#!/usr/bin/env bash
# lint-validate-steps.sh [workflow]
#
# GitHub's default step condition is success(), which is false after any
# earlier failure, so a job stops at its first failed step: on #507 the sixth
# of the 107 steps of the job 'conventions' failed and the 101 behind it did not
# run, so one run reported one failure and said nothing about the rest. The rule
# this lint holds: in the job 'conventions' of the validate workflow every step
# after the checkout step runs after an earlier step failed, provided the
# checkout worked. The checkout step (uses: actions/checkout@...) carries
# 'id: checkout', and every later step carries an if: that is exactly
#   ${{ !cancelled() && steps.checkout.outcome != 'failure' }}
# or that text with ' && (<further condition>)' before the closing braces.
# Example: a step 'lint two' with no if: is skipped as soon as 'lint one'
# fails, and is refused by name. Steps before the checkout are not judged. The
# condition is compared as text after stripping the ends: an equivalent written
# another way is refused.
#
# "!= 'failure'", not "== 'success'": GitHub reads an id that no step carries as
# empty, so a lost 'id: checkout' would skip every step and leave the job green;
# this way the steps run and the lint names the lost id. For the same reason a
# 'steps.<id>' in a further condition, for an id no earlier step of the job
# carries, is refused naming the step and the id.
#
# The further condition cannot undo the rule: its opening parenthesis closes at
# its end, it holds no status function and no job.status, and it names an id as
# steps.<id>, never steps['<id>']. Nor can continue-on-error with a value other
# than a literal false, on the job, the checkout step or a later step.
#
# Reads the workflow as YAML (PyYAML, the validate job's dependency); a
# missing or unparseable file, no job 'conventions', no checkout step or a
# checkout without 'id: checkout' is a refusal, not a vacuous pass. Exit 1 on
# any violation.
set -euo pipefail

WF="${1:-$(cd "$(dirname "$0")/.." && pwd)/.github/workflows/validate.yml}"
[ -f "$WF" ] || { echo "::error::lint-validate-steps: ${WF} does not exist"; exit 1; }

python3 - "$WF" <<'PY'
import re, sys, yaml
path = sys.argv[1]
try:
    wf = yaml.safe_load(open(path))
except Exception as e:  # noqa: BLE001
    print(f"::error file={path}::lint-validate-steps: not parseable YAML: {e}")
    sys.exit(1)
job = ((wf or {}).get("jobs") or {}).get("conventions")
if job is None:
    print(f"::error file={path}::lint-validate-steps: no job 'conventions'; the rule is about its steps")
    sys.exit(1)
steps = job.get("steps") or []
checkout = next((i for i, s in enumerate(steps) if str(s.get("uses") or "").startswith("actions/checkout@")), None)
if checkout is None:
    print(f"::error file={path}::lint-validate-steps: job 'conventions' has no step that uses actions/checkout; the rule needs the boundary it is measured from")
    sys.exit(1)
violations = 0
if steps[checkout].get("id") != "checkout":
    print(f"::error file={path}::lint-validate-steps: the checkout step of job 'conventions' needs id: checkout, the id every later step's condition reads")
    violations += 1
PLAIN = "${{ !cancelled() && steps.checkout.outcome != 'failure' }}"
FURTHER = PLAIN[: -len(" }}")] + " && ("  # then the further condition, then ') }}'
def step_name(s):
    return s.get("name") or s.get("uses") or "<unnamed>"
# continue-on-error hides a failure: on the checkout GitHub goes on with outcome
# 'failure', so every later step is skipped and the job is green.
judged = [("job 'conventions'", job)] + [(f"step '{step_name(s)}'", s) for s in steps[checkout:]]
for what, node in judged:
    coe = node.get("continue-on-error", False)
    if coe is not False:
        print(f"::error file={path}::lint-validate-steps: {what} has continue-on-error: '{coe}', so a failure does not turn the job red; only a literal false is allowed")
        violations += 1
later = steps[checkout + 1:]
for i, s in enumerate(later, checkout + 1):
    name = step_name(s)
    cond = str(s.get("if") or "").strip()
    if cond != PLAIN and not (cond.startswith(FURTHER) and cond.endswith(") }}")):
        what = "declares no if:" if not cond else f"has if: '{cond}'"
        print(f"::error file={path}::lint-validate-steps: step '{name}' {what}; it needs if: {PLAIN}, or that text with ' && (<further condition>)' before the closing braces, so an earlier failure does not skip it")
        violations += 1
        continue
    further = cond[len(FURTHER):-len(") }}")] if cond != PLAIN else ""
    # A parenthesis or a word in a string does not count. A quote inside a
    # string is doubled, so it reads here as two strings side by side.
    bare = re.sub(r"'[^']*'", "", further)
    depth = lowest = 0
    for c in bare:
        depth += {"(": 1, ")": -1}.get(c, 0)
        lowest = min(lowest, depth)
    why = None
    if lowest < 0 or depth != 0:
        why = "its opening parenthesis does not close at its end, so one side of it could run the step alone"
    elif re.search(r"\b(success|failure|always|cancelled)\s*\(|(?<![\w.-])job\.status\b", bare, re.I):
        why = "it holds a status function or job.status, which replaces or narrows the condition before it"
    elif re.search(r"(?<![\w.-])steps\s*\[", bare, re.I):
        why = "it names an id as steps['<id>'], a form this lint does not read; write steps.<id>"
    if why:
        print(f"::error file={path}::lint-validate-steps: step '{name}' has if: '{cond}'; in its further condition {why}")
        violations += 1
        continue
    earlier = {str(e.get("id")) for e in steps[:i]}
    for ref in dict.fromkeys(re.findall(r"(?<![\w.-])(?i:steps)\.([\w-]+)", further)):
        if ref not in earlier:
            print(f"::error file={path}::lint-validate-steps: step '{name}' names steps.{ref} in its further condition, but no earlier step of job 'conventions' has id: {ref}; GitHub reads it as empty")
            violations += 1
if violations:
    print(f"lint-validate-steps: {violations} violation(s)")
    sys.exit(1)
print(f"lint-validate-steps: {len(later)} step(s) after the checkout run after an earlier failure, provided the checkout worked")
PY
