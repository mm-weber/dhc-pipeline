#!/usr/bin/env bash
# definition-lib.sh — reading a definition's published identity. Sourced, not run.
#
# One fact, four readers. A definition's directory name equalled the last segment
# of its `image:` for every definition until image/valkey-compat/, which publishes
# to its runtime sibling's repository as a `-compat` tag (docs/CONVENTIONS.md,
# "Naming"). Everything that has to map between a directory and a published image
# name goes through here: scripts/compile-vex.sh, scripts/lint-pins.sh,
# scripts/lint-vex-product.sh, and build.yml's affected-definitions step.
# scripts/lint-log-anchors.sh goes through here too: its Python asks
# definitions_publishing through a shell that sources this file (Req 6.74).
#
# Shared rather than copied because of the failure mode, not the line count. The
# reader that misses a spelling does not error — it resolves to the directory
# name, which Trivy never produces, and a statement that suppresses nothing
# reports as a clean compile. Four copies of this awk is four places a quoting
# fix has to land and three chances to leave one of them inert.

# push_selection: the push-time selection of build.yml's job "affected
# definitions", the one place it is written. Reads changed paths on stdin, one
# per line, and prints "<name>\t<path>" for each path that makes a push to main
# pick definition <name>: today image/<name>/image.yaml alone (build.yml, VEX
# and accepted-risk files pick a definition only on a pull request). build.yml
# takes the names from it; scripts/apply-tags.sh asks it whether a newer
# commit on main changes the inputs of the definition it tags (Req 2.34), so
# the two cannot disagree. The catalogue's active set filters the job's picks
# afterwards and is not read here.
push_selection() {
  awk -F/ '$1=="image" && NF>=3 && $3=="image.yaml" { print $2 "\t" $0 }'
}

# The repository a definition publishes, verbatim from its top-level `image:`.
# Tolerates a trailing comment and surrounding quotes; first match wins, because
# `image:` is a single top-level scalar.
published_repository() { # definition path
  awk 'sub(/^image:[[:space:]]*/, "") {
         sub(/[[:space:]]*#.*$/, ""); sub(/[[:space:]]+$/, "")
         gsub(/^["'\'']|["'\'']$/, "")
         print; exit
       }' "$1"
}

# Every definition under <root>/image whose published repository ends in <name>,
# as paths relative to <root>. Two results is the runtime/variant case and is
# normal; callers that need one comparison value can take the first, since all
# of them publish the same repository by construction.
#
# Keyed on the published repository rather than on a `-<variant>` name suffix, so
# the three cert-manager definitions — one monorepo, three repositories — are
# correctly not a set.
definitions_publishing() { # root, image name
  local f repo
  for f in "$1"/image/*/image.yaml; do
    [ -f "$f" ] || continue
    repo="$(published_repository "$f")"
    [ "${repo##*/}" = "$2" ] && printf '%s\n' "${f#"$1"/}"
  done
  return 0 # a non-matching last iteration is not a failure
}

# --- the active set (Req 1.13, 1.14, 1.19; task 14.1) -------------------------
# catalogue-policy.yaml's `active_set:` names each definition directory the
# catalogue builds, tracks, tests and publishes. This is its one reader: the
# names, one per line, in declared order. Malformed input is a refusal (exit 2,
# a ::error naming the problem) rather than an empty answer, because Req 1.14
# makes the set the SOLE source of matrix candidates, and an empty matrix is
# indistinguishable from a catalogue with nothing to do (the schedule branch
# that diffed HEAD~1 and rebuilt nothing, review 1.10, is the failure shape).
# Refused: no policy file, no or empty or non-list active_set, a non-string
# entry, a duplicate, and an entry with no image/<name>/image.yaml (Req 1.19).
# A directory the list does not name is inactive, not an error: that is the
# switch. python3 + PyYAML, not yq: the runner and the devcontainer ship
# different yq dialects (check-visibility.sh precedent).
active_definitions() { # root -> the active definition names, one per line
  local root="${1%/}"
  if [ ! -f "$root/catalogue-policy.yaml" ]; then
    printf '::error::active_definitions: no catalogue-policy.yaml under %s (Req 1.13)\n' "$root" >&2
    return 2
  fi
  python3 - "$root" <<'PY'
import os, sys, yaml
root = sys.argv[1]
doc = yaml.safe_load(open(os.path.join(root, "catalogue-policy.yaml"))) or {}
names = doc.get("active_set") if isinstance(doc, dict) else None
def refuse(msg):
    print(f"::error file=catalogue-policy.yaml::active_definitions: {msg} (Req 1.13)", file=sys.stderr)
    sys.exit(2)
if not isinstance(names, list) or not names:
    refuse("active_set must be a non-empty list of definition directory names; a catalogue that builds nothing says so by an empty image/ tree, not by an empty set")
seen = set()
for n in names:
    if not isinstance(n, str) or not n or "/" in n:
        refuse(f"active_set entry {n!r} is not a definition directory name")
    if n in seen:
        refuse(f"active_set names {n} twice")
    seen.add(n)
    if not os.path.isfile(os.path.join(root, "image", n, "image.yaml")):
        refuse(f"active_set entry '{n}' has no definition: image/{n}/image.yaml does not exist (Req 1.19)")
for n in names:
    print(n)
PY
}

