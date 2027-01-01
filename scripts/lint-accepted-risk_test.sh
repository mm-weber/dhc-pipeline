#!/usr/bin/env bash
# Tests for scripts/lint-accepted-risk.sh — self-contained sandbox, no fixture files.
#
# The lint guards the one file in the repo whose whole purpose is to make the
# scan gate stay quiet (Req 6.11, 6.12). Everything it rejects is something that
# would otherwise turn a reviewed, time-boxed risk decision back into a silent
# suppression.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-accepted-risk.sh"
FAILURES=0

run_case() { # name, expected_exit, expect_substring(optional) — sandbox in $SB
  local name="$1" expected="$2" substr="${3:-}"
  local out rc
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if [ "$rc" -ne "$expected" ]; then
    echo "FAIL $name: exit $rc, expected $expected"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1)); return
  fi
  if [ -n "$substr" ] && ! grep -qF "$substr" <<<"$out"; then
    echo "FAIL $name: output missing '$substr'"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1)); return
  fi
  echo "ok   $name"
}

refute_case() { # name, expected_exit, absent_substring
  local name="$1" expected="$2" substr="$3"
  local out rc
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if [ "$rc" -ne "$expected" ]; then
    echo "FAIL $name: exit $rc, expected $expected"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1)); return
  fi
  if grep -qF "$substr" <<<"$out"; then
    echo "FAIL $name: output should not contain '$substr'"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1)); return
  fi
  echo "ok   $name"
}

fresh() {
  SB=$(mktemp -d)
  mkdir -p "$SB/image/grafana" "$SB/triage/accepted-risk"
  printf 'image: ghcr.io/mm-weber/dhc/grafana\n' > "$SB/image/grafana/image.yaml"
  # Req 9.18: the reasoning the valid entry cites must exist as a LOG heading
  printf '# log\n\n## 2026-07-27 grpc\n\nreasoning\n' > "$SB/triage/LOG.md"
  # The clocks come from the policy file (Req 6.49), read through
  # scripts/triage-policy.sh: the largest ceiling bounds every entry from its
  # decided_at, and the warning window is what the rescan reports in.
  cat > "$SB/catalogue-policy.yaml" <<'EOF'
triage:
  aperture: [CRITICAL, HIGH]
  ceilings: {CRITICAL: 30d, HIGH: 90d}
  kev_ceiling: 14d
  expiry_warning: 14d
  kev_feed: https://example.invalid/kev.json
EOF
}

# Dates are computed relative to now: the rules under test are about *duration*,
# so a hardcoded date would silently start testing something else next quarter.
TODAY=$(date -u +%F)
OK_DATE=$(date -u -d "+60 days" +%F)
SOON_DATE=$(date -u -d "+9 days" +%F)
PAST_DATE=$(date -u -d "-1 day" +%F)
FAR_DATE=$(date -u -d "+120 days" +%F)
EDGE_DATE=$(date -u -d "+90 days" +%F)
OLD_DECISION=$(date -u -d "-40 days" +%F)

# A complete, valid entry. Cases below drop or corrupt exactly one field, so a
# failure names the rule under test and nothing else.
write_entry() { # $1 = target file, remaining = raw yaml body lines
  local f="$1"; shift
  { echo "vulnerabilities:"; printf '%s\n' "$@"; } > "$f"
}
valid_body() { # $1 = expiry, $2 = decided_at (default today)
  cat <<YAML
  - id: CVE-2026-33186
    purls: ["pkg:golang/google.golang.org/grpc"]
    paths: ["usr/share/grafana/bin/grafana"]
    treatment: accept
    owner: mm-weber
    ref: "triage/LOG.md#2026-07-27-grpc"
    blocked: "no upstream release pins a fixed grpc; the pipeline sandbox has no egress"
    statement: "accept: grpc is reachable and no fix exists upstream"
    decided_at: ${2:-$TODAY}
    expired_at: $1
YAML
}

# 1: a complete entry passes
fresh
{ echo "vulnerabilities:"; valid_body "$OK_DATE"; } > "$SB/triage/accepted-risk/grafana.yaml"
run_case "complete entry passes" 0

# 1b (Req 9.18, task 13.6): a ref that names no LOG heading fails by name
fresh
{ echo "vulnerabilities:"; valid_body "$OK_DATE" | sed 's|triage/LOG.md#2026-07-27-grpc|triage/LOG.md#2026-07-27-grpc-typo|'; } > "$SB/triage/accepted-risk/grafana.yaml"
run_case "a ref that resolves to no LOG heading fails" 1 "resolves to no heading in triage/LOG.md"

