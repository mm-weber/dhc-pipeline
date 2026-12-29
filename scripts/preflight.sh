#!/usr/bin/env bash
# preflight.sh <owner>/<repository> <root>
#
# One read-only run that asks GitHub whether it holds what a copy of this
# repository needs outside its files (task 32.3, Req 7.21, 7.22). It is built
# slice by slice, and this comment says what it does today, not what is
# planned.
#
# It reads <root>/catalogue-policy.yaml and the committed rulesets,
# <root>/.github/rulesets/*.json, and prints one line per thing on standard
# output: the secrets of the repository first, then the environments, each
# with its rules, then the secrets of the environments, then the deploy
# keys, then private vulnerability reporting, then the committed rulesets,
# then the live rulesets without a committed file, then public, then issues,
# then the page's source, then Dependabot alerts, and last the closing line.
# The state is padded to 8 characters and followed by two spaces. Every
# control character in a line (all below U+0020, U+007F, U+0085, U+2028 and
# U+2029) is printed as one space each, so no text from an answer or from
# the policy file ends a line early and starts one of its own.
#
# The secrets of the repository, declared under `workflows.<file>.secrets`:
# one line per distinct name, in the order of first appearance, with the
# workflows that declare it in the policy file's order. `ok` when GitHub
# holds a secret of that name, `missing` when it holds none, and then the
# line ends with the place where a person sets it (each is one line; the
# second is wrapped here, and <web> is
# https://github.com/<owner>/<repository>):
#
#   ok        secret DHI_TOKEN (renovate.yml, build.yml): GitHub holds it
#   missing   secret DHI_TOKEN (renovate.yml, build.yml): GitHub holds no
#             secret of this name; set it at <web>/settings/secrets/actions
#
# The environments, declared under `workflows.<file>.jobs.<job>.environment`:
# one line per distinct name, with the workflow and job that name it, several
# joined with `, `. `ok` when GitHub holds an environment of that name,
# `missing` when it holds none, and then the line ends with the place where
# a person creates it (the second is again one line, wrapped here):
#
#   ok        environment github-pages (rescan.yml job page): GitHub holds it
#   missing   environment github-pages (rescan.yml job page): GitHub holds no
#             environment of this name; create it at <web>/settings/environments
#
# What hangs on an environment GitHub does not hold is `missing` in the same
# words, `GitHub holds no environment of this name; create it at
# <web>/settings/environments`: its rules line and the line of each secret
# its jobs declare. Nothing is read for it, neither its list of branches nor
# the names of its secrets.
#
# Which environments GitHub holds is known from one read, the list of the
# repository's environments. When that read gives no verdict (see `not read`
# below), nothing is known about any of them: every declared environment's
# line, its rules line and the line of each secret its jobs declare are
# `not read` with that read's reason, and no list of branches and no
# environment's secrets are read. A 404 there is such a failed read, never
# an absence: GitHub answers it without a token when it shows no such
# repository (one line, wrapped here):
#
#   not read  rules of environment github-pages (register rows M23 and M36):
#             GitHub answered 404 (Not Found)
#
# The rules of each environment, directly after that environment's line; of
# one GitHub holds they are judged. Asked (register rows M23 and M36): it
# serves the repository's default branch alone, has no reviewer and no wait
# timer. `ok` when it serves the default branch alone, as GitHub answers it,
# and has neither; otherwise `missing`, naming what it holds, its parts
# joined with `, ` in this order: what it serves, its reviewers, its wait
# timer; then what is asked and the place where a person changes it (each is
# one line, wrapped here):
#
#   ok        rules of environment github-pages (register rows M23 and M36):
#             it serves main alone, without reviewers or a wait timer
#   missing   rules of environment github-pages (register rows M23 and M36):
#             it serves main and release/*, asked is main alone without
#             reviewers or a wait timer; change it at
#             <web>/settings/environments
#   missing   rules of environment github-pages (register rows M23 and M36):
#             it serves staging, has 1 reviewer, has a wait timer of 30
#             minutes, asked is main alone without reviewers or a wait timer;
#             change it at <web>/settings/environments
#
# What it serves stands in its entry of the environments answer: `every
# branch` (`deployment_branch_policy` null), `protected branches`
# (`protected_branches` true), or a list of its own, and that list is read
# then and only then. The list holds branches and tags alike: its names are
# joined with ` and `, an entry of `type` tag is printed as `tag <name>` and
# is no branch, whatever its name, an entry without a `type` is a branch, and
# an empty list is `no branch`. Its reviewers are the `reviewers` entries of
# the rule of type `required_reviewers` among the entry's `protection_rules`:
# `has 1 reviewer`, `has 2 reviewers`. Its wait timer is the value of the
# rule of type `wait_timer` there, in minutes: `has a wait timer of 1
# minute`, `of 30 minutes`; a value of 0 is no wait timer.
#
# The secrets of the environments, after all environments and their rules.
# A secret that a job declares under `workflows.<file>.jobs.<job>.secrets`
# is a secret of the environment that job names: one line per name, with the
# workflow and job that declare it. `ok` when GitHub holds a secret of that
# name in that environment; `missing` when that environment holds none, also
# when the repository's own secrets hold the name, and then the line ends
# with the place where a person sets it (each is one line, wrapped here):
#
#   ok        secret STATUS_DATA_DEPLOY_KEY of environment status-data
#             (rescan.yml job status-data): GitHub holds it
#   missing   secret STATUS_DATA_DEPLOY_KEY of environment status-data
#             (rescan.yml job status-data): GitHub holds no secret of this
#             name in that environment; set it at <web>/settings/environments
#
# The deploy keys, only when a committed ruleset lets a deploy key through:
# it has a bypass actor of `actor_type` `DeployKey`. The line names those
# rulesets by the `name` their files hold, in the order of the file names,
# joined with `, `. Asked is exactly one key with write access; a key with
# `read_only` true does not count. `ok` when GitHub holds exactly one;
# `missing` when it holds none, and then the line ends with the place where
# a person adds it; `missing` too when it holds two or more, naming the
# count, and then the line tells a person to delete all but one (each is one
# line, wrapped here):
#
#   ok        deploy keys (ruleset status-data-writer; Req 6.71, register
#             row M36): GitHub holds one with write access
#   missing   deploy keys (ruleset status-data-writer; Req 6.71, register
#             row M36): GitHub holds none with write access, asked is one;
#             add it at <web>/settings/keys
#   missing   deploy keys (ruleset status-data-writer; Req 6.71, register
#             row M36): GitHub holds 2 with write access, asked is one;
#             delete all but one at <web>/settings/keys
#
# Private vulnerability reporting. The command does not read it itself: it
# runs `check-governance.sh`, the script beside itself, once, as
# `check-governance.sh <root>/.github/rulesets <owner>/<repository> <file>`,
# and takes `reporting.enabled` from the record that script writes to that
# file. The file lies in a temporary directory, removed when the record is
# read. The record decides, not that script's result (it ends with a failure
# when reporting is off), and its own lines are not printed, on neither
# stream. `ok` when the record says `true`; `missing` when it says `false`,
# and then the line ends with the place where a person switches it on; a
# record that says neither has no line yet (each is one line, wrapped here):
#
#   ok        private vulnerability reporting (Req 9.2, register row M15):
#             it is on
#   missing   private vulnerability reporting (Req 9.2, register row M15):
#             it is off; switch it on at <web>/settings/security_analysis
#
# The committed rulesets, one line each in the order of the file names, from
# the same record: its `rulesets` entry of the `name` the file holds. The
# line names the ruleset by that name and the file by its path under the
# root. `ok` when the entry is `ok`, has a `live_id` and no difference.
# `missing` when the entry holds differences: the line counts them and names
# each as the record holds it, `<path>: committed <value>, live <value>`,
# joined with `; ` in the record's order, and ends with the place where a
# person edits the ruleset. A value that is null prints `absent`, a text as
# it is, a list of required checks (not empty, each entry with a `context`)
# as those contexts joined with `, `, which is how `check-governance.sh`
# words it in its own lines, and anything else as compact JSON, an empty
# list as `[]`. `missing` too when the entry is not `ok`, holds no difference
# and has no `live_id`: no live ruleset carries the name, or several do. The
# record has one entry for both, so the line names both states and both ways
# out, importing the file or deleting all but one. An entry in any other
# state (not `ok`, no difference, a `live_id`: found and not read), and a
# file without an entry, has no line yet (each is one line, wrapped here):
#
#   ok        ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8,
#             register row M15): GitHub holds it as committed
#   missing   ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8,
#             register row M15): GitHub holds it with 3 differences:
#             enforcement: committed active, live disabled;
#             rules.pull_request.allowed_merge_methods: committed ["squash"],
#             live ["merge","squash"]; rules.required_signatures: committed
#             present, live absent; edit it at <web>/settings/rules
#   missing   ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8,
#             register row M15): GitHub holds none or several active rulesets
#             of this name; import the file or delete all but one at
#             <web>/settings/rules
#
# Then the live rulesets without a committed file, one `missing` line for
# each entry of the record's `live_only`, in the record's order, with its
# name and id and the two ways out. The governance script lists there what
# is active and targets branches, nothing else (one line, wrapped here):
#
#   missing   ruleset old (live, id 19534405; Req 9.8, register row M15):
#             .github/rulesets/ holds no file for it; commit its export or
#             delete it at <web>/settings/rules
#
# Public, only while `release.public` is true. The switch is asked of
# `release-policy.sh`, the script beside the command, once, as
# `release-policy.sh <root> public`; it prints `true` or `false`, and the
# command never reads the key from the policy file itself. The repository is
# the read sent anyway, without a token: `ok` when its `private` is false;
# `missing` when it is true, and `missing` when the read is answered 404,
# which is what GitHub answers without a token for a repository it does not
# show. Both end with the place where a person changes it. While the switch
# is not `true` there is no line (each is one line, wrapped here):
#
#   ok        public (release.public: true; Req 2.21): the repository is public
#   missing   public (release.public: true; Req 2.21): GitHub says the
#             repository is private; change it at <web>/settings
#   missing   public (release.public: true; Req 2.21): GitHub shows no
#             repository <owner>/<repository> without a token, so it is
#             private or the name is wrong; change it at <web>/settings
#
# The read of the repository serves more than that line: each environment's
# rules need its default branch, issues its `has_issues`, the page's source
# its `has_pages`. When it gives no repository (a 404, any other answer than
# the awaited 200, or no answer; see `not read` below), those lines are
# `not read` with that read's reason, each in its own place, and neither a
# list of branches nor the page is read. Public is `not read` with them,
# except on the 404, which is its verdict. An environment's own line and the
# lines of its secrets do not need this read and stay as they are (one line,
# wrapped here):
#
#   not read  issues (Req 6.3: the rescan files each finding as an issue):
#             GitHub answered 404 (Not Found)
#
# Issues, always, whatever the switches say, from `has_issues` of the same
# read of the repository: `ok` when it is true; `missing` when it is false,
# and then the line ends with the place where a person switches them on
# (each is one line, wrapped here):
#
#   ok        issues (Req 6.3: the rescan files each finding as an issue):
#             they are on
#   missing   issues (Req 6.3: the rescan files each finding as an issue):
#             they are off; switch them on at <web>/settings
#
# The page's source, only while `release.page` is true; the switch is asked
# of `release-policy.sh` as `public` is, as `release-policy.sh <root> page`.
# While it says `true`: when `has_pages` of the repository read is false
# there is no page, so the line is `missing`, ends with the place where a
# person sets it, and the page is not read. When it is true the page is
# read, with the token: `ok` when its `build_type` is `workflow`, which
# GitHub's settings call "GitHub Actions"; `missing` when it is `legacy`,
# a page built from a branch, and the line names the branch of the answer's
# `source` and ends with the same place. Any other `build_type` has no line
# yet. While the switch is not `true` there is no line and no read (each is
# one line, wrapped here):
#
#   ok        the page's source (release.page: true; Req 6.61, register row
#             M23): GitHub Actions
#   missing   the page's source (release.page: true; Req 6.61, register row
#             M23): GitHub holds no page, asked is "GitHub Actions"; set it
#             at <web>/settings/pages
#   missing   the page's source (release.page: true; Req 6.61, register row
#             M23): GitHub builds it from the branch gh-pages, asked is
#             "GitHub Actions"; set it at <web>/settings/pages
#
# Dependabot alerts, always, whatever the switches say: GitHub answers the
# read `vulnerability-alerts` with a status. `ok` is the status 204, which
# says they are on; `missing` is the status 404, which says they are off,
# whatever its headers say, and then the line ends with the place where a
# person switches them on (each is one line, wrapped here):
#
#   ok        Dependabot alerts (Req 3.14): they are on
#   missing   Dependabot alerts (Req 3.14): they are off; switch them on at
#             <web>/settings/security_analysis
#
# `not read`: a line is `ok` or `missing` only on an answer that says so.
# Otherwise every line a read serves is `not read`, in its own place, with
# the reason and no place after it, and the run goes on. This holds for
# every read the command sends: the reads with the token, an environment's
# list of branches, which serves its rules line, the read of the
# environments, which serves the lines of every environment, and the read of
# the repository, which serves each environment's rules, public, issues and
# the page's source. The reasons:
#
# - No token is given, GH_TOKEN absent or empty: none of the reads with the
#   token is sent, and no request carries an `Authorization` header.
# - GitHub answers otherwise than awaited and the answer carries
#   `X-Accepted-GitHub-Permissions`: the status and the header's value as
#   answered. The status decides, never a header: the awaited answer is 200,
#   and for the alerts 204 or 404; GitHub sends that header on answers that
#   are fine too, so alone it says nothing.
# - GitHub answers otherwise than awaited without that header: the status,
#   and in parentheses the `message` of the body where the body is a JSON
#   object that holds one as a text; any other body gives the status alone.
# - No answer, the connection refused, closed or timed out: Python's text
#   of the error in parentheses. The read is not sent again.
#
# (each is one line, wrapped here)
#
#   not read  secret DHI_TOKEN (renovate.yml, build.yml): no token given
#             (GH_TOKEN) and GitHub asks for one here
#   not read  secret DHI_TOKEN (renovate.yml, build.yml): GitHub answered 403
#             and asks for the permission secrets=read
#   not read  deploy keys (ruleset status-data-writer; Req 6.71, register row
#             M36): GitHub answered 500 (Server Error)
#   not read  the page's source (release.page: true; Req 6.61, register row
#             M23): GitHub answered 502
#   not read  secret RENOVATE_TOKEN (renovate.yml): no answer from GitHub
#             (<urlopen error [Errno 111] Connection refused>)
#
# The closing line, last: the lines above it counted by their state. A run
# that a Python error ends (see below, after the results) has no closing
# line:
#
#   preflight: 16 ok, 0 missing, 0 not read
#
# Results: 0 when every line is `ok`, 1 when at least one is `missing`, 2
# when none is `missing` and at least one is `not read`. No answer GitHub
# gives to a read, and no read left without an answer, ends the run: each
# gives its lines. What still ends the run with a Python error, and without
# a closing line: an answer with the awaited status whose body has another
# shape than awaited (no JSON, or without a field the command reads), and a
# record of the governance script that is absent or cannot be read.
#
# The reads, under `repos/<owner>/<repository>`, each sent once:
# `actions/secrets?per_page=100`, the repository itself (its `default_branch`,
# `private`, `has_issues` and `has_pages`), `environments?per_page=100`, for
# each environment GitHub holds with a list of branches of its own
# `environments/<name>/deployment-branch-policies?per_page=100`, for each
# environment GitHub holds with a declared secret
# `environments/<name>/secrets?per_page=100`, when a committed ruleset lets a
# deploy key through `keys?per_page=100`, while `release.page` is true and
# the repository has a page `pages`, and `vulnerability-alerts`. Of a list
# the first 100 entries are read. Each read is a GET with
# `Accept: application/vnd.github+json`, `X-GitHub-Api-Version: 2022-11-28`
# and `User-Agent: dhc-pipeline preflight`. GitHub shows the names of
# secrets, the repository's and an environment's, the deploy keys, the page
# and whether Dependabot alerts are on to no reader without a token, so
# those reads carry the token of GH_TOKEN as `Authorization: Bearer <token>`
# and are not sent without one. The others it answers to anyone for a public
# repository, so they carry none, whether or not the run has one. The token
# is never printed. GitHub shows names and never values, so the command
# cannot say whether a credential works. The governance script sends its own
# reads, all without a token; its header says which. `release-policy.sh`
# sends none: it reads the policy file. Both scripts are run with the
# command's environment less GH_TOKEN and GITHUB_TOKEN: they get no token,
# so the reads they send stay without one, whatever such a script does one
# day with a token it finds.
#
# Seam for the tests: DHC_GITHUB_API (default https://api.github.com). The
# scripts get the rest of the environment as it is, so the same address
# reaches the governance script.
set -uo pipefail
REPO="$1"
ROOT="$2"
API="${DHC_GITHUB_API:-https://api.github.com}"
HERE="$(cd "$(dirname "$0")" && pwd)"