# --- the mapping the matrices need (Req 1.14, 1.18, 5.2; task 14.2) ----------

# source_repository <definition> -> the GitHub owner/repo of the definition's
# first git+ source, the depName Renovate tracks and groups bumps under
# (Req 3.3); empty for a repackaged tarball. The second half of Req 1.18's
# "group": two definitions bumped from one source move together.
source_repository() { # definition path
  sed -nE 's#.*url:[[:space:]]*["'\'']?git\+https://github\.com/([^/"'\'' ]+/[^/"'\'' #]+).*#\1#p' "$1" \
    | head -n1 | sed -E 's#\.git$##'
}

# definition_tags <image.yaml> -> the definition's declared `tags:`, one per
# line, declared order; nothing without the key. This is the reading behind
# "supported": a tag some current definition lists (requirements.md, Terms).
# The enumeration and the catalogue page's definitions list both read
# through it (task 15.8), so the two cannot disagree on what a definition
# declares. python3 rather than yq: the runner ships mikefarah yq, the
# devcontainer a python wrapper, and their dialects disagree.
definition_tags() { # definition path
  python3 - "$1" <<'PY'
import sys, yaml
for t in (yaml.safe_load(open(sys.argv[1])) or {}).get("tags") or []:
    print(t)
PY
}

# published_tags <image.yaml> -> the same list as text: an unquoted 2.10 stays
# 2.10, where definition_tags reads a YAML number (2.1). For comparing a tag by
# its spelling. Block style only; lint-pins.sh refuses a flow-style tags:.
published_tags() { # definition path
  awk '/^tags:[[:space:]]*$/ { intags = 1; next }
       intags && sub(/^[[:space:]]*-[[:space:]]*/, "") {
         sub(/[[:space:]]*#.*$/, ""); sub(/[[:space:]]+$/, "")
         gsub(/^["'\'']|["'\'']$/, "")
         print; next
       }
       intags && /^[^[:space:]]/ { intags = 0 }' "$1"
}

# chart_deploys <chart.yaml> -> the definition directories the chart declares
# it deploys (task 14.2's `deploys:` list), one per line, declared order;
# nothing when the list is absent. The e2e matrix and 14.3's probe lint map
# definitions to chart-backed components through this, never through name
# prefixes: three definitions share cert-manager's chart, and the valkey
# chart deploys the compat variant on the runtime definition's behalf.
chart_deploys() { # chart.yaml path
  python3 - "$1" <<'PY'
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1])) or {}
for n in (doc.get("deploys") or []) if isinstance(doc, dict) else []:
    if isinstance(n, str) and n:
        print(n)
PY
}

# chart_probe <chart.yaml> -> the functional probe the chart declares for the
# e2e suite (task 14.3's `probe:`, Req 5.5), a registration name the suite
# resolves (test/e2e, the `probes` registry); nothing when none is declared.
# A value that is not a string is refused (exit 2) naming the file: there is
# no placeholder shape, a chart with nothing to prove declares no probe.
chart_probe() { # chart.yaml path
  python3 - "$1" <<'PY'
import sys, yaml
path = sys.argv[1]
doc = yaml.safe_load(open(path)) or {}
p = doc.get("probe") if isinstance(doc, dict) else None
if p is None:
    sys.exit(0)
if not isinstance(p, str):
    print(f"::error file={path}::chart_probe: probe must be a registration name (a string), got {p!r} (Req 5.5)", file=sys.stderr)
    sys.exit(2)
print(p)
PY
}

# active_components <root> -> one line per chart directory whose deploys list
# meets the active set: "<chart>\t<its active definitions, space-separated,
# declared order>". A chart deploying only inactive definitions is not a
# component today; one deploying a mix keeps its active definitions. Reads the
# active set through active_definitions, so a malformed set is that refusal.
active_components() { # root
  local root="${1%/}" active f c d keep
  active=$(active_definitions "$root") || return $?
  for f in "$root"/chart/*/chart.yaml; do
    [ -f "$f" ] || continue
    c="${f%/chart.yaml}"; c="${c##*/}"
    keep=""
    while IFS= read -r d; do
      [ -n "$d" ] || continue
      if printf '%s\n' "$active" | grep -qxF -- "$d"; then keep="${keep:+$keep }$d"; fi
    done < <(chart_deploys "$f")
    [ -n "$keep" ] && printf '%s\t%s\n' "$c" "$keep"
  done
  return 0
}

