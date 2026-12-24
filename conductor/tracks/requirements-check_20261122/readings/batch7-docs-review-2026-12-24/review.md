# Review of 98fcd9c8 (lows batch 7, documents)

## Incident: my probe script wrote into the wrong worktree

- **What happened:** a hook refused my setup command. The next script's `cd` failed and the rest ran in `/workspace/repos/dhc-pipeline/lows-batch7-code`.
- **The two files you restored:** it changed `image/valkey/image.yaml` and `image/hardened-app/image.yaml`. My last look showed neither as modified.
- **`.github/workflows/validate.yml`, not in your message:** at 03:56:09 PST the script set `permissions: write-all`, then overwrote the file with the copy from this commit. It then matched that branch's HEAD, blob `1831217a`. **Any uncommitted edit to it from before then is lost, and I cannot tell whether there was one.** Ask the slice 86b agent.
- **Suites run there between about 03:54:58 and your restore may have wrong results.** Run them again.
- **A stray `/workspace/repos/dhc-pipeline/c.yaml`:** it was gone when I last looked, and I did not remove it.
- **Results run again:** F40, F44 and F83, on fresh scratch copies. F56 could not be run (see the end).

## Findings

**1. A missing `id: checkout` would make the job green with nothing checked. Certain from GitHub's rules, not run live.**
- **Where:** `conductor/tracks/requirements-check_20261122/spec.md`, "The code pull request of batch 7", item 7.
- **What is wrong:** the condition reads `steps.checkout.outcome`, but no step in `validate.yml` has that id, and the plan does not say to add it. An unknown id gives an empty value, so every later step is skipped, and skipped steps do not fail a job.
- **The new lint cannot catch it from inside the job.** The lint on the code branch checks the id, but its own step would be skipped too.
- **Proposed wording:** "The checkout step gets `id: checkout`. The condition is `${{ !cancelled() && steps.checkout.outcome != 'failure' }}`, so a missing id runs the steps instead of skipping them all."
- **Alternative:** keep `== 'success'` and run the lint in another required job.

**2. Under 7.17, npm code runs after its signature check has failed. Certain.**
- **Where:** `requirements.md`, 7.17; `validate.yml:656-669`.
- **What is wrong:** step 123 checks the signatures of the installed npm packages, and step 124 runs them. Today a refused signature stops step 124. With 7.17 it runs anyway. The lockfile hashes still apply, and the job is still red.
- **Proposed wording for 7.17:** "...SHALL still run every later step of that job, except a step that executes what a failed step was to verify, and SHALL fail that job."
- **Proposed plan text:** step 124 also requires the outcome `success` of step 123, which then needs an id.
- **This narrows the recorded decision, so it is the owner's call.**

**3. The amendment note says 7.17 is already built. Certain.**
- **Where:** `requirements.md:114`, "Every later step now runs once the checkout has succeeded, and the job is still red."
- **Evidence:** only step 28 of 124 has an `if:`, an event filter.
- **Proposed wording:** "With 7.17 every later step runs once the checkout has succeeded, and the job stays red. Specified before it is built: batch 7's code pull request builds it."
- **The same sentence is needed for 1.6, 4.5, 5.9, 5.10 and 9.18.** The note never says their checks are still to come.

**4. The note says F44 already has a check. Certain.**
- **Where:** `requirements.md:114`, "F44 (a definition's three tags in their order) is a convention with a check (7.4)".
- **Evidence:** `docs/CONVENTIONS.md`, Naming, says "That a release carries both aliases is read at review" and gives no order. Reversed tags and a single tag both passed `lint-pins.sh`.
- **Proposed wording:** "F44 (...) becomes a convention with a check under 7.4 in the code pull request".

**5. 5.9 still promises more than the code will do. Certain.**
- **Where:** `requirements.md:239`, "in every validation run".
- **Evidence:** `lint-probes.sh` exits before printing any report if the active set or any `proofs` entry is malformed. A failed checkout or a cancelled run prints nothing either.
- **Proposed wording:** "...in every validation run whose checkout succeeded and whose active set and proof declarations are well-formed."

**6. "The seventh step" and "124 steps" are counted differently. Certain.**
- **Where:** `requirements.md:114`.
- **Evidence:** at commit 1a99634 the job had 107 steps in the file. The registry step was the 6th, with 101 behind it. The LOG's "seventh" fits only if GitHub's own "Set up job" step is counted, while 124 leaves it out.
- **Proposed wording:** "on #507 the sixth of 107 steps failed and the 101 behind it did not run".
- The code branch's lint header repeats "seventh".

**7. The F39 record does not say it departs from option 2. Certain.**
- **Where:** `low-findings.md`, F39.
- **What is wrong:** option 2 says "the steps that install tools stay as they are" and uses `!cancelled()` alone. The decision includes the install steps and adds the checkout condition.
- **Proposed addition:** "This differs from option 2 as written in two points: the installing steps carry the condition too, and it also asks for the checkout."

**8. Smaller points**
- **`docs/live-evidence.md:303`, certain:** the "and" before 7.15 was removed with no comma. Write "(...task 22.5), 7.15 (...)".
- **`design.md:2794`, certain:** the failure table lacks the new 5.10 case. Add "or with a reason of more than one line".
- **`low-findings.md`, F44, certain:** the new status says "still open", while the 2026-12-18 status, the count and the batch table say "partly fixed".
- **7.17, doubt:** "every later step" is untrue for step 28 on other events and for a cancelled run. Add "whose own condition holds, unless the run is cancelled".
- **7.17, doubt:** a step with `continue-on-error: true` would fail without failing the job. The planned lint does not refuse it.
- **7.2, doubt:** "skips with a stated reason" leaves open whether a path skipped without a reason must be linted, and nothing checks for reasons. Clearer: "outside the paths its committed configuration skips, each skip carrying its reason there".
- **5.9 and 5.10, doubt:** a one-line reason written as a YAML `|` block ends in a line break. Say that a closing line break does not count. The code branch already strips it.

## Checked and found right

- **Decisions:** all eight ticked options match the assignment. The criteria follow them, apart from the points above.
- **Numbers:** 124 steps, one with a condition, at step 28. Four skipped paths. Nine yamllint errors in nine files with `data/` checked.
- **F82:** the new comments leave yamllint's file list unchanged, and `yamllint .` reports no errors.
- **Examples run on proper copies:**
  - A look-alike frontend on hardened-app passes `lint-pins.sh`.
  - `write-all` ends in a Python traceback.
  - The second line of a none reason is not printed.
  - A fenced `## fake heading` resolves.
- **Ledger:** no new sentence claims a run that did not happen. Row 7.17 is unexercised, valkey's issue is an https address, no none proof is declared, and the LOG has no fenced heading line. The ledger, conventions and statement-citation lints pass.
- **The GitHub Actions condition, by reading:**
  - With the id in place it works. `!cancelled()` replaces the default "only after success" rule, and the `${{ }}` is needed because YAML reads a leading `!` as a tag.
  - Files and PATH entries from earlier steps remain available after a failure.
  - If yamllint itself fails, the packages are already installed. If pip fails, the steps using yamale fail as well.
  - If crane or cosign is not installed, the real-tool suite refuses with exit 2, so it does not pass falsely.
  - Steps 27 and 28 each fetch their own base.

## Could not check

- **F56's `issue: n/a`:** yamale is not installed here. The schema says `str()`, which takes any text, so this is by reading only.
- **Any live GitHub Actions behaviour, and the run ids in the ledger:** no network was allowed.
- **The owner's own words:** I compared only with the decisions recorded in `low-findings.md`.
