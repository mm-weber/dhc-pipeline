#!/usr/bin/env bash
# Tests for scripts/lint-compat.sh: the compat decision's review-by clock
# (Req 4.8; task 11.4). A sandbox of chart/<name>/chart.yaml files; DHC_TODAY
# pins the day.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-compat.sh"
FAILURES=0
run_case() { # name expected_exit [substring]
  local name="$1" expected="$2" substr="${3:-}" out rc
  out=$(DHC_TODAY="${TODAY:-2026-09-06}" "$LINT" "$SB" 2>&1); rc=$?
  if [ "$rc" -ne "$expected" ]; then echo "FAIL $name: exit $rc, expected $expected"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); return; fi
  if [ -n "$substr" ] && ! grep -qF "$substr" <<<"$out"; then echo "FAIL $name: output missing '$substr'"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); return; fi
  echo "ok   $name"
}
definition() { # name variant -> image/<name>/image.yaml declaring the variant
  mkdir -p "$SB/image/$1"; printf 'image: ghcr.io/x/dhc/%s\nvariant: %s\n' "${1%-compat}" "$2" > "$SB/image/$1/image.yaml"
}
fresh() {
  SB=$(mktemp -d); mkdir -p "$SB/chart/valkey" "$SB/chart/grafana"
  definition grafana runtime; definition valkey runtime; definition valkey-compat compat
  printf 'upstream:\n  name: grafana\n  repository: https://x\n  version: 1.0.0\ndeploys: [grafana]\n' > "$SB/chart/grafana/chart.yaml"
  policy 92d
}
policy() { # compat_ceiling value -> $SB/catalogue-policy.yaml (F17: the ceiling is declared, never a constant)
  printf 'compat_ceiling: %s\n' "$1" > "$SB/catalogue-policy.yaml"
}
compat() { # review_by [decided_at] [variant] [deploys]
  printf 'upstream:\n  name: valkey\n  repository: https://x\n  version: 0.11.0\ndeploys: [%s]\ncompat:\n  variant: %s\n  reason: a shell is needed\n  issue: triage/upstream/x.md\n  decided_at: %s\n  review_by: %s\n' "${4:-valkey-compat, valkey}" "${3:-valkey-compat}" "${2:-2026-08-25}" "$1" > "$SB/chart/valkey/chart.yaml"
}

# 1: no compat block anywhere is the ordinary chart, not a failure
fresh; rm -f "$SB/chart/valkey/chart.yaml"
run_case "a chart without a compat decision passes" 0 "0 compat decision(s)"

# 2: a review-by date ahead passes and is reported with the days left
fresh; compat 2026-11-24
run_case "a future review-by date passes" 0 "review by 2026-11-24 (79 day(s) ahead)"

# 3: the day itself is still ahead (the same rule as expired_at: live through the day)
fresh; compat 2026-09-06
run_case "the review-by day itself still passes" 0

# 4: a past review-by date fails, naming the chart, the date and the remedy
fresh; compat 2026-09-01
run_case "a past review-by date fails" 1 "::error file=chart/valkey/chart.yaml::compat decision (Req 4.8): review_by 2026-09-01 has passed (today 2026-09-06); record a dated re-decision"

# 5: a clock running backwards fails
fresh; compat 2026-08-01 2026-08-25
run_case "review_by before decided_at fails" 1 "a clock running backwards"

# 6: a missing or malformed date fails by name
fresh; compat "next quarter"
run_case "a non-date review_by fails" 1 "review_by is missing or not a YYYY-MM-DD date"
fresh; printf 'upstream:\n  name: valkey\n  repository: https://x\n  version: 0.11.0\ndeploys: [valkey-compat, valkey]\ncompat:\n  variant: valkey-compat\n  reason: r\n  issue: i\n  review_by: 2026-11-24\n' > "$SB/chart/valkey/chart.yaml"
run_case "a missing decided_at fails" 1 "decided_at is missing"

