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
later = steps[checkout + 1:]
for i, s in enumerate(later, checkout + 1):
    name = s.get("name") or s.get("uses") or "<unnamed>"
    cond = str(s.get("if") or "").strip()
    if cond != PLAIN and not (cond.startswith(FURTHER) and cond.endswith(") }}")):
        what = "declares no if:" if not cond else f"has if: '{cond}'"
        print(f"::error file={path}::lint-validate-steps: step '{name}' {what}; it needs if: {PLAIN}, or that text with ' && (<further condition>)' before the closing braces, so an earlier failure does not skip it")
        violations += 1
        continue
    further = cond[len(FURTHER):-len(") }}")] if cond != PLAIN else ""
    earlier = {str(e.get("id")) for e in steps[:i]}
    for ref in dict.fromkeys(re.findall(r"(?<![\w.-])steps\.([\w-]+)", further)):
        if ref not in earlier:
            print(f"::error file={path}::lint-validate-steps: step '{name}' names steps.{ref} in its further condition, but no earlier step of job 'conventions' has id: {ref}; GitHub reads it as empty")
            violations += 1
if violations:
    print(f"lint-validate-steps: {violations} violation(s)")
    sys.exit(1)
print(f"lint-validate-steps: {len(later)} step(s) after the checkout run after an earlier failure, provided the checkout worked")
PY
