#!/usr/bin/env bash
# Tests for scripts/check-inactive-digests.sh: the detective half of Req 1.15
# (review D7). Fixtures: a policy file with an active set, definitions with
# their tags, today's enumeration.tsv, and the previous status issue body
# whose fenced JSON block is the baseline.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
CHECK="$HERE/check-inactive-digests.sh"
FAILURES=0
D1=sha256:1111111111111111111111111111111111111111111111111111111111111111
D2=sha256:2222222222222222222222222222222222222222222222222222222222222222
D3=sha256:3333333333333333333333333333333333333333333333333333333333333333
D9=sha256:9999999999999999999999999999999999999999999999999999999999999999

definition() { # name published-name tags...
  local name="$1" pub="$2"; shift 2
  mkdir -p "$SB/image/$name"
  { printf 'image: ghcr.io/x/dhc/%s\ntags:\n' "$pub"; printf '  - %s\n' "$@"; } > "$SB/image/$name/image.yaml"
}
policy() { # active names...
  { printf 'active_set:\n'; printf '  - %s\n' "$@"; } > "$SB/catalogue-policy.yaml"
}
row() { # repo tag digest -> one enumeration row (index digest, one platform)
  printf '%s\t%s\t%s\tlinux/amd64\t%s\tsupported\n' "ghcr.io/x/dhc/$1" "$2" "$3" "$3" >> "$SB/enumeration.tsv"
}
baseline() { # json -> previous.md with the fenced block the status tool writes
  printf '<!-- catalogue-status -->\n## Catalogue status\n\ntext\n\n```json\n%s\n```\n' "$1" > "$SB/previous.md"
}
repo_json() { # published-name "tag digest" pairs... -> one repositories[] entry, one digest per pair
  local pub="$1"; shift
  local entries=""
  for pair in "$@"; do entries="${entries:+$entries,}{\"digest\":\"${pair#* }\",\"tags\":[\"${pair% *}\"]}"; done
  printf '{"repository":"ghcr.io/x/dhc/%s","digests":[%s]}' "$pub" "$entries"
}
fresh() {
  SB=$(mktemp -d)
  definition grafana grafana 13-alpine3.23 13.1.5-alpine3.23
  definition valkey valkey 9-alpine3.23
  definition valkey-compat valkey 9-alpine3.23-compat
  : > "$SB/enumeration.tsv"
  row grafana 13-alpine3.23 "$D1"; row grafana 13.1.5-alpine3.23 "$D1"
  row valkey 9-alpine3.23 "$D2"; row valkey 9-alpine3.23-compat "$D3"
  baseline "{\"repositories\":[$(repo_json grafana "13-alpine3.23 $D1" "13.1.5-alpine3.23 $D1"),$(repo_json valkey "9-alpine3.23 $D2" "9-alpine3.23-compat $D3")]}"
}
split_file() { # definition published-name digests-json -> one definition's status file
  printf '{"definition":"%s","repository":"ghcr.io/x/dhc/%s","digests":%s,"findings":[]}\n' "$1" "$2" "$3" > "$SB/previous.md/definitions/$1.json"
}
split_baseline() { # the baseline of fresh as a directory: an index and one file per definition
  local entries="" pair
  rm -f "$SB/previous.md"; mkdir -p "$SB/previous.md/definitions"
  for pair in "grafana grafana" "valkey valkey" "valkey-compat valkey"; do
    entries="${entries:+$entries,}{\"definition\":\"${pair% *}\",\"repository\":\"ghcr.io/x/dhc/${pair#* }\",\"file\":\"definitions/${pair% *}.json\"}"
  done
  printf '{"files":[%s]}\n' "$entries" > "$SB/previous.md/index.json"
  split_file grafana grafana "[{\"digest\":\"$D1\",\"tags\":[\"13-alpine3.23\",\"13.1.5-alpine3.23\"]}]"
  split_file valkey valkey "[{\"digest\":\"$D2\",\"tags\":[\"9-alpine3.23\"]}]"
  split_file valkey-compat valkey "[{\"digest\":\"$D3\",\"tags\":[\"9-alpine3.23-compat\"]}]"
}
run_case() { # name expected_exit [substring]
  local name="$1" expected="$2" substr="${3:-}" out rc
  out=$("$CHECK" "$SB" "$SB/enumeration.tsv" "$SB/previous.md" "$SB/out.json" 2>&1); rc=$?
  if [ "$rc" -ne "$expected" ]; then echo "FAIL $name: exit $rc, expected $expected"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); return; fi
  if [ -n "$substr" ] && ! grep -qF "$substr" <<<"$out"; then echo "FAIL $name: output missing '$substr'"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); return; fi
  echo "ok   $name"
}
out_is() { # name jq-filter expected
  local got; got=$(jq -r "$2" "$SB/out.json")
  [ "$got" = "$3" ] && echo "ok   $1" || { echo "FAIL $1: out.json $2 = $got, expected $3"; FAILURES=$((FAILURES+1)); }
}