# --- the functional proof per definition (Req 5.8 to 5.10; task 17.2) --------
# catalogue-policy.yaml's `proofs:` map names, per definition, how the
# catalogue proves it works: the kind of proof and, for a `none` entry, the
# reason (Req 5.8 to 5.10; task 17.2; design Decision 14). This is its
# reader: one line per entry, name, kind and reason, tab-separated, in
# declared order. A none entry carries no date on purpose: the gap is printed
# by name on every validation run instead, and the chart pull request that
# closes it follows the first publish (Decision 14, the owner's call of
# 2026-10-16).
#
# Malformed input is a refusal by name (exit 2, a ::error naming the entry;
# Req 5.10), never an empty answer and never a traceback, in the order the
# code checks it: a `proofs:` that is not a map, or an entry that is not one
# (`app: none`); an entry naming a definition outside the active set, since a
# declaration for nothing is a stale record that leaves with the deactivation
# (the set is read through active_definitions, so a malformed set is that
# refusal); a kind other than chart or none, because the catalogue implements
# those two and no other, and a kind nobody implements would read as a proof
# that nobody runs; a none entry without a reason (absent, or blank), because
# a declared gap says why it is there; an entry of either kind with a reason
# of more than one line, because an entry is printed as one line and a second
# one would be lost or read as another entry. The reason is judged and printed
# with the whitespace at its ends stripped. Every
# entry is checked before any is printed, so a refusal prints no entry line
# (the active_definitions shape).
proof_entries() { # root -> one tab-separated line per proofs entry, declared order
  local root="${1%/}" active
  active=$(active_definitions "$root") || return $?
  python3 - "$root" "$active" <<'PY'
import os, sys, yaml
doc = yaml.safe_load(open(os.path.join(sys.argv[1], "catalogue-policy.yaml"))) or {}
entries = doc.get("proofs")
if entries is None:
    entries = {}
active = set(sys.argv[2].splitlines())
def refuse(msg):
    print(f"::error file=catalogue-policy.yaml::proof_entries: {msg} (Req 5.10)", file=sys.stderr)
    sys.exit(2)
if not isinstance(entries, dict):
    refuse(f"proofs must be a map from definition name to an entry with kind and reason, not a {type(entries).__name__}")
for name, entry in entries.items():
    if name not in active:
        refuse(f"proofs entry '{name}' names a definition outside the active set; a declaration for nothing is a stale record, remove it with the deactivation")
    if not isinstance(entry, dict):
        refuse(f"proofs entry '{name}' must be a map with kind (and, for none, a reason), got '{entry}'")
    kind = entry.get("kind", "")
    if kind not in ("chart", "none"):
        refuse(f"proofs entry '{name}' declares kind '{kind}', which this catalogue does not implement; the kinds are chart and none, and a smoke check is no kind of proof: it is declared under smoke:, beside the proof (design Decision 14, amended 2026-12-15)")
    if kind == "none":
        reason = entry.get("reason")
        if reason is None or not str(reason).strip():
            refuse(f"proofs entry '{name}' is a none proof without a reason; a declared gap says why it is there")
    if len(str(entry.get("reason", "")).strip().splitlines()) > 1:
        refuse(f"proofs entry '{name}' is a {kind} proof whose reason has more than one line; each entry is printed as one line, so write the reason on one line")
for name, entry in entries.items():
    print("\t".join((name, entry.get("kind", ""), str(entry.get("reason", "")).strip())))
PY
}

# proof_of <root> <definition> -> the one definition's proof: its proofs entry
# line, in the proof_entries shape, when the map names it; else the single
# word chart, because an active definition no entry declares is proved the
# way Req 5.8 already demands, by the chart that deploys it (Req 5.8 to 5.10;
# task 17.2). Reads through proof_entries rather than parsing the policy a
# second time, so a refused map is that reader's refusal and prints nothing.
proof_of() { # root, definition
  local entries line
  entries=$(proof_entries "$1") || return $?
  while IFS= read -r line; do
    [ "${line%%$'\t'*}" = "$2" ] && { printf '%s\n' "$line"; return 0; }
  done <<<"$entries"
  echo chart
}

