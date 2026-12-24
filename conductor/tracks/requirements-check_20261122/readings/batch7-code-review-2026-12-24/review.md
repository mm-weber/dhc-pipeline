## Findings

No blocking finding.

### Should fix

**1. `continue-on-error` on the checkout can turn the job green with every check skipped.** `scripts/lint-validate-steps.sh:52` and `:58-71` never read `continue-on-error`.
- **Evidence:** probe copies with `continue-on-error: true` on the checkout, on a later step and on the job all passed.
- **Why it matters:** GitHub keeps `outcome` as `failure` for such a checkout, but the job goes on. All 125 later steps are then skipped and the job is green. Before this branch the later steps would have run and failed. On a later step, the flag hides that step's failure, and Req 7.17 says the job shall fail. Today's workflow has no `continue-on-error` in this job, so this is a gap in the lint, not a live fault.
- **Fix:** refuse any `continue-on-error` other than a literal false on the job, the checkout and every later step, as `lint-release-steps.sh` does. Add one test for each place.

**2. The further condition can undo the rule.** `scripts/lint-validate-steps.sh:61`. The line checks only how the text starts and ends. All of these passed:

| Further condition | Effect |
|---|---|
| `&& (success())`, `&& (!failure())`, `&& (job.status == 'success')` | An earlier failure skips the step again, which is F39 itself |
| `&& (github.event_name == 'push') \|\| (always())` | The step runs even when the checkout failed |
| `&& (false)` | The step never runs |

- The manual says "Not held: what a further condition says" (`docs/user-manual.md:3889`), so part of this is a stated limit. But the first two rows contradict what the lint says it holds.
- **Fix:** require the first parenthesis to close at the end of the text. Refuse `success(`, `failure(`, `always(`, `cancelled(` and `job.status` inside it.

**3. The id check misses two spellings.** `scripts/lint-validate-steps.sh:68`. The pattern finds only lower-case `steps.<id>`.
- **Evidence:** `steps['gone'].outcome == 'success'` and `Steps.gone.outcome == 'success'` both passed with no step `gone`. GitHub accepts both spellings, so the step would silently never run.
- **Fix:** match without regard to case, and refuse the bracket form.

**4. A syntax line whose frontend is not pinned still passes.** `scripts/lint-pins.sh:312` and `:318`.
- **Evidence:** `# syntax=dhi.io/build:2-alpine3.23 @sha256:<64 hex>` (a space before the `@`) and `... x@sha256:<64 hex>` gave no syntax finding. The digest is searched anywhere on the line, while the new name check reads only the first word. As I know BuildKit, it also uses only the first word, so the frontend is a floating tag, which Req 1.6 refuses.
- The digest half is older than this branch, but the new code already isolates the right word.
- **Fix:** test the digest on that first word, anchored at its end. Add this line as a test.

**5. Several new tests stay green with their rule weakened.** I changed the code on a copy and ran the suites (a cut-down one for `lint-pins`).

| Rule | Weakening that survived | Missing test |
|---|---|---|
| Frontend name, `lint-pins.sh:321` | any name containing `dhi.io/build`; any name starting `dhi.io/` | `ghcr.io/x/dhi.io/build`, `dhi.io/other` |
| `tags:` that is no list, `lint-pins.sh:426` | skipping it, as before | `tags:` left empty, `tags: 1.0.0-alpine3.23` |
| Issue address, `chart/chart.schema.yaml:43` | `http` allowed; any scheme; anything after `https://` | an `http://` address, one with a space |
| End of the condition, `lint-validate-steps.sh:61` | dropping the `endswith` check | text after the last parenthesis |
| Fences in `lint-live-evidence.sh:141-149` | inline-code guard, tildes, indentation, closing rule: each removed alone | the 7b and 7c cases of `lint-log-anchors_test.sh` |
| Reason of one line, `definition-lib.sh:249` | judging without stripping the ends | a reason with blank lines before or after it |

The fence rule is copied into two scripts, and only the copy in `lint-log-anchors.sh` is fully tested. Add the cases, or share the reader.

### Minor

