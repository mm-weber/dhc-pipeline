#!/usr/bin/env bash
# Tests for scripts/one-image-checks.sh, which runs the validate workflow's
# commands over a tree as GitHub would (Req 7.25, Req 7.26).
# Contract: one-image-checks.sh <tree> <label> runs the run steps of
# <tree>/.github/workflows/validate.yml in <tree>, in file order, each with
# bash -e and an empty standard input, and reports every failing one. A
# step's output stands between '::group::<label>: <step name>' and
# '::endgroup::'; the last line is
# '<label>: <ran> step(s) ran, <failed> failed, <left> left out'.
#   Exit 0: a command ran and none failed.
#   Exit 1: a step failed, or the workflow holds no command.
#   Exit 2: usage, a missing or unparseable workflow, or something in it the
#     script does not handle: one '::error::one-image-checks: ' line on
#     standard error.
# Every case writes a tiny workflow into a fresh tree of its own.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
CHECKS="$HERE/one-image-checks.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
expect() { # name, expected rc, actual rc, output, needles...
  local name="$1" want="$2" rc="$3" out="$4"; shift 4
  if [ "$rc" -ne "$want" ]; then fail "$name" "exit=$rc, wanted $want" "$out"; return; fi
  local n; for n in "$@"; do
    if ! grep -qF -- "$n" <<<"$out"; then fail "$name" "missing '$n'" "$out"; return; fi
  done
  pass "$name"
}

SB="$(mktemp -d)" || exit 1
trap 'rm -rf "$SB"' EXIT
SB="$(cd "$SB" && pwd -P)"
LABEL='every other image removed'

# workflow: a fresh tree, TREE, whose validate workflow is standard input
workflow() {
  TREE="$(mktemp -d "$SB/tree.XXXXXX")"
  mkdir -p "$TREE/.github/workflows"
  cat > "$TREE/.github/workflows/validate.yml"
}
# run: the script over TREE, with a clean TMPDIR, from a directory that is not the tree and with a standard input that is not empty, so a
# step that is handed either one shows it. Sets RC, OUT (standard output) and SEEN (both outputs, for a failure's text)
# and RUN_TMP (the TMPDIR it was given)
run() {
  RUN_TMP="$(mktemp -d "$SB/tmp.XXXXXX")"
  OUT="$(cd "$SB" && TMPDIR="$RUN_TMP" "$CHECKS" "$TREE" "$LABEL" 2>"$SB/stderr" <<<'the standard input of the caller')"; RC=$?
  SEEN="$OUT"$'\n'"$(cat "$SB/stderr")"
}

# 1. a passing step runs in the tree
name="1 a passing step runs in the tree, with an empty standard input, its output in its group"
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  lint:
    runs-on: ubuntu-24.04
    steps:
      - name: Say where
        run: |
          echo "$PWD" > ran-in
          echo "read: [$(cat)]"