# 2: no accepted-risk files at all is fine — nothing is being suppressed
fresh
run_case "empty lane passes" 0

# 3: an empty vulnerabilities list is fine
fresh
printf 'vulnerabilities: []\n' > "$SB/triage/accepted-risk/grafana.yaml"
run_case "empty list passes" 0

# --- Req 6.11: required fields ---------------------------------------------

for field in treatment owner ref blocked statement expired_at; do
  fresh
  { echo "vulnerabilities:"; valid_body "$OK_DATE" | grep -v "^    ${field}:"; } \
    > "$SB/triage/accepted-risk/grafana.yaml"
  run_case "missing '${field}' fails" 1 "$field"
done

# 4: a missing id is nameless — the entry cannot even be discussed
fresh
{ echo "vulnerabilities:"; valid_body "$OK_DATE" | sed 's/^  - id: .*/  - purls: ["pkg:golang\/x"]/'; } \
  > "$SB/triage/accepted-risk/grafana.yaml"
run_case "missing 'id' fails" 1 "id"

# 5: violations name the file and cite the requirement
fresh
{ echo "vulnerabilities:"; valid_body "$OK_DATE" | grep -v "^    owner:"; } \
  > "$SB/triage/accepted-risk/grafana.yaml"
run_case "violation names the file" 1 "triage/accepted-risk/grafana.yaml"
run_case "violation names the entry" 1 "CVE-2026-33186"
run_case "violation cites the requirement" 1 "Req 6.11"

# --- Req 6.11: treatment vocabulary ----------------------------------------

# 6: only accept|transfer. 'mitigate' is not an exception — it is a fix PR.
fresh
{ echo "vulnerabilities:"; valid_body "$OK_DATE" | sed 's/treatment: accept/treatment: mitigate/'; } \
  > "$SB/triage/accepted-risk/grafana.yaml"
run_case "unknown treatment fails" 1 "mitigate"

# 7: transfer is an acceptance with an external owner — it needs the tracker
fresh
{ echo "vulnerabilities:"; valid_body "$OK_DATE" | sed 's/treatment: accept/treatment: transfer/'; } \
  > "$SB/triage/accepted-risk/grafana.yaml"
run_case "transfer without issue fails" 1 "issue"

# 8: transfer with an issue passes
fresh
{ echo "vulnerabilities:"; valid_body "$OK_DATE" \
    | sed 's/treatment: accept/treatment: transfer/;s|^    owner:|    issue: 28\n    owner:|'; } \
  > "$SB/triage/accepted-risk/grafana.yaml"
run_case "transfer with issue passes" 0

# --- Req 6.11: the expiry ceiling ------------------------------------------

# 9: an expiry already in the past is a decision nobody re-made
fresh
{ echo "vulnerabilities:"; valid_body "$PAST_DATE"; } > "$SB/triage/accepted-risk/grafana.yaml"
run_case "past expiry fails" 1 "$PAST_DATE"
run_case "past expiry says so" 1 "has lapsed: expired_at $PAST_DATE is the first day without coverage"

# 10: more than the largest ceiling (90d here) after decided_at is an
#     indefinite acceptance wearing a date (Req 6.11)
fresh
{ echo "vulnerabilities:"; valid_body "$FAR_DATE"; } > "$SB/triage/accepted-risk/grafana.yaml"
run_case "expiry beyond the largest ceiling fails" 1 "90"

# 11: the boundary is usable, not just theoretical
fresh
{ echo "vulnerabilities:"; valid_body "$EDGE_DATE"; } > "$SB/triage/accepted-risk/grafana.yaml"
run_case "expiry at 89 days passes" 0

# 12: a non-date is not an expiry
fresh
{ echo "vulnerabilities:"; valid_body "when-upstream-fixes-it"; } > "$SB/triage/accepted-risk/grafana.yaml"
run_case "non-date expiry fails" 1 "YYYY-MM-DD"

# 13: an expiry inside the notice window warns but does not fail — the PR that
# happens to run then is not the PR that should be forced to re-decide
fresh
{ echo "vulnerabilities:"; valid_body "$SOON_DATE"; } > "$SB/triage/accepted-risk/grafana.yaml"
run_case "near expiry warns, passes" 0 "expires in"
run_case "near-expiry warning names the owner" 0 "mm-weber"

# 14: a comfortable expiry produces no warning noise
fresh
{ echo "vulnerabilities:"; valid_body "$OK_DATE"; } > "$SB/triage/accepted-risk/grafana.yaml"
refute_case "distant expiry does not warn" 0 "expires in"