# 1: every definition active: nothing to assert, said so
fresh; policy grafana valkey valkey-compat
run_case "all active: nothing to assert, named" 0 "check-inactive-digests: 3 active, 0 inactive; nothing to assert today (Req 1.15)"
out_is "all active: the record says so" '.inactive | length' 0

# 2: an inactive definition whose tags reference the same digests as the
#    last status passes, and the record carries what was asserted
fresh; policy grafana valkey
run_case "inactive and unchanged: passes, counting the tags held" 0 "check-inactive-digests: 1 tag(s) of 1 inactive definition(s) (valkey-compat) unchanged since the last status (Req 1.15)"
out_is "unchanged: no gains recorded" '.gains | length' 0
out_is "unchanged: the tags asserted" '.asserted' 1

# 3: a tag of an inactive definition moved to a new digest: a gain, named
fresh; policy grafana valkey
sed -i "s|9-alpine3.23-compat\t$D3\tlinux/amd64\t$D3|9-alpine3.23-compat\t$D9\tlinux/amd64\t$D9|" "$SB/enumeration.tsv"
run_case "inactive tag moved to a new digest: fails by name" 1 "::error::check-inactive-digests: inactive definition valkey-compat gained a digest: 9-alpine3.23-compat now references sha256:99999999999 (was sha256:33333333333 at the last status); deactivation pushes no digest and applies no tag (Req 1.15)"
out_is "moved: the gain is recorded with both digests" '.gains[0] | "\(.definition) \(.tag) \(.digest) \(.previous)"' "valkey-compat 9-alpine3.23-compat $D9 $D3"

# 4: a tag the last status did not know under an inactive definition: a gain
fresh; policy grafana valkey
row valkey 9.1-alpine3.23-compat "$D3"
sed -i 's|^  - 9-alpine3.23-compat$|  - 9-alpine3.23-compat\n  - 9.1-alpine3.23-compat|' "$SB/image/valkey-compat/image.yaml"
run_case "a new tag under an inactive definition: fails by name" 1 "inactive definition valkey-compat gained a tag: 9.1-alpine3.23-compat now references sha256:33333333333 (not published at the last status)"

# 5: the shared repository: the active valkey moving is not the inactive
#    valkey-compat's gain (the comparison is per tag, not per repository)
fresh; policy grafana valkey
sed -i "s|9-alpine3.23\t$D2\tlinux/amd64\t$D2|9-alpine3.23\t$D9\tlinux/amd64\t$D9|" "$SB/enumeration.tsv"
run_case "an active sibling in the same repository may move" 0 "unchanged since the last status"

# 6: an inactive definition's tag with no repository entry at the last status
fresh; policy grafana valkey
baseline "{\"repositories\":[$(repo_json grafana "13-alpine3.23 $D1")]}"
run_case "no baseline entry for the repository at all: the tag counts as gained" 1 "gained a tag: 9-alpine3.23-compat now references sha256:33333333333 (not published at the last status)"

# 7: no previous status: nothing can be asserted, said so, not a failure
fresh; policy grafana valkey
: > "$SB/previous.md"
run_case "no previous status: a warning naming the inactive definitions, exit 0" 0 "::warning::check-inactive-digests: no previous status to compare against; nothing asserted today for valkey-compat (Req 1.15)"
out_is "no baseline: recorded as not asserted" '.asserted' 0

