I found three medium findings, four low ones and some document errors. The rule works on its own examples and passes the real workflows. The gaps are other ways to export a shell function, a job's `container.env` and a custom `shell:`, other ways to write the env file, and tests that wrong code passes. I reviewed f9eea3aa from a `git archive` copy, so the repository is untouched (status clean). Raw outputs are in `/workspace/tmp/dhc-lows-batch3-a-20261215/review4/results.txt`, the probe roots in `/workspace/tmp/dhc-lows-batch3-a-20261215/review4/probes/`.

Each lint probe below is a sandbox root with one declared workflow, run as `scripts/lint-workflow-policy.sh <root>`. Each "bash runs it" line was measured in bash 5.2.15.

## Medium

**1. Other ways to export a function pass the lint** (`scripts/lint-workflow-policy.sh:230-231, 249`)
- **Passes with rc=0, and bash runs the function (SHADOW printed) in each case:**
  - `set -a` followed by `trivy() {…}`
  - `declare -f -x trivy`
  - `typeset -fx trivy`
  - `export -f -- trivy`
  - `export -f "trivy"`
  - `env 'BASH_FUNC_trivy%%=() {…}' scripts/scan-image.sh …`
  - `echo 'BASH_FUNC_trivy%%=() {…}' >> "$GITHUB_ENV"`
- **Why the BASH_FUNC_ line passes:** `steer_assigned` reads `\w*` and then asks for `=`, but the name ends in `%%`. Reading case E, the measured attack, was exactly this `BASH_FUNC_…%%` route.
- **Caught:** `export -f a b` and `declare -fx`. In a step's `env:` block, `BASH_FUNC_trivy%%` is refused.
- **Documents:** the manual (`user-manual.md:3503`) promises "a `BASH_FUNC_` name, `export -f`".
- **Change:**
  - match `BASH_FUNC_[^=\s]*(=|<<)`;
  - accept `-f` and `-x` in any order and in separate words, for `declare`, `typeset` and `export`, and allow `--` or quotes before the name;
  - refuse `set -a`, `set -o allexport` and `bash -a` in run text.

**2. A job's container env and a custom shell pass** (the steering loop reads only `spec["env"]`, `step["env"]` and `step["run"]`)
- **Passes with rc=0:**
  - `container: {image: …, env: {XDG_CACHE_HOME: /tmp/c}}`
  - `container.options: --env HOME=/tmp/h`
  - a step's `shell: env XDG_CACHE_HOME=/tmp/c bash -e {0}`
  - a workflow's `defaults.run.shell: env BASH_ENV=/tmp/steer.sh bash -e {0}`
- **Effect on GitHub:** GitHub documents `container.env` and the custom shell `command … {0}`. I did not run either on GitHub.
- **Against the requirement:** Req 7.10 says "a job, a step … sets".
- **Change:** read `container.env` like a job's env block, and search `container.options` and every `shell:` (the step's and both `defaults`) for steering names.

**3. Tests that wrong code passes.** Each mutant ran on a scratch copy.
- **The lint suite and the real tree both pass:**
  - M1: only XDG_CACHE_HOME, BASH_ENV and TRIVY_SKIP_DIRS refused;
  - M3: `HOME` dropped;
  - M4: `declare -fx` dropped;
  - M5: `BASH_FUNC_` dropped;
  - M9: declarations ignored.
- **The smoke suite passes ("all consumer-smoke tests passed"):**
  - S1: only `TRIVY_SKIP_DIRS` checked;
  - S2: every `TRIVY_` name refused, `TRIVY_DB_REPOSITORY` included;
  - S3: exit 2 ignored, so the recipe runs anyway.
- **S2 breaks the live rescan.** The rescan step carries the top-level `TRIVY_DB_REPOSITORY`. With it set to the declared value, S2 prints `::error::consumer-smoke: the environment sets TRIVY_DB_REPOSITORY , so the published recipe was not run …` and exits 1, so the smoke would be red every day.
- **Change:**
  - in the smoke suite, a passing case with the declared `TRIVY_DB_REPOSITORY`, a second name such as `TRIVY_VEX`, the address mismatch case, and the exit-2 case;
  - in the lint suite, cases for `HOME=`, `declare -fx` and a `BASH_FUNC_` env key.

## Low

**4. On a refusal, the rescan summary reads like a clean smoke** (`rescan.yml:708-716, 1340`)
- **Input:** the step's lines run locally with `TRIVY_SKIP_DIRS` set.
- **Output:** the step exits 1 and writes no `smoke.json`. The outputs then become `failed_steps=0`, `missing=0`, `suppressed=0`, `unneeded=0`, so the summary says "0 failed step(s) … 0 missing", and no smoke section is printed (`:1399`). The address mismatch and the exit-2 path (an unreadable policy) give the same zeros.
- **Change:** write a `refused` or `not run` output, and say it by name, as the rescan's own F58 rule (R10) already asks: a check not made is named, never counted as 0.

