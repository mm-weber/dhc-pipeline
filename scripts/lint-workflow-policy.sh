#!/usr/bin/env bash
# lint-workflow-policy.sh [root]: compare every workflow's schedule cron and
# permissions blocks against catalogue-policy.yaml's `workflows:` declarations
# (Req 7.10). GitHub reads schedule triggers and permissions only as literal
# workflow YAML, so this lint is what binds the literals to the one committed
# home of declared values (Req 7.7); each mismatch fails by name.
#
# Both directions, since review D3 (2026-09-09): a cron or permissions block
# present in a workflow must match its declaration exactly, every workflow
# file (.yml or .yaml) must be declared, and a schedule declared for a
# workflow that carries none fails too. That last case passed with a notice
# while task 9.2 was wiring build.yml's cron; once wired, its absence is the
# drift that silently stops a daily promise (Req 2.14, 2.22).
#
# Since task 16.8 (Req 7.10 as amended): a workflow_dispatch input is a
# declared value too, so each input a workflow carries must be listed by name
# under its declaration's `inputs` map, and each input listed there must be
# carried by the workflow. An input present on both sides is held equal to its
# declaration in type, options, default and required; its description is prose
# GitHub shows on the run form, which the lint drops before comparing.
#
# Since task 21.3 (Req 7.10 as amended): a variable of a workflow's top-level
# `env:` block is a declared value too, because GitHub reads that block as
# literal YAML like a cron. Both directions, as for a dispatch input: each
# variable the block carries must be listed by name under
# `workflows.<file>.env`, and each variable listed there must be carried by
# the block. A variable present on both sides is held equal to its
# declaration.
#
# YAML via python3 + PyYAML (the lint-accepted-risk.sh precedent; installed by
# validate.yml's yamllint step, present in the devcontainer).
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
ROOT="${ROOT%/}"

python3 - "$ROOT" <<'PY'
import glob, os, sys, yaml

root = sys.argv[1]
policy_path = os.path.join(root, "catalogue-policy.yaml")
if not os.path.isfile(policy_path):
    print(f"lint-workflow-policy: no catalogue-policy.yaml under {root}", file=sys.stderr)
    sys.exit(1)
declared = (yaml.safe_load(open(policy_path)) or {}).get("workflows") or {}

failures = 0
def err(wf, msg):
    global failures
    print(f"::error file=.github/workflows/{wf}::lint-workflow-policy: {wf}: {msg} (Req 7.10)")
    failures += 1