# 8: a malformed active set is the reader's refusal, passed through
fresh; printf 'active_set: []\n' > "$SB/catalogue-policy.yaml"
run_case "a malformed active set refuses with the reader's exit code" 2 "active_set must be a non-empty list"

# 9: an inactive definition whose tags are absent today (retired) holds nothing and gains nothing
fresh; policy grafana valkey
sed -i "/9-alpine3.23-compat/d" "$SB/enumeration.tsv"
run_case "an inactive definition with no tag published today: nothing gained" 0 "0 tag(s) of 1 inactive definition(s) (valkey-compat) unchanged"

# The previous status as a directory, split by definition (Req 6.47, 1.15;
# task 26.1). previous.md is that directory in the cases below.
error_names() { # name file: an ::error line of the script itself names the file
  local out
  out=$("$CHECK" "$SB" "$SB/enumeration.tsv" "$SB/previous.md" "$SB/out.json" 2>&1)
  if ! grep '^::error::check-inactive-digests: ' <<<"$out" | grep -qF "$2"; then echo "FAIL $1: no ::error line names '$2'"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); return; fi
  if grep -qF "nothing asserted" <<<"$out"; then echo "FAIL $1: output says 'nothing asserted'"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); return; fi
  echo "ok   $1"
}

# 10: unchanged against the split status: the same pass line as with the issue body
fresh; policy grafana valkey; split_baseline
run_case "split status, unchanged: passes, counting the tags held" 0 "check-inactive-digests: 1 tag(s) of 1 inactive definition(s) (valkey-compat) unchanged since the last status (Req 1.15)"
out_is "split status, unchanged: the tags asserted" '.asserted' 1

# 11: a moved tag against the split status: the same error as with the issue body
fresh; policy grafana valkey; split_baseline
sed -i "s|9-alpine3.23-compat\t$D3\tlinux/amd64\t$D3|9-alpine3.23-compat\t$D9\tlinux/amd64\t$D9|" "$SB/enumeration.tsv"
run_case "split status, tag moved to a new digest: fails by name" 1 "::error::check-inactive-digests: inactive definition valkey-compat gained a digest: 9-alpine3.23-compat now references sha256:99999999999 (was sha256:33333333333 at the last status); deactivation pushes no digest and applies no tag (Req 1.15)"
out_is "split status, moved: the gain is recorded with both digests" '.gains[0] | "\(.definition) \(.tag) \(.digest) \(.previous)"' "valkey-compat 9-alpine3.23-compat $D9 $D3"

# 12: another definition's digests are null: it adds nothing to the baseline
fresh; policy grafana valkey; split_baseline
split_file grafana grafana null
run_case "split status, null digests of another definition: passes" 0 "1 tag(s) of 1 inactive definition(s) (valkey-compat) unchanged since the last status"

# 13: a file the index names is missing
fresh; policy grafana valkey; split_baseline
rm "$SB/previous.md/definitions/valkey-compat.json"
run_case "split status, a named file is missing: fails naming it" 1 "definitions/valkey-compat.json"
error_names "split status, missing file: the ::error names it" "definitions/valkey-compat.json"

# 14: a file the index names does not parse, here an active definition's
fresh; policy grafana valkey; split_baseline
printf '{"definition":' > "$SB/previous.md/definitions/grafana.json"
run_case "split status, a named file does not parse: fails naming it" 1 "definitions/grafana.json"
error_names "split status, unparseable file: the ::error names it" "definitions/grafana.json"

# 15: the index does not parse
fresh; policy grafana valkey; split_baseline
printf '{"files":' > "$SB/previous.md/index.json"
run_case "split status, the index does not parse: fails naming it" 1 "index.json"
error_names "split status, unparseable index: the ::error names it" "index.json"

# 16: a directory without an index is no previous status
fresh; policy grafana valkey; split_baseline
rm "$SB/previous.md/index.json"
run_case "a directory without index.json: the no previous status warning, exit 0" 0 "::warning::check-inactive-digests: no previous status to compare against; nothing asserted today for valkey-compat (Req 1.15)"
out_is "a directory without index.json: recorded as not asserted" '.asserted' 0

if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES test(s) failed"; exit 1; fi
echo "all check-inactive-digests tests passed"