# --- Req 6.7, 6.11: decided_at, the clock's start ---------------------------

# 14a: decided_at is required; without it no ceiling can be measured
fresh
{ echo "vulnerabilities:"; valid_body "$OK_DATE" | grep -v decided_at; } > "$SB/triage/accepted-risk/grafana.yaml"
run_case "missing decided_at fails" 1 "decided_at"

# 14b: the ceiling runs from decided_at, not from today: a decision made 40
#      days ago with an expiry 70 days out spans 110 days and fails, even
#      though "70 days from today" passed the old rule
fresh
{ echo "vulnerabilities:"; valid_body "$(date -u -d "+70 days" +%F)" "$OLD_DECISION"; } > "$SB/triage/accepted-risk/grafana.yaml"
run_case "ceiling measured from decided_at, not today" 1 "110"

# 14c: an expiry before its decision is a clock running backwards
fresh
{ echo "vulnerabilities:"; valid_body "$OK_DATE" "$FAR_DATE"; } > "$SB/triage/accepted-risk/grafana.yaml"
run_case "expiry before decided_at fails" 1 "before"

# 14d: a decided_at that is not a date
fresh
{ echo "vulnerabilities:"; valid_body "$OK_DATE" "soon"; } > "$SB/triage/accepted-risk/grafana.yaml"
run_case "non-date decided_at fails" 1 "decided_at"

# 14e: the warning window is the policy's, not a constant
fresh
sed -i 's/expiry_warning: 14d/expiry_warning: 3d/' "$SB/catalogue-policy.yaml"
{ echo "vulnerabilities:"; valid_body "$SOON_DATE"; } > "$SB/triage/accepted-risk/grafana.yaml"
refute_case "a 9-day expiry does not warn under a 3-day window" 0 "expires in"

# --- Req 6.11: the filename is the scope -----------------------------------

# 15: the filename names the image the exceptions apply to; a typo would
# silently suppress nothing, or worse, nothing anyone reviewed
fresh
{ echo "vulnerabilities:"; valid_body "$OK_DATE"; } > "$SB/triage/accepted-risk/graphana.yaml"
run_case "filename without a definition fails" 1 "image/graphana"

# 16: non-yaml files in the lane are documentation, not exceptions
fresh
printf '# how to author an exception\n' > "$SB/triage/accepted-risk/README.md"
run_case "README in the lane ignored" 0

# --- Req 6.12: no suppression outside the lane -----------------------------

# 17: a root .trivyignore is Trivy's default pickup path — an unreviewed
# suppression channel that bypasses every rule above
fresh
printf 'CVE-2026-33186\n' > "$SB/.trivyignore"
run_case "root .trivyignore fails" 1 "Req 6.12"
run_case "root .trivyignore is named" 1 ".trivyignore"

# 18: the yaml form, anywhere in the tree
fresh
mkdir -p "$SB/image/grafana"
printf 'vulnerabilities: []\n' > "$SB/image/grafana/.trivyignore.yaml"
run_case "nested .trivyignore.yaml fails" 1 "Req 6.12"

# 19: the lane's own files are obviously exempt
fresh
{ echo "vulnerabilities:"; valid_body "$OK_DATE"; } > "$SB/triage/accepted-risk/grafana.yaml"
refute_case "lane files are not stray ignores" 0 "Req 6.12"

# 20: vendored trees are not ours to police
fresh
mkdir -p "$SB/node_modules/trivy-thing"
printf 'CVE-1\n' > "$SB/node_modules/trivy-thing/.trivyignore"
run_case "vendored .trivyignore ignored" 0

# --- multiple entries -------------------------------------------------------

# 21: one bad entry among good ones is found and named
fresh
{ echo "vulnerabilities:"; valid_body "$OK_DATE"
  valid_body "$OK_DATE" | sed 's/CVE-2026-33186/CVE-2026-99999/;s/^    owner: .*//'; } \
  > "$SB/triage/accepted-risk/grafana.yaml"
run_case "bad entry among good ones is caught" 1 "CVE-2026-99999"

# --- Req 6.7, 6.11 (formerly 6.24): an exception names the binaries it covers -

# 22: without paths, an entry keyed on id + purls matches its package in EVERY
#     binary of the image, so deciding one binary silently decides the rest
fresh
{ echo "vulnerabilities:"; valid_body "$OK_DATE" | grep -v "^    paths:"; } \
  > "$SB/triage/accepted-risk/grafana.yaml"
