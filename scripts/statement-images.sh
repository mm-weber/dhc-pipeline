#!/usr/bin/env bash
# statement-images.sh <base-root> [root]
#
# The published images that the statements a pull request adds name (Req 6.73; FR-2), for a
# statement that says not_affected with the justification vulnerable_code_not_in_execute_path.
# base-root and root are what scripts/lint-vex-append.sh takes: the base of the pull request as
# files (scripts/base-tree.sh writes it) and the head, this repository by default. Added has one
# definition, the append lint's: the script runs
#   scripts/lint-vex-append.sh <base-root> <root>
# with LINT_VEX_APPEND_NEW naming a file in a temporary directory and the lint's own output sent to
# standard error, and reads the new claims from that file. A claim is one statement and one
# product. Of the new claims it takes those with that status and that justification whose product
# is a pkg:oci purl, and finds the image of each as the rest of the repository finds it
# (scripts/definition-lib.sh): the definitions of the head whose image: ends in the product's name
# (definitions_publishing), the repository being that image: line (published_repository). A claim
# at a version names <repository>:<version>, the version being the tag. A claim without a version
# speaks for every release: it names every tag (published_tags) of each of those definitions, a
# runtime and its variant alike. It prints on standard output the lines <repository><TAB><tag>,
# sorted (LC_ALL=C), each once, which scripts/image-manifests.sh reads, and nothing else. Exit 0
# with the lines; 2 for usage.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/definition-lib.sh
. "$HERE/definition-lib.sh"

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
  echo "usage: statement-images.sh <base-root> [root]" >&2
  exit 2
fi
root="${2:-$HERE/..}"

# The lint's file of the new claims lives here.
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

# Standard output holds only the pairs, so what the lint prints goes to standard error.
LINT_VEX_APPEND_NEW="$tmp/new" "$HERE/lint-vex-append.sh" "$1" "$root" >&2

# The lint writes a purl's type in lower case, its name as the last path segment and "" for no
# version.
jq -r 'select(.status == "not_affected" and .justification == "vulnerable_code_not_in_execute_path"
         and .type == "oci")
       | "\(.name)\t\(.version)"' "$tmp/new" |
  while IFS=$'\t' read -r name version; do
    definitions_publishing "$root" "$name" | while IFS= read -r definition; do
      repository=$(published_repository "$root/$definition")
      if [ -n "$version" ]; then
        printf '%s\n' "$version"
      else
        published_tags "$root/$definition"
      fi | while IFS= read -r tag; do printf '%s\t%s\n' "$repository" "$tag"; done
    done
  done | LC_ALL=C sort -u
