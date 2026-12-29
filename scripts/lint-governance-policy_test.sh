#!/usr/bin/env bash
# Tests for scripts/lint-governance-policy.sh (requirements check, cluster
# 3.16, finding F32, the owner's option 1 of 2026-11-28): the committed
# ruleset export keeps requiring the gates (Req 9.8).
#
# check-governance.sh compares .github/rulesets/main_sec.json with the live
# ruleset for equality only, so dropping a gate from both is green everywhere.
# catalogue-policy.yaml's 'governance:' key declares what the export must hold:
#   ruleset:          the ruleset's name (the export is
#                     .github/rulesets/<ruleset>.json, its "name" equal)
#   required_checks:  the job names the export requires as status checks
#   required_rules:   the rule types the export carries
# The lint fails by name, exit 1, one '::error::lint-governance-policy: ...'
# line per finding, when the export lacks a declared check, lacks a declared
# rule type, has strict_required_status_checks_policy or
# dismiss_stale_reviews_on_push not true, when a
# declared check is no job 'name:' in any .github/workflows/*.yml or *.yaml,
# when the ruleset name differs, or when catalogue-policy.yaml has no
# governance key. It fails by name too unless the export is switched on for
# the default branch: "enforcement" is "active", "target" is "branch",
# conditions.ref_name.include holds "~DEFAULT_BRANCH" and exclude does not
# (check-governance.sh would otherwise keep the live ruleset equal to a
# switched-off export). Extra checks or rules in the export are allowed. A
# file that is not one YAML or JSON document fails by name, never with a
# traceback; so do a non-list rules or required_status_checks, an export that
# is no JSON object, a policy document that is empty or not a mapping, a
# governance.required_checks that is empty or holds a non-string, and a
# ruleset name that is no string. Exit 2 on usage.
#
# Known limits (F32), not covered: bypass_actors; the values inside rules
# other than these two settings; a gate dropped from both the declaration and
# the export in one PR (only review catches that); job names in reusable
# (workflow_call) or non-pull_request workflows count as job names all the
# same.
#
# Sandboxes only: the real tree is wired in the docs step.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-governance-policy.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
expect() { # name, expected rc, actual rc, output, needles...
  local name="$1" want="$2" rc="$3" out="$4"; shift 4
  if [ "$rc" -ne "$want" ]; then fail "$name" "exit=$rc, wanted $want" "$out"; return; fi
  local n; for n in "$@"; do
    if ! grep -qF -- "$n" <<<"$out"; then fail "$name" "missing '$n'" "$out"; return; fi
  done
  pass "$name"
}
refute() { # name, output, needle: the needle must NOT be in the output
  local name="$1" out="$2" n="$3"
  if grep -qF -- "$n" <<<"$out"; then fail "$name" "unexpected '$n'" "$out"; return; fi
  pass "$name"
}
run_lint() { OUT=$("$LINT" "$SB" 2>&1); RC=$?; }

E='::error::lint-governance-policy: '
SANDBOXES=()
trap 'rm -rf "${SANDBOXES[@]}"' EXIT