# --- the smoke check per definition (Req 5.11 to 5.13; task 17.5) -----------
# catalogue-policy.yaml's `smoke:` map holds, per active definition, the start
# its image is put through once before it is published: the text the start
# must print, `${VERSION}` standing for the definition's version, the
# arguments it is started with, and its entrypoint where the image's own must
# be replaced (Req 5.11 to 5.13; task 17.5). Its form is held by
# catalogue-policy.schema.yaml (Req 7.12). smoke_check is the map's one reader
# of a check, used by the lint and the start alike (smoke_names, below it,
# reads the map's names): one line per field, key and value separated
# by a tab, `text` first, then one `arg` line per argument, then one
# `entrypoint` line per part of the entrypoint, each in declared order. The
# order is the reader's, whatever order the keys are written in. The text is
# printed as written, a trailing blank kept: `${VERSION}` is the start's to
# replace, not the reader's. python3 + PyYAML, not yq, for the reason
# active_definitions gives.
#
# A definition the map does not name is a refusal by name (exit 2, a ::error
# naming it and saying to declare its check; Req 5.13), never an empty answer
# and never a traceback: the start of an image without a check stops with a
# reason. A policy file without a `smoke:` map, or with an empty one, names no
# definition and takes the same refusal. A text holding a line break is
# refused by name the same way, with its own reason: the output is one line
# per field, so the start would take the text's first line for the whole and
# ask less than the check says. So is an argument holding one, named in the
# refusal: the start would cut it in two and start the image with arguments
# nobody declared. So is a part of the entrypoint holding one, named too: the
# image would be started with a program nobody declared. Every refusal comes
# before any line is printed.
smoke_check() { # root, definition -> "text\t<text>", then "arg\t<value>" per argument, then "entrypoint\t<part>" per part
  python3 - "${1%/}" "$2" <<'PY'
import os, sys, yaml
doc = yaml.safe_load(open(os.path.join(sys.argv[1], "catalogue-policy.yaml")))
name = sys.argv[2]
def refuse(msg):
    print(f"::error file=catalogue-policy.yaml::smoke_check: {msg} (Req 5.13)", file=sys.stderr)
    sys.exit(2)
check = (doc.get("smoke") or {}).get(name)
if check is None:
    refuse(f"definition '{name}' has no smoke check; declare its check under smoke:, with the text its start must print")
def one_line(value, what, why, fix): # a field's value, printed as one line of the output, holds no line break
    if "\n" in str(value):
        refuse(f"the smoke check of '{name}' holds a line break in its {what}; the output is one line per field, so the start would {why}: {fix}")
one_line(check["text"], "text", "take the first line for the whole text", "write the text on one line")
for value in check.get("args") or []:
    one_line(value, f"argument {str(value)!r}", "cut the argument in two and start the image with arguments nobody declared", "write each argument on one line")
for part in check.get("entrypoint") or []:
    one_line(part, f"entrypoint's part {str(part)!r}", "cut the part in two and start the image with a program nobody declared", "write each part on one line")
print(f"text\t{check['text']}")
for value in check.get("args") or []:
    print(f"arg\t{value}")
for part in check.get("entrypoint") or []:
    print(f"entrypoint\t{part}")
PY
}

# smoke_names <root>: the names the `smoke:` map holds, one per line, in
# declared order, for the lint to hold against the active set: a check for a
# definition outside it is a stale record, which leaves with the deactivation,
# commented out where it stands (Req 5.13). A policy file without a `smoke:`
# map, or with an empty one, prints nothing: it names no definition. A check
# commented out is no name, since the file is read parsed, where a comment is
# not.
smoke_names() { # root -> the names under smoke:, one per line, declared order
  python3 - "${1%/}" <<'PY'
import os, sys, yaml
doc = yaml.safe_load(open(os.path.join(sys.argv[1], "catalogue-policy.yaml")))
for name in doc.get("smoke") or {}:
    print(name)
PY
}

# smoke_changed <base policy file> <head policy file>: the names whose smoke
# check differs between the two files, one per line, sorted: a check added in
# the head, removed from it, or edited in any of its text, arguments and
# entrypoint (Req 5.14). build.yml's affected-definitions step builds the
# named definitions on a pull request, as it builds the image an accepted-risk
# file names (Req 6.9), so a wrong text is found in the pull request that
# writes it, not in that image's next build. It takes two files, not a root:
# the build hands it the base's text through `git show` into a file. The
# checks are compared parsed, name by name, so the order of the keys or of
# the entries in a file is no change; the order of the arguments, and of the
# entrypoint's parts, is. A file without a `smoke:` map, or with an empty
# one, holds no check: each check of the other file is named.
smoke_changed() { # base policy file, head policy file -> the names whose check differs, one per line, sorted
  python3 - "$1" "$2" <<'PY'
import sys, yaml
base, head = ((yaml.safe_load(open(path)).get("smoke") or {}) for path in sys.argv[1:3])
for name in sorted(set(base) | set(head)):
    if base.get(name) != head.get(name):
        print(name)
PY
}

# --- the removed list (requirements check, finding F8) -----------------------
# catalogue-policy.yaml's `removed:` list records each published pair
# (definition directory, repository) that left the tree, one entry per pair: a
# map with exactly the keys definition, repository (a full reference, host and
# path, without tag or digest), date (a calendar day, read through days.py's
# as_day) and reason, and optionally served_by, whose one value is the string
# upstream: the repository is upstream's, in a fork that moved its image:
# lines. removed_entries is its one reader, with one validation behind two
# functions: removed_pairs prints every entry, removed_upstream the ones marked
# served_by: upstream. Both print definition and repository, tab-separated, one
# line per entry, in declared order; removed_unpublished, further down, reads
# removed_pairs for the repositories no definition in the tree publishes to.
# The reader removed_entries answers for all three: no section, or an empty
# list, prints nothing; anything else it cannot read is a refusal (exit 2, one
# ::error line naming the entry's number, counted from 1, and the problem),
# never an empty answer: an empty answer drops the repository out of the daily
# checks. Refused: no policy file, or one that is not a YAML map; a section
# that is not a list (a bare `removed:` included); an entry that is not a map,
# or has a missing, extra or malformed key (a served_by that is not upstream
# included); a pair declared twice; a second top-level `removed:`, or a key
# repeated in an entry (PyYAML would keep the last one silently). Every entry
# is checked before any is printed.
DEFINITION_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" # where days.py is
removed_pairs() { # root -> "<definition>\t<repository>" per removed entry, declared order
  removed_entries "$1" all
}
removed_upstream() { # root -> the same, of the entries marked served_by: upstream alone
  removed_entries "$1" upstream
}
removed_entries() { # root, all|upstream -> the lines of the two above
  local root="${1%/}"
  if [ ! -f "$root/catalogue-policy.yaml" ]; then
    printf '::error::removed_pairs: no catalogue-policy.yaml under %s\n' "$root" >&2
    return 2
  fi
  python3 - "$root" "$DEFINITION_LIB_DIR" "$2" <<'PY'
import os, re, sys, yaml
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[2])
from days import as_day
KEYS = ("definition", "repository", "date", "reason")
MARK = "served_by"  # optional
HOST = r"(?:localhost|[a-z0-9-]+(?:\.[a-z0-9-]+)+|[a-z0-9-]+(?=:))(?::[0-9]+)?"
SEGMENT = r"[a-z0-9]+(?:(?:\.|__?|-+)[a-z0-9]+)*"
def refuse(msg):
    print(f"::error file=catalogue-policy.yaml::removed_pairs: {msg}", file=sys.stderr)
    sys.exit(2)
