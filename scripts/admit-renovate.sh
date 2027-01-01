#!/usr/bin/env bash
# admit-renovate.sh <clone> <base commit> <head commit> <verdict file>
#
# Decides whether a Renovate pull request changes nothing but digest lines of
# the catalogue's own images under chart/, each the digest the registry states
# for its tag (task 34.8), or nothing but a patch of definitions compiled from
# source, each the commit its origin states (task 34.9; Req 3.5, 3.18, 3.19).
# RENOVATE_AUTHOR is the e-mail address Renovate's commits carry as author.
#
# Admitted: one commit by Renovate that holds one of two shapes.
#
# A chart's digest line: digests alone change, 64 hex digits each, in
# chart/**/values.yaml or chart/**/config/values-hardened.yaml. Each closes one
# of the two blocks renovate.json5 reads: the lines repository, tag and digest,
# or registry, repository and tag with the digest on the tag. The image lies in
# the namespace catalogue-policy.yaml declares in the base commit.
#
# A patch of a definition: image/<name>/image.yaml, of the kind
# compile-from-source in the base commit's catalogue-policy.yaml. The version of
# its source rises in the patch part alone; the date of its stamp is a day up to
# today (DHC_TODAY, else the clock's UTC day) and not before the date it replaces;
# and the file is byte for byte what this checkout's refresh-definition.sh writes
# for that version, commit and date.
# It has one git source, and the base commit holds it as the merge base does.
# The refresh is replayed offline on made-up statements, so it proves how the
# lines follow from the three, and nothing about a signature. That is asked of
# this checkout's check-authenticity.sh afterwards, which is ended after
# ADMIT_CHECK_LIMIT seconds (default 900; the tests set it). Last, GitHub is
# asked whether the new commit builds on the present one: a signed commit names
# no version, so an old release would pass under the next version's tag.
#
# Refused, each by a reason of its own: no change at all; a second commit,
# another author; a file that is added, deleted, binary, of a changed mode or of
# neither shape; both shapes in one change; a line that changes a chart's tag or
# names an image outside the namespace; a definition of another kind, that main
# changed since the merge base, with a second git source, from another
# repository, whose version rises further, falls or stays, also when its commit
# changes (a tag that moved is a person's to judge), or whose date is no such day;
# the first line that differs from the replay; a commit that does not build on
# the present one. Anything else is refused by the general reason of its shape.
# Every file is looked at before the end. Only when nothing is refused is the
# registry asked for every line, or the origin for every definition, and a read
# that fails is tried again as definition-lib.sh sets it.
#
# The verdict file: {"verdict": "approve" or "not-admitted", "head": "<commit>",
# "reasons": [{"file", "line", "reason"}]}. The line is the head's; it is null for
# a file as a whole, and so is the file for the change as a whole. "not-admitted"
# is written before anything is read and "approve" last, so a crash never leaves
# an approval.
#
# Exit 0 with either verdict; 1 when the registry or the origin states otherwise,
# also when another read failed; 2 when something could not be read, or the check
# did not end in time. 1 and 2 leave "not-admitted" and one ::error for each
# reason.
#
# The clone holds both commits as data: blobs are read from git, never from the
# checkout, and no file of it is run.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/definition-lib.sh
. "$HERE/definition-lib.sh"

[ $# -eq 4 ] || {
  echo "::error::admit-renovate: usage: admit-renovate.sh <clone> <base commit> <head commit> <verdict file>" >&2
  exit 2
}
CLONE="$1" BASE="$2" HEAD="$3" VERDICT="$4"
# A replace ref in the clone would show git another commit under the head's id,
# and the approval would stand on one that nobody looked at.
export GIT_NO_REPLACE_OBJECTS=1

defused() { # stdin -> the same text; the runner reads "##[" as a command anywhere in a line
  LC_ALL=C sed 's/##\[/## [/g'
}