# The fresh sandbox mirrors today's shape: the seven required checks, each a
# job name in some workflow (one of them a *.yaml file), and the seven rule
# types, with the strict up-to-date setting on. It passes.
fresh() {
  SB=$(mktemp -d)
  SANDBOXES+=("$SB")
  mkdir -p "$SB/.github/workflows" "$SB/.github/rulesets"
  cat > "$SB/catalogue-policy.yaml" <<'EOF'
release:
  public: true
governance:
  ruleset: main_sec
  required_checks:
    - "yamllint, pin lint, policy tests"
    - go module (e2e)
    - go module (rescan tool)
    - render + policy gate
    - e2e gate
    - build gate
    - PR body
  required_rules:
    - pull_request
    - required_status_checks
    - required_signatures
    - required_linear_history
    - non_fast_forward
    - deletion
    - code_scanning
EOF
  cat > "$SB/.github/workflows/validate.yml" <<'EOF'
name: validate
on:
  pull_request:
jobs:
  lint:
    name: yamllint, pin lint, policy tests
    runs-on: ubuntu-latest
    steps: [{run: "true"}]
  go-unit:
    name: go module (e2e)
    runs-on: ubuntu-latest
    steps: [{run: "true"}]
  go-rescan:
    name: go module (rescan tool)
    runs-on: ubuntu-latest
    steps: [{run: "true"}]
EOF
  cat > "$SB/.github/workflows/gates.yml" <<'EOF'
name: gates
on:
  pull_request:
jobs:
  chart:
    name: render + policy gate
    runs-on: ubuntu-latest
    steps: [{run: "true"}]
  e2e:
    name: e2e gate
    runs-on: ubuntu-latest
    steps: [{run: "true"}]
  build:
    name: build gate
    runs-on: ubuntu-latest
    steps:
      - name: a step
        run: "true"
EOF
  cat > "$SB/.github/workflows/pr-body.yaml" <<'EOF'
name: PR body
on:
  pull_request:
jobs:
  check:
    name: PR body
    runs-on: ubuntu-latest
    steps: [{run: "true"}]
EOF
  cat > "$SB/.github/rulesets/main_sec.json" <<'EOF'
{
  "name": "main_sec",
  "target": "branch",
  "enforcement": "active",
  "conditions": {"ref_name": {"exclude": [], "include": ["~DEFAULT_BRANCH"]}},
  "rules": [
    {"type": "non_fast_forward"},
    {"type": "pull_request", "parameters": {"required_approving_review_count": 1,
      "dismiss_stale_reviews_on_push": true}},
    {"type": "required_linear_history"},
    {"type": "required_status_checks", "parameters": {
      "strict_required_status_checks_policy": true,
      "do_not_enforce_on_create": false,
      "required_status_checks": [
        {"context": "yamllint, pin lint, policy tests", "integration_id": 15368},
        {"context": "go module (e2e)", "integration_id": 15368},
        {"context": "go module (rescan tool)", "integration_id": 15368},
        {"context": "render + policy gate", "integration_id": 15368},
        {"context": "e2e gate", "integration_id": 15368},
        {"context": "build gate", "integration_id": 15368},
        {"context": "PR body", "integration_id": 15368}
      ]}},
    {"type": "required_signatures"},
    {"type": "deletion"},
    {"type": "code_scanning", "parameters": {"code_scanning_tools": [
      {"tool": "CodeQL", "security_alerts_threshold": "all", "alerts_threshold": "errors"}]}}
  ],
  "bypass_actors": [{"actor_id": 5, "actor_type": "RepositoryRole", "bypass_mode": "always"}]
}
EOF
}

# export_edit '<python statements over the parsed export d>': rewrites the
# sandbox's main_sec.json; rule(d, type) returns a rule, checks(d) the list.
export_edit() {
  python3 - "$SB/.github/rulesets/main_sec.json" "$1" <<'PY'
import json, sys
path, code = sys.argv[1], sys.argv[2]
d = json.load(open(path))
def rule(d, t):
    return next(r for r in d["rules"] if r["type"] == t)
def checks(d):
    return rule(d, "required_status_checks")["parameters"]["required_status_checks"]
exec(code)
json.dump(d, open(path, "w"), indent=2)
PY
}

# declare_check '<name>': adds a required check to the sandbox's governance.
declare_check() {
  python3 - "$SB/catalogue-policy.yaml" "$1" <<'PY'
import sys
p, name = sys.argv[1], sys.argv[2]
s = open(p).read()
open(p, "w").write(s.replace("    - PR body\n", "    - PR body\n    - " + name + "\n", 1))
PY
}

# 1: today's shape passes, silent of errors
fresh
run_lint
expect "the declared checks and rules all present pass" 0 "$RC" "$OUT"
refute "a pass prints no error" "$OUT" "::error::"

# 2: a declared check the export lacks fails by name (the gate dropped from
#    the export; check-governance.sh would be green if it left the live
#    ruleset too)
fresh
export_edit 'checks(d)[:] = [c for c in checks(d) if c["context"] != "build gate"]'
run_lint
expect "a missing required check fails by name" 1 "$RC" "$OUT" \
  "${E}main_sec.json does not require \"build gate\" (catalogue-policy.yaml governance.required_checks)"
refute "the checks still present are not named" "$OUT" "\"e2e gate\""