try:
    with open(os.path.join(sys.argv[1], "catalogue-policy.yaml"), encoding="utf-8") as f:
        loader = yaml.SafeLoader(f)
        # the nodes beside the document: they still hold a key written twice
        node = loader.get_single_node()
        doc = None if node is None else loader.construct_document(node)
except (yaml.YAMLError, ValueError) as e:
    refuse("the file is not readable as YAML: " + " ".join(str(e).split()))
if not isinstance(doc, dict):
    refuse("the file is not a YAML map")
sections = [v for k, v in node.value if k.value == "removed"]
if len(sections) > 1:
    refuse("the file has the key removed more than once; only the last would be read")
entries = doc.get("removed", [])
if not isinstance(entries, list):
    refuse(f"removed must be a list of entries, not a {type(entries).__name__}")
pairs, marked = [], []
for i, e in enumerate(entries, 1):
    if not isinstance(e, dict):
        refuse(f"removed entry {i} must be a map with the keys {', '.join(KEYS)}, got {e!r}")
    written = [k.value for k, _ in sections[0].value[i - 1].value]
    for k in KEYS:
        if k not in e:
            refuse(f"removed entry {i} has no {k}")
    for k in (*KEYS, MARK):
        if written.count(k) > 1:
            refuse(f"removed entry {i} has the key {k} more than once; only the last would be read")
    for k in e:
        if k not in (*KEYS, MARK):
            refuse(f"removed entry {i} has an unknown key {k!r}; the keys are {', '.join(KEYS)} and, optionally, {MARK}")
    d, r = e["definition"], e["repository"]
    if not isinstance(d, str) or not re.fullmatch(r"[A-Za-z0-9._-]+", d) or d in (".", ".."):
        refuse(f"removed entry {i}: definition {d!r} is not a definition directory name")
    if not isinstance(r, str) or not re.fullmatch(f"{HOST}(?:/{SEGMENT})+", r):
        refuse(f"removed entry {i}: repository {r!r} is not a full reference (host/path) without tag or digest")
    if as_day(e["date"]) is None:
        refuse(f"removed entry {i}: date {str(e['date'])!r} is not a plain ISO date (YYYY-MM-DD)")
    if not isinstance(e["reason"], str) or not e["reason"].strip():
        refuse(f"removed entry {i}: reason must be a non-empty string")
    if MARK in e and e[MARK] != "upstream":
        refuse(f"removed entry {i}: {MARK} {e[MARK]!r} is not upstream, its one accepted value")
    if (d, r) in pairs:
        refuse(f"removed entry {i} declares {d} and {r} twice")
    pairs.append((d, r))
    if MARK in e:
        marked.append((d, r))
for d, r in marked if sys.argv[3] == "upstream" else pairs:
    print(f"{d}\t{r}")
PY
}