for path in sorted(glob.glob(os.path.join(root, ".github", "workflows", "*.yml")) + glob.glob(os.path.join(root, ".github", "workflows", "*.yaml"))):
    wf = os.path.basename(path)
    # GitHub refuses to run a workflow whose YAML does not parse, and says so
    # only on the run page: no job starts, so a required check simply never
    # appears. Catch it here, by name, rather than crashing with a traceback.
    try:
        doc = yaml.safe_load(open(path)) or {}
    except yaml.YAMLError as exc:
        err(wf, f"is not parseable YAML, so GitHub would run none of its jobs: {str(exc).strip()}".replace("\n", " "))
        continue
    decl = declared.get(wf)
    if decl is None:
        err(wf, "workflow has no declaration in catalogue-policy.yaml's workflows section")
        continue

    # Schedule: PyYAML parses the bare `on:` key as boolean True.
    on = doc.get("on", doc.get(True, {})) or {}
    crons = [e.get("cron") for e in (on.get("schedule") or []) if isinstance(e, dict)]
    want_cron = decl.get("schedule")
    if crons and want_cron is None:
        err(wf, f"schedule trigger '{crons[0]}' is not declared (declaration says none)")
    elif crons and crons[0] != want_cron:
        err(wf, f"schedule trigger '{crons[0]}' differs from declared '{want_cron}'")
    elif len(crons) > 1:
        err(wf, f"carries {len(crons)} schedule triggers; one declared value covers one")
    elif not crons and want_cron:
        # Review D3 (2026-09-09): a declared schedule the workflow lacks is
        # drift in the direction that silently stops a daily promise
        # (Req 2.14, 2.22); it used to pass with a notice.
        err(wf, f"declares schedule '{want_cron}' in catalogue-policy.yaml but the workflow carries no schedule trigger")

    # Dispatch inputs (task 16.8, Req 7.10 as amended): an input a workflow
    # carries is a declared value like a cron, listed by name under the
    # declaration's `inputs` map. A bare `workflow_dispatch:` parses as None.
    inputs = (on.get("workflow_dispatch") or {}).get("inputs") or {}
    decl_inputs = decl.get("inputs") or {}
    for name in inputs:
        if name not in decl_inputs:
            listed = ", ".join(f"'{k}'" for k in decl_inputs) or "none"
            err(wf, f"workflow_dispatch input '{name}' is not declared (declared inputs: {listed})")
            continue
        # An input on both sides is held equal in type, options, default and
        # required. The description is prose GitHub shows on the run form,
        # which the declaration never carries, so it is dropped first.
        actual = {k: v for k, v in (inputs[name] or {}).items() if k != "description"}
        wanted = decl_inputs[name] or {}
        bad = [k for k in sorted(set(actual) | set(wanted)) if actual.get(k) != wanted.get(k)]
        if bad:
            detail = ", ".join(f"{k}: workflow says {actual.get(k)!r}, declared {wanted.get(k)!r}" for k in bad)
            err(wf, f"workflow_dispatch input '{name}' differs from its declaration: {detail}")
    for name in decl_inputs:
        if name not in inputs:
            # The D3 direction: a declared input the workflow lacks is drift
            # that silently drops a declared value.
            err(wf, f"declares workflow_dispatch input '{name}' in catalogue-policy.yaml but the workflow carries no such input")

    # Environment values (task 21.3, Req 7.10 as amended): a variable of the
    # top-level `env:` block is a declared value like a cron, listed by name
    # under the declaration's `env` map. Both directions, as for an input: a
    # variable the block carries and the map lacks fails, and so does one the
    # map lists and the block lacks; one on both sides is held equal. An
    # absent block, an absent map and a null or empty one all read as no
    # variables.
    env = doc.get("env") or {}
    decl_env = decl.get("env") or {}
    for name in env:
        if name not in decl_env:
            listed = ", ".join(f"'{k}'" for k in decl_env) or "none"
            err(wf, f"top-level env variable '{name}' is not declared under workflows.{wf}.env (declared env variables: {listed})")
            continue
        if env[name] != decl_env[name]:
            err(wf, f"top-level env variable '{name}' differs from its declaration in workflows.{wf}.env: workflow says {env[name]!r}, declared {decl_env[name]!r}")
    for name in decl_env:
        if name not in env:
            # The D3 direction again: a declared variable the block lacks is
            # drift that silently drops a declared value.
            err(wf, f"declares env variable '{name}' under workflows.{wf}.env in catalogue-policy.yaml but the workflow carries no such top-level env variable")

    def diff_perms(where, actual, wanted):
        actual = actual or {}
        wanted = wanted or {}
        keys = sorted(set(actual) | set(wanted))
        bad = [k for k in keys if actual.get(k) != wanted.get(k)]
        if bad:
            detail = ", ".join(f"{k}: workflow says {actual.get(k)!r}, declared {wanted.get(k)!r}" for k in bad)
            err(wf, f"{where} permissions differ: {detail}")

    diff_perms("workflow-default", doc.get("permissions"), decl.get("permissions"))

    decl_jobs = decl.get("jobs") or {}
    for job, spec in (doc.get("jobs") or {}).items():
        if not isinstance(spec, dict) or "permissions" not in spec:
            continue
        if job not in decl_jobs:
            err(wf, f"job '{job}' carries an explicit permissions block with no declaration")
            continue
        diff_perms(f"job '{job}'", spec.get("permissions"), (decl_jobs.get(job) or {}).get("permissions"))
    for job in decl_jobs:
        spec = (doc.get("jobs") or {}).get(job)
        if not isinstance(spec, dict) or "permissions" not in spec:
            err(wf, f"declared job '{job}' permissions are not present in the workflow")

if failures:
    print(f"lint-workflow-policy: {failures} declaration mismatch(es)", file=sys.stderr)
    sys.exit(1)
print("lint-workflow-policy: every workflow schedule, dispatch input, environment value and permissions block matches catalogue-policy.yaml")
PY
