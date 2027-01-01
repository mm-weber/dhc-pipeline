#!/usr/bin/env bash
# lint-workflow-policy.sh [root]: compare every workflow's schedule cron,
# workflow_dispatch inputs, top-level `env:` block, permissions blocks, each
# job's runner and environment and the secrets the workflow names against
# catalogue-policy.yaml's `workflows:` declarations and its top-level `runner`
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
# declaration. A declared variable is set in that one place: set again lower
# down it overrides the top-level value for its job or step in silence, and
# the declared value would be held equal and not used. So each declared name
# is looked for in every job's `env:` block and its container's, in every
# step's `env:` block, on every shell line (a step's and both defaults) and in
# every step's `run:` text, and each place found fails naming the job, or the
# job and the step. A `run:` text is read without its whole comment lines and
# searched for the name directly followed by `=` or `<<` and not preceded by
# a letter, a digit, an underscore, `$` or `{`: that finds an assignment
# before a command, an `export` and a line written to `$GITHUB_ENV` in either
# form, and passes a read, a comparison and a longer name that only contains
# the declared one; a line written to `$GITHUB_ENV` that names it as a word
# fails too. What the rule does not see: the lint reads workflow files only,
# so a script under `scripts/` that assigns the variable is outside it. And
# the search is of the text, not of the shell's grammar: a printed line that
# holds the name followed by `=` is refused too and has to be reworded (a
# comment line is not read), and a spelling that sets the variable without
# that shape (`read NAME`, `NAME+=`) is not found.
#
# Since task 21.5 (Req 7.10 as amended): a job's entry under
# `workflows.<file>.jobs` may hold a runner, `runs-on`, alone, for a job that
# runs elsewhere than the top-level `runner`. Such an entry asks for no
# permissions block; only an entry that names `permissions` asks the job for
# one. And a block on a job whose entry names no permissions fails, an empty
# one too: GitHub reads `permissions: {}` as no permissions, where the job
# would otherwise inherit its workflow's. A job whose entry names `runs-on`
# is held to it, equal as parsed YAML, as a permission is: `ubuntu-latest`
# and `[ubuntu-latest]` differ here, though GitHub reads both the same. Every
# other job, one without an entry or whose entry names permissions only, is
# held the same way to the top-level `runner`, so a change of that one line
# names every job still on the old runner until its line follows. A policy
# file without that line, or with it left without a value, fails once in an
# annotation of catalogue-policy.yaml naming the key, not once per job. A
# job that calls a reusable workflow (`uses:` at the job's level) has no
# runner of its own and is passed over, and an entry that declares one for
# it fails; a job with neither `runs-on` nor `uses:` fails as a job without
# a runner. The D3 direction holds for an entry too: one for a job the
# workflow does not carry fails, whatever it declares, and so does an entry
# that declares neither `runs-on` nor `permissions`.
#
# Since the steering amendment of 2026-12-16 (Req 7.10, #544, the owner's
# option A): a variable that steers a tool from outside the scripts, a
# `TRIVY_` or `XDG_` name, `HOME`, `BASH_ENV` or an exported shell function,
# fails wherever a workflow sets it unless the policy file declares it: in a
# job's, its container's or a step's `env:` block, in a container's
# `options` (`--env`, `-e`), on any `shell:` line, as a `NAME=` or
# `NAME<<` at a command start in a run text or a `bash -c` / `sh -c` string,
# on a line written to `$GITHUB_ENV` that names it, as a function exported in
# any spelling (`export -f`, `declare -fx`, `typeset -fx`, a
# `BASH_FUNC_<name>%%` value), and wherever `allexport` is turned on
# (`set -a`, `-o allexport`). Comment lines are not read. The lint reads
# text, not the shell's execution: what that cannot see is listed in the
# manual's scan gate, step 5 (docs/user-manual.md).
#
# Since F86 (Req 7.7): each option of rescan.yml's dispatch input `drill`,
# other than `none`, must have an entry under `triage.drills` in the policy
# file, which holds the substitute feed address the drill fetches. An option
# without one fails by name here, not only when someone dispatches it. The
# other direction holds too: an entry under `triage.drills` that the input
# does not offer as an option fails by name, because nobody can choose it on
# the run form and its address is never fetched. An entry named `none` fails
# by name too, although the input offers `none`: that option substitutes
# nothing, so it may hold no address. Only rescan.yml is held to this.
#
# Since F83 (Req 7.10): a permissions block written as one word, GitHub's
# read-all or write-all, in a workflow or in its declaration, is no map of
# scopes to compare, so it fails naming the workflow, the place and the word.
#
# Since task 32.2 (Req 7.10 as amended): a secret is kept by GitHub and
# stands in no file, so the secrets of the repository that a workflow's jobs
# name are a declared list, `workflows.<file>.secrets`. A job names a secret
# where a text of its parsed YAML, a value at any depth, holds `secrets.NAME`
# inside a `${{ }}` expression, or the index form, `secrets['NAME']` and
# `secrets["NAME"]`, the word `secrets` in any spelling of case. The value
# of an `if:` key, on the job or on a step, is searched whole: GitHub reads
# an `if:` value as an expression without braces, so a name written there is
# held to the declaration too. A comment is no YAML and names none, and
# neither do the words of a text outside an expression, where GitHub reads
# no secret. GitHub reads a secret's name without regard to case, so a name
# is folded to capitals where it is read and a declared name before it is
# compared: `secrets.deploy_key` and `secrets.DEPLOY_KEY` are one secret,
# give one line, and are printed in capitals, the form the policy file
# writes. `GITHUB_TOKEN` is GitHub's own token, made for each run, and is
# never asked for, in any spelling. Each other secret that a job names and
# the list lacks fails, naming the workflow, the job and the secret. A job
# with an `environment:` key, whatever the key holds, has the secrets it
# names declared as its environment's, at the job's own entry and not in this
# list, under `workflows.<file>.jobs.<job>.secrets`: each one that entry
# lacks fails, naming the workflow, the job and the secret. Where the
# workflow's list holds such a name, that one line says so and names both
# keys, and the list's own line for a name nobody reads is not printed beside
# it: the name stands in the wrong place, it is not left behind. What a job
# with that key names never counts as a read of the workflow's list. The
# other direction holds for that list too: a name it holds that no job
# without that key names, and no text outside the jobs, fails, naming the
# workflow and the secret, one line for each name. The list tells whoever
# copies the repository which secrets to set, and a name left in it after its
# last read asks for a secret that nothing uses. An entry's list is held the
# same way: a name it holds that its job does not name fails, naming the
# workflow, the job, the secret and the list's key, one line for each name.
# And an entry that holds `secrets` for a job without an `environment:` key
# fails once, whatever the list holds: an entry's secrets are those of the
# environment its job names, so that list belongs to no environment, and such
# a job has its secrets in the workflow's list.
# A text of the workflow outside its `jobs` key is read as a job's texts
# are: the top-level `env:` block, `run-name:`, `concurrency:` and whatever
# else stands there. A secret named there belongs to no job, so it is held
# to the workflow's list: one the list lacks fails, naming the workflow and
# the secret and no job, and such a read counts as a read of that list, so
# its name is not one left behind.
# A read that names no secret fails whatever is declared: the whole context,
# as `toJSON(secrets)`, an index made while the job runs, as
# `secrets[format('{0}_KEY', matrix.target)]`, a filter, `secrets.*`, an
# index left empty, and every other place where the word `secrets` stands
# in an expression without one of the named forms behind it. No list can
# hold what such a read takes, so its line names the workflow, the job, or
# no job for a read outside the jobs, and the expression as written, and an
# expression that stands twice in a job gives one line. No name is made out
# of such a read and it counts for no list. A job that calls another
# workflow and hands it every secret, `secrets: inherit` in place of a map
# of names, fails the same way, with or without an entry. A text between
# single quotes in an expression is a text and no read: neither the word nor
# a name is taken from inside it, so
# `contains(github.event.head_commit.message, 'secrets')` passes.
# An expression ends where GitHub's runner ends it, at the first `}}`
# outside a text between single quotes, so a read behind a `}}` that such a
# text holds, as in `${{ format('{{0}} is {0}', secrets.NAME) }}`, is a
# read, and an expression that is never closed is read to the end of the
# YAML text it stands in.
# An environment is GitHub's named place for a job's secrets and rules.
# GitHub keeps it as it keeps a secret, so the environment a job names is a
# declared value too, `workflows.<file>.jobs.<job>.environment`. A job names
# one as `environment: <name>` or as a map with `name:`, and the name is
# taken from either form. A job that names one fails, naming the workflow,
# the job and the environment, where its entry declares no environment or
# it has no entry. So an environment is a third thing an entry may declare,
# and may be all it declares: the entry that fails as declaring nothing is
# now one with none of `runs-on`, `permissions` and `environment`. The name
# a job names is held equal to its entry's, as written, as a runner is: a
# name that differs fails with one line that holds both, and never the map
# the job's name stood in. The other direction holds too: an entry that
# declares an environment for a job without an `environment:` key fails,
# naming the job and the declared name, since it tells whoever copies the
# repository to create an environment that nothing uses.
# An environment the lint cannot name fails whatever is declared, with one
# line of its own that names the workflow and the job, and none of the
# comparisons above is printed beside it. One such is a name that holds an
# expression, `environment: ${{ inputs.target }}` or the same under `name:`
# in a map: which environment the job runs in is decided when it runs, so
# no declaration can say it, not even one that repeats the expression letter
# for letter. The others give no name at all: an `environment:` key without
# a value, a map without a `name:` or with an empty one, a value that is no
# text. An expression elsewhere in the map, as in its `url:`, changes
# nothing.
#
# Since task 37.2 (Req 7.44): a job that checks this repository out and, in a
# later step, runs one of its scripts has `scripts/setup-tools.sh`, and
# nothing else, as the run text of the step directly after its first
# checkout, so the script runs with the pinned tools and not with those the
# runner image brings. A job without that step fails once, naming the
# workflow and the job. That step may be skipped by no condition but
# `${{ !cancelled() && steps.checkout.outcome != 'failure' }}`, the one
# scripts/lint-validate-steps.sh requires, and may not fail unseen: another
# `if:`, or a `continue-on-error` other than a literal false, fails naming
# the workflow, the job and the key. A script is run where a run text,
# without its whole comment lines, holds a path `scripts/<name>.sh` or
# `scripts/<name>.py`, in whatever form. The search is of the
# text, so a mere mention, as in an `echo`, counts as a run too. Not judged:
# a job with a runner label that ends in `-arm`, a job without a checkout and
# a job that runs no script.
#
# YAML via python3 + PyYAML (the lint-accepted-risk.sh precedent; installed by
# scripts/setup-tools.sh in each job, present in the devcontainer).
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
ROOT="${ROOT%/}"

