# The low findings, F39 to F94: suggestions

One suggestion per finding of [low-findings.md](./low-findings.md), with the reason. Kept apart from the decision sheet so the owner can decide first and compare after. Where a suggestion follows a pattern the owner already chose for F1 to F38, it names it:

- **The F3/F4/F24 rule:** a read that fails stops the step by name; it is never replaced by an empty value.
- **The F9 rule:** skipped, counted, the run red at the end by name.
- **The F20 rule:** a daily report that could not evaluate says so by name; it never prints "none" or 0.
- **The F21 rule:** missing evidence fails by name; findings do not gate.
- **The F23 case:** where the documents call a rule lint-enforced and it is not, make the lint true.
- **F35/F36:** a list that claims to be complete gets a check.
- **F38:** narrow the requirement when it asks for more than is useful.

**Refreshed 2026-12-03.** Each finding now carries a dated status line, read against main at 7c6024e (see the status section and the batches at the top of [low-findings.md](./low-findings.md)). The suggestions themselves were not rewritten.

## F39: A failing validate step hides the lints after it

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 2. **Why:** it is the D1 rule the owner already chose for the rescan (lint-rescan-steps.sh: a step added without `always()` fails by name), applied to validate, and it is cheap. It also lifts four PARTIAL criteria and makes F61's line print on more runs. The valkey date makes the case concrete: a compat lapse is a monthly possibility now (review_by 2026-12-24), and on such a day every PR's other lints go dark. Unsure only about the install steps: before the slice, list which lints need what earlier steps install, so the conditions do not turn one failure into ten.