write_verdict() { # <verdict>, the list of reasons as JSON on stdin -> the verdict file
  jq -e --arg v "$1" --arg h "$HEAD" '{verdict: $v, head: $h, reasons: .}' > "$VERDICT" ||
    { echo "::error::admit-renovate: $VERDICT: the verdict cannot be written" >&2; exit 2; }
}
whole_change() { # <reason> -> a list with this one reason, without file and line
  jq -n --arg r "$1" '[{file: null, line: null, reason: $r}]'
}
refuse() { # the list of reasons as JSON on stdin -> "not-admitted", one line for each reason, exit 0
  write_verdict not-admitted
  jq -r '.reasons[] | "admit-renovate: not admitted: "
    + (if .file then .file + (if .line then " line \(.line)" else "" end) + ": " else "" end) + .reason' "$VERDICT" | defused
  exit 0
}
fail() { # <exit code>, the list of reasons as JSON on stdin -> "not-admitted", one ::error for each reason
  write_verdict not-admitted
  # GitHub reads %, a line break and, in a property, : and , as its own syntax.
  jq -r 'def text: gsub("%"; "%25") | gsub("\r"; "%0D") | gsub("\n"; "%0A");
    def property: text | gsub(":"; "%3A") | gsub(","; "%2C");
    .reasons[] | "::error"
    + (if .file then " file=" + (.file | property) + (if .line then ",line=\(.line)" else "" end) else "" end)
    + "::admit-renovate: " + (.reason | text) + " (Req 3.19)"' "$VERDICT" | defused >&2
  exit "$1"
}
stop() { # <exit code> <reason> -> "not-admitted" with the reason, and the end
  [ "$1" -ne 0 ] || refuse <<< "$(whole_change "$2")"
  fail "$1" <<< "$(whole_change "$2")"
}

line_reason() { # <file> <line> <reason> -> a list with this one reason
  jq -n --arg f "$1" --argjson l "$2" --arg r "$3" '[{file: $f, line: $l, reason: $r}]'
}
stated_digest() { # <image>:<tag> -> the digest the registry states, exit 1 when no attempt read one
  local answer code cause rest attempt=1
  while :; do
    # A crane that hangs is ended after 60s, and killed 5s later if it stays.
    answer=$(timeout -k 5 60 crane digest "$1" < /dev/null 2> "$WORK/err"); code=$?
    if [ "$code" -eq 0 ]; then
      [[ ! "$answer" =~ ^sha256:[0-9a-f]{64}$ ]] || { printf '%s\n' "$answer"; return 0; }
      cause="the answer is no digest"
    else
      # One line of crane's own, inside ours: it cannot start a workflow command.
      cause=$(tr -d '\r' < "$WORK/err" | grep . | tail -n 1)
      cause="crane exit $code: ${cause:-no message}"
    fi
    rest=$(retry_rest "$attempt") || return 1
    attempt=$((attempt + 1))
    echo "retrying $1 in ${rest%%|*}s${rest#*|} (attempt $attempt of $(retry_total)): $cause" | defused >&2
    sleep "${rest%%|*}"
  done
}

write_verdict not-admitted <<< "$(whole_change "the check did not finish")"
[ -n "${RENOVATE_AUTHOR:-}" ] || stop 2 "RENOVATE_AUTHOR is unset or empty"
# Checked here, since timeout reads 0 as no limit.
LIMIT="${ADMIT_CHECK_LIMIT:-900}"
[[ "$LIMIT" =~ ^[1-9][0-9]{0,4}$ ]] || stop 2 "ADMIT_CHECK_LIMIT is no number of seconds from 1 to 99999"
# A full commit id cannot move between two reads, as a branch name can.
for id in "$BASE" "$HEAD"; do
  [[ "$id" =~ ^[0-9a-f]{40}$ ]] || stop 2 "$id is no full commit id"
done
WORK=$(mktemp -d) || stop 2 "a temporary directory could not be created"
trap 'rm -rf "$WORK"' EXIT

