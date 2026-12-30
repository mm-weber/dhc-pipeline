#!/usr/bin/env bash
# one-image-copy.sh off|removed <new directory> [root]
#
# Writes a copy of the repository into <new directory>, which must not be
# there yet, so a CI job can run validation on it (Req 7.24 to 7.26; task
# 33.3). root defaults to the repository this script sits in.
#
# It copies the files of root as they stand in its
# working tree, a change not yet committed and an untracked file among them,
# with their permission bits and with each symlink kept as a symlink, a
# dangling one too. A tracked file deleted from disk is left out. git
# names the files, so root must be the top of a git working tree, and what git
# ignores is never written to the copy: .keys/ holds real tokens. The .git at
# root's top is left out too: in a worktree it is a file that points back at
# the original repository, so git run in the copy would act on that one.
#
# The copy's catalogue-policy.yaml is reduced to one image definition, the
# first entry of root's active_set: every other active definition loses its
# line there and its entry under products, smoke and proofs, whole when it is
# written over several lines, a comment inside it included. Every other line
# stays byte for byte, the comments and blank lines between and after the
# entries among them, and root's own file is only read. The one exception is
# a map that named only other definitions: its key line gets {} behind the
# colon, a comment there kept, since a bare key is null and not a map. The
# reduced text is made before anything is copied.
#
# The reduction takes whole lines, so an entry that shares its line with the
# kept one or with its section's key cannot be dropped by itself. The reduced
# text is therefore parsed and held against the original: active_set is the
# kept definition alone, products, smoke and proofs hold what they held for it
# and nothing else, and every other top-level key is equal. A text that fails
# this, or no longer parses, is refused.
#
# With removed, every directory under the copy's image/ but the kept
# definition's is then deleted, one that active_set does not name too. A plain
# file there stays, and off keeps every directory.
#
# With removed, every chart that does not deploy the kept definition is deleted
# too: a directory under the copy's chart/ whose chart.yaml does not name it
# under deploys. A chart that deploys it among others stays whole, and so do a
# directory without a chart.yaml and a plain file. off keeps every chart.
#
# With removed, triage/accepted-risk/<name>.yaml, the exceptions of the
# definition <name>, is deleted for every name but the kept one. Every other
# file there stays, a root without the directory is fine, and off keeps all.
#
# With removed, the OpenVEX files triage/vex/*.json keep only the products of
# the image the kept definition publishes: those whose "@id" is pkg:oci/<name>
# followed by @, ? or the end, <name> being the last segment of its published
# repository, not its directory name. A statement left without products goes,
# and a file left without statements is deleted. A file that loses something is
# written again with an indent of 2, its other keys unchanged and in order, and
# one that loses nothing stays byte for byte. A root without the directory is
# fine, and off keeps every file.
#
# The copy's renovate.json5 is then rendered again for the reduced policy by
# the copy's own scripts/render-tracking.sh, since its ignorePaths follow
# active_set. A failure there ends in exit 1, the copy not whole.
#
# Last, the copy becomes a git repository of its own, with one commit that
# holds every file of the copy, one that root tracks although its .gitignore
# names it among them. The commit is unsigned and its author is made up, so neither
# a git identity nor a signing key is needed. A failure there is exit 1 too.
#
# Exit 0: the copy is written, and one line on standard output, with nothing
# on standard error, names the form, the kept definition, how many others were
# switched off (off: the other active definitions) or removed (removed: the
# image directories deleted), and the copy. Exit 2, a refusal: nothing is
# written, and one line on standard error says why,
# '::error::one-image-copy: <what> (Req 7.25)' or active_definitions' own ::error line. Wrong arguments are refused first,
# with the usage in the line: fewer than two or more than three, an empty
# <new directory>, or a form other than off and removed. A <new directory> that
# is already there is refused next, whatever it is, a dangling symlink too, and
# stays as it was. A root that is no git repository of its own is refused after
# that: one outside any repository, a subdirectory of one, or one that does not
# exist; a symlink to a repository's top is allowed. A <new directory> inside
# root is refused once active_set is read, judged by where its path leads:
# through .., from a relative path or through a symlink too. Any other exit:
# the copy is not written, or not whole.
set -euo pipefail

