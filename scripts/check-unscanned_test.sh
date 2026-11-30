#!/usr/bin/env bash
# Tests for scripts/check-unscanned.sh (finding F9, cluster 3.3 "rescan reads
# fail closed"): the scan step of the daily rescan skips and counts a platform
# manifest whose scan failed, and writes one line per such manifest to a
# record (always written, empty on a good day):
#   <repository>@<manifest digest> TAB <platform> TAB <index digest>
# The final step of the run hands that record to this script, which fails the
# run when and only when the record names an unscanned manifest, naming each
# one, after every other image has had its run.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
CHECK="$HERE/check-unscanned.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
check() { # half name, expected rc, actual rc, output, needles...; sets WHY on a miss
  local half="$1" want="$2" rc="$3" out="$4"; shift 4
  if [ "$rc" -ne "$want" ]; then WHY=("$half: exit=$rc, wanted $want" "$out"); return 1; fi
  local n; for n in "$@"; do
    if ! grep -qF -- "$n" <<<"$out"; then WHY=("$half: missing '$n'" "$out"); return 1; fi
  done
}
fresh() { SB=$(mktemp -d); }

REPO=ghcr.io/acme/dhc/grafana
IDX=sha256:$(printf '1%.0s' $(seq 64))
AMD=sha256:$(printf 'a%.0s' $(seq 64))
ARM=sha256:$(printf 'b%.0s' $(seq 64))

# 1: the run fails when and only when the record names an unscanned manifest:
#    (i) two platforms of one index digest: exit 1, one ::error:: line per
#        manifest, and the count; (ii) an empty record: exit 0, count of 0
name="the record decides: two unscanned manifests fail by name, an empty record passes"
fresh
printf '%s@%s\t%s\t%s\n' "$REPO" "$AMD" linux/amd64 "$IDX" "$REPO" "$ARM" linux/arm64 "$IDX" > "$SB/unscanned.tsv"
: > "$SB/empty.tsv"
WHY=()
out1=$("$CHECK" "$SB/unscanned.tsv" 2>&1); rc1=$?
out2=$("$CHECK" "$SB/empty.tsv" 2>&1); rc2=$?
if check "(i) two lines" 1 "$rc1" "$out1" \
     "::error::rescan: ${REPO}@${AMD} (linux/amd64) was not scanned today" \
     "::error::rescan: ${REPO}@${ARM} (linux/arm64) was not scanned today" \
     "2 platform manifest(s) not scanned" \
   && check "(ii) empty record" 0 "$rc2" "$out2" "0 platform manifest(s) not scanned"; then
  pass "$name"
else
  fail "$name" "${WHY[@]}"
fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all check-unscanned tests passed"