from=$(git -C "$CLONE" merge-base "$BASE" "$HEAD") || stop 2 "the merge base of $BASE and $HEAD cannot be read"
tree_of() { # <commit> -> the id of its tree, exit 1 when the tree is not there to read
  local tree
  tree=$(git -C "$CLONE" rev-parse --verify --quiet "$1^{tree}") && git -C "$CLONE" cat-file -e "$tree" &&
    printf '%s\n' "$tree"
}
old_tree=$(tree_of "$from") || stop 2 "the tree of $from cannot be read"
new_tree=$(tree_of "$HEAD") || stop 2 "the tree of $HEAD cannot be read"
[ "$old_tree" != "$new_tree" ] || stop 0 "no change"
commits=$(git -C "$CLONE" rev-list --count "$from..$HEAD") || stop 2 "the commits up to $HEAD cannot be read"
[ "$commits" = 1 ] || stop 0 "the change is $commits commits; one by Renovate is admitted"
author=$(git -C "$CLONE" show -s --format=%ae "$HEAD") || stop 2 "$HEAD: the author cannot be read"
[ "$author" = "$RENOVATE_AUTHOR" ] || stop 0 "the commit is by another author than Renovate"
# One commit can still be a merge, of the merge base and an older commit.
parents=$(git -C "$CLONE" rev-list --parents -n 1 "$HEAD") || stop 2 "$HEAD cannot be read"
[ "$parents" = "$HEAD $from" ] || stop 0 "the merge base is not the commit's only parent"

# The policy is the base commit's: a pull request cannot widen it for itself.
git -C "$CLONE" cat-file blob "$BASE:catalogue-policy.yaml" > "$WORK/policy" ||
  stop 2 "catalogue-policy.yaml cannot be read in $BASE"

# Prints "<image>:<tag> <digest> <line> <file>" for each changed line of a chart,
# or "<name> <commit> <line> <file>" for each definition, "<repository> <present
# commit> <commit> <line> <file>" in $WORK/histories, and the definition in
# $WORK/tree as the head has it; exit 3 when any part of the change is
# refused, the reasons as JSON in $WORK/reasons.
# -I: no module is loaded from the working directory.
python3 -I - "$CLONE" "$from" "$HEAD" "$WORK" "$HERE" "$BASE" > "$WORK/pins" 2> "$WORK/err" <<'PY'
import datetime, json, os, re, subprocess, sys, yaml
clone, base, head, work, here, main = sys.argv[1:] # base is the merge base, main the base commit
UNKNOWN = "the change is not digest lines of the catalogue's own images alone"
NO_PATCH = "the change is not a patch as scripts/refresh-definition.sh writes it"
reasons = []
def refuse(file, line, reason):
    entry = {"file": file, "line": line, "reason": reason}
    if entry not in reasons:
        reasons.append(entry)
def finish():
    with open(f"{work}/reasons", "w") as out:
        json.dump(reasons, out)
    sys.exit(3 if reasons else 0)
def need(held): # what the whole change must hold
    if not held:
        refuse(None, None, UNKNOWN)
        finish()
def output(*command, cwd=clone, env=None): # what a command prints, run in the clone
    return subprocess.run(command, cwd=cwd, env=env, check=True, stdout=subprocess.PIPE).stdout
def put(path, content): # a file below the work directory
    os.makedirs(os.path.dirname(f"{work}/{path}"), exist_ok=True)
    with open(f"{work}/{path}", "wb") as out:
        out.write(content)
def lines(commit, path):
    return output("git", "cat-file", "blob", f"{commit}:{path}").split(b"\n")
policy = yaml.safe_load(open(f"{work}/policy", "rb"))
namespace = policy["verification"]["registry"]
if not isinstance(namespace, str) or not namespace:
    sys.exit("catalogue-policy.yaml: verification.registry is no text")
from_source = [name for name, product in (policy.get("products") or {}).items()
               if product["kind"] == "compile-from-source"]

