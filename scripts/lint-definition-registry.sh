#!/usr/bin/env bash
# lint-definition-registry.sh [root]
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
# criterion; a definition inside is not named.
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
ROOT="${ROOT%/}"

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=definition-lib.sh
. "$HERE/definition-lib.sh"

NAMESPACE=$(python3 -c 'import sys,yaml; print(((yaml.safe_load(open(sys.argv[1])) or {}).get("verification") or {}).get("registry", ""))' "$ROOT/catalogue-policy.yaml")

read_count=0
outside=0
for f in "$ROOT"/image/*/image.yaml; do
  name="${f%/image.yaml}"
  name="${name##*/}"
  img=$(published_repository "$f")
  read_count=$((read_count + 1))
  # Quoted, the namespace is matched as text: its dots are not a pattern.
  if ! [[ "$img" =~ ^"$NAMESPACE"(/[^/]+)+$ ]]; then
    echo "::error file=image/${name}/image.yaml::lint-definition-registry: ${name}: image '${img}' is outside the declared registry namespace '${NAMESPACE}' (catalogue-policy.yaml verification.registry, Req 7.15)"
    outside=$((outside + 1))
  fi
done
[ "$outside" -eq 0 ] || exit 1

echo "lint-definition-registry: ${read_count} definitions read under image/, each inside the declared registry namespace '${NAMESPACE}' (catalogue-policy.yaml verification.registry, Req 7.15)"