# removed_unpublished <root> -> each repository of the removed list that no
# image/*/image.yaml under <root> publishes to, once, sorted (LC_ALL=C), one
# per line; nothing for no section or an empty list. The rescan's status step
# reads these repositories' open rows as removed (Req 6.68; spec item 40), so
# the answer is keyed on the repository an image.yaml publishes to, whichever
# directory publishes it, active or not, never on the entry's directory. The
# list is read through removed_pairs, so a refused list is that refusal (its
# ::error line, nothing printed, exit 2); an image.yaml that cannot be read is
# an ::error line naming it, nothing printed, exit 2. scripts/check-removed.sh
# reads the same two sources, removed_pairs and published_repository, for its
# "still published by a current definition" skip.
removed_unpublished() { # root -> the removed repositories no definition publishes to
  local root="${1%/}" pairs published="" f repo
  pairs=$(removed_pairs "$root") || return $?
  [ -n "$pairs" ] || return 0
  for f in "$root"/image/*/image.yaml; do
    [ -f "$f" ] || continue
    if ! repo=$(published_repository "$f"); then
      printf '::error::removed_unpublished: %s cannot be read\n' "$f" >&2
      return 2
    fi
    published+="$repo"$'\n'
  done
  while IFS= read -r repo; do
    grep -qxF -- "$repo" <<<"$published" || printf '%s\n' "$repo"
  done < <(cut -f2 <<<"$pairs" | LC_ALL=C sort -u)
  return 0
}

# --- authenticity (Req 1.10, 1.11, 3.8; task 11.2) ---------------------------
# Each definition declares, beside its source url, how its upstream's
# authenticity is established:
#   # authenticity: signed-tag              an annotated tag GitHub verifies
#   # authenticity: signed-commit           a lightweight tag on a commit GitHub verifies
#   # authenticity: cross-origin-checksum   two origins state the same checksum
# A refresh appends what it verified and when, so the diff carries the
# evidence: "# authenticity: signed-tag, verified v1.21.2 (GitHub verification:
# valid), 2026-09-06". The class is the first word after the colon.
# shellcheck disable=SC2034  # read by lint-pins.sh, which sources this file
AUTHENTICITY_CLASSES="signed-tag signed-commit cross-origin-checksum"

authenticity_class() { # definition path -> the class (empty: no marker)
  local line
  line=$(grep -m1 -E '^[[:space:]]*#[[:space:]]*authenticity:' "$1" || true)
  [ -n "$line" ] || return 0
  line="${line#*authenticity:}"
  line="${line#"${line%%[![:space:]]*}"}"
  printf '%s' "${line%%[, ]*}"
}

authenticity_stamp() { # definition path, text -> the first marker line becomes "# authenticity: <text>"
  awk -v text="$2" '
    !done && /^[[:space:]]*#[[:space:]]*authenticity:/ {
      match($0, /^[[:space:]]*/); print substr($0, 1, RLENGTH) "# authenticity: " text; done = 1; next
    }
    { print }' "$1" > "$1.tmp" && mv "$1.tmp" "$1"
}