python3 - "$ROOT" <<'PY'
import glob, os, re, sys, yaml

root = sys.argv[1]
policy_path = os.path.join(root, "catalogue-policy.yaml")
if not os.path.isfile(policy_path):
    print(f"lint-workflow-policy: no catalogue-policy.yaml under {root}", file=sys.stderr)
    sys.exit(1)
policy = yaml.safe_load(open(policy_path)) or {}
declared = policy.get("workflows") or {}
default_runner = policy.get("runner")

failures = 0
def err(wf, msg, req="Req 7.10"):
    global failures
    print(f"::error file=.github/workflows/{wf}::lint-workflow-policy: {wf}: {msg} ({req})")
    failures += 1

# The top-level `runner` (task 21.5, Req 7.10 as amended) is the runner of
# every job without one of its own declared. A policy file without it, or
# with the key left without a value, holds none of those jobs to anything.
# The fault is one missing line of the policy file, so it is named once and
# there, not at each job. The schema refuses such a file first in validate,
# but this lint runs alone too.
if default_runner is None:
    print("::error file=catalogue-policy.yaml::lint-workflow-policy: catalogue-policy.yaml declares no top-level runner, so no job without a runner of its own declared is held to one (Req 7.10)")
    failures += 1

# The secrets a workflow names (task 32.2, Req 7.10 as amended). GitHub reads
# a secret inside an expression and nowhere else, so each text of the parsed
# YAML, a job's or one outside the jobs, is searched `${{ }}` by `${{ }}` and,
# but for the one value named below, never as a whole: a text may hold an
# expression and, outside it, words that only look like a secret's name. The
# parser has dropped every comment before this reads anything. A name stands
# behind `secrets.`, and that word is not the tail of a longer one or a field
# of another value (`steps.x.outputs.secrets.NAME`).
# A read is written in more forms than that one, and each is a read here:
# the index form, `secrets['NAME']` and `secrets["NAME"]`, with or without
# blanks inside the brackets, and the word `secrets` in any spelling of
# case, as `SECRETS.NAME`. Each has to be read for its name: an index form
# the scan did not know would fail as a read without a name (below) and its
# secret could be declared nowhere, and a spelling of the word it did not
# know would pass unseen.
# One value is searched whole and not expression by expression, the value of
# an `if:` key, on the job or on a step: GitHub reads an `if:` value as an
# expression without braces, so a name written there is held to the
# declaration like any other. Whether GitHub lets an `if:` read a secret is
# not judged here, and holding the name is the safe side either way. The
# value of every other key stays unread outside its braces.
# GitHub reads a secret's name without regard to case, so `secrets.deploy_key`
# and `secrets.DEPLOY_KEY` are one secret. Each name is therefore folded to
# capitals, the form the policy file writes, here where it is read and
# before the spellings are counted: two spellings in one job are one name
# and one line. A declared name goes through the same fold before it is
# compared, so the lint run alone does not rest on the schema having refused
# a name in lower case first.
# Not every read has a name. `toJSON(secrets)` hands over the whole context,
# `secrets[format('{0}_KEY', matrix.target)]` takes the one whose name is
# made while the job runs, `secrets.*` takes each of them, and an index left
# empty names nothing. So the word `secrets` in an expression, wherever it
# is not followed by one of the named forms, is a read without a name. No
# name is made out of it: a function's name or the written index taken for
# one would ask for a secret that does not exist. What it gives is the
# expression it stands in, as written and drawn onto one line, for the error
# to quote, since no declaration can list what such a read takes.
# One scan takes all of this from an expression, from left to right. A text
# in an expression stands between single quotes, and the scan passes over it
# whole: `contains(x, 'secrets')` holds the word and reads nothing, so
# neither the word nor a name is taken from inside the quotes. A quote
# inside a text is written twice, which the scan sees as two texts side by
# side and passes over just the same.
# Where an expression ends is the runner's rule (actions/runner,
# TemplateReader.cs): behind `${{` a single quote opens a quoted text and
# the next one closes it, and the first `}}` outside a quoted text ends the
# expression. A `}}` inside one does not: `{{` and `}}` are how `format()`
# writes a literal brace, so in
# `${{ format('{{0}} is {0}', secrets.NAME) }}` the read stands behind a
# `}}` and is a read all the same. The pattern goes by the quotes, as the
# runner does, and never counts `{{` against `}}`: a quoted text may hold
# either in any number. Nor does it ever take a quote for a plain
# character, so no second try at the same text can end the expression at a
# `}}` inside a quoted text. An expression that is never closed, for want
# of a `}}` outside a quoted text or of a quote's partner, runs to the end
# of the YAML text it stands in, and all of that is read. GitHub refuses
# such a file, and here a read behind the fault is not passed over in
# silence.
expression = re.compile(r"\$\{\{((?:'[^']*(?:'|\Z)|[^'])*?)(?:\}\}|\Z)")
secret_read = re.compile(r"""'[^']*'|(?<![\w.-])secrets(?![\w-])(?:\.([A-Za-z_][A-Za-z0-9_-]*)|\s*\[\s*(?:'([^']+)'|"([^"]+)")\s*\])?""", re.I)
def fold(name):
    return str(name).upper()