# 3: every missing check is named, one line each
fresh
export_edit 'checks(d)[:] = [c for c in checks(d) if c["context"] not in ("e2e gate", "PR body")]'
run_lint
expect "two missing checks are both named" 1 "$RC" "$OUT" \
  "${E}main_sec.json does not require \"e2e gate\" (catalogue-policy.yaml governance.required_checks)" \
  "${E}main_sec.json does not require \"PR body\" (catalogue-policy.yaml governance.required_checks)"

# 4: a declared rule type the export lacks fails by name
fresh
export_edit 'd["rules"] = [r for r in d["rules"] if r["type"] != "required_signatures"]'
run_lint
expect "a missing rule type fails by name" 1 "$RC" "$OUT" \
  "$E" "main_sec.json" "required_signatures" "governance.required_rules"

# 5: the required_status_checks rule gone takes every check with it, and the
#    rule is named
fresh
export_edit 'd["rules"] = [r for r in d["rules"] if r["type"] != "required_status_checks"]'
run_lint
expect "a missing status-check rule fails naming the rule and a check" 1 "$RC" "$OUT" \
  "required_status_checks" "governance.required_rules" \
  "${E}main_sec.json does not require \"build gate\" (catalogue-policy.yaml governance.required_checks)"

# 6: the strict up-to-date setting false, absent, or the text "true" fails
#    by name
fresh
export_edit 'rule(d, "required_status_checks")["parameters"]["strict_required_status_checks_policy"] = False'
run_lint
expect "strict setting false fails by name" 1 "$RC" "$OUT" "$E" "strict_required_status_checks_policy"
fresh
export_edit 'del rule(d, "required_status_checks")["parameters"]["strict_required_status_checks_policy"]'
run_lint
expect "strict setting absent fails by name" 1 "$RC" "$OUT" "$E" "strict_required_status_checks_policy"
fresh
export_edit 'rule(d, "required_status_checks")["parameters"]["strict_required_status_checks_policy"] = "true"'
run_lint
expect "strict setting as the text true fails by name" 1 "$RC" "$OUT" "$E" "strict_required_status_checks_policy"

# 6b: the pull request rule's dismiss_stale_reviews_on_push false fails with
#     one error naming the setting and what is given up; true passes (Req 3.19)
fresh
export_edit 'rule(d, "pull_request").setdefault("parameters", {})["dismiss_stale_reviews_on_push"] = False'
run_lint
expect "dismiss stale reviews false fails by name" 1 "$RC" "$OUT" \
  "$E" "main_sec.json" "dismiss_stale_reviews_on_push" \
  "an approval would outlive the change it was given for"
N=$(grep -cF -- "$E" <<<"$OUT")
if [ "$N" -eq 1 ]; then pass "dismiss stale reviews false gives one error"
else fail "dismiss stale reviews false gives one error" "errors=$N, wanted 1" "$OUT"; fi
fresh
export_edit 'rule(d, "pull_request").setdefault("parameters", {})["dismiss_stale_reviews_on_push"] = True'
run_lint
expect "dismiss stale reviews true passes" 0 "$RC" "$OUT"

# 6c: the pull_request rule gone fails naming the rule, never with a traceback
fresh
export_edit 'd["rules"] = [r for r in d["rules"] if r["type"] != "pull_request"]'
run_lint
expect "a missing pull request rule fails by name" 1 "$RC" "$OUT" \
  "$E" "main_sec.json carries no pull_request rule" "governance.required_rules"
refute "a missing pull request rule gives no traceback" "$OUT" "Traceback"

# 7: a declared check that is no job name in any workflow fails by name, even
#    when the export requires it too (a typo copied to both places)
fresh
sed -i 's/^    - build gate$/    - buld gate/' "$SB/catalogue-policy.yaml"
export_edit 'checks(d).append({"context": "buld gate", "integration_id": 15368})'
run_lint
expect "a declared check no workflow job is named fails by name" 1 "$RC" "$OUT" \
  "$E" "\"buld gate\"" ".github/workflows"
refute "the typo is not reported as missing from the export" "$OUT" "does not require \"buld gate\""

