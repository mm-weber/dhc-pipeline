#!/usr/bin/env bash
# lint-definition-registry.sh [root] [name]
#
# The validate-side check that holds every definition's image to the declared
# registry namespace (Req 7.15; task 21.4). catalogue-policy.yaml declares the
# namespace once, as verification.registry, and each definition repeats it in
# its `image:` line. Until this script, the one check of that line was the
# four lines of the `case` in build.yml's step `meta`, which look at the one
# definition a build job is building; a build job starts for a definition
# whose own file changed, so a definition a pull request forgot to move was
# never looked at. This script reads every <root>/image/*/image.yaml, where
# root defaults to the repository this script sits in, a definition outside
# the active set too: its file still names the place it would publish to.
# With a name behind the root it reads <root>/image/<name>/image.yaml alone:
# that is the call of a build job, which holds the one definition it builds,
# and a fault in another definition is not that call's to report.
#
# A definition's repository is inside when it is the namespace, one slash and
# a name of one or more path segments, none of them empty. That is the `case`
# in build.yml with its holes closed: the namespace and a slash alone, and a
# name with an empty segment, passed there and fail here; a nested name passes
# in both. Each definition is judged on its own, so a variant that publishes
# its runtime sibling's repository is inside like the sibling. The image is
# read through published_repository of definition-lib.sh, the scripts' one
# reader of that line; the namespace with python3 + PyYAML, not yq: the runner
# and the devcontainer ship different yq dialects (check-visibility.sh
# precedent).
#
# Exit 0 with one all-green line, naming how many definitions were read and
# the namespace, when every definition is inside. Exit 1 with one annotation
# per definition outside, naming its file, its image, the namespace and the
# criterion, and one per definition whose file holds no image: line, which has
# no image to judge and is named all the same; a definition inside is not
# named. Exit 2 when nothing could be judged, with one refusal on standard
# error and no verdict: no catalogue-policy.yaml under the root, one that does
# not parse as YAML, one that parses but is no map or whose verification
# section is no map, a verification.registry missing, empty or written with no
# value (this script keeps no default of its own), one that is there and is no
# text (a list, a map, a number, true, false or a date), no definition under
# image/, or a name given whose file image/<name>/image.yaml is not there. A
# root this script cannot read is no verdict on its definitions, and a lint
# that finds nothing to read does not pass.
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
ROOT="${ROOT%/}"
NAME="${2:-}"

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=definition-lib.sh
. "$HERE/definition-lib.sh"

# The eight refusals come before any definition is judged: each leaves no
# namespace or no definition to judge, and a verdict then would be a guess.
# A name does not skip the policy file's: the one definition is held to the
# same namespace as every definition is.
[ -f "$ROOT/catalogue-policy.yaml" ] || { echo "::error::lint-definition-registry: no catalogue-policy.yaml under ${ROOT}, so no declared registry namespace to hold the definitions to (Req 7.15)" >&2; exit 2; }

# The reader exits 3 on a file that does not parse, 4 on a file that is no map,
# 5 on a verification section that is no map and 6 on a key that is there and
# is no text, so each refusal is told apart from a key that is not there; any
# other failure of the reader ends this script with its own status. An empty
# file, and a section or a key written with no value, read as null and keep
# the refusal of a missing key: `or ""` makes the key's null the empty text of
# a missing key (the reading reattest.sh took in task 21.3). The key is asked
# for text before that `or ""`, which would make a false or a 0 the empty
# text too and name the wrong cause.
NAMESPACE=$(python3 -c '
import sys, yaml
try:
    doc = yaml.safe_load(open(sys.argv[1]))
except yaml.YAMLError:
    sys.exit(3)
doc = {} if doc is None else doc
if not isinstance(doc, dict):
    sys.exit(4)
section = doc.get("verification")
section = {} if section is None else section
if not isinstance(section, dict):
    sys.exit(5)
registry = section.get("registry")
if registry is not None and not isinstance(registry, str):
    sys.exit(6)
print(registry or "")' "$ROOT/catalogue-policy.yaml") || {
  rc=$?
  case "$rc" in
    3) echo "::error::lint-definition-registry: catalogue-policy.yaml under ${ROOT} does not parse as YAML, so its verification.registry, the declared registry namespace, cannot be read (Req 7.15)" >&2 ;;
    4) echo "::error::lint-definition-registry: catalogue-policy.yaml under ${ROOT} parses as YAML but is no map, so its verification.registry, the declared registry namespace, cannot be read (Req 7.15)" >&2 ;;
    5) echo "::error::lint-definition-registry: catalogue-policy.yaml verification is no map, so its verification.registry, the declared registry namespace, cannot be read (Req 7.15)" >&2 ;;
    6) echo "::error::lint-definition-registry: catalogue-policy.yaml verification.registry is no text, so it declares no registry namespace to hold the definitions to (Req 7.15)" >&2 ;;
    *) exit "$rc" ;;
  esac
  exit 2; }
[ -n "$NAMESPACE" ] || { echo "::error::lint-definition-registry: catalogue-policy.yaml verification.registry is missing or empty, and this script keeps no default of its own (Req 7.15)" >&2; exit 2; }

# With a name, the one file it names, quoted so a name is never a pattern; a
# name with no file is no definition to judge, and judging every other one in
# its place would be a verdict on a definition never read. Without a name, a
# glob that matches nothing stays the pattern itself, so a first entry that is
# no file means no definition.
if [ -n "$NAME" ]; then
  definitions=("$ROOT/image/$NAME/image.yaml")
  [ -f "${definitions[0]}" ] || { echo "::error::lint-definition-registry: no definition image/${NAME}/image.yaml under ${ROOT}, so nothing to judge (Req 7.15)" >&2; exit 2; }
else
  definitions=("$ROOT"/image/*/image.yaml)
  [ -f "${definitions[0]}" ] || { echo "::error::lint-definition-registry: no definition found under ${ROOT}/image, so nothing to judge (Req 7.15)" >&2; exit 2; }
fi

read_count=0
outside=0
for f in "${definitions[@]}"; do
  name="${f%/image.yaml}"
  name="${name##*/}"
  read_count=$((read_count + 1))
  # The reader gives the same empty text for a file without the line as for a
  # line without a value; only the first has no image: line to name.
  if ! grep -q '^image:' "$f"; then
    echo "::error file=image/${name}/image.yaml::lint-definition-registry: ${name}: no image: line, so the place it publishes to cannot be held to the declared registry namespace '${NAMESPACE}' (catalogue-policy.yaml verification.registry, Req 7.15)"
    outside=$((outside + 1))
    continue
  fi
  img=$(published_repository "$f")
  # Quoted, the namespace is matched as text: its dots are not a pattern.
  if ! [[ "$img" =~ ^"$NAMESPACE"(/[^/]+)+$ ]]; then
    echo "::error file=image/${name}/image.yaml::lint-definition-registry: ${name}: image '${img}' is outside the declared registry namespace '${NAMESPACE}' (catalogue-policy.yaml verification.registry, Req 7.15)"
    outside=$((outside + 1))
  fi
done
[ "$outside" -eq 0 ] || exit 1

# One definition read, by name or as the only one under image/, is no "each".
if [ "$read_count" -eq 1 ]; then
  counted="1 definition read under image/, inside"
else
  counted="${read_count} definitions read under image/, each inside"
fi
echo "lint-definition-registry: ${counted} the declared registry namespace '${NAMESPACE}' (catalogue-policy.yaml verification.registry, Req 7.15)"