# 7: the trigger is bound to the record (Req 4.5; review D7): a chart whose
# deploys: names a compat variant must carry the decision for it
fresh; printf 'upstream:\n  name: valkey\n  repository: https://x\n  version: 0.11.0\ndeploys: [valkey-compat, valkey]\n' > "$SB/chart/valkey/chart.yaml"
run_case "deploying a compat variant without a compat block fails, naming both" 1 "::error file=chart/valkey/chart.yaml::compat decision (Req 4.5): deploys: names the compat variant valkey-compat but records no decision for it; add a compat: block (variant, reason, issue, decided_at, review_by)"
fresh; compat 2026-11-24 2026-08-25 valkey
run_case "a decision naming a runtime definition fails" 1 "compat decision (Req 4.5): compat.variant names valkey, which is not a compat variant (image/valkey/image.yaml declares variant: runtime)"
fresh; compat 2026-11-24 2026-08-25 valkey-compat "valkey"
run_case "a decision about a variant the chart does not deploy fails" 1 "compat decision (Req 4.5): compat.variant names valkey-compat, which deploys: does not list"
fresh; compat 2026-11-24 2026-08-25 valkey-compat "valkey-compat, valkey, ghost"
run_case "deploys: naming a definition with no image.yaml fails by name" 1 "compat decision (Req 4.5): deploys: names ghost, but image/ghost/image.yaml does not exist"
fresh; compat 2026-11-24
run_case "a deployed compat variant with its decision passes and is counted" 0 "1 compat decision(s), every review-by date ahead, every deployed compat variant decided"

# 8: a calendar day is a plain ISO date and nothing else (the time rule, spike
# of 2026-12-01). YAML reads '2026-12-24 08:00:00' and '2026-12-24T08:00:00Z'
# as datetimes; the lint cut both to their day and passed them. Each is refused
# by name; the plain date beside it passes (the control).
fresh; compat "2026-12-24 08:00:00"
run_case "a review_by datetime with a space is refused by name" 1 "::error file=chart/valkey/chart.yaml::compat decision (Req 4.8): review_by is missing or not a YYYY-MM-DD date"
fresh; compat 2026-12-24T08:00:00Z
run_case "a review_by datetime with a zone is refused by name" 1 "::error file=chart/valkey/chart.yaml::compat decision (Req 4.8): review_by is missing or not a YYYY-MM-DD date"
fresh; compat 2026-11-24 "2026-08-25 08:00:00"
run_case "a decided_at datetime with a space is refused by name" 1 "::error file=chart/valkey/chart.yaml::compat decision (Req 4.5): decided_at is missing or not a YYYY-MM-DD date"
fresh; compat 2026-11-24 2026-08-25T08:00:00Z
run_case "a decided_at datetime with a zone is refused by name" 1 "::error file=chart/valkey/chart.yaml::compat decision (Req 4.5): decided_at is missing or not a YYYY-MM-DD date"
fresh; compat 2026-11-24 2026-08-25
run_case "plain ISO dates for both pass" 0 "decided 2026-08-25, review by 2026-11-24"

# 9: the seam itself is held to the time rule (spike of 2026-12-01): a
# DHC_TODAY that is not a plain ISO date is refused by name with exit 2 and
# one ::error line, the way the other two day checks refuse it, never with a
# Python traceback and never by reading the wall clock instead.
today_refused() { # DHC_TODAY
  local day="$1" name="DHC_TODAY=$1 is refused by name, exit 2, no traceback" out rc
  out=$(DHC_TODAY="$day" "$LINT" "$SB" 2>&1); rc=$?
  if [ "$rc" -ne 2 ]; then echo "FAIL $name: exit $rc, expected 2"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); return; fi
  if grep -q "Traceback" <<<"$out"; then echo "FAIL $name: output carries a traceback"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); return; fi
  if [ "$(grep -c '^::error::lint-compat: DHC_TODAY .*is not a plain ISO date' <<<"$out")" -ne 1 ]; then echo "FAIL $name: expected exactly one line '::error::lint-compat: DHC_TODAY ... is not a plain ISO date'"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); return; fi
  echo "ok   $name"
}
fresh; compat 2026-12-24
today_refused tomorrow
today_refused 20261224