run_case "missing 'paths' fails" 1 "Req 6.7, 6.11"

# 23: an empty list names no binary, so it scopes nothing
fresh
{ echo "vulnerabilities:"; valid_body "$OK_DATE" | sed 's|^    paths: .*|    paths: []|'; } \
  > "$SB/triage/accepted-risk/grafana.yaml"
run_case "empty 'paths' fails" 1 "Req 6.7, 6.11"

# 24: a paths value that is not a list cannot scope anything either
fresh
{ echo "vulnerabilities:"; valid_body "$OK_DATE" \
    | sed 's|^    paths: .*|    paths: "usr/share/grafana/bin/grafana"|'; } \
  > "$SB/triage/accepted-risk/grafana.yaml"
run_case "scalar 'paths' fails" 1 "Req 6.7, 6.11"

# --- Req 6.25: two entries for one CVE may not claim the same binary --------

# 25: the same CVE on the same binary twice is one decision written twice.
#     Trivy applies one of them; the other is invisible and unreviewable.
#     The second entry gets its own statement, so only the path rule can fire
#     here (one statement twice is case 25b, which also says Req 6.25).
fresh
{ echo "vulnerabilities:"; valid_body "$OK_DATE"
  valid_body "$OK_DATE" | sed 's|^    statement: .*|    statement: "accept: the same binary decided a second time"|'; } \
  > "$SB/triage/accepted-risk/grafana.yaml"
run_case "same id, same path fails" 1 "Req 6.25"
run_case "in the path rule's own words" 1 "claims path"

# 25b: one id and one statement in two entries fail too (Req 6.25): the report
#      of Req 6.26 tells the entries of a file apart by id and statement alone,
#      so once one of the two suppresses nothing the report no longer names it.
#      The spec's example: the elasticsearch plugin's entry for CVE-2026-78667
#      given the zipkin entry's statement word for word. The shared id cannot
#      tell the two apart, so the line names each by its index ("entry N").
fresh
printf '\n## Transfer: the two plugins\n\nreasoning\n' >> "$SB/triage/LOG.md"
zipkin_statement="transfer: waiting on a grafana release bundling a zipkin build on Go 1.26.9+ (grafana/grafana-zipkin-datasource#94); the vulnerable code is absent here, statement deferred to 13.1.8"
plugin_entry() { # $1 = plugin, $2 = its upstream issue
  cat <<YAML
  - id: CVE-2026-78667
    purls: ["pkg:golang/stdlib"]
    paths: ["usr/share/grafana/data/plugins-bundled/$1/*"]
    treatment: transfer
    owner: mm-weber
    issue: "$2"
    ref: "triage/LOG.md#transfer-the-two-plugins"
    blocked: "a prebuilt plugin inside a repackaged release tarball; no bump reaches it"
    statement: "$zipkin_statement"
    decided_at: $TODAY
    expired_at: $OK_DATE
YAML
}
{ echo "vulnerabilities:"
  plugin_entry zipkin "https://github.com/grafana/grafana-zipkin-datasource/issues/94"
  plugin_entry elasticsearch "https://github.com/grafana/grafana-elasticsearch-datasource/issues/450"; } \
  > "$SB/triage/accepted-risk/grafana.yaml"
run_case "same id, same statement fails" 1 "Req 6.25"
out=$("$LINT" "$SB" 2>&1)
if grep -F "Req 6.25" <<<"$out" | grep -F "entry 0" | grep -qF "entry 1"; then
  echo "ok   the Req 6.25 line names both entries"
else
  echo "FAIL the Req 6.25 line names both entries"; echo "$out" | sed 's/^/    /'
  FAILURES=$((FAILURES+1))
fi

# 25c: that error is written at the id line of the entry that repeats, not at
#      the first entry's: a pull request that adds the copy changes the copy's
#      lines, and an annotation on an unchanged line is easy to miss. On the
#      drill commit 692eeb9 the copy stood at line 48 and the error said line=28.
fresh
printf '\n## Transfer: the two plugins\n\nreasoning\n' >> "$SB/triage/LOG.md"
{ echo "vulnerabilities:"
  plugin_entry zipkin "https://github.com/grafana/grafana-zipkin-datasource/issues/94"
  plugin_entry elasticsearch "https://github.com/grafana/grafana-elasticsearch-datasource/issues/450"; } \
  > "$SB/triage/accepted-risk/grafana.yaml"