# git's own listing, NUL-separated: ":<old mode> <new mode> <blob> <blob> <status>", <path>.
listing = output("git", "diff-tree", "-r", "-z", "--raw", "--no-renames", "--ignore-submodules=none",
                 base, head).split(b"\0")
files = [(*entry[1:].split(b" "), path) for entry, path in zip(listing[0::2], listing[1::2])]
# A path that holds a line break could pass for a second header of the record.
need(files and not any(b"\n" in path for *_, path in files))
# pr-change.sh has no record for a file that becomes a link or the like. Such a
# change is refused below in any case, so it goes without the binary marks.
record = None
if not any(status == b"T" for *_, status, _ in files):
    record = output(f"{here}/pr-change.sh", base, head).split(b"\n")
KINDS = {b"A": "added", b"D": "deleted", b"M": "modified", b"T": "modified"}
charts, definitions = [], []
for old_mode, new_mode, _, _, letter, path in files:
    # Printable ASCII alone, so a path stays on its line in the log.
    if not re.fullmatch(rb"[ -~]+", path) or letter not in KINDS:
        refuse(None, None, UNKNOWN)
        continue
    status, old_mode, new_mode, path = KINDS[letter], old_mode.decode(), new_mode.decode(), path.decode()
    if status != "modified":
        refuse(path, None, f"the file is {status}")
        continue
    if old_mode != new_mode:
        refuse(path, None, f"the file's mode changes from {old_mode} to {new_mode}")
    binary = record and re.fullmatch(rb"-binary [0-9a-f]{40}", record[
        record.index(f"modified {old_mode} {new_mode} {path}".encode()) + 1])
    if binary:
        refuse(path, None, "the file is binary")
    definition = re.fullmatch(r"image/([a-z0-9][a-z0-9-]*)/image\.yaml", path)
    if definition and definition[1] not in from_source:
        refuse(path, None, "no compile-from-source definition")
    elif not definition and not re.fullmatch(r"chart/.+/(config/values-hardened|values)\.yaml", path):
        refuse(path, None, "3.12 admits a chart's values file alone")
    elif binary or letter == b"T": # no lines to compare
        continue
    elif not new_mode.startswith("100"): # a symbolic link
        refuse(path, None, UNKNOWN)
    elif definition:
        definitions.append((definition[1], path))
    else:
        charts.append((path, old_mode != new_mode))
need(charts or definitions or reasons)
if charts and definitions:
    refuse(None, None, "a chart's digest line and a definition in one change; one shape is admitted")

# The blobs are compared, not the record: a line keeps its place in the file.
part = rb"[a-z0-9]+(?:[._-]+[a-z0-9]+)*"  # no "..", which could leave the namespace
path_of = part + rb"(?:/" + part + rb")*"
tag = rb"(?P<tag>[A-Za-z0-9_][A-Za-z0-9_.-]*)"
digest = rb"sha256:(?P<hex>[0-9a-f]{64})"
# The two blocks, three lines each, the digest on the last one.
blocks = [
    rb'(?P<indent> *)repository: +(?P<repository>' + path_of + rb') *\n'
    rb'(?P=indent)tag: +(?P<q1>"?)' + tag + rb'(?P=q1) *\n'
    rb'(?P=indent)digest: +(?P<q2>"?)' + digest + rb'(?P=q2) *',
    rb'(?P<indent> *)registry: +(?P<q1>"?)(?P<registry>' + part + rb')(?P=q1) *\n'
    rb'(?P=indent)repository: +(?P<q2>"?)(?P<repository>' + path_of + rb')(?P=q2) *\n'
    rb'(?P=indent)tag: +(?P<q3>"?)' + tag + rb'@' + digest + rb'(?P=q3) *',
]
def at(side, end): # the block whose last line is line index end, or None
    text = b"\n".join(side[end - 2:end + 1]) if 2 <= end < len(side) else b""
    return re.fullmatch(blocks[0], text) or re.fullmatch(blocks[1], text)
