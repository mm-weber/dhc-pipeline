#!/usr/bin/env bash
# lint-release-steps.sh [workflow]
#
# Req 2.26: in the build workflow's release job the rule is the opposite of the
# rescan workflow's (review disposition D1, scripts/lint-rescan-steps.sh). A
# pushed digest whose release-time scan produced no report, or left a platform
# manifest unscanned, is signed by nothing, attested by nothing and carries no
# tag. GitHub's default step condition is success(), which is false after any
# earlier failure, and that default is exactly the fail-closed behaviour the
# release wants: the fail-closed gate, the per-manifest report attestations,
# the OpenVEX compilation, the signing and the tagging are all stopped by a
# failed scan. The rule this lint holds: every step after the step whose id is
# `relscan` keeps that default, so none of them declares a condition
# containing `always()`, `failure()`, `!cancelled()` or `success() ||`, each of
# which would publish the digest anyway. Steps before the scan are the
# producers (metadata, build, manifest enumeration) and are not judged.
#
# The same job, the release job that runs the definitions matrix, is held to
# two more rules. Req 2.33: no two runs tag one definition at once, so the job
# carries `concurrency:` with a group that contains matrix.name and
# cancel-in-progress false (a leg cancelled halfway through its tags would
# leave them split); a job with no group, a group without matrix.name,
# cancel-in-progress true, or a workflow-level concurrency block (which
# queues or cancels whole runs, every definition with them) is refused by
# name. Req 2.34 to 2.36 wired: the step "apply definition-derived tags"
# exists, runs exactly `scripts/apply-tags.sh` (no expression spliced into
# the shell, no inline tagging), has IMAGE, DIGEST, TAGS, NAME and RUN_SHA in
# env with RUN_SHA set to ${{ github.sha }}, keeps a condition holding
# github.ref == 'refs/heads/main', and comes after a step of the job that
# installs crane (`install-tool.sh crane`), which the script calls.
#
# Reads the workflow as YAML (PyYAML, the validate job's dependency); a
# missing `relscan` step or an unreadable file is a refusal, not a vacuous
# pass, because a lint that cannot find the boundary it measures from has
# judged no step at all.
# Exit 1 on any violation.
set -euo pipefail

WF="${1:-$(cd "$(dirname "$0")/.." && pwd)/.github/workflows/build.yml}"
[ -f "$WF" ] || { echo "::error::lint-release-steps: ${WF} does not exist; the rule needs the workflow it is measured in (Req 2.26)"; exit 1; }

python3 - "$WF" <<'PY'
import re, sys, yaml
path = sys.argv[1]
try:
    wf = yaml.safe_load(open(path))
except Exception as e:  # noqa: BLE001
    print(f"::error file={path}::lint-release-steps: not parseable YAML: {e} (Req 2.26)")
    sys.exit(1)
jobs = (wf or {}).get("jobs") or {}
scan_job = next((n for n, j in jobs.items() if any(s.get("id") == "relscan" for s in ((j or {}).get("steps") or []))), None)
if scan_job is None:
    print(f"::error file={path}::lint-release-steps: no step with `id: relscan` in any job; the rule needs the boundary it is measured from, so a workflow whose release job never scans the pushed digest is refused and no step count is reported (Req 2.26)")
    sys.exit(1)
steps = jobs[scan_job].get("steps") or []
scan = next(i for i, s in enumerate(steps) if s.get("id") == "relscan")
# Each of these escapes the default success() condition, so the step would run
# even though the release-time scan it depends on failed.
ESCAPES = ("always()", "failure()", "!cancelled()", "success() ||")
violations = 0
later = steps[scan + 1:]
for s in later:
    name = s.get("name") or s.get("uses") or "<unnamed>"
    cond = str(s.get("if") or "")
    compact = "".join(cond.split())
    hit = next((e for e in ESCAPES if e.replace(" ", "") in compact), None)
    if hit:
        print(f"::error file={path}::lint-release-steps: step '{name}' has if: '{cond}', whose {hit} escapes GitHub's default success() condition; every step after `relscan` stays stopped by a failed release-time scan, because a digest whose scan produced no report is signed by nothing, attested by nothing and carries no tag (Req 2.26)")
        violations += 1

