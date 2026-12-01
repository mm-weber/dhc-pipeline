#!/usr/bin/env bash
# lint-removed.sh <base-root> [root]
#
# A published pair (definition directory, the repository its image: line names)
# does not leave the tree unrecorded (requirements check, finding F8). The daily
# checks build their repository list from the tree, so a pair that leaves
# without an entry in catalogue-policy.yaml's removed list leaves its old
# repository unscanned and unreported. base-root holds image/ and
# catalogue-policy.yaml as the base of a pull request or of a push to main has
# them; root is the head, this repository by default. Three rules, each
# violation one ::error line naming the definition and the repository:
#
#   V1. A pair the base publishes is published by the head or listed in its
#       removed list. A deleted directory, a renamed one and a changed image:
#       line all take a pair out of the tree.
#   V2. An entry of the base's removed list is in the head's, unless the head
#       publishes that pair again.
#   V3. No entry of the head's removed list names a pair the head publishes.
#
# Before the rules, a head with a symlink at or under image/,
# catalogue-policy.yaml or triage/vex, or at triage, is refused, one ::error
# line per link naming its path below root: base-tree.sh refuses a base that
# holds one, so on main it would block its own repair.
#
# Image: lines are read through definition-lib's published_repository, the
# removed list through its removed_pairs. Exit 0 with one summary line; 1 on
# any violation, on such a symlink, or on a head list removed_pairs refuses (its
# refusal is printed); 2 when there is nothing to compare: a usage error, a base
# without image/ or without a published pair, a base list removed_pairs
# refuses, an image.yaml that is there and cannot be read (a dangling symlink
# and a directory of that name included), or a head that cannot be searched for
# symlinks.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/definition-lib.sh
. "$HERE/definition-lib.sh"

if [ $# -lt 1 ] || [ $# -gt 2 ] || [ -z "$1" ]; then
  echo "::error::lint-removed: usage: lint-removed.sh <base-root> [root]" >&2
  exit 2
fi
BASE="${1%/}"
ROOT="${2:-$HERE/..}"
ROOT="${ROOT%/}"

if [ ! -d "$BASE/image" ]; then
  echo "::error::lint-removed: base-root $BASE has no image/ directory, so there is nothing to compare against" >&2
  exit 2
fi

published_pairs() { # root -> "<definition>\t<repository>" per definition with an image: line
  local f n repo
  for f in "$1"/image/*/image.yaml; do
    [ -e "$f" ] || [ -L "$f" ] || continue # absent; a dangling symlink is not
    n="${f%/image.yaml}"; n="${n##*/}"
    # -f first: awk may skip a directory with only a warning
    if [ ! -f "$f" ] || ! repo=$(published_repository "$f"); then
      echo "::error::lint-removed: $f cannot be read" >&2
      return 2
    fi
    [ -z "$repo" ] || printf '%s\t%s\n' "$n" "$repo"
  done
}
has() { grep -qxF -- "$2" <<<"$1"; } # list, pair

base_pairs=$(published_pairs "$BASE") || exit 2
if [ -z "$base_pairs" ]; then
  echo "::error::lint-removed: base-root $BASE publishes no pair, so there is nothing to compare against" >&2
  exit 2
fi
if ! base_removed=$(removed_pairs "$BASE"); then
  echo "::error::lint-removed: the removed list of base-root $BASE cannot be read, so there is nothing to compare against" >&2
  exit 2
fi
head_pairs=$(published_pairs "$ROOT") || exit 2

places=()
vex=triage/vex
[ ! -L "$ROOT/triage" ] || vex=triage # the link itself, not what lies behind it
for p in image catalogue-policy.yaml "$vex"; do
  if [ -e "$ROOT/$p" ] || [ -L "$ROOT/$p" ]; then places+=("$ROOT/$p"); fi
done
links=()
if [ "${#places[@]}" -gt 0 ]; then
  mapfile -d '' -t links < <(find "${places[@]}" -type l -print0)
  wait $! || { echo "::error::lint-removed: $ROOT cannot be searched for symlinks" >&2; exit 2; }
fi
for f in "${links[@]}"; do
  p=${f#"$ROOT"/}
  echo "::error::lint-removed: the head holds a symlink at ${p@Q}: base-tree.sh refuses a base that holds one" >&2
done
[ "${#links[@]}" -eq 0 ] || exit 1

if ! head_removed=$(removed_pairs "$ROOT"); then
  echo "lint-removed: the removed list is malformed; nothing else checked"
  exit 1
fi

violations=0
err() { echo "::error file=catalogue-policy.yaml::lint-removed: $1"; violations=$((violations + 1)); }

# V1
while IFS=$'\t' read -r d r; do
  pair="$d"$'\t'"$r"
  has "$head_pairs" "$pair" || has "$head_removed" "$pair" \
    || err "image/$d/ published $r in the base and no longer does; add an entry with that definition and repository to the removed list"
done <<<"$base_pairs"

# V2
while IFS=$'\t' read -r d r; do
  [ -n "$d" ] || continue
  pair="$d"$'\t'"$r"
  has "$head_removed" "$pair" || has "$head_pairs" "$pair" \
    || err "the base's entry for image/$d/ and $r is gone from the removed list; an entry leaves only when the pair is published again"
done <<<"$base_removed"

# V3
while IFS=$'\t' read -r d r; do
  [ -n "$d" ] || continue
  if has "$head_pairs" "$d"$'\t'"$r"; then
    err "the removed list has an entry for image/$d/ and $r, a pair the tree publishes; drop the entry"
  fi
done <<<"$head_removed"

if [ "$violations" -gt 0 ]; then
  echo "lint-removed: $violations violation(s)"
  exit 1
fi
echo "lint-removed: $(grep -c . <<<"$base_pairs") published pair(s) in the base, each published by the head or in its removed list; $(grep -c . <<<"$head_removed" || true) removed entr(ies)"