def image_of(m):
    return b"/".join(m[name] for name in ("registry", "repository") if name in m.groupdict()).decode()
def around_hex(m):
    return m.string[:m.start("hex")], m.string[m.end("hex"):]

def digest_lines(): # the first shape: each changed line is a digest alone
    for path, mode_changes in charts:
        old, new = lines(base, path), lines(head, path)
        changed = [n for n in range(len(new)) if old[n:n + 1] != new[n:n + 1]]
        # Lines added or removed leave no pairs to compare.
        if len(old) != len(new) or not (changed or mode_changes):
            refuse(path, None, UNKNOWN)
            continue
        for n in changed:
            before, after = at(old, n), at(new, n)
            if before and after and around_hex(before) == around_hex(after):
                if image_of(after).startswith(namespace + "/"):
                    print(f"{image_of(after)}:{after['tag'].decode()} sha256:{after['hex'].decode()} {n + 1} {path}")
                else:
                    refuse(path, n + 1, f"the image is outside {namespace}")
                continue
            # A tag on a line of its own stands one line above the block's end.
            for end in (n, n + 1):
                before, after = at(old, end), at(new, end)
                if before and after and image_of(before) == image_of(after) and before["tag"] != after["tag"]:
                    tag_line = end - 2 + after.string.count(b"\n", 0, after.start("tag"))
                    refuse(path, tag_line + 1, "the tag changes; 3.12 admits a digest alone")
                    break
            else:
                refuse(path, n + 1, UNKNOWN)

# The first line of each kind is the one the refresh and the check read.
source = (rb".*git\+https://", rb" *- url: git\+https://github\.com/(?P<repository>[\w-]+/[\w-]+)\.git#"
          rb"(?P<tag>(?P<v>v?)(?P<version>(?:(?:0|[1-9]\d{0,8})\.){2}(?:0|[1-9]\d{0,8})))")
# What the refresh and the check take for a source, wherever it stands in a line.
any_source = rb"git\+https://[^#\"]+#v?[0-9]"
checksum = (rb"\s*checksum:", rb" *checksum: (?P<commit>[0-9a-f]{40})")
stamp = (rb"\s*#\s*authenticity:", rb" *# authenticity: .*, (?P<date>\d{4}-\d{2}-\d{2})")
def first(side, kind): # the index of the first line of this kind, and its match when it is written strictly
    begins, whole = kind
    for n, line in enumerate(side):
        if re.match(begins, line):
            return n, re.fullmatch(whole, line)
    return None, None
def replayed(name, old, n, was, tag, commit, date): # the base's file as the refresh writes it for these three
    tagged = old[:n] + [was.string[:was.start("tag")] + tag] + old[n + 1:]
    put(f"replay/{name}/image.yaml", b"\n".join(tagged))
    # Made up: "verified" for the commit, which also stands in for the tag object.
    # The real answer is check-authenticity.sh's, below.
    valid = {"verified": True, "reason": "valid"}
    for kind in ("commits", "git/tags"):
        put(f"api/repos/{was['repository'].decode()}/{kind}/{commit}",
            json.dumps({"verification": valid, "commit": {"verification": valid},
                        "tag": tag.decode(), "object": {"type": "commit", "sha": commit}}).encode())
    output(f"{here}/refresh-definition.sh", f"{work}/replay/{name}", cwd=work, env={
        **os.environ, "DHC_GITHUB_API": f"file://{work}/api", "REFRESH_TODAY": date,
        "REFRESH_SHA_OVERRIDE": commit, "REFRESH_TAG_SHA_OVERRIDE": commit})
    with open(f"{work}/replay/{name}/image.yaml", "rb") as result:
        return result.read().split(b"\n")
today = datetime.date.fromisoformat(os.environ.get("DHC_TODAY") or f"{datetime.datetime.now(datetime.timezone.utc):%F}")
def is_day(text): # a day of the calendar, today at the latest
    try:
        return datetime.date.fromisoformat(text) <= today
    except ValueError:
        return False
