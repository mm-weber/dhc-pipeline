#!/usr/bin/env bash
# lint-rescan-steps.sh [workflow]
#
# Review disposition D1 (2026-09-09): in the rescan workflow every step after
# the scan is a daily assertion or a publication, and each of them must run
# whether or not an unrelated earlier step failed. GitHub's default step
# condition is success(), which is false after any earlier failure, so a
# designed persistent failure (an upstream signal that moved, register M18)
# or a KEV feed outage used to suspend the visibility invariant, the
# admission proof, the posture checks, the smoke test and the status issue
# for as long as it lasted. The rule this lint holds: every step after the
# step whose id is `scan` declares an `if:` that contains `always()`, stating
# its real data dependency beside it (`steps.<producer>.outcome ==
# 'success'`) and refusing by name inside the step when an input file is
# missing. Steps before the scan are the producers (login, install,
# enumerate) and are not judged. A second job (the catalogue page's
# deployment, task 15.8) is a publication too: its job-level `if:` must
# contain `always()`, keyed on the rescan job's outputs rather than its
# result, so the page goes live whatever else failed that day.
#
# One rescan at a time (review of PR B, finding 1): the workflow carries a
# workflow-level `concurrency:` with `group: rescan` and
# `cancel-in-progress: false`. Without it the 06:17 schedule and a dispatch
# at 06:20 at a month start both opened 'Catalogue status 2026-12' and the
# next day's lookup refused the pair.
#
# The status after a failed re-attestation (F71, Req 6.63): step
# status_previous, the first step of the status build (step status is keyed
# on its success, held by scripts/lint-rescan-reads.sh R6), runs with exactly
#   if: always() && (steps.reattest.outcome == 'success' || steps.reattest.outcome == 'failure')
# so a digest whose re-attestation failed keeps its last known clocks in a
# status still built that day, while a re-attestation that was skipped (its
# read of the cve issues failed) or cancelled wrote no record to build from.
# Example: valkey@sha256:1a2b... fails with "compile"; the reattest step is
# red, so the run is red, and the status is still built from the record. The
# rule is measured when the job holding the scan has a step with id
# status_previous; a workflow without that id is refused by
# scripts/lint-rescan-reads.sh, not here. The condition is compared as text
# after stripping the ends: an equivalent written another way is refused.
#
# One name per attempt for the page's artifact (Req 6.61, 6.62): every
# attempt of a run uploads into the same run, and actions/deploy-pages
# refuses a run that holds two artifacts of the name it looks for. Example:
# on 2026-12-11 rescan run 48740732431 was re-run twice, and both times the
# page was not deployed: 'Multiple artifacts named "github-pages" were
# unexpectedly found for this workflow run'. So each step of the scan's job
# that uses actions/upload-pages-artifact gives a `with: name:` containing
# ${{ github.run_attempt }}, compared as text; without a name the action
# takes github-pages every time. A workflow without such a step is not judged.
# With such a step, each step of any job that uses actions/deploy-pages takes
# the name from the scan's job: `with: artifact_name:` is exactly
# ${{ needs.<the scan job's id>.outputs.<key> }}, compared as text after
# stripping the ends. Example: "Re-run failed jobs" starts the page job alone
# in attempt 2; a name computed there says github-pages-2, while the rescan
# job uploaded github-pages-1 and did not run again. Its outputs are kept.
# The key is one the scan's job declares under `outputs:`, and that output's
# text is the `with: name:` of an upload step of that job: one letter lost in
# either, and the deployment looks for an artifact nobody uploaded, every day.
# Each other job with such a deploy step names the scan's job in its `needs:`,
# alone or in a list: without it those outputs are empty there, and a job keyed
# on them is skipped every day without being red.
#
# Reads the workflow as YAML (PyYAML, the validate job's dependency); a
# missing scan step or an unreadable file is a refusal, not a vacuous pass.
# Exit 1 on any violation.
set -euo pipefail

WF="${1:-$(cd "$(dirname "$0")/.." && pwd)/.github/workflows/rescan.yml}"
[ -f "$WF" ] || { echo "::error::lint-rescan-steps: ${WF} does not exist"; exit 1; }

python3 - "$WF" <<'PY'
import re, sys, yaml
path = sys.argv[1]
try:
    wf = yaml.safe_load(open(path))
except Exception as e:  # noqa: BLE001
    print(f"::error file={path}::lint-rescan-steps: not parseable YAML: {e}")
    sys.exit(1)
jobs = (wf or {}).get("jobs") or {}
scan_job = next((n for n, j in jobs.items() if any(s.get("id") == "scan" for s in ((j or {}).get("steps") or []))), None)
if scan_job is None:
    print(f"::error file={path}::lint-rescan-steps: no step with `id: scan` in any job; the rule needs the boundary it is measured from")
    sys.exit(1)
steps = jobs[scan_job].get("steps") or []
scan = next(i for i, s in enumerate(steps) if s.get("id") == "scan")
STATUS_PREV_IF = "always() && (steps.reattest.outcome == 'success' || steps.reattest.outcome == 'failure')"  # step status_previous (F71, Req 6.63)
ATTEMPT = "${{ github.run_attempt }}"  # in the name of the page's artifact (Req 6.61, 6.62)
violations = 0
others = 0
conc = (wf or {}).get("concurrency")
if not isinstance(conc, dict) or conc.get("group") != "rescan":
    what = "has no workflow-level concurrency" if conc is None else f"has concurrency: '{conc.get('group') if isinstance(conc, dict) else conc}'"
    print(f"::error file={path}::lint-rescan-steps: the workflow {what}; it needs concurrency with group: rescan and cancel-in-progress: false, so two rescans (the 06:17 schedule and a dispatch) never run at once and open the month's status issue twice (review of PR B, finding 1)")
    violations += 1