copy_line=$(grep -n '^  - id: ' "$SB/triage/accepted-risk/grafana.yaml" | sed -n 2p | cut -d: -f1)
out=$("$LINT" "$SB" 2>&1)
if grep -F "Req 6.25" <<<"$out" | grep -qF "::error file=triage/accepted-risk/grafana.yaml,line=${copy_line}::"; then
  echo "ok   the Req 6.25 statement error is anchored at the copy's id line ($copy_line)"
else
  echo "FAIL the Req 6.25 statement error is anchored at the copy's id line ($copy_line)"; echo "$out" | sed 's/^/    /'
  FAILURES=$((FAILURES+1))
fi

# 25d: a statement nobody wrote is not one statement written twice. Two entries
#      of one id, neither with a statement, get the missing-field error
#      (Req 6.11) each, which already says what is wrong, and no repeat line.
fresh
printf '\n## Transfer: the two plugins\n\nreasoning\n' >> "$SB/triage/LOG.md"
{ echo "vulnerabilities:"
  plugin_entry zipkin "https://github.com/grafana/grafana-zipkin-datasource/issues/94" | grep -v '^    statement:'
  plugin_entry elasticsearch "https://github.com/grafana/grafana-elasticsearch-datasource/issues/450" | grep -v '^    statement:'; } \
  > "$SB/triage/accepted-risk/grafana.yaml"
out=$("$LINT" "$SB" 2>&1); rc=$?
missing=$(grep -F "Req 6.11" <<<"$out" | grep -cF "is missing 'statement'")
for check in "exit 1:$([ "$rc" -eq 1 ] && echo y)" \
             "the missing statement named for each entry:$([ "$missing" -eq 2 ] && echo y)" \
             "and no line says the id and statement repeat:$(grep -qF "repeats the id" <<<"$out" || echo y)"; do
  if [ "${check##*:}" = y ]; then echo "ok   two entries without a statement: ${check%:*}"
  else echo "FAIL two entries without a statement: ${check%:*}"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); fi
done

# 26: the case the whole rule exists to permit — one CVE, two binaries, two
#     upstreams, two decisions. CVE-2026-27145 (#22) is exactly this shape.
fresh
{ echo "vulnerabilities:"; valid_body "$OK_DATE"
  valid_body "$OK_DATE" | sed 's|usr/share/grafana/bin/grafana|usr/share/grafana/data/plugins-bundled/zipkin/*|;s|^    statement: .*|    statement: "accept: the zipkin plugin waits on its own upstream"|'; } \
  > "$SB/triage/accepted-risk/grafana.yaml"
run_case "same id, different paths and statements passes" 0

# 27: different CVEs on the same binary are unrelated decisions
fresh
{ echo "vulnerabilities:"; valid_body "$OK_DATE"
  valid_body "$OK_DATE" | sed 's/CVE-2026-33186/CVE-2026-99999/'; } \
  > "$SB/triage/accepted-risk/grafana.yaml"
run_case "different ids, same path passes" 0

# --- the time rule: decided_at and expired_at are calendar days -------------

# 28: a calendar day is a plain ISO date (a YAML date or the string
#     YYYY-MM-DD). A datetime in its place is refused by name, never truncated
#     to its day: YAML reads '2027-02-20 00:00:00' as a datetime, the tier
#     check (check-exceptions.sh) cannot read it, and the exception would
#     pass here and be skipped there. One line names file, entry and field.
calendar_day_case() { # name, field, sed expression applied to the valid entry
  local name="$1" field="$2" expr="$3" out rc
  fresh
  { echo "vulnerabilities:"; valid_body "$OK_DATE" | sed "$expr"; } > "$SB/triage/accepted-risk/grafana.yaml"
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if [ "$rc" -ne 1 ]; then
    echo "FAIL $name: exit $rc, expected 1"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1)); return
  fi
  if ! grep -F "triage/accepted-risk/grafana.yaml" <<<"$out" | grep -F "CVE-2026-33186" | grep -qF "$field"; then
    echo "FAIL $name: no line names the file, the entry and '$field'"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1)); return
  fi
  echo "ok   $name"
}
calendar_day_case "expired_at with a time of day fails by name" expired_at \
  "s|^    expired_at: .*|    expired_at: $OK_DATE 00:00:00|"
calendar_day_case "expired_at with a time and an offset fails by name" expired_at \
  "s|^    expired_at: .*|    expired_at: ${OK_DATE}T23:30:00-05:00|"
calendar_day_case "decided_at with a time of day fails by name" decided_at \
  "s|^    decided_at: .*|    decided_at: $TODAY 10:00:00|"