wrong=""
if [ $# -lt 2 ] || [ $# -gt 3 ]; then wrong="$# argument(s) given, wanted 2 or 3"
elif [ "$1" != off ] && [ "$1" != removed ]; then wrong="unknown form '$1'"
elif [ -z "$2" ]; then wrong="the name of the new directory is an empty text"
fi
if [ -n "$wrong" ]; then
  echo "::error::one-image-copy: $wrong; usage: one-image-copy.sh off|removed <new directory> [root] (Req 7.25)" >&2
  exit 2
fi

NEW="$2"
# a slash behind a symlink makes -L follow it, and a dangling one is then missed
while [[ "$NEW" == ?*/ ]]; do NEW="${NEW%/}"; done
if [ -e "$NEW" ] || [ -L "$NEW" ]; then
  echo "::error::one-image-copy: the new directory '$NEW' is already there, give a name that is not (Req 7.25)" >&2
  exit 2
fi
ROOT="${3:-$(cd "$(dirname "$0")/.." && pwd)}"

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=definition-lib.sh
. "$HERE/definition-lib.sh"

# in a subdirectory git answers for the repository around it, so its top is
# held against root's physical path
if ! real_root=$(cd "$ROOT" 2> /dev/null && pwd -P) \
  || [ "$(git -C "$ROOT" rev-parse --show-toplevel 2> /dev/null)" != "$real_root" ]; then
  echo "::error::one-image-copy: the root '$ROOT' is no git repository of its own, give the top directory of one (Req 7.25)" >&2
  exit 2
fi

active=$(active_definitions "$ROOT")
# both paths are resolved, and the slash keeps a sibling like root-copy allowed
real_new=$(realpath -m -- "$NEW")
if [[ "$real_new" == "${real_root%/}"/* ]]; then
  echo "::error::one-image-copy: the new directory '$NEW' is inside the root '$real_root', give a path outside it (Req 7.25)" >&2
  exit 2
fi
policy=$(mktemp)
trap 'rm -f "$policy"' EXIT
# The lines to drop come from the parsed file's node positions, so a comment
# or a text that happens to name a definition is never taken for its entry.
python3 - "$ROOT/catalogue-policy.yaml" "$active" > "$policy" <<'PY'
import sys, yaml
text = open(sys.argv[1], "rb").read().decode("utf-8")
lines = text.split("\n")
names = sys.argv[2].splitlines()
dropped = set(names[1:]) # the first one is kept
gone = set()

def refuse(msg):
    print(f"::error::one-image-copy: catalogue-policy.yaml cannot be reduced to '{names[0]}' by whole lines: {msg}; write each entry on lines of its own (Req 7.25)", file=sys.stderr)
    sys.exit(2)

def last_line(node):
    # A block collection's end_mark sits at the next token, past the comments
    # and blank lines behind it, so its last line is that of its parts. The
    # key's own line counts too: an alias has the position of its anchor.
    if isinstance(node, yaml.CollectionNode) and not node.flow_style:
        parts = node.value
        if isinstance(node, yaml.MappingNode):
            parts = [n for pair in parts for n in pair]
        return max([node.start_mark.line] + [last_line(n) for n in parts])
    end = node.end_mark
    if end.column > 0:
        return end.line
    # a block scalar ends at the start of a line, past any blank lines
    line = end.line - 1
    while not lines[line].strip():
        line -= 1
    return line

for section, body in yaml.compose(text).value:
    if section.value == "active_set":
        entries = [(n, n) for n in body.value]
    elif section.value in ("products", "smoke", "proofs"):
        entries = body.value
    else:
        continue
    for name, value in entries:
        if name.value in dropped:
            end = max(last_line(name), last_line(value))
            gone.update(range(name.start_mark.line, end + 1))
    if entries and all(name.value in dropped for name, _ in entries):
        key = section.end_mark
        colon = lines[key.line].index(":", key.column) + 1
        lines[key.line] = lines[key.line][:colon] + " {}" + lines[key.line][colon:]
reduced = "\n".join(l for i, l in enumerate(lines) if i not in gone)

want = yaml.safe_load(text)
want["active_set"] = names[:1]
for section in ("products", "smoke", "proofs"):
    if isinstance(want.get(section), dict):
        want[section] = {n: v for n, v in want[section].items() if n == names[0]}
try:
    have = yaml.safe_load(reduced)
except yaml.YAMLError as e:
    # the parser's own message has several lines, an ::error has one
    refuse("the reduced text does not parse: " + " ".join(str(e).split()))
if not isinstance(have, dict):
    refuse("the reduced text is not a map")
if have != want:
    wrong = [str(k) for k in {**want, **have} if k not in have or k not in want or have[k] != want[k]]
    refuse("the reduced text would be wrong under " + ", ".join(wrong))
sys.stdout.buffer.write(reduced.encode("utf-8"))
PY

mkdir "$NEW"
git -C "$ROOT" ls-files -z --cached --others --exclude-standard \
  | while IFS= read -r -d '' f; do
      # git still names a file deleted from disk; -L keeps a dangling symlink
      if [ -e "$ROOT/$f" ] || [ -L "$ROOT/$f" ]; then printf '%s\0' "$f"; fi
    done \
  | tar -C "$ROOT" --null --no-recursion -T - -cf - \
  | tar -C "$NEW" -xpf -
# cat, not mv: the copied file keeps its mode
cat "$policy" > "$NEW/catalogue-policy.yaml"
kept="${active%%$'\n'*}"
others="$(($(wc -l <<< "$active") - 1)) other definition(s) switched off"
if [ "$1" = removed ]; then
  # before the rendering, which names every inactive directory it finds
  deleted=0
  for dir in "$NEW"/image/*/; do
    dir="${dir%/}"
    [ "${dir##*/}" != "$kept" ] || continue
    rm -rf "$dir"
    deleted=$((deleted + 1))
  done
  for chart in "$NEW"/chart/*/chart.yaml; do
    [ -f "$chart" ] || continue
    # an assignment of its own: a chart.yaml that cannot be read ends the run
    deploys=$(chart_deploys "$chart")
    grep -qxF -- "$kept" <<< "$deploys" || rm -rf "${chart%/chart.yaml}"
  done
  for risk in "$NEW"/triage/accepted-risk/*.yaml; do
    # -f: without a match the pattern itself is the name, and no such file is fine
    [ "${risk##*/}" = "$kept.yaml" ] || rm -f "$risk"
  done
  # exit 1 whatever its status, as below
  image=$(published_repository "$NEW/image/$kept/image.yaml") || exit 1
  python3 - "$NEW/triage/vex" "${image##*/}" <<'PY'
import json, pathlib, re, sys
ours = re.compile("pkg:oci/" + re.escape(sys.argv[2]) + r"(?:[@?]|\Z)")
for path in pathlib.Path(sys.argv[1]).glob("*.json"):
    doc = json.loads(path.read_text(encoding="utf-8"))
    statements = []
    for statement in doc["statements"]:
        products = [p for p in statement["products"] if ours.match(p["@id"])]
        if products:
            statements.append({**statement, "products": products})
    if not statements:
        path.unlink()
    elif statements != doc["statements"]:
        doc["statements"] = statements
        path.write_text(json.dumps(doc, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
PY
  others="$deleted other definition(s) removed"
fi
# exit 1 whatever its status: 2 would say that nothing is written
# its line on standard output is not shown, its errors are
"$NEW/scripts/render-tracking.sh" "$NEW" > /dev/null || exit 1
# -f: root may track a file its .gitignore names, and what root ignores and
# does not track was never copied
{ git -C "$NEW" init -q \
  && git -C "$NEW" add -A -f \
  && git -C "$NEW" -c user.name=one-image-copy -c user.email=one-image-copy@example.invalid \
    -c commit.gpgsign=false commit -q -m "the repository reduced to one image definition"; } || exit 1
echo "one-image-copy: $1: kept $kept, $others, in $NEW"