**5. Other ways to set a variable or write the env file pass**
- **Passes with rc=0, and bash sets the value each time:**
  - `printf '%s=%s\n' XDG_CACHE_HOME /tmp/c >> "$GITHUB_ENV"`
  - `printf '%s<<%s…' BASH_ENV …`
  - `export XDG_CACHE_HOME+=/tmp/c`
  - `read -r XDG_CACHE_HOME` with `export`, or after `set -a`
  - `for XDG_CACHE_HOME in …; do export …`
  - `printf -v XDG_CACHE_HOME`
  - `: "${XDG_CACHE_HOME:=/tmp/c}"`
  - `eval`
  - a `github-script` step running `core.exportVariable('XDG_CACHE_HOME', …)`
- **Change:** refuse any bare steering name in run text, meaning one not preceded by `$` or `{`, plus the `:=` form. Or list these limits in the manual and in the comment at `:214-228`.

**6. A declared name written in the `<<` form still passes** (`lint:225-226`)
- **Input:** `printf '%s\n' 'TRIVY_DB_REPOSITORY<<E' 'example.invalid/trivy-db:2' 'E' >> "$GITHUB_ENV"`
- **Output:** rc=0. The comment says "A declared name set there fails above as set again", which is false for `<<`.
- **Run-time cover:** `trivy-env-check.sh` refuses the wrong address when the step runs: `TRIVY_DB_REPOSITORY is 'example.invalid/trivy-db:2', not the address the policy file declares …`.
- **Change:** let the set-again rule match `<<` too, or correct the comment.

**7. False refusals on plausible text.** The real workflows all pass.
- **Refused:**
  - a comment `# On the runner HOME=/home/runner…`
  - `echo "HOME=$HOME"`
  - `docker run -e HOME=/tmp …`, which sets a container's environment, not the step's
  - `printf 'XDG_CACHE_HOME=/cache\n' > app.env`
- **A comment that mentions `export -f`:** the comment `# never export -f trivy here: every bash below would run it` gives 8 annotations, naming `here:`, `every`, `bash` and the other words as functions.
- **Manual:** the steering row (`user-manual.md:3828`) says only "Remove it". Unlike the set-again row, it gives no advice to reword a comment.
- **Change:** read one name per word up to a separator, skip comment lines, and add the reword advice.

**8. Documents**
- `triage/README.md:166-167`, "checks the step's environment the same way": `trivy-env-check.sh` with `XDG_CACHE_HOME`, `HOME` and `BASH_ENV` set gives rc=0. It checks `TRIVY_` names only.
- `user-manual.md:3829` lists one refusal shape. It leaves out the address mismatch line and the exit-2 path.
- `user-manual.md:3503`:
  - a period is missing in "(Req 7.10) A variable";
  - `declare -fx` is not named there, though the code refuses it;
  - "a `BASH_FUNC_` name" holds for env blocks only.
- `consumer-smoke.sh:63-67`: the exit list is not updated for the environment refusal (exit 1) or an unreadable policy (exit 2).
- `design.md:1905-1910`, `lanes.md:241` and `triage/README.md:162-165` all say "set by a job, a step or a write to `$GITHUB_ENV`". Findings 2 and 5 show cases this does not cover.
- The lint's header (`:1-66`) does not mention the steering rule.

## Outside the requirement's list (facts only)
- **`$GITHUB_PATH`:** `echo /tmp/fakebin >> "$GITHUB_PATH"` passes. `build.yml:356, 387` and `rescan.yml:192` put trivy on PATH this same way, so a later write of another folder puts its own `trivy` first.
- **Remote reusable workflow:** its `with:` is not read. There is none in the repository today.
- **`ENV` is not a gap:** non-interactive `sh` (dash) and `bash --posix` did not read it ("body" only). `BASH_ENV` did ("ENV-FILE-RAN body").
- **Other recipe steps:** the smoke's check covers the recipe's trivy step only. grype (`GRYPE_`) and cosign (`COSIGN_`, `SIGSTORE_`) settings are outside Req 6.70.

## Checked and sound
- **Runs at f9eea3aa:** the lint on the real tree, the lint suite and the smoke suite all pass.
- **Shapes the lint refuses:**
  - an undeclared workflow-level `XDG_CACHE_HOME`, by the existing rule;
  - `BASH_ENV<<X_DELIM`, a different delimiter;
  - `env -S 'XDG_CACHE_HOME=…'`;
  - `declare -x XDG_CACHE_HOME=`;
  - `typeset -x HOME=`;
  - `HOME` and `BASH_FUNC_trivy%%` in a step's `env:` block;
  - a declared name in a job's `env:` block, as set again.
- **Reads pass:** `${HOME}`, `$XDG_CACHE_HOME`, `case … TRIVY_*=*`.
- **Smoke order:** the check runs after the two policy reads and before `mktemp` and every recipe step. Test 27's stub log shows no cosign, trivy, grype or docker call.
- **Smoke message:** the line the step prints matches the manual word for word, on a line of its own. The mismatch path names Req 7.13, and on exit 2 `triage-policy` names the cause.
- **Readings:** cases E, F, G and H (`review-results.txt:9-12`) match the "measured on 2026-12-15" sentences in the manual and the lint comment. The amendment's own example (test 21) is refused.

**Decision for you:** whether findings 1 and 2 (other ways to export a function, `container.env` and `shell:`) are fixed in #545 or recorded as limits in the manual and the lint comment.