# 9a: the ceiling (F17, Req 4.8; cluster 3.11). Moving review_by alone must
# not clear a lapse: review_by may run at most compat_ceiling days after
# decided_at (catalogue-policy.yaml, whole days written as <n>d, the style of
# triage.kev_ceiling), so a lapse clears only with a new decided_at, the
# pattern of an accepted-risk entry's ceiling (lint-accepted-risk.sh).
fresh; compat 2099-01-01 2026-08-25
run_case "review_by far past the ceiling fails by name (the F17 probe)" 1 "::error file=chart/valkey/chart.yaml::compat decision (Req 4.8): review_by 2099-01-01 is more than 92 days after decided_at 2026-08-25"
fresh; compat 2026-11-25 2026-08-25
run_case "review_by exactly the ceiling after decided_at passes" 0 "decided 2026-08-25, review by 2026-11-25"
fresh; compat 2026-11-26 2026-08-25
run_case "review_by one day past the ceiling fails by name" 1 "compat decision (Req 4.8): review_by 2026-11-26 is more than 92 days after decided_at 2026-08-25"
fresh; compat 2026-12-24 2026-11-23
TODAY=2026-12-02 run_case "the real valkey record (31 days) passes" 0 "decided 2026-11-23, review by 2026-12-24 (22 day(s) ahead)"
fresh; compat 2026-12-24 2026-11-23; policy 30d
TODAY=2026-12-02 run_case "the ceiling is the policy's, not a constant" 1 "review_by 2026-12-24 is more than 30 days after decided_at 2026-11-23"
# a missing or malformed ceiling is a refusal by name (exit 2), never a default
fresh; compat 2026-11-24; rm -f "$SB/catalogue-policy.yaml"
run_case "no catalogue-policy.yaml is refused by name" 2 "catalogue-policy.yaml"
fresh; compat 2026-11-24; printf 'triage: {}\n' > "$SB/catalogue-policy.yaml"
run_case "a policy without compat_ceiling is refused by name" 2 "compat_ceiling"
for v in 92 ninety-two "92 days" 92h "''"; do
  fresh; compat 2026-11-24; policy "$v"
  run_case "compat_ceiling '$v' is refused by name" 2 "compat_ceiling"
done

# 9b: a decision dated in the future fails (F17): otherwise a decided_at moved
# ahead with review_by would carry the ceiling past any lapse.
fresh; compat 2026-12-24 2026-12-03
# the message cites Req 4.8, which carries the rule (cluster 3.11; was Req 4.5)
TODAY=2026-12-02 run_case "decided_at after today fails by name" 1 "::error file=chart/valkey/chart.yaml::compat decision (Req 4.8): decided_at 2026-12-03 is after today 2026-12-02"
fresh; compat 2026-12-24 2026-12-02
TODAY=2026-12-02 run_case "decided_at today passes" 0 "decided 2026-12-02, review by 2026-12-24"