EOF
run
ran_in="$(cat "$TREE/ran-in" 2>/dev/null)"
group="::group::$LABEL: Say where"$'\n''read: []'$'\n''::endgroup::'
last="$LABEL: 1 step(s) ran, 0 failed, 0 left out"
if [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$SEEN"
elif [ "$ran_in" != "$TREE" ]; then fail "$name" "the step ran in '$ran_in', wanted '$TREE'" "$SEEN"
elif [[ $'\n'"$OUT"$'\n' != *$'\n'"$group"$'\n'* ]]; then fail "$name" "standard output does not hold these lines together:" "$group" "it holds:" "$SEEN"
elif [ "$(tail -n 1 <<<"$OUT")" != "$last" ]; then fail "$name" "the last line is not '$last'" "$SEEN"
else pass "$name"; fi

# 2. failing steps are named, and the later steps still run
name="2 a failing step is named with its exit code and its commands, right after its group and again at the end, and the later steps still run"
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  lint:
    runs-on: ubuntu-24.04
    steps:
      - name: Lint two things
        run: |
          # scripts/not-a-command.sh is only spoken of here
          exit 3
          scripts/a.sh --all
          scripts/b_test.sh
          scripts/a.sh
      - name: Pass between
        run: echo between >> passed
      - name: Look for a file
        run: |
          test -f not-there
          echo "not reached"
      - name: Pass last
        run: echo last >> passed
EOF
run
passed="$(cat "$TREE/passed" 2>/dev/null)"
want="::group::$LABEL: Lint two things
::endgroup::
::error::one-image-checks: $LABEL: step 'Lint two things' failed with exit 3: scripts/a.sh, scripts/b_test.sh (Req 7.26)
::group::$LABEL: Pass between
::endgroup::
::group::$LABEL: Look for a file
::endgroup::
::error::one-image-checks: $LABEL: step 'Look for a file' failed with exit 1: test -f not-there (Req 7.26)
::group::$LABEL: Pass last
::endgroup::
$LABEL: failed: step 'Lint two things' (exit 3): scripts/a.sh, scripts/b_test.sh
$LABEL: failed: step 'Look for a file' (exit 1): test -f not-there
$LABEL: 4 step(s) ran, 2 failed, 0 left out"
if [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$SEEN"
elif [ "$passed" != $'between\nlast' ]; then fail "$name" "a step after a failing one did not run: the passing steps left '$passed', wanted 'between' and 'last'" "$SEEN"
elif [ "$OUT" != "$want" ]; then fail "$name" "standard output is not these lines:" "$want" "it is:" "$SEEN"
else pass "$name"; fi

# 3. no command found is a failure
name="3 a workflow that holds no command is a failure that says nothing was checked, and the count line is still last"
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  lint:
    runs-on: ubuntu-24.04
    steps: []
EOF
run
want="::error::one-image-checks: $LABEL: no command found in .github/workflows/validate.yml, so nothing was checked (Req 7.25)
$LABEL: 0 step(s) ran, 0 failed, 0 left out"
if [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$SEEN"
elif [ "$OUT" != "$want" ]; then fail "$name" "standard output is not these lines:" "$want" "it is:" "$SEEN"
else pass "$name"; fi

# 4. steps that cannot run over a copy are left out by name
name="4 an action and a step that compares with a base are left out, each named on one line with its reason, and the ordinary step still runs"
workflow <<'EOF'
name: validate
on: [pull_request, push]
jobs:
  lint:
    runs-on: ubuntu-24.04
    steps:
      - uses: actions/checkout@v5
        id: checkout
      - name: Set up Python
        uses: actions/setup-python@v6
      - name: Compare with the base
        if: "${{ !cancelled() && steps.checkout.outcome != 'failure' && (github.event_name == 'pull_request' || github.event_name == 'push') }}"
        env:
          BEFORE: ${{ github.event.before }}
        run: touch compared
      - name: Lint
        run: touch linted
EOF
run
action="an action, the calling job brings its tools"
missing=""
for want in \
  "$LABEL: left out: actions/checkout@v5: $action" \
  "$LABEL: left out: Set up Python: $action" \
  "$LABEL: left out: Compare with the base: it compares with a base, and a copy has none"; do
  [ "$(grep -cxF -- "$want" <<<"$OUT")" -eq 1 ] || missing+="$want"$'\n'
done
last="$LABEL: 1 step(s) ran, 0 failed, 3 left out"
if [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$SEEN"
elif [ -n "$missing" ]; then fail "$name" "standard output does not hold each of these lines once:" "$missing" "it holds:" "$SEEN"
elif [ -e "$TREE/compared" ]; then fail "$name" "the step that compares with a base ran" "$SEEN"
elif [ ! -e "$TREE/linted" ]; then fail "$name" "the ordinary step did not run" "$SEEN"
elif [ "$(tail -n 1 <<<"$OUT")" != "$last" ]; then fail "$name" "the last line is not '$last'" "$SEEN"
else pass "$name"; fi

# 5. the job that calls this script is left out whole
name="5 every step of a job that calls one-image-checks.sh is left out by name, and a job that runs its suite or speaks of it in a comment still runs"
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  unit:
    runs-on: ubuntu-24.04
    steps:
      - name: Test the checks
        run: scripts/one-image-checks_test.sh
      - name: Speak of the checks
        run: |
          # scripts/one-image-checks.sh runs this step over a copy too
          touch spoken
  copies:
    runs-on: ubuntu-24.04
    strategy:
      matrix:
        form: [removed, inactive]
    steps:
      - uses: actions/checkout@v5
      - name: Make the copy
        run: touch copied
      - name: Check the copy
        run: scripts/one-image-checks.sh "${RUNNER_TEMP}/copy" "a label"
      - name: Say which form
        run: echo "${{ matrix.form }}"
EOF
mkdir "$TREE/scripts"
printf '#!/usr/bin/env bash\ntouch tested\n' > "$TREE/scripts/one-image-checks_test.sh"
printf '#!/usr/bin/env bash\ntouch called\n' > "$TREE/scripts/one-image-checks.sh"
chmod +x "$TREE/scripts/"*.sh
run
itself="its job calls one-image-checks.sh, which would run itself"
missing=""
for want in \
  "$LABEL: left out: actions/checkout@v5: $itself" \
  "$LABEL: left out: Make the copy: $itself" \
  "$LABEL: left out: Check the copy: $itself" \
  "$LABEL: left out: Say which form: $itself"; do
  [ "$(grep -cxF -- "$want" <<<"$OUT")" -eq 1 ] || missing+="$want"$'\n'
done
last="$LABEL: 2 step(s) ran, 0 failed, 4 left out"
if [ ! -e "$TREE/tested" ] || [ ! -e "$TREE/spoken" ]; then fail "$name" "a step of the job that does not call the script did not run" "$SEEN"
elif [ -e "$TREE/copied" ] || [ -e "$TREE/called" ]; then fail "$name" "a step of the job that calls the script ran" "$SEEN"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$SEEN"
elif [ -n "$missing" ]; then fail "$name" "standard output does not hold each of these lines once:" "$missing" "it holds:" "$SEEN"
elif [ "$(tail -n 1 <<<"$OUT")" != "$last" ]; then fail "$name" "the last line is not '$last'" "$SEEN"
else pass "$name"; fi

# 6. a step runs in its working-directory
name="6 a step runs in its working-directory, and one whose working-directory is not in the tree fails like any other, by name, and the later step still runs"
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  lint:
    runs-on: ubuntu-24.04
    steps:
      - name: Work below
        working-directory: sub
        run: echo "$PWD" > ran-in
      - name: Work nowhere
        working-directory: not-there
        run: touch strayed
      - name: Pass last
        run: touch passed
EOF
mkdir "$TREE/sub"
run
ran_in="$(cat "$TREE/sub/ran-in" 2>/dev/null)"
missing=""
for want in \
  "::error::one-image-checks: $LABEL: step 'Work nowhere' failed with exit 1: touch strayed (Req 7.26)" \
  "$LABEL: failed: step 'Work nowhere' (exit 1): touch strayed"; do
  [ "$(grep -cxF -- "$want" <<<"$OUT")" -eq 1 ] || missing+="$want"$'\n'
done
last="$LABEL: 3 step(s) ran, 1 failed, 0 left out"
if [ "$ran_in" != "$TREE/sub" ]; then fail "$name" "the step with working-directory sub left '$ran_in' in sub/ran-in, wanted '$TREE/sub'" "$SEEN"
elif grep -qF Traceback <<<"$SEEN"; then fail "$name" "a working-directory that is not in the tree ends in a Python traceback" "$SEEN"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$SEEN"
elif [ -e "$TREE/strayed" ]; then fail "$name" "the step whose working-directory is not in the tree ran" "$SEEN"
elif [ -n "$missing" ]; then fail "$name" "standard output does not hold each of these lines once:" "$missing" "it holds:" "$SEEN"
elif [ ! -e "$TREE/passed" ]; then fail "$name" "the step after the failing one did not run" "$SEEN"
elif [ "$(tail -n 1 <<<"$OUT")" != "$last" ]; then fail "$name" "the last line is not '$last'" "$SEEN"
else pass "$name"; fi

# 7. the environment of a step
name="7 a step's env wins over its job's, that over the workflow's, that over the caller's, values arrive as text, and GITHUB_WORKSPACE is the tree"
workflow <<'EOF'
name: validate
on: pull_request
env:
  TO_STEP: workflow
  TO_JOB: workflow
  TO_WORKFLOW: workflow
jobs:
  lint:
    runs-on: ubuntu-24.04
    env:
      TO_STEP: job
      TO_JOB: job
    steps:
      - name: Say the environment
        env:
          TO_STEP: step
          BARE: true
          EMPTY:
          EVENT: ${{ github.event_name }}
          BASE: ${{ github.base_ref }}
        run: |
          for n in TO_STEP TO_JOB TO_WORKFLOW TO_CALLER BARE EMPTY EVENT BASE GITHUB_WORKSPACE; do
            echo "$n=[${!n-not set}]"
          done > environment
EOF
TO_STEP=caller TO_JOB=caller TO_WORKFLOW=caller TO_CALLER=caller EMPTY=caller BASE=caller GITHUB_WORKSPACE="$SB" run
environment="$(cat "$TREE/environment" 2>/dev/null)"
want="TO_STEP=[step]
TO_JOB=[job]
TO_WORKFLOW=[workflow]
TO_CALLER=[caller]
BARE=[true]
EMPTY=[]
EVENT=[one-image-copy]
BASE=[]
GITHUB_WORKSPACE=[$TREE]"
if [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$SEEN"
elif [ "$environment" != "$want" ]; then fail "$name" "the step's environment is not these lines:" "$want" "it is:" "$environment"
else pass "$name"; fi

# 8. what a step hands to the later steps of its job
name="8 what a step writes to GITHUB_ENV and GITHUB_PATH reaches the later steps of its job only, each job has its own empty files and RUNNER_TEMP, and the caller's stay as they were"
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  one:
    runs-on: ubuntu-24.04
    env:
      OVER_JOB: job
      UNDER_STEP: job
    steps:
      - name: Hand over
        run: |
          ./fresh > fresh-one
          {
            echo "PLAIN=handed over"
            echo
            echo "EQUALS=a=b=c"
            echo "OVER_JOB=file"
            echo "UNDER_STEP=file"
          } >> "$GITHUB_ENV"
          echo "$PWD/bin" >> "$GITHUB_PATH"
          echo "name=value" >> "$GITHUB_OUTPUT"
          echo "a summary" >> "$GITHUB_STEP_SUMMARY"
          touch "$RUNNER_TEMP/from-one"
      - name: Hand over and fail
        run: |
          echo "FROM_FAILED=taken" >> "$GITHUB_ENV"
          exit 3
      - name: Look in the same job
        env:
          UNDER_STEP: step
        run: ./look > seen-one
  two:
    runs-on: ubuntu-24.04
    steps:
      - name: Look in the next job
        run: |
          ./fresh > fresh-two
          ./look > seen-two
EOF
cat > "$TREE/fresh" <<'EOF'
#!/usr/bin/env bash
for n in GITHUB_ENV GITHUB_PATH GITHUB_OUTPUT GITHUB_STEP_SUMMARY; do
  if [ ! -f "${!n}" ] || [ -s "${!n}" ]; then echo "$n is not an empty file"; fi
done
if [ ! -d "$RUNNER_TEMP" ] || [ -n "$(ls -A "$RUNNER_TEMP")" ]; then echo "RUNNER_TEMP is not an empty directory"; fi
EOF
cat > "$TREE/look" <<'EOF'
#!/usr/bin/env bash
for n in PLAIN EQUALS OVER_JOB UNDER_STEP FROM_FAILED; do
  echo "$n=[${!n-not set}]"
done
echo "command: $(which-one)"
echo "RUNNER_TEMP holds: [$(ls -A "$RUNNER_TEMP")]"
EOF
caller="$(mktemp -d "$SB/caller.XXXXXX")"
mkdir "$TREE/bin" "$caller/bin" "$caller/temp"
printf '#!/usr/bin/env bash\necho of the job\n' > "$TREE/bin/which-one"
printf '#!/usr/bin/env bash\necho of the caller\n' > "$caller/bin/which-one"
chmod +x "$TREE/fresh" "$TREE/look" "$TREE/bin/which-one" "$caller/bin/which-one"
for f in env path output summary temp/file; do echo "of the caller" > "$caller/$f"; done
PATH="$caller/bin:$PATH" GITHUB_ENV="$caller/env" GITHUB_PATH="$caller/path" GITHUB_OUTPUT="$caller/output" \
  GITHUB_STEP_SUMMARY="$caller/summary" RUNNER_TEMP="$caller/temp" run
seen_one="$(cat "$TREE/seen-one" 2>/dev/null)"
seen_two="$(cat "$TREE/seen-two" 2>/dev/null)"
not_fresh="$(cat "$TREE/fresh-one" "$TREE/fresh-two" 2>&1)"
want_one="PLAIN=[handed over]
EQUALS=[a=b=c]
OVER_JOB=[file]
UNDER_STEP=[step]
FROM_FAILED=[taken]
command: of the job
RUNNER_TEMP holds: [from-one]"
want_two="PLAIN=[not set]
EQUALS=[not set]
OVER_JOB=[not set]
UNDER_STEP=[not set]
FROM_FAILED=[not set]
command: of the caller
RUNNER_TEMP holds: []"
touched=""
for f in env path output summary temp/file; do
  [ "$(cat "$caller/$f" 2>/dev/null)" = "of the caller" ] || touched+="$f "
done
[ "$(ls -A "$caller/temp")" = file ] || touched+="temp "
last="$LABEL: 4 step(s) ran, 1 failed, 0 left out"
if [ "$seen_one" != "$want_one" ]; then fail "$name" "a later step of the job did not see these lines:" "$want_one" "it saw:" "$seen_one" "$SEEN"
elif [ "$seen_two" != "$want_two" ]; then fail "$name" "the next job did not see these lines:" "$want_two" "it saw:" "$seen_two" "$SEEN"
elif [ -n "$not_fresh" ]; then fail "$name" "a job did not start with files and a RUNNER_TEMP of its own:" "$not_fresh" "$SEEN"
elif [ -n "$touched" ]; then fail "$name" "the caller's own were changed: $touched" "$SEEN"
elif [ -n "$(ls -A "$RUN_TMP")" ]; then fail "$name" "the script left this in its TMPDIR:" "$(ls -A "$RUN_TMP")" "$SEEN"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$SEEN"
elif [ "$(tail -n 1 <<<"$OUT")" != "$last" ]; then fail "$name" "the last line is not '$last'" "$SEEN"
else pass "$name"; fi

# 9. a GITHUB_ENV line that is not NAME=value
name="9 a GITHUB_ENV line that is not NAME=value is a refusal that names the step and the line, its group is closed, and the next step does not run"
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  lint:
    runs-on: ubuntu-24.04
    steps:
      - name: Hand over many lines
        run: |
          {
            echo "NAME<<EOF"
            echo "text"
            echo "EOF"
          } >> "$GITHUB_ENV"
          touch handed-over
      - name: Look at them
        run: touch looked
EOF
run
refusal="$(cat "$SB/stderr")"
group="::group::$LABEL: Hand over many lines"$'\n''::endgroup::'
if [ ! -e "$TREE/handed-over" ]; then fail "$name" "the step that writes the line did not run to its end" "$SEEN"
elif [ -e "$TREE/looked" ]; then fail "$name" "the step after the refused line ran" "$SEEN"
elif [ "$RC" -ne 2 ]; then fail "$name" "exit=$RC, wanted 2" "$SEEN"
elif [[ "$refusal" != '::error::one-image-checks: '*' (Req 7.25)' || "$refusal" == *$'\n'* ]]; then fail "$name" "standard error is not one '::error::one-image-checks: ' line that ends in '(Req 7.25)'" "$SEEN"
elif [[ "$refusal" != *'Hand over many lines'* || "$refusal" != *'NAME<<EOF'* ]]; then fail "$name" "the refusal does not name both the step 'Hand over many lines' and the line 'NAME<<EOF'" "$SEEN"
elif [[ $'\n'"$OUT"$'\n' != *$'\n'"$group"$'\n'* ]]; then fail "$name" "standard output does not hold these lines together:" "$group" "it holds:" "$SEEN"
else pass "$name"; fi

# 10. a step that needs earlier steps to have passed
name="10 a step whose if: needs earlier steps of its job runs only if each of them ran and passed, else it is left out, named with the one that did not pass"
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  one:
    runs-on: ubuntu-24.04
    steps:
      - name: Pass
        id: good
        run: echo good >> ran
      - name: Fail
        id: bad
        run: |
          echo bad >> ran
          exit 3
      - name: Set up Python
        id: away
        uses: actions/setup-python@v6
      - name: Need good and bad
        id: both
        if: "${{ !cancelled() && steps.checkout.outcome != 'failure' && (steps.good.outcome == 'success' && steps.bad.outcome == 'success') }}"
        run: echo needs good and bad >> ran
      - name: Need good
        if: "${{ !cancelled() && steps.checkout.outcome != 'failure' && (steps.good.outcome == 'success') }}"
        run: echo needs good >> ran
      - name: Need away
        if: "${{ !cancelled() && steps.checkout.outcome != 'failure' && (steps.away.outcome == 'success') }}"
        run: echo needs away >> ran
      - name: Need a step left out by its condition
        if: "${{ !cancelled() && steps.checkout.outcome != 'failure' && (steps.both.outcome == 'success') }}"
        run: echo needs both >> ran
      - name: Need nothing
        if: "${{ !cancelled() && steps.checkout.outcome != 'failure' }}"
        run: echo needs nothing >> ran
  two:
    runs-on: ubuntu-24.04
    steps:
      - name: Need good before this job has it
        if: "${{ !cancelled() && steps.checkout.outcome != 'failure' && (steps.good.outcome == 'success') }}"
        run: echo needs good of job one >> ran
      - name: Pass in job two
        id: good
        run: echo good of job two >> ran
      - name: Pass where job one failed
        id: bad
        run: echo bad of job two >> ran
      - name: Need bad of job two
        if: "${{ !cancelled() && steps.checkout.outcome != 'failure' && (steps.bad.outcome == 'success') }}"
        run: echo needs bad of job two >> ran
EOF
run
ran="$(cat "$TREE/ran" 2>/dev/null)"
want_ran="good
bad
needs good
needs nothing
good of job two
bad of job two
needs bad of job two"
missing=""
for want in \
  "$LABEL: left out: Need good and bad: step 'bad' did not pass" \
  "$LABEL: left out: Need away: step 'away' did not pass" \
  "$LABEL: left out: Need a step left out by its condition: step 'both' did not pass" \
  "$LABEL: left out: Need good before this job has it: step 'good' did not pass"; do
  [ "$(grep -cxF -- "$want" <<<"$OUT")" -eq 1 ] || missing+="$want"$'\n'
done
last="$LABEL: 7 step(s) ran, 1 failed, 5 left out"
if [ "$ran" != "$want_ran" ]; then fail "$name" "the steps that ran are not these:" "$want_ran" "they are:" "$ran" "$SEEN"
elif [ -n "$missing" ]; then fail "$name" "standard output does not hold each of these lines once:" "$missing" "it holds:" "$SEEN"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$SEEN"
elif [ "$(tail -n 1 <<<"$OUT")" != "$last" ]; then fail "$name" "the last line is not '$last'" "$SEEN"
else pass "$name"; fi

# 11. an expression the script does not know
name="11 an expression the script does not know, in an env value, a run text or a working-directory, is a refusal that names the step, before any command runs"
WRONG=""
# refused_unrun: runs the script over TREE, unless an earlier workflow of the case was wrong already; WRONG and SEEN then hold the first wrong one
refused_unrun() { # what the workflow holds, the step, job or file the refusal names, and the text it quotes, if any
  [ -z "$WRONG" ] || return 0
  run
  local refusal; refusal="$(cat "$SB/stderr")"
  if [ -e "$TREE/marker" ]; then WRONG="$1: a command ran before the refusal"
  elif [ "$RC" -ne 2 ]; then WRONG="$1: exit=$RC, wanted 2"
  elif [[ "$refusal" != '::error::one-image-checks: '*'Req 7.25'* || "$refusal" == *$'\n'* ]]; then WRONG="$1: standard error is not one '::error::one-image-checks: ' line that cites Req 7.25"
  elif [[ "$refusal" != *"$2"* ]]; then WRONG="$1: the refusal does not name '$2'"
  elif [[ "$refusal" != *"${3-}"* ]]; then WRONG="$1: the refusal does not quote '$3'"
  elif [ -n "$OUT" ]; then WRONG="$1: standard output is not empty"; fi
}
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  lint:
    runs-on: ubuntu-24.04
    steps:
      - name: Leave a marker
        run: touch marker
      - name: Use the commit
        env:
          COMMIT: ${{ github.sha }}
        run: echo "$COMMIT"
EOF
refused_unrun "github.sha in a step's env" 'Use the commit'
workflow <<'EOF'
name: validate
on: pull_request
env:
  COMMIT: ${{ github.sha }}
jobs:
  lint:
    runs-on: ubuntu-24.04
    steps:
      - name: Leave a marker
        run: touch marker
EOF
refused_unrun "github.sha in the workflow's env" 'Leave a marker'
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  lint:
    runs-on: ubuntu-24.04
    steps:
      - name: Leave a marker
        run: touch marker
      - name: Use the commit
        run: echo "${{ github.sha }}"
EOF
refused_unrun "github.sha in a run text" 'Use the commit'
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  lint:
    runs-on: ubuntu-24.04
    steps:
      - name: Leave a marker
        run: touch marker
      - name: Use the commit
        working-directory: ${{ github.sha }}
        run: pwd
EOF
refused_unrun "github.sha in a working-directory" 'Use the commit'
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  lint:
    runs-on: ubuntu-24.04
    steps:
      - name: Leave a marker
        run: touch marker
      - name: Use the event
        run: echo "${{ github.event_name }}"
EOF
refused_unrun "github.event_name in a run text" 'Use the event'
if [ -n "$WRONG" ]; then fail "$name" "$WRONG" "$SEEN"
else pass "$name"; fi

# 12. a condition the script does not know
name="12 a condition the script does not know is a refusal that names the step and the condition, before any command runs"
WRONG=""
known="!cancelled() && steps.checkout.outcome != 'failure'"
for condition in \
  'always()' \
  'success()' \
  '${{ failure() }}' \
  "\${{ $known && (steps.a.outcome != 'success') }}" \
  "\${{ $known && (steps.a.outcome == 'success' || steps.b.outcome == 'success') }}"; do
  workflow <<'EOF'
name: validate
on: pull_request
jobs:
  lint:
    runs-on: ubuntu-24.04
    steps:
      - name: Leave a marker
        id: a
        run: touch marker
      - name: Pass between
        id: b
        run: touch marker
      - name: Ask for more
        run: touch marker
EOF
  printf '        if: "%s"\n' "$condition" >> "$TREE/.github/workflows/validate.yml"
  refused_unrun "if: $condition" 'Ask for more' "$condition"
done
if [ -n "$WRONG" ]; then fail "$name" "$WRONG" "$SEEN"
else pass "$name"; fi

# 13. a key the script does not handle
name="13 a key the script does not handle, on a step, a job or the workflow, is a refusal that names where it stands and the key, before any command runs, and one on a step or job that is left out is not judged"
WRONG=""
# each: what the refusal names, then the line put at the end of the workflow, whose indent says what it belongs to
while IFS='|' read -r where line; do
  workflow <<'EOF'
name: validate
on: pull_request
jobs:
  first:
    runs-on: ubuntu-24.04
    steps:
      - name: Leave a marker
        run: touch marker
  lint:
    runs-on: ubuntu-24.04
    steps:
      - name: Do the work
        run: touch marker
EOF
  printf '%s\n' "$line" >> "$TREE/.github/workflows/validate.yml"
  key="$(sed 's/^ *//; s/:.*//' <<<"$line")"
  refused_unrun "$key on $where" "$where" "'$key'"
done <<'EOF'
Do the work|        shell: bash
Do the work|        continue-on-error: true
Do the work|        made-up-key: anything
lint|    defaults: {run: {shell: bash}}
lint|    container: ubuntu:24.04
lint|    strategy: {matrix: {form: [removed, inactive]}}
lint|    if: always()
validate.yml|defaults: {run: {shell: bash}}
EOF
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  lint:
    runs-on: ubuntu-24.04
    steps:
      - name: Leave a marker
        run: touch marker
      - name: Do nothing
        env:
          SOME: text
EOF
refused_unrun "a step with neither run nor uses" 'Do nothing' 'neither run nor uses'
# every key the script handles, and unhandled ones only where nothing would run
workflow <<'EOF'
name: validate
on: pull_request
permissions: {}
concurrency: validate
env: {}
jobs:
  lint:
    name: Lint
    runs-on: ubuntu-24.04
    permissions: {}
    env: {}
    steps:
      - uses: actions/checkout@v5
        continue-on-error: true
        with:
          fetch-depth: 0
      - name: Compare with the base
        if: github.event_name == 'pull_request'
        shell: bash
        run: touch compared
      - name: Do the work
        id: work
        if: "${{ !cancelled() && steps.checkout.outcome != 'failure' }}"
        env: {}
        working-directory: .
        run: touch worked
  copies:
    runs-on: ubuntu-24.04
    if: always()
    strategy: {matrix: {form: [removed, inactive]}}
    defaults: {run: {shell: bash}}
    steps:
      - name: Check the copy
        shell: bash
        run: scripts/one-image-checks.sh copy "a label"
EOF
if [ -z "$WRONG" ]; then
  run
  last="$LABEL: 1 step(s) ran, 0 failed, 3 left out"
  if [ "$RC" -ne 0 ]; then WRONG="keys the script handles, or on what is left out: exit=$RC, wanted 0"
  elif [ ! -e "$TREE/worked" ]; then WRONG="keys the script handles: the step did not run"
  elif [ "$(tail -n 1 <<<"$OUT")" != "$last" ]; then WRONG="keys on what is left out: the last line is not '$last'"; fi
fi
if [ -n "$WRONG" ]; then fail "$name" "$WRONG" "$SEEN"
else pass "$name"; fi

# 14. what cannot be read
name="14 a wrong number of arguments, a workflow that is missing or does not parse, and a part of it that is not the map or list it must be, are each a refusal that names the cause, before any command runs"
WRONG=""
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  first:
    runs-on: ubuntu-24.04
    steps:
      - name: Leave a marker
        run: touch marker
EOF
for arguments in 0 1 3; do
  given=("$TREE" "$LABEL" more)
  OUT="$(cd "$SB" && "$CHECKS" "${given[@]:0:arguments}" 2>"$SB/stderr" </dev/null)"; RC=$?
  refusal="$(cat "$SB/stderr")"
  if [ "$RC" -ne 2 ] || [ -n "$OUT" ] || [ -e "$TREE/marker" ] || [[ "$refusal" == *$'\n'* ]] ||
    [[ "$refusal" != '::error::one-image-checks: '*'usage: one-image-checks.sh <tree> <label>'*'Req 7.25'* ]]; then
    WRONG="$arguments argument(s): exit=$RC, wanted 2 and one usage line on standard error only"; SEEN="$OUT"$'\n'"$refusal"; break
  fi
done
workflow </dev/null
rm "$TREE/.github/workflows/validate.yml"
refused_unrun "no workflow file" '.github/workflows/validate.yml'
workflow <<'EOF'
name: validate
on: pull_request
jobs: [lint
EOF
refused_unrun "a workflow that does not parse" '.github/workflows/validate.yml' 'YAML'
workflow <<'EOF'
- name: validate
- jobs
EOF
refused_unrun "a workflow that is a list" '.github/workflows/validate.yml' 'map'
workflow <<'EOF'
name: validate
on: pull_request
EOF
refused_unrun "a workflow without jobs" 'jobs' 'map'
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  - lint
EOF
refused_unrun "jobs that is a list" 'jobs' 'map'
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  first:
    runs-on: ubuntu-24.04
    steps:
      - name: Leave a marker
        run: touch marker
  lint:
    runs-on: ubuntu-24.04
EOF
refused_unrun "a job without steps" 'lint' 'list'
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  first:
    runs-on: ubuntu-24.04
    steps:
      - name: Leave a marker
        run: touch marker
  lint:
    runs-on: ubuntu-24.04
    steps: text
EOF
refused_unrun "steps that is text" 'lint' 'list'
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  first:
    runs-on: ubuntu-24.04
    steps:
      - name: Leave a marker
        run: touch marker
  lint:
    runs-on: ubuntu-24.04
    steps:
      - text
EOF
refused_unrun "a step that is text" 'lint' 'map'
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  first:
    runs-on: ubuntu-24.04
    steps:
      - name: Leave a marker
        run: touch marker
  lint:
    runs-on: ubuntu-24.04
    steps:
      - name: Do the work
        env: text
        run: touch marker
EOF
refused_unrun "a step's env that is text" 'Do the work' 'map'
if [ -n "$WRONG" ]; then fail "$name" "$WRONG" "$SEEN"
else pass "$name"; fi

# 15. a working-directory that leaves the tree
name="15 a working-directory that leaves the tree, by '..' or as an absolute path, is a refusal that names the step and the directory, before any command runs"
WRONG=""
mkdir "$SB/elsewhere"
for directory in '../elsewhere' "$SB/elsewhere"; do
  workflow <<'EOF'
name: validate
on: pull_request
jobs:
  lint:
    runs-on: ubuntu-24.04
    steps:
      - name: Leave a marker
        run: touch marker
      - name: Work outside
        run: pwd
EOF
  printf '        working-directory: "%s"\n' "$directory" >> "$TREE/.github/workflows/validate.yml"
  refused_unrun "working-directory: $directory" 'Work outside' "$directory"
done
if [ -n "$WRONG" ]; then fail "$name" "$WRONG" "$SEEN"
else pass "$name"; fi

# 16. a tree given as a relative path
name="16 a tree given as a relative path is GITHUB_WORKSPACE as an absolute path to every step, and the steps run in the tree and in their working-directory"
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  lint:
    runs-on: ubuntu-24.04
    steps:
      - name: Work in the tree
        run: printf '%s\n' "$PWD" "$GITHUB_WORKSPACE" > seen
      - name: Work below
        working-directory: sub
        run: printf '%s\n' "$PWD" "$GITHUB_WORKSPACE" > seen
EOF
mkdir "$TREE/sub"
RUN_TMP="$(mktemp -d "$SB/tmp.XXXXXX")"
OUT="$(cd "$SB" && TMPDIR="$RUN_TMP" "$CHECKS" "$(basename "$TREE")" "$LABEL" 2>"$SB/stderr" </dev/null)"; RC=$?
SEEN="$OUT"$'\n'"$(cat "$SB/stderr")"
seen="$(cat "$TREE/seen" "$TREE/sub/seen" 2>/dev/null)"
want="$TREE
$TREE
$TREE/sub
$TREE"
if [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$SEEN"
elif [ "$seen" != "$want" ]; then fail "$name" "the directory and the GITHUB_WORKSPACE of the two steps are not these lines:" "$want" "they are:" "$seen"
else pass "$name"; fi

# 17. a step without a name
name="17 a run step without a name goes by 'Run ' and the first line of its run text that is not blank or a comment, in its group line and when it fails"
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  lint:
    runs-on: ubuntu-24.04
    steps:
      - run: echo one
      - run: |
          # a comment is not the name

          exit 3
          scripts/a.sh
EOF
run
want="::group::$LABEL: Run echo one
one
::endgroup::
::group::$LABEL: Run exit 3
::endgroup::
::error::one-image-checks: $LABEL: step 'Run exit 3' failed with exit 3: scripts/a.sh (Req 7.26)
$LABEL: failed: step 'Run exit 3' (exit 3): scripts/a.sh
$LABEL: 2 step(s) ran, 1 failed, 0 left out"
if [ "$OUT" != "$want" ]; then fail "$name" "standard output is not these lines:" "$want" "it is:" "$SEEN"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$SEEN"
else pass "$name"; fi

# 18. a step's standard error
name="18 a step's standard error stands in its group, in the order it was written, and the script's own standard error is empty"
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  lint:
    runs-on: ubuntu-24.04
    steps:
      - name: Write to both
        run: |
          echo "first, to standard output"
          echo "second, to standard error" >&2
          echo "third, to standard output"
EOF
run
errors="$(cat "$SB/stderr")"
want="::group::$LABEL: Write to both
first, to standard output
second, to standard error
third, to standard output
::endgroup::
$LABEL: 1 step(s) ran, 0 failed, 0 left out"
if [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$SEEN"
elif [ "$OUT" != "$want" ]; then fail "$name" "standard output is not these lines:" "$want" "it is:" "$OUT" "standard error is:" "$errors"
elif [ -n "$errors" ]; then fail "$name" "standard error is not empty, it is:" "$errors"
else pass "$name"; fi

# 19. a job that waits for the job that calls this script
name="19 every step of a job whose needs, text or list, names the job that calls one-image-checks.sh is left out with that reason and not judged, and needs on a job that waits only for an ordinary one is a refusal that names the key"
WRONG=""
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  text-gate:
    needs: copies
    if: always()
    runs-on: ubuntu-24.04
    steps:
      - env:
          COPIES: ${{ needs.copies.result }}
        run: |
          touch gated
          [ "$COPIES" = "success" ]
      - name: Say how it went
        if: failure()
        shell: bash
        run: echo "${{ needs.copies.result }}" > gated
  lint:
    runs-on: ubuntu-24.04
    steps:
      - name: Do the work
        run: touch worked
  copies:
    runs-on: ubuntu-24.04
    steps:
      - name: Check the copy
        run: scripts/one-image-checks.sh copy "a label"
  list-gate:
    needs: [lint, copies]
    if: always()
    runs-on: ubuntu-24.04
    steps:
      - env:
          COPIES: ${{ needs.copies.result }}
        run: test "$COPIES" = success
EOF
run
waits="its job needs a job that calls one-image-checks.sh, and that one is left out"
want="$LABEL: left out: Run touch gated: $waits
$LABEL: left out: Say how it went: $waits
::group::$LABEL: Do the work
::endgroup::
$LABEL: left out: Check the copy: its job calls one-image-checks.sh, which would run itself
$LABEL: left out: Run test \"\$COPIES\" = success: $waits
$LABEL: 1 step(s) ran, 0 failed, 4 left out"
if [ "$RC" -ne 0 ]; then WRONG="jobs that need the job that calls the script: exit=$RC, wanted 0"
elif [ "$OUT" != "$want" ]; then WRONG="jobs that need the job that calls the script: standard output is not these lines:"$'\n'"$want"$'\n'"it is:"
elif [ ! -e "$TREE/worked" ] || [ -e "$TREE/gated" ]; then WRONG="jobs that need the job that calls the script: the ordinary step did not run, or a gate's step did"; fi
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  lint:
    runs-on: ubuntu-24.04
    steps:
      - name: Leave a marker
        run: touch marker
  copies:
    runs-on: ubuntu-24.04
    steps:
      - name: Check the copy
        run: scripts/one-image-checks.sh copy "a label"
  after-lint:
    needs: [lint]
    runs-on: ubuntu-24.04
    steps:
      - name: Do the work
        run: touch marker
EOF
refused_unrun "needs on a job that needs only an ordinary job" "job 'after-lint'" "'needs'"
if [ -n "$WRONG" ]; then fail "$name" "$WRONG" "$SEEN"
else pass "$name"; fi

# 20. a step the script cannot name
name="20 a step without a name that has neither run nor uses, or whose run text holds only a comment, is a refusal that names its job, before any command runs"
WRONG=""
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  lint:
    runs-on: ubuntu-24.04
    steps:
      - name: Leave a marker
        run: touch marker
      - id: nothing
EOF
refused_unrun "a step with only an id" "job 'lint'" 'neither run nor uses'
workflow <<'EOF'
name: validate
on: pull_request
jobs:
  lint:
    runs-on: ubuntu-24.04
    steps:
      - name: Leave a marker
        run: touch marker
      - run: |
          # only a comment
EOF
refused_unrun "a step without a name whose run text holds only a comment" "job 'lint'"
if [ -n "$WRONG" ]; then fail "$name" "$WRONG" "$SEEN"
else pass "$name"; fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all one-image-checks tests passed"