def patch(name, path): # one definition: refused by the first reason that holds, or printed and put into the tree
    # Mode and blob; nothing where the file is gone.
    if len({output("git", "ls-tree", "--full-tree", "-z", commit, "--", path) for commit in (base, main)}) > 1:
        return refuse(path, None, "main changed the file since the merge base")
    old, new = lines(base, path), lines(head, path)
    if sum(len(re.findall(any_source, line)) for line in old if not re.match(rb"\s*#", line)) > 1:
        return refuse(path, None, "the definition has more than one git source")
    (n, was), (at_source, now) = first(old, source), first(new, source)
    (_, old_pin), (at_pin, pin) = first(old, checksum), first(new, checksum)
    (_, old_stamped), (at_stamp, stamped) = first(old, stamp), first(new, stamp)
    if not (was and now):
        return refuse(path, None, NO_PATCH)
    if was["repository"] != now["repository"]:
        return refuse(path, at_source + 1, "the source is another repository")
    before, after = ([int(number) for number in m["version"].split(b".")] for m in (was, now))
    if was["v"] != now["v"]:
        return refuse(path, None, NO_PATCH)
    if after < before:
        return refuse(path, at_source + 1, "the version falls; 3.5 admits a patch")
    for old_number, new_number, which in zip(before, after, ("major", "minor")):
        if new_number != old_number:
            return refuse(path, at_source + 1, f"the version rises in its {which} part; 3.5 admits a patch")
    if not (old_pin and pin) or at_stamp is None:
        return refuse(path, None, NO_PATCH)
    commit = pin["commit"].decode()
    if after == before:
        if old_pin["commit"] == pin["commit"]:
            return refuse(path, None, "neither the version nor the commit changes")
        # A tag that moved: the origin may verify the new commit, and a person decides.
        return refuse(path, at_pin + 1, "the commit changes and the version stays; 3.5 admits a patch")
    if not (stamped and is_day(stamped["date"].decode())):
        return refuse(path, at_stamp + 1, "the date is no day up to today")
    # A first stamp has no date yet. Written as they are, the dates sort as text.
    if old_stamped and stamped["date"] < old_stamped["date"]:
        return refuse(path, at_stamp + 1, "the date is before the one it replaces")
    want = replayed(name, old, n, was, now["tag"], commit, stamped["date"].decode())
    if want != new:
        differs = next((i for i, (a, b) in enumerate(zip(want, new)) if a != b), min(len(want), len(new)))
        # Where the end is cut off, the last line there is; what follows the final line break is none.
        last = len(new) - (new[-1] == b"")
        return refuse(path, min(differs + 1, last), "the line is not what scripts/refresh-definition.sh writes")
    put(f"tree/{path}", b"\n".join(new))
    print(f"{name} {commit} {at_pin + 1} {path}")
    with open(f"{work}/histories", "a") as histories:
        print(was["repository"].decode(), old_pin["commit"].decode(), commit, at_pin + 1, path, file=histories)
def patches(): # the second shape: each definition is what the refresh writes for a patch
    for name, path in definitions:
        patch(name, path)
    # These definitions alone, so no other origin is asked.
    if definitions:
        put("tree/catalogue-policy.yaml", json.dumps({"active_set": [name for name, _ in definitions]}).encode())

digest_lines()
patches()
finish()
PY
code=$?
defused < "$WORK/err" >&2
case $code in
  0) [ -s "$WORK/pins" ] || stop 2 "the changed lines cannot be read" ;;
  3) refuse < "$WORK/reasons" ;;
  *) stop 2 "the changed lines cannot be read" ;;
esac