# --- the time rule: today comes from DHC_TODAY, the wall clock is the fallback -

# 29: the lint judges by the day it is told (DHC_TODAY, a plain YYYY-MM-DD,
#     the seam lint-compat.sh already has), so a run does not depend on which
#     side of midnight UTC it started. The fixture dates are literals around
#     a fixed day far from the real one: read by the wall clock, 2031-03-10
#     is years away and nothing has lapsed. A DHC_TODAY that is not a plain
#     ISO date is refused by name, never replaced by the wall clock.
on_day_case() { # name, DHC_TODAY, expected_exit, expect_substring(optional)
  local name="$1" day="$2" expected="$3" substr="${4:-}" out rc
  out=$(DHC_TODAY="$day" "$LINT" "$SB" 2>&1); rc=$?
  if [ "$expected" = nonzero ] && [ "$rc" -ne 0 ]; then expected="$rc"; fi
  if [ "$rc" != "$expected" ]; then
    echo "FAIL $name: exit $rc, expected $expected"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1)); return
  fi
  if [ -n "$substr" ] && ! grep -qF "$substr" <<<"$out"; then
    echo "FAIL $name: output missing '$substr'"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1)); return
  fi
  echo "ok   $name"
}
fresh
{ echo "vulnerabilities:"; valid_body "2031-03-10" "2031-03-01"; } > "$SB/triage/accepted-risk/grafana.yaml"
on_day_case "on DHC_TODAY=2031-03-15 an entry expiring 2031-03-10 has lapsed" 2031-03-15 1 "has lapsed: expired_at 2031-03-10 is the first day without coverage"
fresh
{ echo "vulnerabilities:"; valid_body "2031-04-01" "2031-03-01"; } > "$SB/triage/accepted-risk/grafana.yaml"
on_day_case "on DHC_TODAY=2031-03-15 an entry expiring 2031-04-01 passes" 2031-03-15 0
on_day_case "DHC_TODAY=tomorrow is refused by name" tomorrow nonzero "DHC_TODAY"

# --- pins from the mutation review of the time rule ---------------------------

# 30: the expiry-day boundary (owner's decision of 2026-12-01, Trivy's reading
#     product wide). expired_at is the first day without coverage: Trivy drops
#     the entry at midnight UTC at the start of expired_at, so an entry is
#     live while today < expired_at and expired when today >= expired_at. One
#     day before expired_at is the last covered day: the lint warns with 1 day
#     left. On expired_at itself the entry is reported with its expired error
#     and the lint fails, and so it does one day later.
fresh
{ echo "vulnerabilities:"; valid_body "2031-03-15" "2031-03-01"; } > "$SB/triage/accepted-risk/grafana.yaml"
on_day_case "on DHC_TODAY=2031-03-14 an entry expiring 2031-03-15 is on its last covered day" 2031-03-14 0 "expires in 1 days (2031-03-15)"
on_day_case "on DHC_TODAY=2031-03-15 an entry expiring 2031-03-15 is expired" 2031-03-15 1 "has lapsed: expired_at 2031-03-15 is the first day without coverage"
on_day_case "and one day later, on DHC_TODAY=2031-03-16, as well" 2031-03-16 1 "has lapsed: expired_at 2031-03-15 is the first day without coverage"

# 32: the words of the lapsed line (owner's decision of 2026-12-01). On
#     expired_at itself "is in the past" is not true, so the line says the
#     exception has lapsed and names expired_at as the first day without
#     coverage. "has lapsed" is the one token every reader matches (the grep
#     in rescan.yml, LoadExpiries in triage/rescan), the old words are gone,
#     the rest of the line's information stays (entry, file, line, what to
#     do), and the line carries no long dash.
lapsed_line=$(DHC_TODAY=2031-03-15 "$LINT" "$SB" 2>&1 | grep -F "expired_at 2031-03-15" || true)
lapsed_want='::error file=triage/accepted-risk/grafana.yaml,line='
if [[ "$lapsed_line" == "$lapsed_want"*"::risk treatment (Req 6.11): "*" has lapsed: expired_at 2031-03-15 is the first day without coverage"*"re-decide the risk or drop the entry" ]] \
   && [[ "$lapsed_line" != *"is in the past"* ]] && [[ "$lapsed_line" != *$'\xe2\x80\x94'* ]]; then
  echo "ok   the lapsed line says 'has lapsed', names the first day without coverage, and has no long dash"
