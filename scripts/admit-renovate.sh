#!/usr/bin/env bash
# admit-renovate.sh <clone> <base commit> <head commit> <verdict file>
#
# Decides whether a Renovate pull request changes nothing but digest lines of
# the catalogue's own images under chart/, each the digest the registry states
# for its tag (Req 3.18, 3.19; task 34.8). RENOVATE_AUTHOR is the e-mail address
# Renovate's commits carry as author.
#
# Admitted: one commit by Renovate that changes digests alone, 64 hex digits
# each, in chart/**/values.yaml or chart/**/config/values-hardened.yaml. Each
# closes one of the two blocks renovate.json5 reads: the lines repository, tag
# and digest, or registry, repository and tag with the digest on the tag. The
# image lies in the namespace catalogue-policy.yaml declares in the base commit.
#
# Refused, each by a reason of its own: no change at all; a second commit,
# another author; a file that is added, deleted, binary, of a changed mode or no
# chart's values file; a line that changes a tag or names an image outside the
# namespace. Anything else is refused by one general reason. Every file and line
# is looked at before the end. Only when nothing is refused is the registry
# asked, for every line, and a read that fails is tried again as
# definition-lib.sh sets it.
#
# The verdict file: {"verdict": "approve" or "not-admitted", "head": "<commit>",
# "reasons": [{"file", "line", "reason"}]}. The line is the head's; it is null for
# a file as a whole, and so is the file for the change as a whole. "not-admitted"
# is written before anything is read and "approve" last, so a crash never leaves
# an approval.
#
# Exit 0 with either verdict; 1 when the registry states another digest, also
# when another read failed; 2 when something could not be read. 1 and 2 leave
# "not-admitted" and one ::error for each reason.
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

# The namespace is the base commit's: a pull request cannot widen it for itself.
git -C "$CLONE" cat-file blob "$BASE:catalogue-policy.yaml" > "$WORK/policy" ||
  stop 2 "catalogue-policy.yaml cannot be read in $BASE"

# Prints "<image>:<tag> <digest> <line> <file>" for each changed line; exit 3
# when any part of the change is refused, the reasons as JSON in $WORK/reasons.
# -I: no module is loaded from the working directory.
python3 -I - "$CLONE" "$from" "$HEAD" "$WORK" "$HERE/pr-change.sh" > "$WORK/pins" 2> "$WORK/err" <<'PY'
import json, re, subprocess, sys, yaml
clone, base, head, work, pr_change = sys.argv[1:]
UNKNOWN = "the change is not digest lines of the catalogue's own images alone"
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
def output(*command): # what a command prints, run in the clone
    return subprocess.run(command, cwd=clone, check=True, stdout=subprocess.PIPE).stdout
def lines(commit, path):
    return output("git", "cat-file", "blob", f"{commit}:{path}").split(b"\n")
namespace = yaml.safe_load(open(f"{work}/policy", "rb"))["verification"]["registry"]
if not isinstance(namespace, str) or not namespace:
    sys.exit("catalogue-policy.yaml: verification.registry is no text")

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
    record = output(pr_change, base, head).split(b"\n")
KINDS = {b"A": "added", b"D": "deleted", b"M": "modified", b"T": "modified"}
paths = []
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
    if not re.fullmatch(r"chart/.+/(config/values-hardened|values)\.yaml", path):
        refuse(path, None, "3.12 admits a chart's values file alone")
    elif binary or letter == b"T": # no lines to compare
        continue
    elif not new_mode.startswith("100"): # a symbolic link
        refuse(path, None, UNKNOWN)
    else:
        paths.append((path, old_mode != new_mode))
need(paths or reasons)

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

for path, mode_changes in paths:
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
finish()
PY
code=$?
defused < "$WORK/err" >&2
case $code in
  0) [ -s "$WORK/pins" ] || stop 2 "the changed lines cannot be read" ;;
  3) refuse < "$WORK/reasons" ;;
  *) stop 2 "the changed lines cannot be read" ;;
esac

right=0 differs=0 unread=0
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
done < "$WORK/pins" > "$WORK/answers"
# A digest that differs outweighs a read that failed: the exit is 1.
[ "$differs" -eq 0 ] || fail 1 <<< "$(jq -s add "$WORK/answers")"
[ "$unread" -eq 0 ] || fail 2 <<< "$(jq -s add "$WORK/answers")"

# Counted, so a loop that did not run cannot end in "approve".
[ "$right" -eq "$(wc -l < "$WORK/pins")" ] || stop 2 "not every changed line was compared with the registry"
# The message first: when it fails, the verdict and the exit still agree.
echo "admit-renovate: $HEAD is admitted"
write_verdict approve <<< "[]"