python3 - "$REPO" "$ROOT" "$API" "$HERE" <<'PY'
import glob, http.client, json, os, subprocess, sys, tempfile, urllib.error, urllib.request
import yaml

repo, root, api, here = sys.argv[1:5]
web = f"https://github.com/{repo}"
states = []  # the state of every line printed, in order
# The environment of the scripts this command runs: its own, the token's two
# names taken out, so the reads they send stay without one. It is a copy and
# never one built anew: everything else must reach them, DHC_GITHUB_API
# first of all, or the governance script would read from its default address.
scripts_env = {k: v for k, v in os.environ.items() if k not in ("GH_TOKEN", "GITHUB_TOKEN")}

def read(path, token=None):
    """One read: the answer's status, its headers and its body parsed, None for
    a 204, which has no body. An answer with an error status is handed back
    too, its body parsed where it is JSON and None where it is not. A token
    goes along only where one is handed in."""
    headers = {
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "dhc-pipeline preflight",
    }
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(f"{api}/{path}", headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return r.status, r.headers, None if r.status == 204 else json.load(r)
    except urllib.error.HTTPError as e:
        try:
            body = json.load(e)
        except ValueError:
            body = None
        return e.code, e.headers, body

def ask(path, awaited, token=None):
    """One read and what it gave: the status and the body of an awaited answer,
    and None; or the status, None and why the lines this read serves are not
    read, the status None too where no answer came. The status decides first:
    the permission header alone says nothing, answers that are fine carry it
    too."""
    try:
        status, headers, body = read(path, token)
    except (OSError, http.client.HTTPException) as e:
        # No answer: the connection refused, closed or timed out.
        return None, None, f"no answer from GitHub ({e})"
    if status in awaited:
        return status, body, None
    permission = headers.get("X-Accepted-GitHub-Permissions")
    if permission:
        return status, None, f"GitHub answered {status} and asks for the permission {permission}"
    # The message only from a body that is a JSON object and holds one as a
    # text; any other body gives the status alone.
    message = body.get("message") if isinstance(body, dict) else None
    if isinstance(message, str):
        return status, None, f"GitHub answered {status} ({message})"
    return status, None, f"GitHub answered {status}"

def read_with_token(path, awaited):
    """One read with the token, in the one place that sends such a read, and
    what it gave, as `ask` hands it back. The token is that of GH_TOKEN;
    absent or empty is none, and then no request is sent."""
    token = os.environ.get("GH_TOKEN")
    if not token:
        return None, None, "no token given (GH_TOKEN) and GitHub asks for one here"
    return ask(path, awaited, token)

def get_with_token(path):
    """One read with the token whose awaited answer is a 200: its body and
    None; or None and why the lines this read serves are not read."""
    _, body, unread = read_with_token(path, (200,))
    return body, unread

def line(state, thing, needs, holds, place=None):
    """One line; a missing thing's ends with the place where a person sets it.
    Every control character in it is printed as one space, so no text from an
    answer or from the policy file ends the line early and starts its own."""
    states.append(state)
    text = f"{state:<8}  {thing} ({needs}): {holds}" + (f"; {place}" if place else "")
    print("".join(" " if ord(c) < 0x20 or ord(c) in (0x7F, 0x85, 0x2028, 0x2029) else c for c in text))

def worded(value):
    """One side of a ruleset's difference: nothing there as absent, a text as it is, a list of
    required checks as their contexts (as check-governance.sh words it), the rest as compact JSON."""
    if value is None:
        return "absent"
    if isinstance(value, str):
        return value
    if isinstance(value, list) and value and all(isinstance(x, dict) and "context" in x for x in value):
        return ", ".join(x["context"] for x in value)
    return json.dumps(value, separators=(",", ":"))

def switch(name):
    """A release switch, true or false, as release-policy.sh beside this script prints it; never read here."""
    return subprocess.run([os.path.join(here, "release-policy.sh"), root, name], env=scripts_env,
                          stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, text=True).stdout.strip()

with open(os.path.join(root, "catalogue-policy.yaml")) as f:
    policy = yaml.safe_load(f)

# Each secret of the repository, with the workflows that declare it.
declared = {}
for file, workflow in policy["workflows"].items():
    for name in workflow.get("secrets", []):
        declared.setdefault(name, []).append(file)
body, unread = get_with_token(f"repos/{repo}/actions/secrets?per_page=100")
if not unread:
    held = {s["name"] for s in body["secrets"]}
for name, files in declared.items():
    thing, needs = f"secret {name}", ", ".join(files)
    if unread:
        line("not read", thing, needs, unread)
    elif name in held:
        line("ok", thing, needs, "GitHub holds it")
    else:
        line("missing", thing, needs, "GitHub holds no secret of this name",
             f"set it at {web}/settings/secrets/actions")

# Each declared environment, with the workflow and job that name it; a
# secret such a job declares is a secret of its environment.
environments = {}
environment_secrets = {}  # environment -> secret -> the jobs that declare it
for file, workflow in policy["workflows"].items():
    for job, entry in workflow.get("jobs", {}).items():
        if "environment" in entry:
            environments.setdefault(entry["environment"], []).append(f"{file} job {job}")
            for secret in entry.get("secrets", []):
                environment_secrets.setdefault(entry["environment"], {}).setdefault(secret, []).append(
                    f"{file} job {job}")
# The repository, read without a token: public, each environment's rules
# (the default branch), issues and the page's source need something from it.
# When it gives no repository its reason is theirs, and neither a list of
# branches nor the page is read; public alone has a verdict on a 404.
shown, repository, unshown = ask(f"repos/{repo}", (200,))
if not unshown:
    default = repository["default_branch"]
# Which environments GitHub holds is known from one read. When it gives no
# verdict nothing is known about any of them: its reason is every
# environment's, on its own line, its rules line and the lines of its
# secrets, and nothing more is read for any of them. A 404 here is such a
# failed read, never an absence.
_, answer, unknown = ask(f"repos/{repo}/environments?per_page=100", (200,))
if not unknown:
    there = {e["name"]: e for e in answer["environments"]}
# What an environment GitHub does not hold gives: its own line, its rules
# line and the lines of its secrets all say this, and nothing is read for it.
absent = ("GitHub holds no environment of this name", f"create it at {web}/settings/environments")
for name, jobs in environments.items():
    thing, needs = f"environment {name}", ", ".join(jobs)
    rules, rows = f"rules of environment {name}", "register rows M23 and M36"
    if unknown:
        line("not read", thing, needs, unknown)
        line("not read", rules, rows, unknown)
    elif name in there:
        line("ok", thing, needs, "GitHub holds it")
        if unshown:
            # The default branch is not known, so the rules are not judged.
            line("not read", rules, rows, unshown)
            continue
        # Its rules: what it serves, compared with the default branch alone,
        # its reviewers and its wait timer. Its entry says every branch,
        # protected branches or a list of its own; that list is read only
        # where the entry names one.
        entry = there[name]
        branch_policy = entry["deployment_branch_policy"]
        listed = unread = None
        if branch_policy is None:
            serves = "every branch"
        elif branch_policy["protected_branches"]:
            serves = "protected branches"
        else:
            # The list holds branches and tags alike, told apart by `type`
            # alone; an entry without one is a branch.
            _, answer, unread = ask(f"repos/{repo}/environments/{name}/deployment-branch-policies?per_page=100",
                                    (200,))
            if not unread:
                listed = [f"tag {p['name']}" if p.get("type") == "tag" else p["name"]
                          for p in answer["branch_policies"]]
                serves = " and ".join(listed) or "no branch"
        if unread:
            # The list was not read, so the rules are not judged.
            line("not read", rules, rows, unread)
            continue
        alone = listed == [default]
        holds = [f"it serves {default} alone" if alone else f"it serves {serves}"]
        reviewers = sum(len(rule["reviewers"]) for rule in entry["protection_rules"]
                        if rule["type"] == "required_reviewers")
        if reviewers:
            holds.append(f"has {reviewers} reviewer{'s' if reviewers > 1 else ''}")
        minutes = sum(rule["wait_timer"] for rule in entry["protection_rules"]
                      if rule["type"] == "wait_timer")
        if minutes:
            holds.append(f"has a wait timer of {minutes} minute{'s' if minutes > 1 else ''}")
        if alone and not reviewers and not minutes:
            line("ok", rules, rows, f"it serves {default} alone, without reviewers or a wait timer")
        else:
            line("missing", rules, rows,
                 f"{', '.join(holds)}, asked is {default} alone without reviewers or a wait timer",
                 f"change it at {web}/settings/environments")
    else:
        line("missing", thing, needs, *absent)
        line("missing", rules, rows, *absent)

# Each declared secret of an environment, after all environments: one read
# of the names per environment GitHub holds that has one declared.
for environment, secrets in environment_secrets.items():
    exists = not unknown and environment in there
    unread = unknown
    if exists:
        body, unread = get_with_token(f"repos/{repo}/environments/{environment}/secrets?per_page=100")
        if not unread:
            names = {s["name"] for s in body["secrets"]}
    for secret, jobs in secrets.items():
        thing, needs = f"secret {secret} of environment {environment}", ", ".join(jobs)
        if unread:
            line("not read", thing, needs, unread)
        elif not exists:
            line("missing", thing, needs, *absent)
        elif secret in names:
            line("ok", thing, needs, "GitHub holds it")
        else:
            line("missing", thing, needs, "GitHub holds no secret of this name in that environment",
                 f"set it at {web}/settings/environments")

# The committed rulesets, in the order of their file names: they say whether
# a deploy key is let through, and each has a line of its own further down.
committed = []  # (the file's path under the root, the ruleset)
for path in sorted(glob.glob(os.path.join(root, ".github", "rulesets", "*.json"))):
    with open(path) as f:
        committed.append((os.path.relpath(path, root), json.load(f)))

# The deploy keys, only when a committed ruleset lets a deploy key through:
# asked is exactly one key with write access.
through = [ruleset["name"] for _, ruleset in committed
           if any(actor["actor_type"] == "DeployKey" for actor in ruleset.get("bypass_actors", []))]
if through:
    body, unread = get_with_token(f"repos/{repo}/keys?per_page=100")
    if not unread:
        writing = [key for key in body if not key["read_only"]]
    thing, needs = "deploy keys", f"ruleset {', '.join(through)}; Req 6.71, register row M36"
    if unread:
        line("not read", thing, needs, unread)
    elif len(writing) == 1:
        line("ok", thing, needs, "GitHub holds one with write access")
    elif not writing:
        line("missing", thing, needs, "GitHub holds none with write access, asked is one",
             f"add it at {web}/settings/keys")
    else:
        line("missing", thing, needs, f"GitHub holds {len(writing)} with write access, asked is one",
             f"delete all but one at {web}/settings/keys")

# Private vulnerability reporting, from the record of check-governance.sh,
# the script beside this one: it is run once and its own lines are dropped.
with tempfile.TemporaryDirectory() as tmp:
    record_file = os.path.join(tmp, "governance.json")
    subprocess.run([os.path.join(here, "check-governance.sh"), os.path.join(root, ".github", "rulesets"),
                    repo, record_file], env=scripts_env,
                   stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    with open(record_file) as f:
        record = json.load(f)
thing, needs = "private vulnerability reporting", "Req 9.2, register row M15"
if record["reporting"]["enabled"] is True:
    line("ok", thing, needs, "it is on")
elif record["reporting"]["enabled"] is False:
    line("missing", thing, needs, "it is off", f"switch it on at {web}/settings/security_analysis")

# Each committed ruleset, from the same record: its entry there, by name.
entries = {entry["name"]: entry for entry in record["rulesets"]}
for path, ruleset in committed:
    entry = entries.get(ruleset["name"])
    thing, needs = f"ruleset {ruleset['name']}", f"{path}; Req 9.8, register row M15"
    if entry and entry["ok"] is True and entry["live_id"] is not None and not entry["differences"]:
        line("ok", thing, needs, "GitHub holds it as committed")
    elif entry and entry["differences"]:
        count = len(entry["differences"])
        named = "; ".join(f"{d['path']}: committed {worded(d['committed'])}, live {worded(d['live'])}"
                          for d in entry["differences"])
        line("missing", thing, needs, f"GitHub holds it with {count} difference{'s' if count > 1 else ''}: {named}",
             f"edit it at {web}/settings/rules")
    elif entry and entry["ok"] is False and not entry["differences"] and entry["live_id"] is None:
        # No live ruleset carries the name, or several do: none was compared.
        line("missing", thing, needs, "GitHub holds none or several active rulesets of this name",
             f"import the file or delete all but one at {web}/settings/rules")

# Each live ruleset the record lists as having no committed file.
for live in record["live_only"]:
    line("missing", f"ruleset {live['name']}", f"live, id {live['id']}; Req 9.8, register row M15",
         ".github/rulesets/ holds no file for it", f"commit its export or delete it at {web}/settings/rules")

# Public, only while release.public is true; the repository is the read
# sent above without a token. A 404 is what GitHub answers there for a
# repository it does not show, so it is a verdict for this line alone.
if switch("public") == "true":
    thing, needs = "public", "release.public: true; Req 2.21"
    if shown == 404:
        line("missing", thing, needs,
             f"GitHub shows no repository {repo} without a token, so it is private or the name is wrong",
             f"change it at {web}/settings")
    elif unshown:
        line("not read", thing, needs, unshown)
    elif repository["private"] is False:
        line("ok", thing, needs, "the repository is public")
    elif repository["private"] is True:
        line("missing", thing, needs, "GitHub says the repository is private", f"change it at {web}/settings")

# Issues, always, from the same read of the repository.
thing, needs = "issues", "Req 6.3: the rescan files each finding as an issue"
if unshown:
    line("not read", thing, needs, unshown)
elif repository["has_issues"] is True:
    line("ok", thing, needs, "they are on")
elif repository["has_issues"] is False:
    line("missing", thing, needs, "they are off", f"switch them on at {web}/settings")

# The page's source, only while release.page is true: asked is that GitHub
# builds the page from a workflow.
if switch("page") == "true":
    thing, needs = "the page's source", "release.page: true; Req 6.61, register row M23"
    if unshown:
        line("not read", thing, needs, unshown)
    elif repository["has_pages"] is False:
        # No page whose source could be asked: the page read is not sent.
        line("missing", thing, needs, 'GitHub holds no page, asked is "GitHub Actions"',
             f"set it at {web}/settings/pages")
    elif repository["has_pages"] is True:
        page, unread = get_with_token(f"repos/{repo}/pages")
        if unread:
            line("not read", thing, needs, unread)
        elif page["build_type"] == "workflow":
            line("ok", thing, needs, "GitHub Actions")
        elif page["build_type"] == "legacy":
            # Built from a branch: the line names the branch of the answer.
            branch = page["source"]["branch"]
            line("missing", thing, needs, f'GitHub builds it from the branch {branch}, asked is "GitHub Actions"',
                 f"set it at {web}/settings/pages")

# Dependabot alerts, always: GitHub answers this read with a status, 204
# while they are on and 404 while they are off, whatever the headers say.
# Any other answer is not the awaited one.
thing, needs = "Dependabot alerts", "Req 3.14"
status, _, unread = read_with_token(f"repos/{repo}/vulnerability-alerts", (204, 404))
if unread:
    line("not read", thing, needs, unread)
elif status == 204:
    line("ok", thing, needs, "they are on")
elif status == 404:
    line("missing", thing, needs, "they are off", f"switch them on at {web}/settings/security_analysis")

# The closing line, last: the lines above it counted by their state.
print("preflight: " + ", ".join(f"{states.count(state)} {state}" for state in ("ok", "missing", "not read")))

sys.exit(1 if "missing" in states else 2 if "not read" in states else 0)
PY