elif conc.get("cancel-in-progress") is not False:
    print(f"::error file={path}::lint-rescan-steps: the workflow's concurrency group rescan has cancel-in-progress: {conc.get('cancel-in-progress')}; it needs cancel-in-progress: false, so a queued rescan waits and never cuts off a running one (review of PR B, finding 1)")
    violations += 1
for name, job in jobs.items():
    if name == scan_job:
        continue
    cond = str((job or {}).get("if") or "")
    if "always()" not in cond:
        what = "declares no if: (it needs one containing always())" if not cond else f"has if: '{cond}' without always()"
        print(f"::error file={path}::lint-rescan-steps: job '{name}' {what}; a job after the rescan is a publication and runs whatever the rescan's result, keyed on its outputs (review disposition D1; task 15.8)")
        violations += 1
    else:
        others += 1
later = steps[scan + 1:]
for s in later:
    name = s.get("name") or s.get("uses") or "<unnamed>"
    cond = str(s.get("if") or "")
    if "always()" not in cond:
        what = "declares no if: (it needs one containing always())" if not cond else f"has if: '{cond}' without always()"
        print(f"::error file={path}::lint-rescan-steps: step '{name}' {what}; every step after the scan runs regardless of earlier failures and refuses by name on a missing input (review disposition D1)")
        violations += 1
prev = next((s for s in steps if s.get("id") == "status_previous"), None)
if prev is not None:
    name = prev.get("name") or "status_previous"
    cond = str(prev.get("if") or "").strip()
    if cond != STATUS_PREV_IF:
        what = "declares no if:" if not cond else f"has if: '{cond}'"
        print(f"::error file={path}::lint-rescan-steps: step '{name}' (id status_previous) {what}; it needs exactly if: {STATUS_PREV_IF}, so the status is built after a failed re-attestation, its failed digests keeping their last known clocks, and never after a skipped or cancelled one, which wrote no record (F71, Req 6.63)")
        violations += 1
uploads = [s for s in steps if str(s.get("uses") or "").startswith("actions/upload-pages-artifact@")]
for s in uploads:
    name = s.get("name") or s.get("uses")
    artifact = str((s.get("with") or {}).get("name") or "")
    if ATTEMPT not in artifact:
        what = "gives its artifact no with: name: (the action then takes github-pages every time)" if not artifact else f"names its artifact '{artifact}'"
        print(f"::error file={path}::lint-rescan-steps: step '{name}' {what}; it needs a with: name: containing {ATTEMPT}, because every attempt of a run uploads into the same run and actions/deploy-pages refuses two artifacts of one name, so a re-run could not publish the page (Req 6.61, 6.62)")
        violations += 1
output = f"${{{{ needs.{scan_job}.outputs."  # the deploy step's artifact_name, up to the output's key
deploys = [s for j in jobs.values() for s in ((j or {}).get("steps") or []) if str(s.get("uses") or "").startswith("actions/deploy-pages@")]
outputs = jobs[scan_job].get("outputs") or {}
uploaded = [str((s.get("with") or {}).get("name") or "github-pages").strip() for s in uploads]  # github-pages: the action's own default
for s in deploys if uploads else []:
    name = s.get("name") or s.get("uses")
    artifact = str((s.get("with") or {}).get("artifact_name") or "").strip()
    form = re.fullmatch(re.escape(output) + r"([A-Za-z0-9_-]+) \}\}", artifact)
    if not form:
        what = "gives no with: artifact_name: (the action then looks for github-pages)" if not artifact else f"has artifact_name: '{artifact}'"
        print(f"::error file={path}::lint-rescan-steps: step '{name}' {what}; it needs with: artifact_name: to be exactly {output}<key> }}}}, the name job '{scan_job}' uploaded under, because a re-run can start this job alone, where its own attempt number names an artifact nobody uploaded (Req 6.61, 6.62)")
        violations += 1
        continue
    key = form.group(1)
    text = str(outputs.get(key) or "").strip()
    if key not in outputs or text not in uploaded:
        names = "' and '".join(uploaded)
        what = f"job '{scan_job}' declares no such output" if key not in outputs else f"that output is '{text}', while the page is uploaded as '{names}'"
        print(f"::error file={path}::lint-rescan-steps: step '{name}' takes its artifact_name from output '{key}', but {what}; it needs an output of job '{scan_job}' whose text is the upload step's with: name:, or the deployment looks for an artifact nobody uploaded, on every run (Req 6.61, 6.62)")
        violations += 1
for name, job in jobs.items() if uploads else []:
    if name == scan_job or not any(s in deploys for s in ((job or {}).get("steps") or [])):
        continue
    needs = job.get("needs") or []
    needs = [needs] if isinstance(needs, str) else needs
    if scan_job not in needs:
        what = "declares no needs:" if not needs else f"has needs: {', '.join(needs)}"
        print(f"::error file={path}::lint-rescan-steps: job '{name}' {what}; it deploys the page job '{scan_job}' uploads and needs the line needs: {scan_job} (or that name in its list), because without it the outputs of job '{scan_job}' are empty there, and a job keyed on them is skipped every day without being red (Req 6.61, 6.62)")
        violations += 1
if violations:
    print(f"lint-rescan-steps: {violations} violation(s)")
    sys.exit(1)
held = ", step status_previous runs after a successful or failed re-attestation" if prev is not None else ""
print(f"lint-rescan-steps: {len(later)} step(s) after the scan and {others} other job(s) conditioned on always(), one rescan at a time (concurrency group rescan){held}; no daily assertion or publication is suspended by an unrelated failure")
PY