## F40: The lint does not check which build frontend a definition names

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 2. **Why:** one slice, inside a pull request (cluster 3.12) that already changes the same lint, and it closes the only case that would pass silently. It is the F5 rule the owner chose (a builder reference outside the lint's keys should not pass) applied to the one reference F5 does not read: F5 reads definitions as YAML, and `# syntax=` is a comment, so F5's fix does not cover it.

## F41: CONVENTIONS.md still says the drill definition declares a none proof

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** one sentence, and cluster 3.15 already edits this file, so it costs nothing extra. Leaving a false present-tense claim in the conventions is what the documentation track was set up to remove.

## F42: The builder contract says nothing downstream reads a definition; several steps do

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** the F38 pattern: when a sentence asks for more than the design gives, and the design is fine, the sentence is narrowed to what is true. The definition fields are a stable, small interface; naming them makes the seam honest at the cost of one paragraph.

## F43: The manual's list of validate checks is incomplete and out of order

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 2. **Why:** phase 3 adds at least five new lints (clusters 3.11, 3.12, 3.14, 3.15, 3.16), so a hand-kept ordered list would be wrong again within weeks. The F38 pattern: narrow the claim to what can stay true. The scripts table already carries the detail.

## F44: Only the version part of a tag is checked

**Status 2026-12-03 (main 7c6024e): partly fixed by #469.** The suggestion below was written before that change; the sheet's status line says what remains.

**Suggested:** option 2. **Why:** F28 is already decided and touches the same lines; spelling out count and order costs one test case and protects the one place (build.yml:382) that silently trusts the order. This is the F35/F36 pattern in small: where code depends on a list's shape, the shape gets a check.

## F45: Two publish reasons publish without showing what changed in the package set

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 3. **Why:** the F38 pattern: the requirement asks for a diff in cases where there is often nothing to diff against, and the code already names the reason. Option 2 adds output nobody has missed. Unsure about how often `platform-set-differs` happens with readable sides; if the LOG shows it in real nightlies, option 2's first half becomes worth one slice.

## F46: The tag step moves every tag before it checks any

**Status 2026-12-03 (main 7c6024e): fixed by #471.** The suggestion below is kept as the record; there is nothing left to decide unless the owner wants to.

**Suggested:** option 1. **Why:** the case is not expected (a single-source create copies the index), lanes.md already tells the truth, and the code's red run names the tag. Making the manual match is the cheap honest fix. If the owner wants the behaviour the manual describes, option 2 needs one measurement first: whether the dry-run output hashes to the pushed digest on a real release.

## F47: The rescan's switch step cannot fail on a malformed switch

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** the F3/F4/F24 rule the owner applied to the rescan's other reads: a read that fails stops the step by name, it is not replaced by an empty value. The fix is two lines and closes lanes.md:755's open item. The only path to it is the admin bypass, so it is low, but the cost is lower.

## F48: The release-step lint does not see continue-on-error

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** one slice in a lint that exists for exactly this rule (Req 2.26), so the rule stops resting on an accident of data flow. It is the same shape the owner chose for F21 and F33: the property is held by a named check, not by what happens to fail next.

## F49: The manual's cron table names one publish reason of several

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** two table cells, and the corrected wording states the actual rule ("equality must be proven") in fewer words than today's. It can ride in the documents cluster (3.17).

## F50: Decision 6 says attestations use --recursive, and cites retired criteria

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 2. **Why:** design decisions in this file are kept as dated records and corrected by notes (design.md:317-322 is the precedent, and F51 relies on it), so a note keeps both the history and the truth. Option 1 is equally cheap if the owner prefers decisions to read as current. Goes with F51 (same decision, same pull request).

## F51: Decision 6 still says workflows read the switches with yq

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** one clause, in the same edit as F50. Option 2 is defensible because the correction exists; the clause only saves a reader from acting on the first sentence.

## F52: The manual's artifact list calls BuildKit provenance the verifiable link and leaves out the SLSA statement

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** F37's fix decides what the provenance claims are per mode; this list is one more place that states them, so it belongs in the same pull request and costs one paragraph. Doing it apart (option 2) risks two documents with two wordings, which is the problem F37 fixes.

## F53: Decision 10 says the manual's recipe runs daily; the README's copy is what runs

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** cluster 3.2 already changes the smoke test (F11) and so changes what "verbatim" means; fixing the sentence there costs nothing. Option 2 is honest too: the drift check makes "manual" and "README" the same text.

## F54: The documents say every built-in Renovate manager is off; two are on

**Status 2026-12-03 (main 7c6024e): partly fixed by #469.** The suggestion below was written before that change; the sheet's status line says what remains.

**Suggested:** option 1. **Why:** the cluster that changes Renovate's documents is the natural place, and the statement matters more after it: F12's fix makes the github-actions manager actually produce pull requests.

## F55: lanes.md draws a refused refresh as a dead end; Renovate still opens the pull request

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** the behaviour is now measured (F12's debug run), the fix is two labels, and cluster 3.13 already redraws this lane's Renovate side. A diagram that hides the pull request a refusal produces would mislead the owner on the next refused bump.

## F56: The README half of the compat decision is unchecked

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1, or 2 if the owner wants one cheap guard. **Why:** in F28 the owner kept README deviations held at review; the compat README is the same kind of prose, and the dated metadata (with F17's 92-day ceiling, cluster 3.11) already forces a re-decision. Option 2 is one line of schema and stops a placeholder `issue`; option 3 is more than the finding is worth for one variant.

## F57: cert-manager's CRD install flag is a deviation the README does not list

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** it makes the tested install and the documented install the same thing, and makes CONVENTIONS.md:353 true, which F28's check then holds. One measurement settles the risk: render the chart with the setting and run the Kyverno policies on it (`scripts/render-chart.sh` and the chart gate) before the slice. If a policy refuses the CRDs, fall back to option 2.

## F58: Two cases skip the daily compat-lapse report

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** it is the F20 shape the owner already decided: a daily report that did not run must not print "none" (or "0"); it says by name that it could not evaluate. Two small slices. Option 2 is defensible because both inputs need a bypass of validate; if the owner treats the admin bypass as out of scope for daily reports, choose 2.

## F59: CONVENTIONS.md says there is no kyverno binary in the devcontainer

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** the sentence is false and points to a CLAUDE.md that says the opposite; pointing at install-tool.sh gives contributors CI's exact version, which matters because local measurements (F16's) were taken on a different one. Aligning the Dockerfile is useful but belongs to the workspace, not this repository.

## F60: The hardened-app README says the image is private

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** one line, false today, and a consumer reads it first. Any documents pull request can carry it.

## F61: The none-proof report is not printed on every validation run

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 2 if F39 takes option 2, otherwise option 1. **Why:** with F39's fix the main cause disappears and the multi-line refusal is one small slice in the one reader. Without it, nothing is declared today and every skipped run is red, so leaving it is defensible; narrowing eleven sentences (option 3) costs more than the gap.

## F62: A pull request changing only test/go.mod runs no e2e test, though the documents say a harness change smoke-tests

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** the documents' intent is right and the gap is one regular expression; the pull requests it misses are opened automatically by the gomod manager, so they come often and unreviewed in detail. It fits cluster 3.5 (F2, e2e coverage), which already reopens the e2e selection.

## F63: design.md says e2e-framework creates the kind cluster; in CI the workflow does

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** one sentence, and the split (who owns the cluster) is the kind of detail that is asked about in an interview setting. Any documents pull request can carry it.

## F64: Nothing links a fix decision to a pull request

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 2. **Why:** the F38 pattern: the criterion asks for a record nobody uses, while the stronger control (close on evidence) is already built. Narrowing the sentence makes the PARTIAL verdict a HELD one at the cost of a sentence. Option 1 is equally honest if the owner reads 6.5 as satisfied by the ruleset.

## F65: Only files named .trivyignore* count as Trivy ignore files, and temp/ and node_modules/ are skipped at any depth

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** the documents call the rule lint-enforced and it is not, which is the F23 case: the owner chose to make the lint true rather than soften the words. The hole was found once already (2026-08-04) and left open, and a config file Trivy reads by default is a realistic way to suppress a finding with no owner and no expiry. Unsure about Trivy's config lookup; reading Trivy 0.72's documentation for the default config path settles whether `trivy.yaml` belongs in the check.

## F66: The LOG citation is checked for existence, not for its evidence

**Status 2026-12-03 (main 7c6024e): partly fixed by #463.** The suggestion below was written before that change; the sheet's status line says what remains.

**Suggested:** option 2. **Why:** F22 already makes the lint read the cited section, so asking that the section names the CVE is a few lines in the same slice series and turns "a heading exists" into "the heading is about this statement". Unsure whether all six existing entries name their CVE id in the section: running the new check over them before the slice settles it (if several fail only by alias, accept the alias).

## F67: "Never cite a module-level result" is not enforced

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** F22 already creates the field where the evidence is named; defining the `govulncheck` kind so it excludes module level is the cheapest way to make Req 6.16 a check rather than a reminder, and it costs one test case in a slice already planned.

## F68: A dead exception is not reported when a live sibling shares its id and statement

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** the report already chose the statement as the key on purpose (:76-78); making the key unique is one lint rule and avoids re-implementing Trivy's path matching. Option 3 is defensible for a latent case; option 1 costs about the same as a sentence explaining why it is safe.

## F69: "Attested" on the page means today's document was compiled, and a skipped digest shows "not attested" though it is

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** the case that would matter (a false "attested") cannot reach the page, and the remaining one sits next to "not scanned" on the same row. Making the manual's sentence true costs two sentences; option 2 is more code for a rare day.

## F70: The "scanned without its VEX" safeguard can never trigger

**Status 2026-12-03 (main 7c6024e): partly fixed by #456.** The suggestion below was written before that change; the sheet's status line says what remains.

**Suggested:** option 1. **Why:** it reuses the mechanism the owner chose in F9 (skipped, counted, run red by name) instead of keeping a second, broken one, and it is the F3/F24 rule: a failed read or build of an input fails closed, it is not replaced by "no VEX". One slice, in the cluster that already changes this loop.

## F71: One failed re-attestation withholds the whole day's status, issue and page

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** design.md:305-306 records the choice and its reason, and the run says so by name. Unsure about frequency after F3's fix: if F3's new failure path proves common in the weeks after cluster 3.3 (count withheld days in the status issue history), option 2 becomes worth reconsidering.

## F72: The status issue body grows without limit

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 2. **Why:** one slice turns a future hard failure into an early warning, and it leaves the real design choice (option 3) to the day it is needed. Unsure how close the body is: the owner reading the current size of status issue #151 (characters in its body) settles whether this is months or years away; if it is years, option 1 is fine.

## F73: The triage READMEs say the folders start empty

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** two sentences, and the fork case is the one where it matters: inherited suppressions are exactly what a fork should look at first. Goes with F74 and F75 (same README).

## F74: triage/README.md says the Trivy gate consumes triage/vex/

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** the "source is never handed to a scanner" rule (Req 6.28) is a core idea of the catalogue, and the README's opening contradicts it. Same pull request as F73 and F75.

## F75: triage/README.md says scan and feed failures soft-fail; a KEV failure fails the run

**Status 2026-12-03 (main 7c6024e): fixed by #454 and #457.** The suggestion below is kept as the record; there is nothing left to decide unless the owner wants to.

**Suggested:** option 1. **Why:** F9 and F18 already change two of the three things this sentence describes, so writing it once after them avoids a second edit; adding the line to F9's documents list is the only action needed.

## F76: "One issue per CVE" is one issue per scanner id, and a closed issue can be filed again

**Status 2026-12-03 (main 7c6024e): partly fixed by #457.** The suggestion below was written before that change; the sheet's status line says what remains.

**Suggested:** option 2. **Why:** F24 already reopens this exact line, and the duplicate is a real (if rare) wrong output, so one more slice there is cheap. Unsure about the size: the number of closed `cve` issues today (owner-side, one `gh issue list --state all` count) decides whether the limit needs paging.

## F77: The documents say an expired exception reddens only the affected pull request; it reddens every one

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** the loud behaviour is the safe one and was exercised on purpose in the drill (tasks.md:454); the documents should describe it. Option 2 would trade a loud, safe signal for a quiet one to match a sentence, the opposite of the owner's choices in F17 and F20, where dates that pass fail by name.

## F78: "One implementation of expired" is at least four

**Status 2026-12-03 (main 7c6024e): fixed by #456.** The suggestion below is kept as the record; there is nothing left to decide unless the owner wants to.

**Suggested:** option 1. **Why:** the LOG already judged the difference as one of notes, not coverage (LOG.md:3482-3484), and the gate follows the stricter clock. Documenting it truthfully is cheap and settles the open todo item. Option 2 is the cleaner end state; choose it if the owner wants "one implementation" to be literally true.

## F79: The manual's scan-gate steps leave out the KEV exception-tier step

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** a pull request that fails at a step the manual does not mention is the hardest red run to read, and cluster 3.6 already changes the KEV shape rule this step relies on (F26), so the manual paragraph belongs there.

## F80: design.md says a drill run publishes attestations only

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** two sentences, and the manual already has the right text to copy, so the design and the manual stop disagreeing.

## F81: The manual says a Pages dashboard does not exist yet

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** one sentence, and the corrected version keeps the useful part (the page adds nothing the JSON does not hold).

## F82: yamllint skips three paths

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** each skip is justified, and data/ holds hand-dropped research inputs (CLAUDE.md: the owner drops open-web research there) that nothing parses. Unsure only if research files in YAML are expected; if so, option 2 is one line.

## F83: A string permissions block crashes the workflow lint instead of naming the value

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** one small slice, and it is Req 7.4's own rule (fail naming the value). Cluster 3.16 (F32) adds a sibling governance lint; the same pull request or the conventions cluster (3.15, F28) can carry it.

## F84: govulncheck's checksum is not recorded here

**Status 2026-12-03 (main 7c6024e): fixed by #468.** The suggestion below is kept as the record; there is nothing left to decide unless the owner wants to.

**Suggested:** option 1. **Why:** the F38 pattern: the requirement asks for more than is useful when an equivalent public control exists, and F30's decided fix relies on the same checksum database for the Go toolchain, so the wording is needed anyway. F36's row for govulncheck then records the control in one place.

## F85: A newer major of a pinned tool waits for dashboard approval

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** the F38 pattern, and the reader's own smallest fix: the major gate is deliberate and correct (cosign v3 is a real compatibility break), so the requirement should say so. One sentence, in cluster 3.13 (Renovate) where Req 3.7's exemptions are written down too (F13).

## F86: Two dispatch inputs have no allowed values, and drill substitutes are checked only at dispatch

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** the run-time check is the right design for names that follow the active set, so the requirement should say so (the F38 pattern); the drill pairs are a small closed list that claims to be complete, which is the F35/F36 pattern: give it a check. One slice, alongside lint-workflow-policy.sh.

## F87: CONVENTIONS.md says the frontend compiles every definition on each PR build

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** one sentence, and cluster 3.15 edits this file to mark each rule's check; this rule's check is exactly the per-PR compile, so it should say which definitions it covers.

## F88: The manual's line for the workflow-policy lint leaves out dispatch inputs

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 2. **Why:** two one-line edits; the step name is what a reader sees on a red run, so it should name what can fail there. Goes with F86 if that adds a drill check to the same lint.

## F89: A LOG citation can resolve to a heading inside a code block

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** one slice, and two decided fixes (F22, F31) are about to route many more citations through this resolver; fixing it first means they inherit a correct reading. Leaving it is defensible only as long as nobody pastes a log excerpt into LOG.md, which is the kind of thing LOG entries do.

## F90: The documents say the smoke test runs the recipe verbatim and reports every step's exit code

**Status 2026-12-03 (main 7c6024e): partly fixed by #453.** The suggestion below was written before that change; the sheet's status line says what remains.

**Suggested:** option 1. **Why:** F11 already removes the substantive gap (the added pipefail), and splitting into steps is what makes the report useful, so the right move is to describe it accurately in the same pull request. Option 2 is cheap if the owner wants "every step's exit code" to stay in the text. Goes with F53.

## F91: SECURITY.md says no digest has been revoked and no advisory published

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** a security statement that is wrong about revocations is the kind of thing a consumer quotes back; the fix is two sentences and cluster 3.2 already opens SECURITY.md. Pointing at the record and the advisories page rather than writing a count keeps it from going stale again.

## F92: The terms memo's re-verification date has passed

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** the date exists because Docker revises the cited pages often (CONVENTIONS.md:478's own reason), so moving it without reading them defeats its purpose. Option 3 is worth considering separately: it is the F17/F20 idea (a date that passes must fail by name), but a validate failure on every pull request for a research task is heavy; a daily-report line may be the better place. Not decided here.

## F93: Decision 10 says the daily checks are all anonymous

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 1. **Why:** the behaviour is fine (Req 2.21 covers anonymous pulls) and lanes.md already describes it; the design should match. It also matters for I1: the owner should know that "anonymous by design" is not how the rescan runs today, because that changes the cost of listing the namespace with the workflow token.

## F94: The revocation schema does not require the tombstone digest

**Status 2026-12-03 (main 7c6024e): still open.**

**Suggested:** option 2. **Why:** the move it guards does not exist, and the manual already says the first step of B2 is a new definition; the schema change belongs in that pull request, where it can be tested against a real entry. Option 1 is cheap too; pick it if the owner prefers to close every schema gap now.