# 9c: review_by moved against the base (F17, owner's option B of 2026-12-02;
# cluster 3.11). Inside the ceiling review_by could still be moved alone, so
# with a second argument, base-root (lint-compat.sh [root] [base-root]: the
# base of a pull request or of a push, as the F8 step extracts it) a decision in both base and head (the same
# chart/<name>/chart.yaml) whose review_by differs must carry a decided_at that
# differs too and is later than the base's. A decision new in the head, one
# removed, or one unchanged is not this rule's business. Without base-root the
# lint is what it was (the control below). The base holds only chart/.
base_compat() { # review_by decided_at -> $BASE/chart/valkey/chart.yaml
  mkdir -p "$BASE/chart/valkey"
  printf 'upstream:\n  name: valkey\n  repository: https://x\n  version: 0.11.0\ndeploys: [valkey-compat, valkey]\ncompat:\n  variant: valkey-compat\n  reason: a shell is needed\n  issue: triage/upstream/x.md\n  decided_at: %s\n  review_by: %s\n' "$2" "$1" > "$BASE/chart/valkey/chart.yaml"
}
fresh_base() { BASE=$(mktemp -d); base_compat 2026-12-24 2026-11-23; }
run_base_case() { # name expected_exit [substring]; lints $SB against base-root $BASE
  local name="$1" expected="$2" substr="${3:-}" out rc
  out=$(DHC_TODAY="${TODAY:-2026-12-02}" "$LINT" "$SB" "$BASE" 2>&1); rc=$?
  if [ "$rc" -ne "$expected" ]; then echo "FAIL $name: exit $rc, expected $expected"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); return; fi
  if [ -n "$substr" ] && ! grep -qF "$substr" <<<"$out"; then echo "FAIL $name: output missing '$substr'"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); return; fi
  echo "ok   $name"
}
# the owner's step-2 example: decided 2026-11-23, review_by 2026-12-24 moved to
# 2027-02-23 (92 days, inside the ceiling) without a new decision
fresh; fresh_base; compat 2027-02-23 2026-11-23
TODAY=2026-12-02 run_case "without base-root the moved review_by still passes (today's behaviour, the control)" 0 "decided 2026-11-23, review by 2027-02-23"
run_base_case "review_by moved alone fails by name against the base" 1 "::error file=chart/valkey/chart.yaml::compat decision (Req 4.8): review_by moved from 2026-12-24 to 2027-02-23 but decided_at stayed 2026-11-23; record a new decision"
# the same move after the lapse (today past 2026-12-24): still not cleared
fresh; fresh_base; compat 2027-02-22 2026-11-23
TODAY=2026-12-30 run_base_case "a lapse cleared by moving review_by alone fails by name" 1 "review_by moved from 2026-12-24 to 2027-02-22 but decided_at stayed 2026-11-23; record a new decision"
# a dated re-decision clears it
fresh; fresh_base; compat 2027-03-20 2026-12-20
TODAY=2026-12-20 run_base_case "review_by moved with a later decided_at passes" 0 "decided 2026-12-20, review by 2027-03-20"
# pinned: review_by moved EARLIER alone is refused too (the owner's rule: if
# review_by changes, decided_at must change to a later date)
fresh; fresh_base; compat 2026-12-10 2026-11-23
run_base_case "review_by moved earlier alone fails by name against the base" 1 "::error file=chart/valkey/chart.yaml::compat decision (Req 4.8): review_by moved from 2026-12-24 to 2026-12-10 but decided_at stayed 2026-11-23; record a new decision"
# decided_at moved earlier is no re-decision
fresh; fresh_base; compat 2027-02-20 2026-11-20
run_base_case "review_by moved with decided_at moved earlier fails by name" 1 "::error file=chart/valkey/chart.yaml::compat decision (Req 4.8): review_by moved from 2026-12-24 to 2027-02-20"
# not this rule's business: unchanged, review_by unchanged, new, removed
fresh; fresh_base; compat 2026-12-24 2026-11-23
run_base_case "an unchanged decision passes against the base" 0 "decided 2026-11-23, review by 2026-12-24"
fresh; fresh_base; compat 2026-12-24 2026-12-01
run_base_case "a new decided_at with review_by unchanged passes against the base" 0 "decided 2026-12-01, review by 2026-12-24"
fresh; BASE=$(mktemp -d); mkdir -p "$BASE/chart/valkey"; printf 'upstream:\n  name: valkey\n  repository: https://x\n  version: 0.11.0\ndeploys: [valkey]\n' > "$BASE/chart/valkey/chart.yaml"; compat 2027-02-23 2026-11-23
run_base_case "a decision new in the head passes against the base" 0 "decided 2026-11-23, review by 2027-02-23"
fresh; fresh_base; printf 'upstream:\n  name: valkey\n  repository: https://x\n  version: 0.11.0\ndeploys: [valkey]\n' > "$SB/chart/valkey/chart.yaml"
run_base_case "a decision removed in the head passes against the base" 0 "0 compat decision(s)"
# a chart new in the head, missing from the base (the base holds chart/ but no chart/valkey/)
fresh; BASE=$(mktemp -d); mkdir -p "$BASE/chart/grafana"; compat 2027-02-23 2026-11-23
run_base_case "a chart new in the head and missing from the base passes" 0 "decided 2026-11-23, review by 2027-02-23"
# a base without chart/ (a fork, or the first change adding chart/) holds no
# decision, so it compares nothing: exit 0, as a base without decisions
fresh; BASE=$(mktemp -d); compat 2027-02-23 2026-11-23
run_base_case "a base-root without chart/ compares nothing and passes" 0 "decided 2026-11-23, review by 2027-02-23"
# a base-root that is not a directory: exit 2 by name, never a pass
fresh; fresh_base; compat 2027-02-23 2026-11-23; rm -rf "$BASE"
run_base_case "a base-root that does not exist is refused by name" 2 "base-root"
fresh; BASE=$(mktemp); compat 2027-02-23 2026-11-23
run_base_case "a base-root that is a file is refused by name" 2 "base-root"
fresh; fresh_base; printf 'compat: [unclosed\n' > "$BASE/chart/valkey/chart.yaml"; compat 2027-02-23 2026-11-23
run_base_case "a base chart.yaml that is not valid YAML is refused by name" 2 "chart/valkey/chart.yaml"
fresh; fresh_base; rm -f "$BASE/chart/valkey/chart.yaml"; mkdir "$BASE/chart/valkey/chart.yaml"; compat 2027-02-23 2026-11-23
run_base_case "a base chart.yaml that is a directory is refused by name" 2 "chart/valkey/chart.yaml"