# --- reading an origin, with retries (task 11.6, Req 3.13) -------------------
# A read that fails is tried again three times, resting 10s, 30s and 90s
# between attempts (DHC_RETRY_RESTS, one rest per retry; the tests set it to
# "0 0 0"). Two exceptions, because waiting cannot help or the origin says how
# long to wait: a GitHub primary rate limit (x-ratelimit-remaining: 0) is not
# retried, its budget resets on the hour and the message names when; a
# Retry-After header (GitHub's secondary limit) sets the rest instead, capped
# at 120s (DHC_RETRY_AFTER_CAP). Every retry is one line on stderr naming the
# url, the rest, the attempt and the reason. Worst case, an origin down for
# the whole run: about 130s per read.
retry_total() { local -a rests; read -r -a rests <<<"${DHC_RETRY_RESTS:-10 30 90}"; echo $((${#rests[@]} + 1)); }
retry_rest() { # <attempt that just failed> [Retry-After seconds] -> "<seconds>|<note>" on stdout; exit 1 when no retry is left
  local -a rests; read -r -a rests <<<"${DHC_RETRY_RESTS:-10 30 90}"
  local n="$1" after="${2:-}" cap="${DHC_RETRY_AFTER_CAP:-120}"
  [ "$n" -le "${#rests[@]}" ] || return 1
  if [[ "$after" =~ ^[0-9]+$ ]]; then
    if [ "$after" -gt "$cap" ]; then printf '%s|, Retry-After asked %ss' "$cap" "$after"; else printf '%s|, as Retry-After asks' "$after"; fi
  else
    printf '%s|' "${rests[$((n - 1))]}"
  fi
}
header_value() { # <name> <headers file> -> the last response's value for that header, empty when absent
  grep -i "^${1}:" "$2" | tail -n 1 | cut -d: -f2- | tr -d ' \r\n'
}

# github_attempt <url> <dir> [curl args...] -> one request to GitHub's REST API
# as RENOVATE_TOKEN, a GET unless the curl args say otherwise, no retry: the
# caller decides what is tried again. The token
# reaches curl on stdin (-H @-), written by printf, a shell builtin, so it is
# in no argument list. The body goes to <dir>/body, the headers to
# <dir>/headers. Sets:
#   GH_CODE    the HTTP status; empty when curl failed
#   GH_REASON  "HTTP <status>", with ", GitHub's rate limit" when it is one;
#              curl's last error line when curl failed
#   GH_AFTER   the Retry-After header's value, else empty
#   GH_LIMITED 1 for a 403 or 429 with x-ratelimit-remaining: 0 or a
#              Retry-After header, else empty
github_attempt() { # url, directory, curl args
  local url="$1" dir="$2" remaining=""
  shift 2
  GH_CODE="" GH_REASON="" GH_AFTER="" GH_LIMITED=""
  rm -f "$dir/body" "$dir/headers"
  if ! GH_CODE=$(printf 'Authorization: Bearer %s\n' "$RENOVATE_TOKEN" \
      | curl -q -sS --max-time 60 -o "$dir/body" -D "$dir/headers" -w '%{http_code}' \
          -H 'Accept: application/vnd.github+json' -H 'X-GitHub-Api-Version: 2022-11-28' \
          -H @- "$@" "$url" 2>"$dir/err"); then
    GH_CODE=""
    GH_REASON=$(tr -d '\r' < "$dir/err" | grep . | tail -n 1)
    GH_REASON="${GH_REASON:-curl failed without a message}"
    return 0
  fi
  GH_REASON="HTTP ${GH_CODE}"
  if [ -f "$dir/headers" ]; then
    GH_AFTER=$(header_value retry-after "$dir/headers")
    remaining=$(header_value x-ratelimit-remaining "$dir/headers")
  fi
  case "$GH_CODE" in
    403 | 429)
      if [ -n "$GH_AFTER" ] || [ "$remaining" = 0 ]; then
        # shellcheck disable=SC2034  # read by the caller, check-alert-read.sh
        GH_LIMITED=1
        GH_REASON="${GH_REASON}, GitHub's rate limit"
      fi ;;
  esac
}

# read_origin <url> [curl args...] -> the body on stdout, exit 0, when the
# origin answered 200 (or a file:// url, the tests' seam, could be opened);
# otherwise exit 1 with one line on stdout naming the url and what happened,
# after the retries above: "<url>: HTTP <status>: <message>, after N attempts"
# (the body's JSON `message`, first sentence, when it carries one), "<url>:
# curl: (<n>) <error>, after N attempts" for a transport failure, or "<url>:
# HTTP 403: <message>; hourly budget resets at HH:MMZ, not retried" for a
# primary rate limit. Not `curl -f`: that reduces a 403 to silence, and on
# 2026-09-16 that silence was recorded as six mismatches.
read_origin() {
  local url="$1"; shift
  local body err hdr code rc attempt=1 total reason msg after rest reset at
  body=$(mktemp); err=$(mktemp); hdr=$(mktemp); total=$(retry_total)
  while :; do
    after=""
    code=$(curl -sSL --max-time 60 -o "$body" -D "$hdr" -w '%{http_code}' "$@" "$url" 2>"$err"); rc=$?
    if [ "$rc" -ne 0 ]; then
      reason=$(tr -d '\n' < "$err")
    elif [ "$code" = 000 ] || [ "$code" = 200 ]; then
      # file:// reports no status; http(s) reports one, and only 200 is an answer
      cat "$body"; rm -f "$body" "$err" "$hdr"; return 0
    else
      reason="HTTP ${code}"; msg=$(origin_message "$body"); [ -n "$msg" ] && reason="${reason}: ${msg}"
      after=$(header_value retry-after "$hdr")
      if { [ "$code" = 403 ] || [ "$code" = 429 ]; } && [ "$(header_value x-ratelimit-remaining "$hdr")" = 0 ]; then
        reset=$(header_value x-ratelimit-reset "$hdr"); at=""
        [[ "$reset" =~ ^[0-9]+$ ]] && at=" at $(date -u -d "@${reset}" +%H:%MZ)"
        printf '%s: %s; hourly budget resets%s, not retried\n' "$url" "$reason" "$at"
        rm -f "$body" "$err" "$hdr"; return 1
      fi
    fi
    if ! rest=$(retry_rest "$attempt" "$after"); then
      printf '%s: %s, after %s attempts\n' "$url" "$reason" "$attempt"
      rm -f "$body" "$err" "$hdr"; return 1
    fi
    attempt=$((attempt + 1))
    echo "retrying ${url} in ${rest%%|*}s${rest#*|} (attempt ${attempt} of ${total}): ${reason}" >&2
    sleep "${rest%%|*}"
  done
}
# origin_message <body file> -> the first sentence of a JSON body's `message`;
# empty when the body is not JSON or carries none.
origin_message() {
  # shellcheck disable=SC2016  # a JavaScript template literal, not shell expansion
  node -e '
    let s = ""; process.stdin.on("data", (d) => (s += d)).on("end", () => {
      let m = ""; try { m = String(JSON.parse(s).message || ""); } catch {}
      process.stdout.write(m.split(/\.\s/)[0].replace(/\.$/, ""));
    });' < "$1" 2>/dev/null || true
}

# listed_sha <ref> -> the sha of exactly that ref in a `git ls-remote` listing
# on stdin, empty when it is not listed. git lists every ref whose name ends in
# the one asked for, and refs/heads/refs/tags/1.0.0, a branch, comes before
# refs/tags/1.0.0, the tag.
listed_sha() { awk -v ref="$1" '$2 == ref { print $1; exit }'; }

# defused: stdin -> the same text; the runner reads "##[" as a command anywhere
# in a line, so a file name of a pull request could give it one.
defused() {
  LC_ALL=C sed 's/##\[/## [/g'
}

# github_read <path> -> read_origin's answer for that path of GitHub's API, with
# the token and the base that github_verification's comment below names.
github_read() {
  local auth=() token="${GITHUB_TOKEN:-${GH_TOKEN:-${RENOVATE_TOKEN:-}}}"
  [ -n "$token" ] && auth=(-H "Authorization: Bearer ${token}")
  read_origin "${DHC_GITHUB_API:-https://api.github.com}/$1" -H 'Accept: application/vnd.github+json' "${auth[@]}"
}

# github_verification <tag|commit> <owner/repo> <sha> [<tag name> <commit>]
# -> "true valid" or "false <reason>" on stdout, exit 0; exit 1 when the
# statement could not be read, the reason on stdout as read_origin names it,
# for the caller to record. A tag object is asked with the name and the commit
# it has to carry: GitHub verifies its signature whatever ref it hangs under, so
# an old release's signed tag under a new name is "true valid" too. One that
# names another tag or commit prints "other <what it names>", exit 0.
# GitHub's verification statement is the signal: it checks the signature
# against the keys the signer registered. DHC_GITHUB_API overrides the API
# base (the tests hand it a file:// tree or a localhost server). The token is
# GITHUB_TOKEN, else GH_TOKEN (gh's name, the one the rescan step sets), else
# RENOVATE_TOKEN; until 2026-09-17 GH_TOKEN was not read, so the daily check
# ran on the anonymous budget of a hosted runner's shared address (Req 3.13).
github_verification() {
  local kind="$1" repo="$2" sha="$3" path body
  case "$kind" in
    tag) path="repos/$repo/git/tags/$sha" ;;
    commit) path="repos/$repo/commits/$sha" ;;
    *) return 2 ;;
  esac
  body=$(github_read "$path") || { printf '%s\n' "$body"; return 1; }
  # shellcheck disable=SC2016  # a JavaScript template literal, not shell expansion
  printf '%s' "$body" | node -e '
    let s = ""; process.stdin.on("data", (d) => (s += d)).on("end", () => {
      const o = JSON.parse(s), [, kind, tag, commit] = process.argv;
      const v = (o.verification ?? (o.commit && o.commit.verification)) || {};
      const { type, sha } = o.object || {};
      if (kind === "tag" && v.verified === true && !(o.tag === tag && sha === commit)) {
        // Whoever made the tag chose these words; they end up in a log line.
        const plain = (x, n) => String(x || "none").replace(/[^\w.+\/-]/g, "?").slice(0, n);
        console.log(`other it names tag ${plain(o.tag, 80)} at ${plain(type, 10)} ${plain(sha, 12)}`);
      } else console.log(`${v.verified === true} ${v.reason || "unknown"}`);
    });' "$kind" "${4:-}" "${5:-}"
}