**6. The Renovate step does not name the install it depends on.** `.github/workflows/validate.yml:806` asks only that the signature check succeeded. `npm ci` (line 794) also verifies packages, by their sha512, so Req 7.17's exception covers it too.
- I found no way through: with a wrong hash, `npm ci` (npm 10.8.2, local registry) exited 1 and left no `node_modules`.
- **Fix:** give the install step an id and require its success as well, so this does not rest on npm's cleanup.

**7. A `kind: chart` reason of several lines can declare another definition as `none`.** `scripts/definition-lib.sh:252` prints it unchecked.
- **Evidence:** with the reason `"x\nother\tnone\tsmuggled"` on `app`, `lint-probes.sh` printed `other: proof none, smuggled` and exited 0, although `other` had no chart and no entry. The output format is older than this branch, and Req 5.10 names only `none` reasons.
- **Fix:** apply the one-line rule to every reason.

**8. The issue address accepts values that lead nowhere.** `chart/chart.schema.yaml:43` takes `https://n/a`, `https://todo` and `https://?`. The comment above it says "so the ask can be followed up".
- **Fix:** require a dot in the host and a path.

**9. A definition with no `tags:` key passes the three-tag rule.** `scripts/lint-pins.sh:426`. The script header says so, but `docs/CONVENTIONS.md:31-35` says `tags:` "holds exactly three" without that exception. `build.yml` reads `.tags[]` with no check for an empty list beside it.
- **Fix:** refuse a missing key, or state the exception.

**10. Documents.**
- `docs/lanes.md:292`: a comma is missing between `F24, F25)"` and `"release steps stay stopped`. The row's requirement column names Req 2.26 but not 7.17, and it does not say what the new lint holds.
- `docs/user-manual.md`, troubleshooting tables: no row for three new refusals: `compat.issue: '…' is not a regex match.`, `permissions must be a map of scopes`, and the reason of more than one line.
- Three comments still list only "a none without a reason": `scripts/lint-probes.sh` (header), `catalogue-policy.yaml:137` and `catalogue-policy.schema.yaml:375`.

## Checked and found right

- **`validate.yml`, old against new:** all 124 old steps are there, in the same order, unchanged except for `if:` and one `id:`. Two steps are new, and the other jobs are identical. The one older condition is kept inside the new one.
- **Running after a failure:**
  - The kyverno and lychee steps install and run in one step, so a failed install stops them.
  - The crane and cosign folder reaches `PATH` only after both installs pass; without the pinned versions the real-tool suite exits 2.
  - `install-tool.sh` copies a file only after its checksum matches.
- **Repository state:** the step, workflow-policy, evidence, conventions, probe, compat, policy-schema and LOG lints pass on the branch. yamllint printed only line-length warnings in the part I read.
- **Suites:** those for validate-steps, log-anchors, live-evidence, workflow-policy, definition-lib, compat and probes pass.
- **F40:** another frontend, a second syntax line, `docker-image://`, `# syntax =` with spaces and upper-case `SYNTAX` are all refused.
- **F44:** a wrong count and a wrong order are refused, and removing either check turns its test red.
- **F83:** both sides are named without a traceback, and the tests fail when the check is removed. `lint-rescan-reads.sh:1115` already handled `write-all`.
- **F89:** every fence weakening I tried in `lint-log-anchors.sh` was caught. I found no third script that reads headings from `triage/LOG.md`.
- **Message texts:** the new manual rows for the tag, frontend and step-condition messages match the code.

## Not checked

- **GitHub's own behaviour:** nothing ran on a runner. Findings 1 to 3 rest on GitHub's documented rules, and finding 4 on my knowledge of BuildKit.
- **`npm audit signatures`:** its verdict on a partly installed tree needs the network. My one attempt, meant to run offline, still tried to reach the Sigstore key server. The firewall refused it, but it was an attempted connection despite your "no network" rule.
- **The full `lint-pins_test.sh`:** I ran only its new cases 242 to 245. The edited older cases (14, 19 and the one without VERSION) and `lint-pins.sh` on the whole repository were not run.
- **The other suites** in `validate.yml`.

The clone is unchanged. The probe files are beside it, in `/tmp/claude-1000/s/883754908462/scratchpad/agents/review7code`.
