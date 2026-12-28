#!/usr/bin/env bash
# preflight.sh <owner>/<repository> <root>
#
# One read-only run that asks GitHub whether it holds what a copy of this
# repository needs outside its files (task 32.3, Req 7.21, 7.22). It is built
# slice by slice, and this comment says what it does today, not what is
# planned.
#
# Today it reports the secrets of the repository. Each name that
# <root>/catalogue-policy.yaml declares under `workflows.<file>.secrets` is
# one line on standard output: `ok` when GitHub holds a secret of that name,
# `missing` when it holds none, and then the line ends with the place where
# a person sets it (each is one line; the second is wrapped here, and <web>
# is https://github.com/<owner>/<repository>):
#
#   ok        secret DHI_TOKEN (renovate.yml, build.yml): GitHub holds it
#   missing   secret DHI_TOKEN (renovate.yml, build.yml): GitHub holds no
#             secret of this name; set it at <web>/settings/secrets/actions
#
# One line per distinct name, in the order of first appearance, with the
# workflows that declare it in the policy file's order. The state is padded
# to 8 characters and followed by two spaces.
#
# Results: 0 when every line is `ok`, 1 when at least one is `missing`.
#
# The one read is `repos/<owner>/<repository>/actions/secrets?per_page=100`,
# so the first 100 names. It is a GET with `Accept:
# application/vnd.github+json`, `X-GitHub-Api-Version: 2022-11-28` and
# `User-Agent: dhc-pipeline preflight`, and it carries the token of GH_TOKEN
# as `Authorization: Bearer <token>`, since GitHub shows these names to no
# reader without one. The token is never printed. GitHub shows names and
# never values, so the command cannot say whether a credential works.
#
# Seam for the tests: DHC_GITHUB_API (default https://api.github.com).
set -uo pipefail
REPO="$1"
ROOT="$2"
API="${DHC_GITHUB_API:-https://api.github.com}"

python3 - "$REPO" "$ROOT" "$API" <<'PY'
import json, os, sys, urllib.request
import yaml

repo, root, api = sys.argv[1:4]
web = f"https://github.com/{repo}"
states = []  # the state of every line printed, in order

def get(path, token=False):
    """One read, its answer's body parsed. The token goes along only where asked."""
    headers = {
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "dhc-pipeline preflight",
    }
    if token:
        headers["Authorization"] = f"Bearer {os.environ['GH_TOKEN']}"
    req = urllib.request.Request(f"{api}/{path}", headers=headers)
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.load(r)

def line(state, thing, needs, holds, place=None):
    """One line; a missing thing's ends with the place where a person sets it."""
    states.append(state)
    print(f"{state:<8}  {thing} ({needs}): {holds}" + (f"; {place}" if place else ""))

with open(os.path.join(root, "catalogue-policy.yaml")) as f:
    policy = yaml.safe_load(f)

# Each secret of the repository, with the workflows that declare it.
declared = {}
for file, workflow in policy["workflows"].items():
    for name in workflow.get("secrets", []):
        declared.setdefault(name, []).append(file)
held = {s["name"] for s in get(f"repos/{repo}/actions/secrets?per_page=100", token=True)["secrets"]}
for name, files in declared.items():
    thing, needs = f"secret {name}", ", ".join(files)
    if name in held:
        line("ok", thing, needs, "GitHub holds it")
    else:
        line("missing", thing, needs, "GitHub holds no secret of this name",
             f"set it at {web}/settings/secrets/actions")

sys.exit(1 if "missing" in states else 0)
PY
