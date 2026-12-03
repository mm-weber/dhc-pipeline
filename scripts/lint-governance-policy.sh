#!/usr/bin/env bash
# lint-governance-policy.sh [root] (default: the current directory): the
# committed ruleset export keeps
# requiring the gates (requirements check, cluster 3.16, finding F32, the
# owner's option 1 of 2026-11-28; Req 9.8).
#
# check-governance.sh compares .github/rulesets/main_sec.json with the live
# ruleset for equality only, so dropping a gate from both would be green
# everywhere. catalogue-policy.yaml's 'governance:' key declares what the
# export must hold:
#   ruleset:          the ruleset's name; the export is
#                     .github/rulesets/<ruleset>.json and its "name" equals it
#   required_checks:  the job names the export requires as status checks
#   required_rules:   the rule types the export carries
# It fails (exit 1), one '::error::lint-governance-policy: ...' line per
# finding, when the export lacks a declared check, lacks a declared rule type,
# has strict_required_status_checks_policy not the boolean true, when a
# declared check is no job 'name:' in any .github/workflows/*.yml or *.yaml
# (a workflow's own name or a step name does not count), when the export's
# ruleset name differs, or when catalogue-policy.yaml has no governance key.
# Extra checks or rules in the export are allowed. The export, the policy file
# or a workflow that is missing, or is not exactly one JSON (the export) or
# YAML document, fails by name, never with a traceback. Exit 2 on usage.
#
# Not covered: bypass_actors and the values inside rules other than the strict
# setting.
#
# YAML via python3 + PyYAML (the lint-workflow-policy.sh precedent).
set -euo pipefail

if [ $# -gt 1 ]; then
  echo "usage: lint-governance-policy.sh [root]" >&2
  exit 2
fi
ROOT="${1:-.}"
if [ ! -d "$ROOT" ]; then
  echo "usage: lint-governance-policy.sh [root]: '$ROOT' is not a directory" >&2
  exit 2
fi

exec python3 - "$ROOT" <<'PY'
import glob, json, os, sys
import yaml

root = sys.argv[1]
POLICY = "catalogue-policy.yaml"
KEY = POLICY + " governance"
failures = 0

def err(msg):
    global failures
    print("::error::lint-governance-policy: " + msg)
    failures += 1

def die(msg):
    err(msg)
    sys.exit(1)

def one_yaml(rel):
    """The one YAML document of rel, or None after an error by name."""
    try:
        with open(os.path.join(root, rel), encoding="utf-8") as f:
            docs = list(yaml.safe_load_all(f))
    except OSError as exc:
        err("%s cannot be read: %s" % (rel, exc.strerror))
        return None
    except yaml.YAMLError as exc:
        err("%s is not one YAML document: %s" % (rel, " ".join(str(exc).split())))
        return None
    if len(docs) != 1:
        err("%s is not one YAML document (%d found)" % (rel, len(docs)))
        return None
    return docs[0]

# The declaration.
policy = one_yaml(POLICY)
if policy is None:
    sys.exit(1)
gov = policy.get("governance") if isinstance(policy, dict) else None
if gov is None:
    die("%s has no governance key: nothing declares what the ruleset export must require" % POLICY)
if not isinstance(gov, dict):
    die("%s governance is not a mapping" % POLICY)
name = gov.get("ruleset")
checks = gov.get("required_checks")
rules = gov.get("required_rules")
for key, val in (("ruleset", name),):
    if not isinstance(val, str) or not val:
        die("%s.%s is not a non-empty string" % (KEY, key))
for key, val in (("required_checks", checks), ("required_rules", rules)):
    if not isinstance(val, list) or not val or not all(isinstance(v, str) and v for v in val):
        die("%s.%s is not a non-empty list of names" % (KEY, key))

# Every declared check is a job name in some workflow.
job_names = set()
paths = sorted(glob.glob(os.path.join(root, ".github", "workflows", "*.yml"))
               + glob.glob(os.path.join(root, ".github", "workflows", "*.yaml")))
for path in paths:
    rel = os.path.relpath(path, root)
    doc = one_yaml(rel)
    if not isinstance(doc, dict):
        continue
    jobs = doc.get("jobs")
    if not isinstance(jobs, dict):
        continue
    for spec in jobs.values():
        if isinstance(spec, dict) and isinstance(spec.get("name"), str):
            job_names.add(spec["name"])
for c in checks:
    if c not in job_names:
        err('"%s" is no job name in any .github/workflows/*.yml or *.yaml (%s.required_checks)' % (c, POLICY + " governance"))

# The export.
exp_rel = os.path.join(".github", "rulesets", name + ".json")
exp_base = name + ".json"
try:
    with open(os.path.join(root, exp_rel), encoding="utf-8") as f:
        text = f.read()
except OSError as exc:
    die("%s cannot be read: %s" % (exp_rel, exc.strerror))
try:
    export = json.loads(text)
except ValueError as exc:
    die("%s is not one JSON document: %s" % (exp_rel, exc))
if not isinstance(export, dict):
    die("%s is not a JSON object" % exp_rel)

if export.get("name") != name:
    err('%s names the ruleset "%s", %s.ruleset declares "%s"' % (exp_base, export.get("name"), KEY, name))

found = [r for r in (export.get("rules") or []) if isinstance(r, dict)]
types = {r.get("type") for r in found}
for t in rules:
    if t not in types:
        err("%s carries no %s rule (%s.required_rules)" % (exp_base, t, POLICY + " governance"))

status = next((r for r in found if r.get("type") == "required_status_checks"), None)
params = (status or {}).get("parameters")
params = params if isinstance(params, dict) else {}
if status is not None and params.get("strict_required_status_checks_policy") is not True:
    err("%s: strict_required_status_checks_policy is %r, not true (a gate passed on a stale base would count)"
        % (exp_base, params.get("strict_required_status_checks_policy")))
contexts = {c.get("context") for c in (params.get("required_status_checks") or []) if isinstance(c, dict)}
for c in checks:
    if c not in contexts:
        err('%s does not require "%s" (catalogue-policy.yaml governance.required_checks)' % (exp_base, c))

if failures:
    print("lint-governance-policy: %d finding(s)" % failures, file=sys.stderr)
    sys.exit(1)
print("lint-governance-policy: %s requires every declared check and rule" % exp_rel)
PY