# 10: the pin's shape (F15, Req 4.1; cluster 3.10): yamale with the real
# schema. upstream.version is one exact chart version X.Y.Z (a semver
# pre-release allowed, build metadata refused; one leading lower-case v
# allowed, as Jetstack's cert-manager chart carries it: 'version: v1.21.3',
# which helm accepts), never a range Helm would
# resolve to a newer chart; upstream.sha256 records the sha256 of the upstream
# chart archive, 64 lower-case hex. Each refusal names the field. The sha256
# below is a fixture value, not the real archive's.
SCHEMA="$HERE/../chart/chart.schema.yaml"
SUM=$(printf 'a%.0s' $(seq 64))
pin() { # version [sha256 line] -> $SB/chart.yaml
  printf 'upstream:\n  name: grafana\n  repository: https://grafana.github.io/helm-charts\n  version: "%s"\n%sdeploys: [grafana]\n' "$1" "${2-  sha256: $SUM
}" > "$SB/chart.yaml"
}
schema_case() { # name expected(pass|refuse) [field the refusal names]
  local name="$1" expected="$2" field="${3:-}" out rc
  if ! command -v yamale >/dev/null 2>&1; then echo "FAIL $name: yamale is not installed, the schema case did not run"; FAILURES=$((FAILURES+1)); return; fi
  out=$(yamale -s "$SCHEMA" "$SB/chart.yaml" 2>&1); rc=$?
  if [ "$expected" = pass ] && [ "$rc" -ne 0 ]; then echo "FAIL $name: refused"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); return; fi
  if [ "$expected" = refuse ] && [ "$rc" -eq 0 ]; then echo "FAIL $name: passed"; FAILURES=$((FAILURES+1)); return; fi
  if [ -n "$field" ] && ! grep -qF "$field:" <<<"$out"; then echo "FAIL $name: the refusal does not name $field"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); return; fi
  echo "ok   $name"
}
SB=$(mktemp -d)
pin 10.5.15
schema_case "an exact version with its archive's sha256 passes" pass
pin 1.2.3-rc.1
schema_case "an exact pre-release version passes" pass
for v in v1.2.3 v1.21.3; do
  pin "$v"
  schema_case "an exact version with one leading v ('$v') passes" pass
done
for v in '>=0.0.0' '~1.2' '^1.2.3' '1.2' '1.2.x' 'V1.2.3' 'vv1.2.3' 'v1.2' 'v>=1.0.0' '' '1.2.3 ' '1.2.3+build.1' '01.2.3' '1.2.3-a+b'; do
  pin "$v"
  schema_case "version '$v' is refused by name" refuse upstream.version
done
pin 10.5.15 ''
schema_case "a pin without sha256 is refused by name" refuse upstream.sha256
pin 10.5.15 "  sha256: $(printf 'A%.0s' $(seq 64))
"
schema_case "an upper-case sha256 is refused by name" refuse upstream.sha256
pin 10.5.15 "  sha256: $(printf 'a%.0s' $(seq 63))
"
schema_case "a short sha256 is refused by name" refuse upstream.sha256
pin 10.5.15 "  sha256: $(printf 'a%.0s' $(seq 65))
"
schema_case "a 65-character sha256 is refused by name" refuse upstream.sha256
pin 10.5.15 "  sha256: sha256:$SUM
"
schema_case "a prefixed sha256 is refused by name" refuse upstream.sha256
printf 'deploys: [hardened-app]\n' > "$SB/chart.yaml"
schema_case "the owned chart without an upstream pin still passes" pass

# 11: the compat decision's upstream issue is an https web address whose host
# has a dot and has a path after it, so the ask can be followed up; the full
# issue address beside the refused values passes (the control).
decision() { # issue -> $SB/chart.yaml, a pinned chart with a compat decision
  pin 10.5.15
  printf 'compat:\n  variant: grafana-compat\n  reason: a shell is needed\n  issue: %s\n  decided_at: 2026-08-25\n  review_by: 2026-11-24\n' "$1" >> "$SB/chart.yaml"
}
decision https://github.com/valkey-io/valkey-helm/issues/247
schema_case "a compat decision with an https issue address passes" pass
decision n/a
schema_case "a compat decision whose issue is 'n/a' is refused by name" refuse compat.issue
# https:// in front is not enough: a host without a dot, or no path, leads nowhere
for v in https://n/a https://todo 'https://?' https://example.com; do
  decision "$v"
  schema_case "a compat decision whose issue is '$v' is refused by name" refuse compat.issue
done
# neither is an http address, nor one with a space in it
for v in http://github.com/valkey-io/valkey-helm/issues/247 'https://github.com/valkey-io/valkey-helm/issues/247 and 248'; do
  decision "$v"
  schema_case "a compat decision whose issue is '$v' is refused by name" refuse compat.issue
done

if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES test(s) failed"; exit 1; fi
echo "all lint-compat tests passed"