# 8: a workflow's top-level name or a step name is not a job name
fresh
declare_check gates
export_edit 'checks(d).append({"context": "gates", "integration_id": 15368})'
run_lint
expect "a workflow name is not a job name" 1 "$RC" "$OUT" "$E" "\"gates\"" ".github/workflows"
fresh
declare_check "a step"
export_edit 'checks(d).append({"context": "a step", "integration_id": 15368})'
run_lint
expect "a step name is not a job name" 1 "$RC" "$OUT" "$E" "\"a step\"" ".github/workflows"

# 9: the export's ruleset name differs from the declared one
fresh
export_edit 'd["name"] = "main_old"'
run_lint
expect "a differing ruleset name fails naming both" 1 "$RC" "$OUT" "$E" "main_old" "main_sec"

# 10: no governance key fails by name, never read as nothing to check
fresh
printf 'release:\n  public: true\n' > "$SB/catalogue-policy.yaml"
run_lint
expect "no governance key fails by name" 1 "$RC" "$OUT" "$E" "catalogue-policy.yaml" "governance"

# 11: extra checks and extra rules in the export are allowed
fresh
export_edit 'checks(d).append({"context": "an extra check", "integration_id": 15368}); d["rules"].append({"type": "creation"})'
run_lint
expect "extra checks and rules in the export pass" 0 "$RC" "$OUT"

# 12: the export missing fails by name
fresh
rm "$SB/.github/rulesets/main_sec.json"
run_lint
expect "a missing export fails by name" 1 "$RC" "$OUT" "$E" ".github/rulesets/main_sec.json"
refute "a missing export gives no traceback" "$OUT" "Traceback"

# 13: a file that is not one YAML or JSON document fails by name, never with a
#     traceback: the export, the policy file, a workflow
fresh
printf '{"name": "main_sec",\n' > "$SB/.github/rulesets/main_sec.json"
run_lint
expect "an export that is not JSON fails by name" 1 "$RC" "$OUT" "$E" "main_sec.json"
refute "a broken export gives no traceback" "$OUT" "Traceback"
fresh
printf '{"name": "main_sec", "rules": []}\n{"name": "second"}\n' > "$SB/.github/rulesets/main_sec.json"
run_lint
expect "an export holding two JSON documents fails by name" 1 "$RC" "$OUT" "$E" "main_sec.json"
refute "two JSON documents give no traceback" "$OUT" "Traceback"
fresh
printf 'governance:\n  ruleset: main_sec\n---\nrelease:\n  public: true\n' > "$SB/catalogue-policy.yaml"
run_lint
expect "two documents in the policy file fail by name" 1 "$RC" "$OUT" "$E" "catalogue-policy.yaml"
refute "the policy file gives no traceback" "$OUT" "Traceback"
fresh
printf 'name: broken\non:\n  push:\njobs:\n  j:\n    runs-on: [ubuntu-latest\n  k: 1\n' > "$SB/.github/workflows/broken.yml"
run_lint
expect "a workflow that does not parse fails by name" 1 "$RC" "$OUT" "$E" ".github/workflows/broken.yml"
refute "a broken workflow gives no traceback" "$OUT" "Traceback"

# 16: the export switched off or pointed away from the default branch fails
#     by name (F32's own scenario: check-governance.sh would keep the live
#     ruleset equal to this export, green)
fresh
export_edit 'd["enforcement"] = "evaluate"'
run_lint
expect "enforcement evaluate fails by name" 1 "$RC" "$OUT" \
  "$E" '"enforcement": "evaluate" does not enforce (main_sec must be active)'
fresh
export_edit 'd["enforcement"] = "disabled"'
run_lint
expect "enforcement disabled fails by name" 1 "$RC" "$OUT" \
  "$E" '"enforcement": "disabled" does not enforce (main_sec must be active)'
fresh
export_edit 'del d["enforcement"]'
run_lint
expect "enforcement absent fails by name" 1 "$RC" "$OUT" "$E" "enforcement" "active"
fresh
export_edit 'd["target"] = "tag"'
run_lint
expect "a tag target fails by name" 1 "$RC" "$OUT" "$E" '"target": "tag"' "branch"
fresh
export_edit 'd["conditions"]["ref_name"]["include"] = ["refs/heads/other"]'
run_lint
expect "include pointed at another branch fails by name" 1 "$RC" "$OUT" \
  "$E" "conditions.ref_name.include lacks ~DEFAULT_BRANCH"
