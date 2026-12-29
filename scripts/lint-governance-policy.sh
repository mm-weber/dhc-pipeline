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
# has strict_required_status_checks_policy not the boolean true or
# dismiss_stale_reviews_on_push not the boolean true (Req 3.19), when a
# declared check is no job 'name:' in any .github/workflows/*.yml or *.yaml
# (a workflow's own name or a step name does not count), when the export's
# ruleset name differs, or when catalogue-policy.yaml has no governance key.
# It fails by name too unless the export is switched on for the default
# branch: "enforcement" is "active", "target" is "branch",
# conditions.ref_name.include holds "~DEFAULT_BRANCH" and exclude does not
# (check-governance.sh would otherwise keep the live ruleset equal to a
# switched-off export). Extra checks or rules in the export are allowed. The
# export, the policy file or a workflow that is missing, or is not exactly one
# JSON (the export) or YAML document, fails by name, never with a traceback;
# so do a non-list rules or required_status_checks, an export that is no JSON
# object, a policy document that is empty or not a mapping, a
# governance.required_checks that is empty or holds a non-string, and a
# ruleset name that is no string. Exit 2 on usage.
#
# Known limits (F32), not covered: bypass_actors; the values inside rules
# other than these two settings; a gate dropped from both the declaration and
# the export in one PR (only review catches that); job names in reusable
# (workflow_call) or non-pull_request workflows count as job names all the
# same.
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

FAILED = object()

def one_yaml(rel):
    """The one YAML document of rel, or FAILED after an error by name."""
    try:
        with open(os.path.join(root, rel), encoding="utf-8") as f:
            docs = list(yaml.safe_load_all(f))
    except OSError as exc:
        err("%s cannot be read: %s" % (rel, exc.strerror))
        return FAILED
    except yaml.YAMLError as exc:
        err("%s is not one YAML document: %s" % (rel, " ".join(str(exc).split())))
        return FAILED
    if len(docs) != 1:
        err("%s is not one YAML document (%d found)" % (rel, len(docs)))
        return FAILED
    return docs[0]

# The declaration.
policy = one_yaml(POLICY)
if policy is FAILED:
    sys.exit(1)
if not isinstance(policy, dict):
    die("%s is not a mapping (an empty document or another shape)" % POLICY)
gov = policy.get("governance")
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

enforcement = export.get("enforcement")
if enforcement != "active":
    err("%s: \"enforcement\": %s does not enforce (%s must be active)" % (exp_base, json.dumps(enforcement), name))
target = export.get("target")
if target != "branch":
    err('%s: "target": %s, not "branch"' % (exp_base, json.dumps(target)))
conds = export.get("conditions")
ref = conds.get("ref_name") if isinstance(conds, dict) else None
ref = ref if isinstance(ref, dict) else {}
include = ref.get("include")
exclude = ref.get("exclude")
if not isinstance(include, list) or "~DEFAULT_BRANCH" not in include:
    err("%s: conditions.ref_name.include lacks ~DEFAULT_BRANCH" % exp_base)
if isinstance(exclude, list) and "~DEFAULT_BRANCH" in exclude:
    err("%s: conditions.ref_name.exclude holds ~DEFAULT_BRANCH" % exp_base)

all_rules = export.get("rules")
if all_rules is not None and not isinstance(all_rules, list):
    err("%s: rules is not a list" % exp_base)
    all_rules = []
found = [r for r in (all_rules or []) if isinstance(r, dict)]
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
pull = next((r for r in found if r.get("type") == "pull_request"), None)
pull_params = (pull or {}).get("parameters")
pull_params = pull_params if isinstance(pull_params, dict) else {}
if pull is not None and pull_params.get("dismiss_stale_reviews_on_push") is not True:
    err("%s: dismiss_stale_reviews_on_push is %r, not true (an approval would outlive the change it was given for) (Req 3.19)"
        % (exp_base, pull_params.get("dismiss_stale_reviews_on_push")))
req = params.get("required_status_checks")
if req is not None and not isinstance(req, list):
    err("%s: required_status_checks is not a list" % exp_base)
    req = []
contexts = {c.get("context") for c in (req or []) if isinstance(c, dict)}
for c in checks:
    if c not in contexts:
        err('%s does not require "%s" (catalogue-policy.yaml governance.required_checks)' % (exp_base, c))

if failures:
    print("lint-governance-policy: %d finding(s)" % failures, file=sys.stderr)
    sys.exit(1)
print("lint-governance-policy: %s requires every declared check and rule" % exp_rel)
PY