def err(msg):
    global violations
    print(f"::error file={path}::lint-release-steps: {msg}")
    violations += 1

def compact(v):
    return "".join(str(v).split())

# Req 2.33: one release of a definition at a time.
if "concurrency" in (wf or {}):
    err("a workflow-level concurrency block queues or cancels whole runs, every definition with them; the group belongs on the release job, keyed by matrix.name (Req 2.33)")
conc = jobs[scan_job].get("concurrency")
if isinstance(conc, str):
    conc = {"group": conc}
if not isinstance(conc, dict) or not conc.get("group"):
    err(f"job '{scan_job}' has no concurrency group, so two runs can tag one definition at once; it needs concurrency: {{ group: release-${{{{ matrix.name }}}}, cancel-in-progress: false }} (Req 2.33)")
else:
    if "matrix.name" not in compact(conc.get("group")):
        err(f"job '{scan_job}' concurrency group '{conc.get('group')}' does not contain matrix.name, so it does not key one queue per definition (Req 2.33)")
    if conc.get("cancel-in-progress") not in (None, False, "false"):
        err(f"job '{scan_job}' has cancel-in-progress: {conc.get('cancel-in-progress')}; a leg cancelled halfway through its tags leaves them split, so it stays false (Req 2.33)")

# Req 2.34 to 2.36: the tag step runs scripts/apply-tags.sh.
TAG = "apply definition-derived tags"
ti = next((i for i, s in enumerate(steps) if str(s.get("name") or "").startswith(TAG)), None)
if ti is None:
    err(f"job '{scan_job}' has no step '{TAG}', so nothing here holds how the tags move (Req 2.34 to 2.36)")
else:
    tag = steps[ti]
    tname = tag.get("name")
    if str(tag.get("run") or "").strip() != "scripts/apply-tags.sh":
        err(f"step '{tname}' must run exactly scripts/apply-tags.sh, with no expression in run: and no inline tagging (Req 2.34 to 2.36)")
    env = tag.get("env") or {}
    missing = [k for k in ("IMAGE", "DIGEST", "TAGS", "NAME", "RUN_SHA") if k not in env]
    if missing:
        err(f"step '{tname}' has no {', '.join(missing)} in env; scripts/apply-tags.sh reads them (Req 2.34)")
    if "RUN_SHA" in env and compact(env["RUN_SHA"]) != "${{github.sha}}":
        err(f"step '{tname}' sets RUN_SHA to '{env['RUN_SHA']}'; it is github.sha, the commit the leg was built from (Req 2.34)")
    if "github.ref=='refs/heads/main'" not in compact(tag.get("if") or ""):
        err(f"step '{tname}' lacks the condition github.ref == 'refs/heads/main', so a run off main could move a tag (Req 2.34)")
    if not any(re.search(r"install-tool\.sh\s+crane\b", str(s.get("run") or "")) for s in steps[:ti]):
        err(f"no step before '{tname}' installs crane (install-tool.sh crane), which scripts/apply-tags.sh calls (Req 2.36)")
if violations:
    print(f"lint-release-steps: {violations} violation(s)")
    sys.exit(1)
print(f"lint-release-steps: {len(later)} step(s) after the release-time scan keep the default success() condition; a failed scan stops the gate, the attestations, the signing and the tag (Req 2.26)")
print(f"lint-release-steps: job '{scan_job}' releases one definition at a time, its concurrency group keyed by matrix.name with cancel-in-progress false (Req 2.33)")
print(f"lint-release-steps: step '{steps[ti].get('name')}' runs scripts/apply-tags.sh on main with IMAGE, DIGEST, TAGS, NAME and RUN_SHA from github.sha, after crane is installed (Req 2.34 to 2.36)")
PY