right=0 differs=0 unread=0 related=0 unrelated=0
ask_registry() { # each changed line of a chart against the registry -> the reasons
  local ref written line path stated
  while read -r ref written line path; do
    if ! stated=$(stated_digest "$ref"); then
      unread=1
      line_reason "$path" "$line" "origin not read: $ref, after $(retry_total) attempts"
    elif [ "$stated" != "$written" ]; then
      differs=1
      line_reason "$path" "$line" "the change writes $written, the registry states $stated for $ref"
    else
      right=$((right + 1))
    fi
  done < "$WORK/pins"
}
ask_origins() { # each definition by check-authenticity.sh -> the reasons
  local name written line path record code want=0
  # From $WORK: neither git nor python reads a file of the caller's directory.
  # Its stdout is left out: the ::error lines there are written here.
  # Without --foreground, timeout ends all that the check started with it.
  (cd "$WORK" && timeout -k 5 "$LIMIT" "$HERE/check-authenticity.sh" "$WORK/tree" "$WORK/records" \
    < /dev/null 2> "$WORK/err" > /dev/null); code=$?
  defused < "$WORK/err" >&2
  # The check itself ends with 0, 1 or 2; 137 is a check that had to be killed.
  case $code in
    124 | 137)
      unread=1
      whole_change "origin not read: check-authenticity.sh did not end within ${LIMIT}s"
      return ;;
  esac
  while read -r name written line path; do
    # One record, or none that counts.
    record=$(jq -cs --arg d "$name" 'map(select(.definition == $d)) | if length == 1 then .[0]
      else {ok: null, detail: "\(length) records by check-authenticity.sh for \($d)"} end' "$WORK/records") || record=""
    case "$(jq -r .ok <<< "$record")" in
      true) right=$((right + 1)) ;;
      false)
        differs=1
        line_reason "$path" "$line" "the change writes $written; check-authenticity: $(jq -r .detail <<< "$record")" ;;
      *) unread=1; line_reason "$path" "$line" "origin not read: $(jq -r .detail <<< "$record")" ;;
    esac
  done < "$WORK/pins"
  [ "$unread" -eq 0 ] || want=2
  [ "$differs" -eq 0 ] || want=1
  [ "$code" -eq "$want" ] || {
    unread=1
    whole_change "check-authenticity.sh ended with exit $code, its records say $want"
  }
}
ask_histories() { # whether each new commit builds on the present one -> the reasons
  local repository present written line path answer status which
  while read -r repository present written line path; do
    which="GitHub's comparison of ${present:0:12} with ${written:0:12}"
    if ! answer=$(github_read "repos/$repository/compare/$present...$written"); then
      unread=1; line_reason "$path" "$line" "origin not read: $which at $answer"
      continue
    fi
    status=$(jq -r .status <<< "$answer" 2> /dev/null)
    case "$status" in
      ahead) related=$((related + 1)) ;;
      behind | diverged | identical)
        unrelated=1
        line_reason "$path" "$line" "the new commit does not build on the present one, ${present:0:12}: GitHub compares it as $status" ;;
      *) unread=1; line_reason "$path" "$line" "origin not read: $which: no status in the answer" ;;
    esac
  done < "$WORK/histories"
}
if [ -d "$WORK/tree" ]; then
  ask_origins
  [ "$differs$unread" != 00 ] || ask_histories
else
  ask_registry
fi > "$WORK/answers"
# A value that differs outweighs a read that failed: the exit is 1.
[ "$differs" -eq 0 ] || fail 1 <<< "$(jq -s add "$WORK/answers")"
[ "$unread" -eq 0 ] || fail 2 <<< "$(jq -s add "$WORK/answers")"
# No value is wrong here, so no error: a person decides.
[ "$unrelated" -eq 0 ] || refuse <<< "$(jq -s add "$WORK/answers")"

# Counted, so a loop that did not run cannot end in "approve".
[ "$right" -eq "$(wc -l < "$WORK/pins")" ] || stop 2 "not every changed value was compared with its origin"
[ ! -d "$WORK/tree" ] || [ "$related" -eq "$right" ] || stop 2 "not every new commit was compared with the present one"
# The message first: when it fails, the verdict and the exit still agree.
echo "admit-renovate: $HEAD is admitted"
write_verdict approve <<< "[]"