else
  echo "FAIL the lapsed line says 'has lapsed', names the first day without coverage, and has no long dash"; echo "$lapsed_line" | sed 's/^/    /'
  FAILURES=$((FAILURES+1))
fi

# 31: a DHC_TODAY that is not a plain ISO date ends the run with exit 2, the
#     code of a run that judged nothing, and not with exit 1, the code of a
#     lane that was read and holds a violation.
on_day_case "DHC_TODAY=tomorrow is refused with exit 2" tomorrow 2 "DHC_TODAY"
on_day_case "DHC_TODAY=20261224 is refused with exit 2" 20261224 2 "DHC_TODAY"

# --- Req 6.10 (F20): a run that could not judge says so, a run that did says how much -

# 33: the daily rescan step (rescan.yml, "accepted-risk expiries") reports the
#     lint's expiry lines and reads every other outcome as a failure, and the
#     status step requires the lint's closing line. So the lint has three
#     outcomes, never two: exit 0 (the lane was read and holds no violation),
#     exit 1 (the lane was read and holds one), both closing with exactly
#     'lint-accepted-risk: N exception(s) checked' as the last line, N the
#     entries read across the lane; and exit 2 (the lint could not evaluate:
#     a policy value missing or malformed, PyYAML not importable, an
#     exceptions file it cannot read), naming the cause and printing no
#     closing line. Before: with expiry_warning removed or PyYAML unimportable
#     the daily report printed '_none_' and its step exited 0 (review F20).
summary_case() { # name, expected_exit, entries_checked, [env assignments]
  local name="$1" expected="$2" n="$3" out rc last; shift 3
  out=$(env "$@" "$LINT" "$SB" 2>&1); rc=$?
  last=$(tail -n 1 <<<"$out")
  if [ "$rc" -ne "$expected" ]; then
    echo "FAIL $name: exit $rc, expected $expected"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1)); return
  fi
  if [ "$last" != "lint-accepted-risk: $n exception(s) checked" ]; then
    echo "FAIL $name: last line is '$last', expected 'lint-accepted-risk: $n exception(s) checked'"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1)); return
  fi
  echo "ok   $name"
}
cannot_evaluate_case() { # name, expect_substring, [env assignments]
  local name="$1" substr="$2" out rc; shift 2
  out=$(env "$@" "$LINT" "$SB" 2>&1); rc=$?
  if [ "$rc" -ne 2 ]; then
    echo "FAIL $name: exit $rc, expected 2"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1)); return
  fi
  if ! grep -qF "$substr" <<<"$out"; then
    echo "FAIL $name: output missing '$substr'"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1)); return
  fi
  if grep -qE '^lint-accepted-risk: [0-9]+ exception\(s\) checked$' <<<"$out"; then
    echo "FAIL $name: a run that could not evaluate printed the closing line"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1)); return
  fi
  echo "ok   $name"
}

# 33a: the closing line on exit 0 and exit 1, counting the entries read
fresh
summary_case "an empty lane closes with 0 exception(s) checked" 0 0
{ echo "vulnerabilities:"; valid_body "$OK_DATE"; } > "$SB/triage/accepted-risk/grafana.yaml"
summary_case "a clean lane closes with 1 exception(s) checked" 0 1
fresh
{ echo "vulnerabilities:"; valid_body "$SOON_DATE"; } > "$SB/triage/accepted-risk/grafana.yaml"
summary_case "a lane with an expiry warning closes with 1 exception(s) checked" 0 1
fresh
{ echo "vulnerabilities:"; valid_body "$OK_DATE"
  valid_body "$OK_DATE" | sed 's/CVE-2026-33186/CVE-2026-99999/;s/^    owner: .*//'; } \
  > "$SB/triage/accepted-risk/grafana.yaml"
summary_case "a lane with a violation closes with 2 exception(s) checked" 1 2
fresh
{ echo "vulnerabilities:"; valid_body "$PAST_DATE" "$OLD_DECISION"; } > "$SB/triage/accepted-risk/grafana.yaml"
summary_case "a lane with a lapsed entry closes with 1 exception(s) checked" 1 1

# 33b: the warning window missing or malformed: nothing can be called
#      expiring, so the run judged nothing and names the value
fresh
{ echo "vulnerabilities:"; valid_body "$SOON_DATE"; } > "$SB/triage/accepted-risk/grafana.yaml"
sed -i '/expiry_warning:/d' "$SB/catalogue-policy.yaml"
cannot_evaluate_case "expiry_warning missing exits 2 by name" "expiry_warning"
fresh
{ echo "vulnerabilities:"; valid_body "$SOON_DATE"; } > "$SB/triage/accepted-risk/grafana.yaml"
sed -i 's/expiry_warning: 14d/expiry_warning: two weeks/' "$SB/catalogue-policy.yaml"
cannot_evaluate_case "expiry_warning malformed exits 2 by name" "expiry_warning"

