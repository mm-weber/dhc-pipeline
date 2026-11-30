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

# 2: a missing record fails by name. The scan step writes the record on every
#    run (empty on a good day), so without it nobody can say that every
#    manifest was scanned: exit 1, one ::error:: line that names the path and
#    says the record is missing, and no closing count (a count of 0 would read
#    as "every manifest was scanned")
name="a missing record fails by name: the path, and no count of 0"
fresh
WHY=()
out=$("$CHECK" "$SB/absent.tsv" 2>&1); rc=$?
want="::error::rescan: the record of unscanned platform manifests $SB/absent.tsv is missing"
if ! check "missing record" 1 "$rc" "$out" "$want"; then
  fail "$name" "${WHY[@]}"
elif ! grep -F -- "$want" <<<"$out" | grep -q '^::error::'; then
  fail "$name" "missing record: the ::error:: line does not start its line" "$out"
elif grep -qF -- "0 platform manifest(s) not scanned" <<<"$out"; then
  fail "$name" "missing record: a count of 0 was printed" "$out"
else
  pass "$name"
fi

# 3: a record whose last line has no trailing newline still counts that line
#    (read returns non-zero on it, with the fields filled): exit 1, the manifest
#    named, and a count of 1
name="a last line without a trailing newline is still counted"
fresh
printf '%s@%s\t%s\t%s' "$REPO" "$AMD" linux/amd64 "$IDX" > "$SB/no-newline.tsv"
WHY=()
out=$("$CHECK" "$SB/no-newline.tsv" 2>&1); rc=$?
if check "no trailing newline" 1 "$rc" "$out" \
     "::error::rescan: ${REPO}@${AMD} (linux/amd64) was not scanned today" \
     "1 platform manifest(s) not scanned"; then
  pass "$name"
else
  fail "$name" "${WHY[@]}"
fi

# 4: a blank line is not a manifest (pin): a record with one blank line and
#    one manifest counts 1, not 2, and the manifest's line carries the index
#    digest it belongs to
name="a blank line is not counted, and the manifest's line carries its index digest"
fresh
printf '\n%s@%s\t%s\t%s\n' "$REPO" "$ARM" linux/arm64 "$IDX" > "$SB/blank-line.tsv"
WHY=()
out=$("$CHECK" "$SB/blank-line.tsv" 2>&1); rc=$?
if ! check "blank line" 1 "$rc" "$out" \
     "::error::rescan: ${REPO}@${ARM} (linux/arm64) was not scanned today; its digest ${IDX} keeps yesterday's attested report" \
     "1 platform manifest(s) not scanned"; then
  fail "$name" "${WHY[@]}"
elif [ "$(grep -c '^::error::' <<<"$out")" -ne 1 ]; then
  fail "$name" "blank line: wanted exactly one ::error:: line" "$out"
elif ! grep -qxF -- "1 platform manifest(s) not scanned" <<<"$out"; then
  fail "$name" "blank line: the closing line is not exactly a count of 1" "$out"
else
  pass "$name"
fi

# 5: no argument is a usage error (pin): exit 2 with the usage line
name="no argument: exit 2 with the usage line"
WHY=()
out=$("$CHECK" 2>&1); rc=$?
if check "no argument" 2 "$rc" "$out" "usage: check-unscanned.sh <record file>" && [ "$out" = "usage: check-unscanned.sh <record file>" ]; then
  pass "$name"
else
  [ "${#WHY[@]}" -gt 0 ] || WHY=("no argument: the output is not the usage line alone" "$out")
  fail "$name" "${WHY[@]}"
fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all check-unscanned tests passed"