fresh
export_edit 'del d["conditions"]'
run_lint
expect "no conditions fails by name" 1 "$RC" "$OUT" \
  "$E" "conditions.ref_name.include lacks ~DEFAULT_BRANCH"
refute "no conditions gives no traceback" "$OUT" "Traceback"
fresh
export_edit 'd["conditions"]["ref_name"]["exclude"] = ["~DEFAULT_BRANCH"]'
run_lint
expect "the default branch excluded fails by name" 1 "$RC" "$OUT" \
  "$E" "conditions.ref_name.exclude" "~DEFAULT_BRANCH"

# 17: a wrong shape in the export fails by name, never with a traceback
fresh
export_edit 'd["rules"] = 5'
run_lint
expect "rules not a list fails by name" 1 "$RC" "$OUT" "$E" "main_sec.json" "rules"
refute "rules not a list gives no traceback" "$OUT" "Traceback"
fresh
export_edit 'rule(d, "required_status_checks")["parameters"]["required_status_checks"] = 5'
run_lint
expect "required_status_checks not a list fails by name" 1 "$RC" "$OUT" \
  "$E" "main_sec.json" "required_status_checks"
refute "required_status_checks not a list gives no traceback" "$OUT" "Traceback"
fresh
printf '[]\n' > "$SB/.github/rulesets/main_sec.json"
run_lint
expect "an export that is no JSON object fails by name" 1 "$RC" "$OUT" "$E" "main_sec.json" "object"
refute "a non-object export gives no traceback" "$OUT" "Traceback"

# 18: a policy document that is empty or no mapping fails by name, never
#     silent and never with a traceback
fresh
printf '~\n' > "$SB/catalogue-policy.yaml"
run_lint
expect "a policy file that is just ~ fails by name" 1 "$RC" "$OUT" "$E" "catalogue-policy.yaml"
refute "a policy file that is just ~ gives no traceback" "$OUT" "Traceback"
fresh
: > "$SB/catalogue-policy.yaml"
run_lint
expect "an empty policy file fails by name" 1 "$RC" "$OUT" "$E" "catalogue-policy.yaml"
fresh
printf -- '- governance\n' > "$SB/catalogue-policy.yaml"
run_lint
expect "a policy file that is a list fails by name" 1 "$RC" "$OUT" "$E" "catalogue-policy.yaml" "mapping"
refute "a list policy file gives no traceback" "$OUT" "Traceback"

# 19: the declaration's shape: required_checks empty or holding a non-string,
#     a ruleset name that is no string, each fail by name
fresh
python3 - "$SB/catalogue-policy.yaml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["governance"]["required_checks"] = []
yaml.safe_dump(d, open(p, "w"))
PY
run_lint
expect "empty required_checks fails by name" 1 "$RC" "$OUT" "$E" "governance.required_checks"
fresh
python3 - "$SB/catalogue-policy.yaml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["governance"]["required_checks"].append(5)
yaml.safe_dump(d, open(p, "w"))
PY
run_lint
expect "a non-string required check fails by name" 1 "$RC" "$OUT" "$E" "governance.required_checks"
refute "a non-string required check gives no traceback" "$OUT" "Traceback"
fresh
sed -i 's/^  ruleset: main_sec$/  ruleset: 5/' "$SB/catalogue-policy.yaml"
run_lint
expect "a non-string ruleset name fails by name" 1 "$RC" "$OUT" "$E" "governance.ruleset"
refute "a non-string ruleset name gives no traceback" "$OUT" "Traceback"

# 14: usage: more than one argument, or a root that is not a directory, exit 2
fresh
OUT=$("$LINT" "$SB" extra 2>&1); RC=$?
expect "two arguments exit 2" 2 "$RC" "$OUT" "usage"
OUT=$("$LINT" "$SB/nope" 2>&1); RC=$?
expect "missing root exit 2" 2 "$RC" "$OUT"

# 15: no argument reads the current directory as the root
fresh
OUT=$(cd "$SB" && "$LINT" 2>&1); RC=$?
expect "no argument reads the current directory" 0 "$RC" "$OUT"

echo
if [ "$FAILURES" -gt 0 ]; then echo "lint-governance-policy_test: $FAILURES failure(s)"; exit 1; fi
echo "lint-governance-policy_test: all passed"