# 33c: PyYAML not importable (a shim on PYTHONPATH whose yaml module fails to
#      import, as in a job where scripts/setup-tools.sh did not run)
NOYAML=$(mktemp -d)
printf 'raise ImportError("No module named yaml (simulated by lint-accepted-risk_test.sh)")\n' > "$NOYAML/yaml.py"
fresh
{ echo "vulnerabilities:"; valid_body "$SOON_DATE"; } > "$SB/triage/accepted-risk/grafana.yaml"
cannot_evaluate_case "PyYAML not importable exits 2 by name" "PyYAML" \
  PYTHONPATH="$NOYAML" PYTHONDONTWRITEBYTECODE=1
fresh
cannot_evaluate_case "PyYAML not importable exits 2 by name, even with an empty lane" "PyYAML" \
  PYTHONPATH="$NOYAML" PYTHONDONTWRITEBYTECODE=1
rm -rf "$NOYAML"

# 33d: an exceptions file the lint cannot read is not a violation in it: the
#      file was never judged. (Under root a mode-000 file stays readable, so
#      the case says so rather than passing on a file that was read.)
fresh
{ echo "vulnerabilities:"; valid_body "$SOON_DATE"; } > "$SB/triage/accepted-risk/grafana.yaml"
chmod 000 "$SB/triage/accepted-risk/grafana.yaml"
if [ -r "$SB/triage/accepted-risk/grafana.yaml" ]; then
  echo "FAIL an unreadable exceptions file exits 2 by name: the file stays readable (run as root?), so the case cannot be set up"
  FAILURES=$((FAILURES+1))
else
  cannot_evaluate_case "an unreadable exceptions file exits 2 by name" "triage/accepted-risk/grafana.yaml"
fi
chmod 644 "$SB/triage/accepted-risk/grafana.yaml"

# --- review F17, F20 (cluster 3.11): pins on the three outcomes ---------------

# 33e: an exceptions file that is not valid YAML is a violation in a lane that
#      was read (exit 1), named by its file; its entries could not be read, so
#      they count as none and the run closes with 0 exception(s) checked.
fresh
printf 'vulnerabilities:\n  - id: CVE-2026-33186\n    paths: [unclosed\n' > "$SB/triage/accepted-risk/grafana.yaml"
run_case "an exceptions file that is not valid YAML fails by name" 1 "triage/accepted-risk/grafana.yaml"
summary_case "an exceptions file that is not valid YAML closes with 0 exception(s) checked" 1 0

# 33f: the largest ceiling missing from the policy (HIGH, 90d here, the
#      bound every entry is measured against): no span can be judged, so the
#      run judged nothing, exits 2 and names the missing ceiling.
fresh
{ echo "vulnerabilities:"; valid_body "$OK_DATE"; } > "$SB/triage/accepted-risk/grafana.yaml"
sed -i 's/ceilings: {CRITICAL: 30d, HIGH: 90d}/ceilings: {CRITICAL: 30d}/' "$SB/catalogue-policy.yaml"
cannot_evaluate_case "the largest ceiling missing from the policy exits 2 by name" "HIGH has no ceiling"

# 33g: the closing count is the sum across the lane, not the last file's:
#      two exceptions files with 2 and 3 entries close with 5.
fresh
mkdir -p "$SB/image/cert-manager"
printf 'image: ghcr.io/mm-weber/dhc/cert-manager\n' > "$SB/image/cert-manager/image.yaml"
{ echo "vulnerabilities:"; valid_body "$OK_DATE"
  valid_body "$OK_DATE" | sed 's/CVE-2026-33186/CVE-2026-99999/'; } \
  > "$SB/triage/accepted-risk/grafana.yaml"
{ echo "vulnerabilities:"; valid_body "$OK_DATE"
  valid_body "$OK_DATE" | sed 's/CVE-2026-33186/CVE-2026-99998/'
  valid_body "$OK_DATE" | sed 's/CVE-2026-33186/CVE-2026-99997/'; } \
  > "$SB/triage/accepted-risk/cert-manager.yaml"
summary_case "two exceptions files with 2 and 3 entries close with 5 exception(s) checked" 0 5

if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES test(s) failed"; exit 1; fi
echo "all tests passed"
