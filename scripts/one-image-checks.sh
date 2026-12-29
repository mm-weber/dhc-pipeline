#!/usr/bin/env bash
# one-image-checks.sh <tree> <label>
#
# Runs the validate workflow's commands over a tree (Req 7.25, Req 7.26): every
# run step of <tree>/.github/workflows/validate.yml, in file order, with bash -e
# and an empty standard input, in <tree> or its working-directory below it. A
# working-directory that is not there fails the step with exit 1, its commands
# not run. A failing step does not stop the later ones.
#
# Left out: a step that uses an action; one whose if: names github.event_name,
# as a copy has no base; one whose if: asks for steps.<id>.outcome == 'success'
# of a step that did not run and pass earlier in its job; every step of a job
# with a run text that names one-image-checks.sh outside a comment line, which
# would run itself without end, and of a job whose needs names such a job.
#
# A step's env wins over what earlier steps of its job wrote to GITHUB_ENV, that
# over the job's env, the workflow's and the caller's, in that order. In env
# values github.event_name is one-image-copy and github.base_ref is empty.
# Directories written to GITHUB_PATH come first in the PATH of the job's later
# steps. Each job has its own GITHUB_ENV, GITHUB_PATH, GITHUB_OUTPUT and
# GITHUB_STEP_SUMMARY files and RUNNER_TEMP directory, empty at its start and
# removed at its end. GITHUB_WORKSPACE is <tree> as an absolute path.
#
# Printed: a line with the reason for each step left out; a step's output and
# standard error between '::group::<label>: <step name>' and '::endgroup::'; an
# '::error::' line after a failed step's group with its exit code and commands,
# repeated on one line at the end; an '::error::' line if no step ran; last, the
# counts of steps that ran, failed and were left out. A step without a name goes
# by its uses text, or by 'Run ' and the first command line of its run text.
#
# Refused before any command runs: a workflow file that is missing or not YAML;
# a workflow, jobs, job, step or env that is not a map, or steps not a list; a
# step with nothing to go by as a name, or with neither run nor uses; a key not
# in HANDLED below; an if: not spelled as in CONDITION below; any other
# expression in an env value, a run text or a working-directory; a
# working-directory that leads out of <tree>, links followed. Of a step that is
# left out, only that it is a map and has something to go by is judged; the keys
# and env of a job are not when its every step is left out for the job's sake.
# Refused after the step that wrote it: a GITHUB_ENV line that is neither blank
# nor NAME=value; no later step runs.
#
# Exit 0 when a step ran and none failed, 1 when one failed or none ran, 2 for
# usage or a refusal, with one line on standard error.
set -euo pipefail