# --- the cross-origin checksum, shared by three checkpoints (Req 3.8 to 3.10) --
# A repackaged tarball's checksum is stated by two origins that do not share a
# pipeline: the object store's sidecar (dl.grafana.com) and the publisher's
# version statement (grafana.com's versions API). refresh-grafana.sh compares
# them before a bump is written (checkpoint 1), verify-arch-pins.sh at PR time
# with the served bytes as a third value (checkpoint 2), check-authenticity.sh
# daily (checkpoint 3). One comparison, one reader of the statement.

# version_statement_url <download host> <version> -> the publisher's version
# statement for that release; empty when no origin is known for the host.
# DHC_VERSIONS_API overrides the base for any host (the tests serve file:// trees).
version_statement_url() {
  case "$1" in
    dl.grafana.com) printf '%s/%s' "${DHC_VERSIONS_API:-https://grafana.com/api/grafana/versions}" "$2" ;;
    *) [ -n "${DHC_VERSIONS_API:-}" ] && printf '%s/%s' "$DHC_VERSIONS_API" "$2" ;;
  esac
  return 0
}

# versions_api_sha <statement json> <arch> -> the sha256 the statement gives
# for the linux <arch> tarball, or empty. Read with node, the one runtime the
# Renovate container, the runners and the devcontainer all have.
versions_api_sha() {
  # shellcheck disable=SC2016  # a JavaScript template, not shell expansion
  printf '%s' "$1" | node -e '
    let s = ""; process.stdin.on("data", (d) => (s += d)).on("end", () => {
      let o; try { o = JSON.parse(s); } catch { return; }
      const suffix = "_linux_" + process.argv[1] + ".tar.gz";
      for (const p of o.packages || []) {
        if (typeof p.url === "string" && p.url.endsWith(suffix)) { process.stdout.write(String(p.sha256 || "")); return; }
      }
    });' "$2" 2>/dev/null || true
}

# shas_agree <what> <label>=<sha>... -> 0 when every value is the same 64-hex
# digest; otherwise prints one line naming every value and returns 1. Both
# numbers, always: a mismatch without them is the message that once sent this
# repository looking in the wrong place for a week.
shas_agree() {
  local what="$1"; shift
  local first="" bad=false line="" kv label val
  for kv in "$@"; do
    label="${kv%%=*}"; val="${kv#*=}"
    [ -n "$line" ] && line="${line}, "
    if [ "${#val}" -ne 64 ] || [ -n "${val//[0-9a-f]/}" ]; then
      bad=true; line="${line}${label} ${val:-none}"; continue
    fi
    line="${line}${label} ${val:0:12}…"
    if [ -z "$first" ]; then first="$val"; elif [ "$val" != "$first" ]; then bad=true; fi
  done
  if [ "$bad" = true ]; then printf '%s: %s do not agree\n' "$what" "$line"; return 1; fi
  return 0
}