def texts(node, whole=False):
    # Each text of the node with a mark: true for the value of an `if:` key,
    # which is an expression as a whole.
    if isinstance(node, str):
        yield node, whole
    elif isinstance(node, dict):
        for key, value in node.items():
            yield from texts(value, key == "if")
    elif isinstance(node, list):
        for value in node:
            yield from texts(value)
def secret_reads(node):
    # Each read of the node as a pair: its name, folded, or None for a read
    # without a name, and the expression it stands in, drawn onto one line
    # because an error is one line. A match that begins with a quote is a
    # text of the expression and no read.
    for text, whole in texts(node):
        for code in [text] if whole else expression.findall(text):
            for m in secret_read.finditer(code):
                if not m.group(0).startswith("'"):
                    name = fold(m.group(m.lastindex)) if m.lastindex else None
                    yield name, " ".join(code.split())
def secrets_named(node):
    return list(dict.fromkeys(name for name, _ in secret_reads(node) if name is not None))
def secrets_unnamed(node):
    # The expressions that hold a read without a name, each one once.
    return list(dict.fromkeys(code for name, code in secret_reads(node) if name is None))

# A path to a script of this repository in a run text (task 37.2, Req 7.44).
repo_script = re.compile(r"(?<![\w-])scripts/[\w.-]+\.(?:sh|py)(?!\w)")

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
    if not isinstance(on, dict): # one trigger, or a list of them
        on = dict.fromkeys([on] if isinstance(on, str) else on)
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

    # Drill substitutes (F86, Req 7.7): an option of rescan.yml's drill input
    # other than none fetches the address triage.drills holds for it, and an
    # entry there that the input does not offer can never be chosen. The
    # option none substitutes nothing, so an entry of that name is refused.
    if wf == "rescan.yml":
        drills = (policy.get("triage") or {}).get("drills") or {}
        options = (inputs.get("drill") or {}).get("options") or []
        for option in options:
            if option != "none" and option not in drills:
                err(wf, f"drill option '{option}' has no entry under triage.drills in catalogue-policy.yaml, so it has no substitute address to fetch", "F86, Req 7.7")
        for entry in drills:
            if entry == "none":
                err(wf, "drill entry 'none' under triage.drills in catalogue-policy.yaml is not allowed, because the option none substitutes nothing and so has no substitute address", "F86, Req 7.7")
            elif entry not in options:
                err(wf, f"drill entry '{entry}' under triage.drills in catalogue-policy.yaml is not an option of the drill input, so its address is never fetched", "F86, Req 7.7")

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

    # A variable that steers a tool from outside the scripts (a TRIVY_ or XDG_
    # name, HOME, BASH_ENV, an exported shell function's BASH_FUNC_ name) is set
    # only where the policy file declares it, the top-level block (Req 7.10 as
    # widened in #544, the owner's answer of 2026-12-16). Measured on Trivy
    # 0.77.0 offline (second review of #536, finding 3): XDG_CACHE_HOME pointing
    # at an empty database dated to need no update until 2099 gave a scan of 0
    # findings against 22, and Trivy logged no warning. Read here: a job's, its
    # container's and a step's env block, and a step's run text and shell line.
    # In a text, a NAME= or NAME<< counts where it sets the step's environment:
    # as a command's leading assignment word (at a line's start or after `;`,
    # `&`, `|`, `(`, `{`, a backquote, `then`, `do` or `else`, maybe after
    # other assignment words) or after export, declare, typeset, readonly, local
    # or env. So `export HOME=` and `HOME=/x trivy` fail, while `echo
    # "HOME=$HOME"`, `docker run -e HOME=/x` and a line written to another file
    # pass (the review of #545, F02, F03, F05); a line written to the
    # environment file is read below. A declared name set there fails below as
    # set again.
    steers = re.compile(r"TRIVY_|XDG_|BASH_FUNC_|(?:HOME|BASH_ENV)$")
    shell_c = re.compile(r"""(?<![\w-])(?:ba)?sh(?:[ \t]+[-+]\w+)*?[ \t]+-\w*c\w*[ \t]+(?:'([^']*)'|"([^"]*)")""")
    def code_of(text):
        return "\n".join(l for l in text.splitlines() if not l.lstrip().startswith("#"))
    # An exported shell function steers every bash the step starts, each script
    # included: bash runs it in place of the command of that name. Bash exports
    # one in more spellings than `export -f` (the review of #545, probes P20 to
    # P26): -f and -x in any order or in separate words for export, declare and
    # typeset, with `--` or quotes before the name; and a BASH_FUNC_<name>%%
    # variable written anywhere in the run text.
    fn_name = r"[A-Za-z_][\w.:-]*"
    exporter = re.compile(r"(?<![\w-])(export|declare|typeset)((?:[ \t]+[^\s;&|#]+)+)")
    fn_def = re.compile(rf"\bfunction[ \t]+({fn_name})|(?<![\w.:-])({fn_name})[ \t]*\([ \t]*\)")
    fn_var = re.compile(rf"BASH_FUNC_({fn_name})%%(?:=|<<)")
    # Allexport (`set -a`, `set -o allexport`, `bash -a`, `bash -o allexport`)
    # exports every variable and function set after it, a plain `read`
    # included (probes P12, P06), so it is refused itself wherever it is turned
    # on, in a run text or on a shell line (the owner's option A of
    # 2026-12-16). One error per place, naming the functions defined after it.
    set_or_bash = re.compile(r"(?<![\w-])(?:set|bash)((?:[ \t]+[^\s;&|#]+)*)")
    def turns_allexport(words):
        # Options only, up to the first word that is none (a script, a command).
        i = 0
        while i < len(words) and words[i] != "--" and words[i][:1] in ("-", "+"):
            w = words[i]
            if w[0] == "-" and not w.startswith("--"):
                if "a" in w[1:] or (w.endswith("o") and words[i + 1:i + 2] == ["allexport"]):
                    return True
            i += 2 if w.endswith("o") and not w.startswith("--") else 1
        return False
    def allexport_error(where, text, kind, run):
        on = next((m.start() for m in set_or_bash.finditer(text) if turns_allexport(m.group(1).split())), None) if isinstance(text, str) else None
        if on is not None:
            fns = list(dict.fromkeys(a or b for a, b in fn_def.findall(run[on:] if text is run else run)))
            named = f", here the function(s) {', '.join(repr(f) for f in fns)}" if fns else ""
            err(wf, f"{where} turns allexport on {kind}, which exports every variable and function set after it, a plain read included{named}")
    def exported_functions(run):
        found = {}
        for m in exporter.finditer(run):
            flags, names, opts = "", [], True
            for w in m.group(2).split():
                if opts and w == "--":
                    opts = False
                elif opts and w[:1] in ("-", "+"):
                    flags += w[1:] if w[0] == "-" else ""
                else:
                    opts = False
                    names.append(w.strip("\"'"))
            if "f" in flags and "n" not in flags and (m.group(1) == "export" or "x" in flags):
                for n in names:
                    if re.fullmatch(fn_name, n):
                        found.setdefault(n, f"with {m.group(1)} in its run text")
        for n in fn_var.findall(run):
            found.setdefault(n, f"as BASH_FUNC_{n}%% in its run text")
        return found
    # A line whose output goes to the environment file sets what it prints
    # there, however it prints it (printf's arguments, the NAME<<DELIMITER
    # form; the review of #545, probes P08, P09), so a steering name anywhere
    # on it, not after `$` or `{`, is refused; a `{ ...; } >> "$GITHUB_ENV"`
    # block counts whole. E2E_KUBECONFIG=$HOME/... only reads HOME and passes.
    to_env_file = re.compile(r"""\d?>>?[ \t]*["']?\$\{?GITHUB_ENV\b""")
    steer_word = re.compile(r"(?<![A-Za-z0-9_${])((?:TRIVY_|XDG_|BASH_FUNC_)\w*|HOME|BASH_ENV)(?![A-Za-z0-9_])")
    def env_file_text(run):
        lines, out = run.splitlines(), []
        for i, line in enumerate(lines):
            if to_env_file.search(line):
                start = i
                if line.lstrip().startswith("}"):
                    while start > 0 and not lines[start].lstrip().startswith("{"):
                        start -= 1
                out.extend(lines[start:i + 1])
        return "\n".join(out)
    # A container's options go to docker create: --env NAME=, --env=NAME= or
    # -e NAME= there sets the variable as the container's env block does.
    options_env = re.compile(r"""(?:^|\s)(?:--env(?:=|\s+)|-e\s+)["']?([A-Za-z_]\w*)=""")
    cmd_start = re.compile(r"(?m)(?:^|[;&|({`]|\b(?:then|do|else)\b)[ \t]*")
    lead_word = re.compile(r"""(?:(?:export|readonly|declare|typeset|local|env)\b|[-+]\w+|([A-Za-z_]\w*)(=|<<)(?:"[^"\n]*"|'[^'\n]*'|[^\s;&|]*))[ \t]*""")
    def steer_settings(text):
        # (name, op) of each steering name a command's leading words set.
        found = []
        for m in cmd_start.finditer(text):
            pos = m.end()
            while (w := lead_word.match(text, pos)) and w.end() > pos:
                if w.group(1) and steers.match(w.group(1)):
                    found.append((w.group(1), w.group(2)))
                pos = w.end()
        return found
    # A shell line starts every run step it covers, so `env NAME=value bash {0}`
    # sets the variable for all of them; searched as a run text is. `bash {0}`
    # sets nothing.
    def shell_steers(where, shell):
        if isinstance(shell, str):
            for name in dict.fromkeys(n for n, _ in steer_settings(shell)):
                if name not in decl_env:
                    err(wf, f"{where} sets '{name}' on its shell line, a variable that steers a tool from outside the scripts, and workflows.{wf}.env does not declare it")
    def default_shell(node):
        run = node["defaults"].get("run") if isinstance(node.get("defaults"), dict) else None
        return run.get("shell") if isinstance(run, dict) else None
    shell_steers("the workflow's default run", default_shell(doc))
    allexport_error("the workflow's default run", default_shell(doc), "in its shell line", "")
    for job, spec in (doc.get("jobs") or {}).items():
        if not isinstance(spec, dict):
            continue
        shell_steers(f"job '{job}' default run", default_shell(spec))
        allexport_error(f"job '{job}' default run", default_shell(spec), "in its shell line", "")
        for name in spec["env"] if isinstance(spec.get("env"), dict) else []:
            if steers.match(str(name)) and name not in decl_env:
                err(wf, f"job '{job}' sets '{name}' in its env block, a variable that steers a tool from outside the scripts, and workflows.{wf}.env does not declare it")
        container = spec.get("container")
        for name in container["env"] if isinstance(container, dict) and isinstance(container.get("env"), dict) else []:
            if steers.match(str(name)) and name not in decl_env:
                err(wf, f"job '{job}' sets '{name}' in its container's env block, a variable that steers a tool from outside the scripts, and workflows.{wf}.env does not declare it")
        for name in dict.fromkeys(options_env.findall(container["options"]) if isinstance(container, dict) and isinstance(container.get("options"), str) else []):
            if steers.match(name) and name not in decl_env:
                err(wf, f"job '{job}' sets '{name}' in its container's options, a variable that steers a tool from outside the scripts, and workflows.{wf}.env does not declare it")
        steps = spec.get("steps")
        for pos, step in enumerate(steps if isinstance(steps, list) else [], 1):
            if not isinstance(step, dict):
                continue
            place = f"job '{job}' step '{step['name']}'" if step.get("name") else f"job '{job}' step {pos}"
            shell_steers(place, step.get("shell"))
            for name in step["env"] if isinstance(step.get("env"), dict) else []:
                if steers.match(str(name)) and name not in decl_env:
                    err(wf, f"{place} sets '{name}' in its env block, a variable that steers a tool from outside the scripts, and workflows.{wf}.env does not declare it")
            # A whole comment line (first non-blank character `#`) is not
            # code and sets nothing, so the rules below read the run text
            # without them (the review of #545, F01 and F04). The command string
            # of bash -c or sh -c is a script of its own, so it is read as run
            # text too, as if it stood on lines of its own.
            run = code_of(step["run"]) if isinstance(step.get("run"), str) else ""
            run += "".join("\n" + (a or b) for a, b in shell_c.findall(run))
            for name, op in dict.fromkeys(steer_settings(run)):
                if name not in decl_env:
                    err(wf, f"{place} sets '{name}' in its run text (it holds '{name}{op}'), a variable that steers a tool from outside the scripts, and workflows.{wf}.env does not declare it")
            allexport_error(place, step.get("shell"), "in its shell line", run)
            allexport_error(place, run, "in its run text", run)
            exported = exported_functions(run) if run else {}
            for fn, how in exported.items():
                err(wf, f"{place} exports shell function '{fn}' ({how}), which every bash the step starts runs in place of the command '{fn}'")
            # Named once per step: a name reported above is not repeated.
            said = {n for n, _ in steer_settings(run)} | {f"BASH_FUNC_{fn}" for fn in exported}
            for name in dict.fromkeys(steer_word.findall(env_file_text(run))):
                if name not in decl_env and name not in said:
                    err(wf, f"{place} writes '{name}' to the environment file in its run text, a variable that steers a tool from outside the scripts, and workflows.{wf}.env does not declare it")

    # A declared variable is set in one place, the top-level block (task
    # 21.3, Req 7.10 as amended). Set again below it, in a job's, its
    # container's or a step's `env:` block, on a shell line (a step's or a
    # default) or in a step's run text, it overrides the top-level value from
    # there on in silence: the comparison above would hold the declared value
    # equal and the job would not use it. The same value set again fails too,
    # since the next edit of either place would part the two. A text is read
    # as the steering rule reads it (#544, the owner's option A of
    # 2026-12-16): a run text without its whole comment lines; the name
    # directly followed by `=` or `<<`, not preceded by a character that makes
    # it a read (`$`, `{`) or the tail of a longer name; and a line written to
    # the environment file that names it as a word. A printed line of that
    # shape is refused too; `read NAME` and `NAME+=` are not found. A script
    # that a step calls is not read. A job or a step that is no map, and an
    # `env:`, a `run:` or a shell of another type, set nothing the lint could
    # name and are passed over.
    for name in decl_env:
        assigned = re.compile(r"(?<![A-Za-z0-9_${])" + re.escape(str(name)) + "(?:=|<<)")
        named = re.compile(r"(?<![A-Za-z0-9_${])" + re.escape(str(name)) + r"(?![A-Za-z0-9_])")
        why = f"below the top-level env block, where it overrides the value declared under workflows.{wf}.env"
        def shell_again(where, shell):
            if isinstance(shell, str) and assigned.search(shell):
                err(wf, f"{where} sets env variable '{name}' again on its shell line, {why}")
        shell_again("the workflow's default run", default_shell(doc))
        for job, spec in (doc.get("jobs") or {}).items():
            if not isinstance(spec, dict):
                continue
            if isinstance(spec.get("env"), dict) and name in spec["env"]:
                err(wf, f"job '{job}' sets env variable '{name}' again in its env block, {why}")
            container = spec.get("container")
            if isinstance(container, dict) and isinstance(container.get("env"), dict) and name in container["env"]:
                err(wf, f"job '{job}' sets env variable '{name}' again in its container's env block, {why}")
            shell_again(f"job '{job}' default run", default_shell(spec))
            steps = spec.get("steps")
            for pos, step in enumerate(steps if isinstance(steps, list) else [], 1):
                if not isinstance(step, dict):
                    continue
                # A step is named by its `name:` when it has one, by its
                # position in the job, counted from 1, when it has none.
                place = f"job '{job}' step '{step['name']}'" if step.get("name") else f"job '{job}' step {pos}"
                if isinstance(step.get("env"), dict) and name in step["env"]:
                    err(wf, f"{place} sets env variable '{name}' again in its env block, {why}")
                shell_again(place, step.get("shell"))
                run = code_of(step["run"]) if isinstance(step.get("run"), str) else ""
                hit = assigned.search(run)
                if hit:
                    err(wf, f"{place} sets env variable '{name}' again in its run text (it holds '{hit.group(0)}'), {why}")
                elif named.search(env_file_text(run)):
                    err(wf, f"{place} writes env variable '{name}' again to the environment file in its run text, {why}")

    def diff_perms(where, actual, wanted):
        actual = actual or {}
        wanted = wanted or {}
        # A block written as one word holds no scopes to compare.
        words = [(side, v) for side, v in (("workflow says", actual), ("declared", wanted)) if not isinstance(v, dict)]
        for side, v in words:
            err(wf, f"{where} permissions must be a map of scopes: {side} {v!r}")
        if words:
            return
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
        # Since task 21.5 an entry may hold a runner alone. A block on its job
        # fails by name, an empty one too: GitHub reads `{}` as no permissions,
        # where the job would otherwise inherit its workflow's.
        entry = decl_jobs.get(job)
        if not isinstance(entry, dict) or "permissions" not in entry:
            err(wf, f"job '{job}' carries an explicit permissions block that its declaration does not name")
            continue
        diff_perms(f"job '{job}'", spec.get("permissions"), (decl_jobs.get(job) or {}).get("permissions"))
    # The D3 direction for a job, one walk over the declared entries (task
    # 21.5, Req 7.10 as amended). An entry for a job the workflow does not
    # carry fails once, whatever it declares: a job renamed or removed leaves
    # its runner or permissions behind, and a reader would take them for a
    # rule in force. An entry that declares none of `runs-on`, `permissions`
    # and `environment` fails too: the schema admits `{}` since task 21.5, and
    # an entry that declares nothing reads as if it held the job to something.
    # The environment is the third of them since task 32.2: a job that names
    # one needs an entry for it, and may need it for nothing else.
    # An entry that names permissions asks the job for a block. Since task
    # 21.5 an entry may hold a runner alone, for a job that runs elsewhere
    # than the top-level `runner`, and then asks for none: the job inherits
    # its workflow's permissions.
    jobs = doc.get("jobs") or {}
    for job, entry in decl_jobs.items():
        if job not in jobs:
            err(wf, f"declares job '{job}' in catalogue-policy.yaml under workflows.{wf}.jobs, but the workflow carries no such job")
            continue
        if isinstance(entry, dict) and "runs-on" not in entry and "permissions" not in entry and "environment" not in entry:
            err(wf, f"job '{job}' has an entry under workflows.{wf}.jobs that declares none of a runner, permissions and an environment")
            continue
        if not isinstance(entry, dict) or "permissions" not in entry:
            continue
        spec = jobs[job]
        if not isinstance(spec, dict) or "permissions" not in spec:
            err(wf, f"declared job '{job}' permissions are not present in the workflow")

    # Runners (task 21.5, Req 7.10 as amended): GitHub reads a job's
    # `runs-on:` as written, like a cron, so each job is held to the runner
    # declared for it, equal as parsed YAML, the rule a permission is held
    # to. That runner is its entry's `runs-on` where the entry names one, and
    # the top-level `runner` otherwise: a job without an entry, or whose entry
    # names permissions only. A policy file without a top-level `runner` skips
    # that second comparison: it fails once, naming the key, before the walk
    # over the workflows. A job that calls a reusable workflow, `uses:` at the
    # job's level, has no runner of its own: GitHub refuses `runs-on` beside
    # it, and the called workflow's jobs are held in their own file. So it is
    # passed over, and an entry that declares a runner for it fails, as it
    # holds the job to nothing. A job with neither `runs-on` nor `uses:` is
    # one GitHub refuses to run, and fails as a job without a runner. An
    # entry for a job the workflow does not carry fails in the walk over the
    # declared entries above.
    for job, spec in (doc.get("jobs") or {}).items():
        if not isinstance(spec, dict):
            continue
        entry = decl_jobs.get(job)
        if "runs-on" not in spec:
            if "uses" not in spec:
                err(wf, f"job '{job}' has neither runs-on nor uses, so GitHub would not run it")
            elif isinstance(entry, dict) and "runs-on" in entry:
                err(wf, f"job '{job}' calls a reusable workflow and has no runner of its own, but workflows.{wf}.jobs.{job}.runs-on declares one")
            continue
        if isinstance(entry, dict) and "runs-on" in entry:
            if spec["runs-on"] != entry["runs-on"]:
                err(wf, f"job '{job}' runs-on differs from its declaration in workflows.{wf}.jobs.{job}.runs-on: workflow says {spec['runs-on']!r}, declared {entry['runs-on']!r}")
        elif default_runner is not None and spec["runs-on"] != default_runner:
            err(wf, f"job '{job}' runs-on differs from the top-level runner in catalogue-policy.yaml: workflow says {spec['runs-on']!r}, declared {default_runner!r}")

    # The approval job (task 34.14, Req 3.18). pull_request_target starts a
    # job with main's rights and secrets beside a change nobody has looked at,
    # so one workflow may start by it. There each job runs for the login the
    # policy file declares alone, and the pull request is fetched by
    # scripts/judge-renovate.sh, as data, and by no step.
    if "pull_request_target" in on:
        if wf != "renovate-approve.yml":
            err(wf, "starts by pull_request_target, which gives its jobs main's rights beside a stranger's change; renovate-approve.yml alone may", "Req 3.18")
        else:
            login = (policy.get("renovate") or {}).get("login")
            condition = f"github.event.pull_request.user.login == '{login}'"
            for job, spec in jobs.items():
                if spec.get("if") != condition:
                    err(wf, f"job '{job}' does not run under the condition {condition}, the login catalogue-policy.yaml declares at renovate.login", "Req 3.18")
                for step in spec.get("steps") or []:
                    # GitHub reads an action's name and its inputs in any case.
                    inputs = {str(name).lower() for name in step.get("with") or {}}
                    if str(step.get("uses")).lower().startswith("actions/checkout@") and {"ref", "repository"} & inputs:
                        err(wf, f"job '{job}' has a checkout with a ref or a repository of its own; it takes main and nothing else", "Req 3.18")
                    command = str(step.get("run")).replace("\\\n", " ")
                    if re.search(r"\bgit\b.*\b(fetch|pull|clone|checkout|switch)\b|\bgh\s+pr\s+(checkout|diff)\b", command):
                        err(wf, f"job '{job}' fetches in a step; the pull request is data for scripts/judge-renovate.sh alone", "Req 3.18")

    # Environments (task 32.2, Req 7.10 as amended): an environment is
    # GitHub's named place for a job's secrets and rules. GitHub keeps it and
    # no file holds it, as with a secret, so whoever copies this repository
    # reads in the policy file which ones to create. A job that names one
    # must therefore have an entry under `workflows.<file>.jobs` that
    # declares an environment, and fails by name where the entry declares
    # none or the job has no entry. GitHub takes the name in two forms, the
    # text `environment: <name>` and a map with `name:` (beside a `url:`),
    # and it is read from either.
    # The name is held equal to the entry's, as written, the rule a runner
    # is held to: an entry that declares another name tells a copy to create
    # the wrong environment. One line for a difference, holding both names;
    # the job's side is the name alone, never the map it stood in. And the
    # D3 direction: an entry that declares an environment for a job without
    # an `environment:` key fails too, as it tells a copy to create one that
    # nothing uses.
    # A declaration can repeat a name only where the name is written out. One
    # that holds an expression, as a plain value or under `name:`, is settled
    # when the job runs: an entry could repeat the expression letter for
    # letter and still not say where the job runs. So it fails before any
    # comparison, whatever is declared, quoting what was written. And an
    # `environment:` key that gives no name fails with a line of its own:
    # one that stands without a value, a map without a `name:` or with an
    # empty one, a value that is no text. That line too stands whatever is
    # declared, and with nothing declared: the fault is in the workflow, and
    # the line for an entry's environment that no job names would send the
    # reader to the policy file. Each of these forms gives its one line and
    # no comparison beside it. Only the name is looked at: an expression in
    # the map's `url:` is no part of where the job runs. The secrets rules
    # below ask for the key alone, so such a job's secrets are still held to
    # its entry.
    for job, spec in (doc.get("jobs") or {}).items():
        if not isinstance(spec, dict):
            continue
        environment = spec.get("environment")
        if isinstance(environment, dict):
            environment = environment.get("name")
        entry = decl_jobs.get(job)
        declares = isinstance(entry, dict) and "environment" in entry
        if isinstance(environment, str) and environment:
            if "${{" in environment:
                err(wf, f"job '{job}' names its environment by an expression, {environment!r}: which environment the job runs in is decided when it runs, so no declaration can say it, and the name is to be written out")
            elif not declares:
                err(wf, f"job '{job}' names environment '{environment}', which is not declared under workflows.{wf}.jobs.{job}.environment")
            elif entry["environment"] != environment:
                err(wf, f"job '{job}' environment differs from its declaration in workflows.{wf}.jobs.{job}.environment: workflow says {environment!r}, declared {entry['environment']!r}")
        elif "environment" in spec:
            written = "no value" if spec["environment"] is None else repr(spec["environment"])
            err(wf, f"job '{job}' has an environment key that holds no plain name, so no declaration can say which environment the job runs in: workflow says {written}")
        elif declares:
            err(wf, f"job '{job}' names no environment, but workflows.{wf}.jobs.{job}.environment in catalogue-policy.yaml declares {entry['environment']!r}")

    # Secrets (task 32.2, Req 7.10 as amended): GitHub keeps a secret and no
    # file holds it, so whoever copies this repository reads in the policy
    # file which ones to set. Each secret of the repository that a job names
    # must therefore be listed under `workflows.<file>.secrets`, and one the
    # list lacks fails once per job, naming the job and the secret.
    # GITHUB_TOKEN is GitHub's own token, made for each run: nobody sets it,
    # so it is never asked for, in any spelling: the names a job names arrive
    # here folded to capitals, and the declared ones are folded as they are
    # taken from the policy file. An absent list and a null or empty one all
    # read as no secrets declared.
    # A job with an `environment:` key has the secrets it names declared with
    # that environment, at its own entry and not in the workflow's list,
    # under `workflows.<file>.jobs.<job>.secrets`: a copy of the repository
    # reads there that the secret is to be set in the environment. So each
    # one that entry lacks fails, naming the job and the secret, and what
    # such a job names never counts as a read of the workflow's list. Where
    # the workflow's list holds the name, the line says that and names both
    # keys, and the name is kept out of the walk over the list below: one
    # line moved is one fault, and a second line calling the name unread
    # would send the reader to two.
    # The D3 direction again: a name the list holds that no job without an
    # environment names, and no text outside the jobs (below), fails too, one
    # line for each name. The list is what a copy of the repository is told
    # to set, so a name left in it after its last read asks for a secret
    # that nothing uses. GITHUB_TOKEN written into the list is such a name:
    # it is dropped from what is read, so nothing is ever counted as naming
    # it.
    # An entry's list is held in that direction too, for the same reason: it
    # is what a copy is told to set in the job's environment. A name it holds
    # that its job does not name fails, one line for each name, naming the
    # job, the secret and the list's key. What a job without an environment
    # names never counts for an entry.
    # An entry that holds the key `secrets` for a job without an
    # `environment:` key fails once, and its names are not walked: an entry's
    # secrets are those of the environment its job names, so this list
    # belongs to no environment, and that is the one fault whatever it holds.
    # A workflow names secrets outside its jobs too: in its top-level `env:`
    # block, which every job then carries, in `run-name:`, in `concurrency:`
    # and in whatever else stands beside `jobs`. Each text there is read as a
    # job's texts are. Such a read belongs to no job and to no environment,
    # so it is held to the workflow's list, its line names no job, and it
    # counts as a read of that list: a name read there alone is in use and
    # not left behind. The keys are not read, only the values: the parser
    # hands the key `on` over as a boolean, which is no text to search.
    # A read without a name fails whatever is declared, in a job with or
    # without an environment and outside the jobs: the whole context, a
    # computed index and the like take secrets that no list can hold, so no
    # declaration answers for them. The line quotes the expression as
    # written, one line for each expression of a job, and such a read counts
    # for no list: a declared name that nothing else reads is still one left
    # behind.
    # A job that calls another workflow passes secrets on under its own
    # `secrets` key, name by name in a map, and those are read as any other
    # text of the job. The word `inherit` in place of the map hands the
    # called workflow every secret the caller can read, so it fails the same
    # way, in any spelling of case, as the context word is read. The walk
    # below reaches every job, with or without an entry: a calling job has no
    # runner to declare, so it often has no entry, and it is the one job that
    # can hold this word.
    decl_secrets = [fold(n) for n in decl.get("secrets") or []]
    workflow_reads = set()
    misplaced = set()
    outside = {key: value for key, value in doc.items() if key != "jobs"}
    for name in secrets_named(outside):
        if name == "GITHUB_TOKEN":
            continue
        workflow_reads.add(name)
        if name not in decl_secrets:
            listed = ", ".join(f"'{k}'" for k in decl_secrets) or "none"
            err(wf, f"names secret '{name}' outside its jobs, which is not declared under workflows.{wf}.secrets (declared secrets: {listed})")
    for written in secrets_unnamed(outside):
        err(wf, f"reads secrets without naming one outside its jobs, in {written!r}: no declaration can list what such a read takes, so each secret is to be read by its own name, as secrets.NAME")
    for job, spec in (doc.get("jobs") or {}).items():
        if not isinstance(spec, dict):
            continue
        entry = decl_jobs.get(job)
        entry_secrets = [fold(n) for n in entry.get("secrets") or []] if isinstance(entry, dict) else []
        names = [n for n in secrets_named(spec) if n != "GITHUB_TOKEN"]
        for name in names:
            if "environment" in spec:
                if name in entry_secrets:
                    continue
                if name in decl_secrets:
                    misplaced.add(name)
                    err(wf, f"job '{job}' names secret '{name}', which is declared at the workflow, under workflows.{wf}.secrets, and belongs at the job's entry, under workflows.{wf}.jobs.{job}.secrets, where a job that names an environment has its secrets declared")
                else:
                    listed = ", ".join(f"'{k}'" for k in entry_secrets) or "none"
                    err(wf, f"job '{job}' names secret '{name}', which is not declared under workflows.{wf}.jobs.{job}.secrets, where a job that names an environment has its secrets declared (declared secrets: {listed})")
                continue
            workflow_reads.add(name)
            if name not in decl_secrets:
                listed = ", ".join(f"'{k}'" for k in decl_secrets) or "none"
                err(wf, f"job '{job}' names secret '{name}', which is not declared under workflows.{wf}.secrets (declared secrets: {listed})")
        for written in secrets_unnamed(spec):
            err(wf, f"job '{job}' reads secrets without naming one, in {written!r}: no declaration can list what such a read takes, so each secret is to be read by its own name, as secrets.NAME")
        passed = spec.get("secrets")
        if isinstance(passed, str) and passed.strip().lower() == "inherit":
            err(wf, f"job '{job}' hands every secret to the workflow it calls, with 'secrets: {passed}': no declaration can list what such a job passes on, so each secret is to be passed by its own name, in a map under the job's secrets key")
        if "environment" in spec:
            for name in dict.fromkeys(entry_secrets):
                if name not in names:
                    err(wf, f"declares secret '{name}' under workflows.{wf}.jobs.{job}.secrets in catalogue-policy.yaml, but job '{job}' does not name it")
        elif isinstance(entry, dict) and "secrets" in entry:
            err(wf, f"job '{job}' names no environment, but its entry declares secrets under workflows.{wf}.jobs.{job}.secrets, the place for the secrets of a job's environment; a job without one has its secrets declared under workflows.{wf}.secrets")
    for name in dict.fromkeys(decl_secrets):
        if name not in workflow_reads and name not in misplaced:
            err(wf, f"declares secret '{name}' under workflows.{wf}.secrets in catalogue-policy.yaml, but neither a job of the workflow without an environment nor a text outside its jobs names it")

    # The pinned tools (task 37.2, Req 7.44): the step directly after a job's
    # first checkout installs them, before a script of this repository runs.
    for job, spec in (doc.get("jobs") or {}).items():
        if not isinstance(spec, dict) or not isinstance(spec.get("steps"), list):
            continue
        runner = spec.get("runs-on")
        if any(str(label).endswith("-arm") for label in (runner if isinstance(runner, list) else [runner])):
            continue
        steps = [step if isinstance(step, dict) else {} for step in spec["steps"]]
        checkout = next((i for i, step in enumerate(steps) if str(step.get("uses")).lower().startswith("actions/checkout@")), None)
        if checkout is None:
            continue
        runs = [step["run"] if isinstance(step.get("run"), str) else "" for step in steps[checkout + 1:]]
        if not any(repo_script.search(code_of(run)) for run in runs):
            continue
        if runs[0].strip() != "scripts/setup-tools.sh":
            err(wf, f"job '{job}' runs a script of this repository, but the step directly after its checkout is not 'run: scripts/setup-tools.sh', which installs the pinned tools", "Req 7.44")
            continue
        # A step that may be skipped or may fail unseen installs nothing for certain.
        install = steps[checkout + 1]
        if "if" in install and str(install["if"]).strip() != "${{ !cancelled() && steps.checkout.outcome != 'failure' }}":
            err(wf, f"job '{job}' installs the pinned tools in a step whose if: may skip it: workflow says {install['if']!r}, allowed is only the condition scripts/lint-validate-steps.sh requires", "Req 7.44")
        if install.get("continue-on-error", False) is not False:
            err(wf, f"job '{job}' installs the pinned tools in a step that may fail unseen: its continue-on-error is {install['continue-on-error']!r}, allowed is only false", "Req 7.44")

if failures:
    print(f"lint-workflow-policy: {failures} declaration mismatch(es)", file=sys.stderr)
    sys.exit(1)
print("lint-workflow-policy: every workflow schedule, dispatch input, env value, permissions block, job runner, job environment and secret name matches catalogue-policy.yaml, and rescan.yml's drill options match its triage.drills; every job held to Req 7.44 installs the pinned tools right after its checkout")
PY