if [ $# -ne 2 ]; then
  echo "::error::one-image-checks: usage: one-image-checks.sh <tree> <label> (Req 7.25)" >&2
  exit 2
fi

python3 - "$1" "$2" <<'PY'
import os, re, subprocess, sys, tempfile, yaml

tree, label = os.path.abspath(sys.argv[1]), sys.argv[2]
FILE = ".github/workflows/validate.yml"

# the if: texts the script knows; the group holds the steps that must have passed
PASSED = r"steps\.[\w-]+\.outcome == 'success'"
CONDITION = rf"\$\{{\{{ !cancelled\(\) && steps\.checkout\.outcome != 'failure'(?: && \(({PASSED}(?: && {PASSED})*)\))? \}}\}}"

# the keys the script handles or may pass over, by level; any other is a refusal
HANDLED = {
    "workflow": {"name", "on", "permissions", "concurrency", "env", "jobs"},
    "job": {"name", "runs-on", "permissions", "env", "steps"},
    "step": {"id", "name", "if", "env", "run", "working-directory"},
}

def refuse(cause):
    """Stop: the script cannot run this workflow as GitHub would."""
    print(f"::error::one-image-checks: {cause} (Req 7.25)", file=sys.stderr, flush=True)
    sys.exit(2)

def expect(kind, value, what):
    """The value, or a refusal when it is not of the kind, dict or list, that it must be."""
    if not isinstance(value, kind):
        refuse(f"{label}: {what} is not a {'map' if kind is dict else 'list'}")
    return value

def judge_keys(level, name, scope):
    """Refuse the first key of a workflow, job or step that the script does not handle, and an env that is not a map."""
    expect(dict, scope.get("env", {}), f"the env of {level} '{name}'")
    for key in scope:
        if key not in HANDLED[level]:
            refuse(f"{label}: {level} '{name}' has a key the script does not handle: '{key}'")

def command_lines(run):
    """The lines of a run text that are neither empty nor a comment."""
    return [line.strip() for line in run.splitlines() if not re.match(r"\s*(#|$)", line)]

def commands(run):
    """The scripts a run text names, once each, else its first line; comment lines do not count."""
    lines = command_lines(run)
    scripts = re.findall(r"scripts/[\w.-]+\.sh\b", "\n".join(lines))
    return ", ".join(dict.fromkeys(scripts)) or lines[0]

def name_of(step):
    """What a step goes by: its name, else its action, else 'Run ' and its first command line."""
    return step.get("name") or step.get("uses") or f"Run {command_lines(step['run'])[0]}"

def calls_itself(job):
    """Whether a step of the job names this script; any mention counts, a comment line does not."""
    return any("one-image-checks.sh" in line for step in job.get("steps", []) for line in command_lines(step.get("run", "")))

def job_left_out(job, jobs):
    """Why no step of a job runs, or None when its steps are judged one by one."""
    if calls_itself(job):
        return "its job calls one-image-checks.sh, which would run itself"
    needs = job.get("needs", [])
    if any(calls_itself(jobs[needed]) for needed in ([needs] if isinstance(needs, str) else needs) if needed in jobs):
        return "its job needs a job that calls one-image-checks.sh, and that one is left out"

def left_out(step, job_reason, passed):
    """Why a step does not run, or None when it does; passed holds the ids of the job's steps that passed. Refuses an unknown if:."""
    if job_reason:
        return job_reason
    if "uses" in step:
        return "an action, the calling job brings its tools"
    if "github.event_name" in step.get("if", ""):
        return "it compares with a base, and a copy has none"
    if "if" not in step:
        return None
    condition = re.fullmatch(CONDITION, step["if"])
    if not condition:
        refuse(f"{label}: step '{name_of(step)}' has a condition the script does not know: {step['if']}")
    for needed in re.findall(r"steps\.([\w-]+)", condition[1] or ""):
        if needed not in passed:
            return f"step '{needed}' did not pass"

def given(scope):
    """The env of a workflow, job or step, its two known expressions filled in."""
    return {name: value.replace("${{ github.event_name }}", "one-image-copy").replace("${{ github.base_ref }}", "")
            for name, value in scope.get("env", {}).items()}

def unknown_expression(workflow, job, step):
    """The first expression in what a step runs with that the script does not fill in, or None."""
    values = [value for scope in (workflow, job, step) for value in given(scope).values()]
    for text in [*values, step["run"], step.get("working-directory", "")]:
        if found := re.search(r"\$\{\{.*?(\}\}|$)", text, re.MULTILINE):
            return found.group()

def directory_of(step):
    """Where a step runs: the tree, or its working-directory seen from there."""
    return os.path.join(tree, step.get("working-directory", ""))

def leaves_tree(path):
    """Whether a path leads out of the tree, links followed."""
    root = os.path.realpath(tree)
    return os.path.commonpath([root, os.path.realpath(path)]) != root

def job_files(directory):
    """A job's own empty files and RUNNER_TEMP, made in directory, by variable name."""
    own = {name: f"{directory}/{name}" for name in ("GITHUB_ENV", "GITHUB_PATH", "GITHUB_OUTPUT", "GITHUB_STEP_SUMMARY", "RUNNER_TEMP")}
    for name, path in own.items():
        os.mkdir(path) if name == "RUNNER_TEMP" else open(path, "w").close()
    return own

def written(path):
    """The lines the job's steps wrote to a file so far, blank ones passed over."""
    with open(path, encoding="utf-8") as f:
        return [line for line in f.read().splitlines() if line]

def environment(workflow, job, step, own):
    """A step's environment, a later scope winning over an earlier one."""
    handed_over = dict(line.split("=", 1) for line in written(own["GITHUB_ENV"]))
    env = {**os.environ, **given(workflow), **given(job), **handed_over, **given(step), **own, "GITHUB_WORKSPACE": tree}
    env["PATH"] = ":".join([*reversed(written(own["GITHUB_PATH"])), env["PATH"]])
    return env

try:
    with open(f"{tree}/{FILE}", encoding="utf-8") as f:
        workflow = yaml.load(f, Loader=yaml.BaseLoader)  # every scalar is text as written
except (OSError, yaml.YAMLError) as error:
    refuse(f"{label}: {FILE} cannot be read as YAML: {' '.join(str(error).split())}")

judge_keys("workflow", FILE, expect(dict, workflow, FILE))
jobs = expect(dict, workflow.get("jobs"), f"jobs in {FILE}")
for job_id, job in jobs.items():
    for step in expect(list, expect(dict, job, f"job '{job_id}'").get("steps"), f"steps of job '{job_id}'"):
        expect(dict, step, f"a step of job '{job_id}'")
        if not (step.get("name") or step.get("uses") or command_lines(step.get("run", ""))):
            lacks = "no command in its run text" if "run" in step else "neither run nor uses"
            refuse(f"{label}: a step of job '{job_id}' has no name and {lacks}")
for job_id, job in jobs.items():
    job_reason = job_left_out(job, jobs)
    if not job_reason:
        judge_keys("job", job_id, job)
    passed = set()  # as if every step that runs passed
    for step in job["steps"]:
        if left_out(step, job_reason, passed):
            continue
        judge_keys("step", name_of(step), step)
        if "run" not in step:
            refuse(f"{label}: step '{name_of(step)}' has neither run nor uses")
        if expression := unknown_expression(workflow, job, step):
            refuse(f"{label}: step '{name_of(step)}' holds an expression the script does not know: {expression}")
        if leaves_tree(directory_of(step)):
            refuse(f"{label}: step '{name_of(step)}' has a working-directory outside the tree: {step['working-directory']}")
        passed.add(step.get("id"))

ran = left = 0
failed = []
for job in jobs.values():
    job_reason = job_left_out(job, jobs)
    passed = set()
    with tempfile.TemporaryDirectory() as directory:
        own = job_files(directory)
        for step in job["steps"]:
            name = name_of(step)
            reason = left_out(step, job_reason, passed)
            if reason:
                print(f"{label}: left out: {name}: {reason}", flush=True)
                left += 1
                continue
            with tempfile.NamedTemporaryFile("w", encoding="utf-8", suffix=".sh") as script:
                script.write(step["run"])
                script.flush()
                print(f"::group::{label}: {name}", flush=True)
                cwd = directory_of(step)
                if os.path.isdir(cwd):
                    env = environment(workflow, job, step, own)
                    code = subprocess.run(["bash", "-e", script.name], cwd=cwd, env=env, stdin=subprocess.DEVNULL, stderr=subprocess.STDOUT).returncode
                else:
                    print(f"no such working-directory: {step['working-directory']}", flush=True)
                    code = 1
                print("::endgroup::", flush=True)
            ran += 1
            if code:
                named = commands(step["run"])
                print(f"::error::one-image-checks: {label}: step '{name}' failed with exit {code}: {named} (Req 7.26)", flush=True)
                failed.append(f"{label}: failed: step '{name}' (exit {code}): {named}")
            else:
                passed.add(step.get("id"))
            for line in written(own["GITHUB_ENV"]):
                if not re.match(r"[A-Za-z_]\w*=", line):
                    refuse(f"{label}: step '{name}' wrote a GITHUB_ENV line that is not NAME=value: {line}")
for line in failed:
    print(line, flush=True)
if not ran:
    print(f"::error::one-image-checks: {label}: no command found in {FILE}, so nothing was checked (Req 7.25)", flush=True)
print(f"{label}: {ran} step(s) ran, {len(failed)} failed, {left} left out", flush=True)
sys.exit(0 if ran and not failed else 1)
PY
