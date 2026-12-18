# Batch 7, read against main at b68ecea3 on 2026-12-18

Read by a reader agent against the tree of b68ecea3, unpacked at
/workspace/tmp/dhc-lows-reread-20261218/src (checked equal to
`git archive b68ecea3`, 794 files, no difference). History from
`git -C /workspace/repos/dhc-pipeline/main` with explicit commits only;
f127ebf..b68ecea3 holds 46 commits. Every script was run on a copy of the
tree at /workspace/tmp/dhc-lows-reread-20261218/scratch-7/copy, one change per
run, the file restored after each; the copy was compared with the source tree
after each batch of probes and showed no difference. Local tools: Python
PyYAML 6.0 (pin 6.0.4 at `.github/requirements-ci.txt:33`), yamale 6.1.0
(pin :23), yamllint 1.38.0 (pin :18).

## F39: A failing validate step hides the lints after it
- **Status today:** still open. No step of the `conventions` job has gained a condition that lets it run after an earlier failure, and the job grew from 105 to 120 steps, five of the new ones lints that stand before the probe lint.
- **Evidence today:**
  - `.github/workflows/validate.yml:12-15`: still one job, `conventions:` with `name: yamllint, pin lint, policy tests`. It holds 120 steps today (lines :12-653), against 105 at f127ebf (counted with the same pattern, `^      - (name|uses):`, over the job's lines). The file is 815 lines long.
  - `validate.yml:302` (was :247): the job's only step condition, `if: github.event_name == 'pull_request' || github.event_name == 'push'`, on the three-lint step at :301-339 (was :246-284). A search for `if:`, `always()`, `cancelled()` and `continue-on-error` finds nothing else in the file but two comments (:198, :247).
  - Step lines and positions today (position counted as the previous reading did, the checkout being step 1):
    - yamllint :22-25 (step 2), chart pins and compat :29-33 (3), revocation record :37-38 (4), policy file schema :45-46 (5): unchanged.
    - lint-pins.sh :95-96, step 10 (was :50-51, step 6).
    - register review dates :119-120, step 13 (was :74-75, step 9).
    - accepted-risk lint :166-167, step 18 (was :111-112, step 13).
    - workflow-policy lint :179-180, step 20 (was step 15).
    - active-set step :261-273, step 27 (was :206-218, step 22).
    - three-lint step :301-339, step 28 (was step 23).
    - lint-probes.sh :352-353, step 30 (was :297-298, step 25).
  - `.github/rulesets/main_sec.json:45`: `"context": "yamllint, pin lint, policy tests"`, unchanged (no commit in the range).
  - `triage/LOG.md:3840-3844` (entry heading :3828, pull request #354): "while validation had stopped one step short of its own". Unchanged: the first 5144 lines of LOG.md are byte-equal to f127ebf's file.
  - `scripts/lint-rescan-steps.sh:11-14`: "every step after the step whose id is `scan` declares an `if:` that contains `always()`". Unchanged.
  - `chart/valkey/chart.yaml:54-55`: `decided_at: 2026-11-23`, `review_by: 2026-12-24`. `scripts/lint-compat.sh:181-184`: `if review < today:`, "review_by {review} has passed". Neither file has a commit in the range.
- **Changed since 2026-12-08:** ten commits touched validate.yml; none adds a condition.
  - 9564fe50 (#530, hand-written Go advisories): new step "hand-written Go advisories (Req 6.69)" at :55-56, step 6, and two suite steps at :391-395.
  - c8c1290e (#507, the registry namespace): new step "every definition inside the declared registry namespace (Req 7.15)" at :65-66, step 7, and its suite at :397-398.
  - afbfec06 (#516, the product record): new step "every active definition held to its product record (Req 7.16)" at :79-80, step 8, and its suite at :400-401.
  - a723e16d (#531, the smoke check): new step "every active definition holds its smoke check (Req 5.13)" at :90-91, step 9, and two suite steps at :403-407.
  - 3e60d269 (#543, Kyverno's restricted standard carried): new step "carried policies match their recorded checksums (Req 7.14)" at :150-151, step 16, and its suite at :382-383.
  - 94f63b7e (#533) replaced one suite step by two (:412-415); 0806c424 (#536) added two suite steps (:463-467).
  - fb73aec6 (#540) added a second Kyverno test step and aa78c24c (#553) removed it again. 766d8774 (#557) changed the Go toolchain of the two Go jobs only.
  - The five new lint steps (6, 7, 8, 9, 16) each hide every later step when they are red, and each is hidden when an earlier step is red.
  - dd09a49a (#524) added a rule to lint-rescan-steps.sh (one artifact name per attempt, from :41); the `always()` rule stands.
  - The dated trigger named on 2026-12-08 did not fire: f2eedbbe (#514, grafana 13.1.11) retired the sixteen grafana exceptions as fixed on 2026-12-10, two days before their `expired_at: 2026-12-12`. `triage/accepted-risk/grafana.yaml` holds one entry today, `expired_at: 2027-02-08` (:45).
- **Options:**
  - 1: doable as written; no file touched. Its risk sentence names the compat lapse day, which is now seven days away: from 2026-12-25 step 3 fails on every pull request and every push to main, and the 117 steps behind it do not run until a dated re-decision lands. The other calendar steps lapse later: the accepted-risk lint (step 18) from 2027-02-08, the register-dates lint (step 13) from 2027-03-02 (row M5, review by 2027-03-01).
  - 2: doable, with these facts moved:
    - The PyYAML note the option cites as validate.yml:87-88 is at :165 today ("Runs after yamllint, which installs PyYAML as a dependency."). The same dependency is stated at :64, :78, :89, :101-102, :118, :174-175 and :187, three of them on steps added in the range.
    - yamale for :31-32, :38, :46 and now :56 (the Go advisories lint, comment :50-54) comes from the same `pip install` at :24.
    - Two steps only install (:600, crane and cosign; :639, the renovate validator), and two install inside the step that uses the tool (:130-136 lychee, :156-159 kyverno). 117 steps are neither the checkout nor a pure install step; one of them (:302) already carries an `if:` to be joined.
    - Cost in files: validate.yml, a new lint (the twin of `scripts/lint-rescan-steps.sh`, which runs at :202-203) and its suite, which the step at :617 ("every script has a test suite, and every suite runs here") requires to run in validate: three files at least.
  - 3: doable as written. The required checks are named today in:
    - `.github/rulesets/main_sec.json:43-71` (seven contexts).
    - `catalogue-policy.yaml:514-521` (`governance.required_checks`, was :392-399), held by `scripts/lint-governance-policy.sh` (validate.yml:188-189), which also asks each name to be a job name in a workflow.
    - `catalogue-policy.schema.yaml:248` (was :195-198; a list of strings, so new names need no schema line).
    - `SECURITY.md:180-183` ("requires seven status checks"), `docs/lanes.md:168`, `:180`, `:247-269` and `:1044`.
    - Cost: at least six files, and the live ruleset, which check-governance.sh holds equal to the export.
- **New since 2026-12-08:**
  - Four drills recorded in LOG.md show the stop at work, all on pull requests merged in the range (see the example).
  - No new check covers it. The two lints of the same kind hold the other workflows (lint-rescan-steps.sh for rescan.yml, lint-release-steps.sh for build.yml); validate's own steps have none.
- **Example today:**
  - Real: validate run 48438541363 on commit 1a99634 of pull request #507, where valkey's `image:` was moved outside the namespace. `triage/LOG.md:5286-5288`: "The validate job stops at its first failed step. On 1a99634 that is the seventh, so the 101 steps behind it were skipped and no suite ran on the drilled file."
  - Real, the same pattern three more times: #500, runs 48109160268 (35879f5) and 48110855962 (27308ce), `LOG.md:5191-5193` ("the steps behind were skipped (90 and 91)"); #513, run 48643706167 (6a2d6fd), `LOG.md:5381-5382` ("the seventeenth of its list, so the 91 steps behind it were skipped"); #516, run 48701124446 (a8e370f), `LOG.md:5569-5570` ("the eighth, so the 102 steps behind it were skipped"). The LOG counts GitHub's own set-up step; in the file each failed step is one place earlier.
  - Constructed from the tree's own date: with the day set to 2026-12-25 the compat step, step 3, exits 1, so the 117 steps behind it would not run, among them the schema step (5), the pin lint (10), the workflow-policy lint (20) and the probe lint (30).
- **Run or read:** run, on the scratch copy.
  - `bash scripts/lint-compat.sh .` printed "review by 2026-12-24 (6 day(s) ahead)", exit 0.
  - `DHC_TODAY=2026-12-24 bash scripts/lint-compat.sh .` printed "(0 day(s) ahead)", exit 0.
  - `DHC_TODAY=2026-12-25 bash scripts/lint-compat.sh .` printed "::error file=chart/valkey/chart.yaml::compat decision (Req 4.8): review_by 2026-12-24 has passed (today 2026-12-25); record a dated re-decision (a new decided_at and review_by) or retire the variant", exit 1.
  - `bash scripts/lint-accepted-risk.sh .` exit 0, "1 exception(s) checked"; with `DHC_TODAY=2027-02-07` exit 0; with `DHC_TODAY=2027-02-08` exit 1, "CVE-2026-137181 has lapsed: expired_at 2027-02-08 is the first day without coverage".
  - `bash scripts/lint-register-dates.sh .` exit 0, "36 rows in the register of docs/CONVENTIONS.md, no review-by date behind today"; with `DHC_TODAY=2027-03-01` exit 0 and a warning for M6; with `DHC_TODAY=2027-03-02` exit 1, "M5: review-by 2027-03-01 passed 1 day ago (Req 9.14)".
  - validate.yml itself: read, and its steps listed and compared with f127ebf's by a script; not run.
- **Not checked:** no workflow was run on GitHub, and the logs of the four drill runs were not read; the stop is taken from the LOG entries and from GitHub's default. The live ruleset was not read. Whether an open pull request already re-decides the valkey compat date was not looked up.

## F89: A LOG citation can resolve to a heading inside a code block
- **Status today:** still open. The resolver still takes every `^#{1,6}\s` line as a heading, fence or not, and since #536 a third check reads the sections it cuts.
- **Evidence today:**
  - `scripts/lint-log-anchors.sh:67-80` (was :61-74): every line matching the pattern at :71 (was :65), `m = re.match(r"^(#{1,6})\s+(.*\S)\s*$", line)`, becomes a heading and a mark. Neither this script nor `lint-live-evidence.sh` holds a fence character or the word "fence" (count 0 in both).
  - `lint-log-anchors.sh:83-91` (`section_text`, was :77-84) cuts sections at those marks; :130-133 is the `resolve` mode (was :117-120).
  - `scripts/lint-live-evidence.sh:60` sets `ANCHORS=...lint-log-anchors.sh`; :151 calls `subprocess.run(["bash", anchors, "resolve", root, *asked], ...)`. The second reader with the same pattern is still at :137-146 (pattern at :139). The script has no commit in the range.
  - `triage/LOG.md` (6442 lines, was 5144): still 14 fence lines, :59 to :1237, seven blocks. An awk pass prints no line starting with `#` inside a fence. The 1298 lines added since f127ebf (from :5145) hold no fence.
- **Changed since 2026-12-08:** two commits changed lint-log-anchors.sh; neither tracks fences.
  - 52308523 (#535, the evidence kinds follow the measurement): the kind `callers` added to `KINDS` (:82); `section_text` now passes over a level-1 heading (:87-88, "A level-1 heading is the log's title: its section is the whole file, so it proves nothing.").
  - 0806c424 (#536, batch 3 pull request A): F66's `names_cve` (:101-104), applied at :190-196: a `vulnerable_code_not_in_execute_path` statement must cite a section that names its CVE id or an alias. It reads `section_text`, so it rests on the same unfenced marks. The same commit refuses malformed statements by name (:168-179).
  - `scripts/lint-log-anchors_test.sh` was changed by the same two commits; a search of it for a fence finds none.
- **Options:**
  - 1: doable as written. Cost: lint-log-anchors.sh and its suite, two files. The option names "the resolver" only; the second reader at lint-live-evidence.sh:137-146 would add that script and its suite, four files. A fix in the marks now serves three checks at once: the citation itself, F22's evidence kind (has_kind, :92-100) and F66's CVE name (names_cve).
  - 2: doable as written; no file touched. LOG.md still holds no fenced heading-like line.
- **New since 2026-12-08:**
  - F66's check (#536) is a third reader of the cut sections; nothing in the tree covers fences.
  - Measured today, the other direction: a fenced shell comment inside a cited section is a level-1 mark, so `section_text` ends the section there, and an "Evidence kind:" line written after the code block is not seen. The statement is refused although its section, as GitHub shows it, holds the kind. This did not need #535 or #536 to happen (the cut at a level-1 mark is older), but F66 now reads the same cut text.
- **Example today:** Made up: none in the repository. In a scratch LOG, a section "## 2026-12-18 evidence for CVE-2026-11111" holds a fenced bash block with the line `# list the symbols` and, after the block, "Evidence kind: govulncheck." A statement citing that section is refused for naming no evidence kind; the same LOG without the fence passes. And a fenced `## fake evidence` line with the kind and the CVE inside the fence lets a statement citing `LOG.md#fake-evidence` pass every check.
- **Run or read:** run, with a copy of the script in /workspace/tmp/dhc-lows-reread-20261218/scratch-7/f89.
  - `bash scripts/lint-log-anchors.sh resolve root 'LOG.md#fake-heading' 'LOG.md#2026-12-18-a-real-heading' 'LOG.md#nothing-here'` printed `ok LOG.md#fake-heading`, `ok LOG.md#2026-12-18-a-real-heading`, `no LOG.md#nothing-here`, exit 0.
  - `statements root` with the fenced shell comment: "statement CVE-2026-11111 (not_affected, vulnerable_code_not_in_execute_path) cites 'LOG.md#2026-12-18-evidence-for-cve-2026-11111', and neither that section nor any 'Evidence kind (CVE-2026-11111): <kind>' line names an evidence kind ...", exit 1. The same LOG with the code lines left unfenced: "1 statement citation(s) resolve to LOG.md headings", exit 0.
  - `statements root4` with the kind and the CVE only inside a fence under `## fake evidence`: "1 statement citation(s) resolve to LOG.md headings", exit 0.
  - On the scratch copy of the tree: `bash scripts/lint-log-anchors.sh all .` printed "1 exception ref(s) and 16 statement citation(s) resolve to LOG.md headings", exit 0; `bash scripts/lint-live-evidence.sh .` printed "186 criteria, one ledger row each (170 exercised, 1 defect, 0 drill, 15 unexercised)", exit 0. Six of the 16 statements under triage/vex/ carry `vulnerable_code_not_in_execute_path` and so pass through has_kind and names_cve.
- **Not checked:** how GitHub renders the file. `~~~` fences were not probed. The second reader (lint-live-evidence.sh:137-146) was read, not probed with a fence.

## F44: Only the version part of a tag is checked
- **Status today:** partly fixed, as on 2026-12-08 (by #469, before both ranges). The OS part and the variant suffix are checked; the number of tags and their order are not, and build.yml still takes the last tag as the full release tag.
- **Evidence today:**
  - `scripts/lint-pins.sh:343-428` (header comment :115-124): the tag-shape check; the loop at :411-421 judges each tag alone, `elif not shape.match(tag):` at :420. No count, no order. The script has no commit in the range, so every line is where it was.
  - `.github/workflows/build.yml:438-440` (was :413-415): "The full release tag is the third of the definition's three tags" and `fullref=$(printf '%s\n' "$TAGS" | tail -n 1)`.
  - `build.yml:327` (was :300-303): the list in the definition's order, `yq '.tags[]' "$f" | tr -d '"' | sed "s#^#${img}:#"`. No other line of the workflows or scripts reads the last tag (search for `tail -n 1` and `.tags`).
  - `scripts/refresh-definition.sh:119-120`: still the literal `alpine3\.23` in both sed lines; no commit in the range.
  - `docs/CONVENTIONS.md:15-42` (Naming, was :15-33; the Check sentence at :33-42, was :24-33). It ends at :41-42: "That a release carries both aliases is read at review." The order of the tags is not mentioned.
  - `.specs/dhc-catalogue-mvp/requirements.md:134` (Terms, was :112): "the third of a definition's three tags, for example `13.1.3-alpine3.23`".
  - All seven definitions carry three tags in the order major, major.minor, full (`image/*/image.yaml` :6-9; valkey-compat :20-23). grafana is at `13.1.11-alpine3.23` (#514), valkey at `9.2.2` (#432).
- **Changed since 2026-12-08:** nothing that bears on it. build.yml was changed by #500, #507, #531, #533, #535 and #536, which moved the two places down by 24 and 25 lines; the lines themselves are the same. c8c1290e (#507) added the registry-namespace bullet to CONVENTIONS Naming (:22-30), moving the Check sentence down by 9 lines. f2eedbbe (#514) and add4b124 (#432) changed tags' versions, not their order.
- **Options:**
  - 1: doable as written, and it is today's state; no file touched. The risk it names is what remains.
  - 2: changed, as on 2026-12-08. "The F28 slice" is merged, so this would be a new slice on lint-pins.sh: two of its four items are done (the OS segment, lint-pins.sh:372-387, and the suffix, read from `variant:` at :388-394), two are open (exactly three tags, their order). The line it cites as build.yml:382 is :440 today. Cost: lint-pins.sh, lint-pins_test.sh and the sentence at CONVENTIONS.md:41-42, three files.
  - 3: doable as written; no file touched.
- **New since 2026-12-08:** nothing. No new reader of the tag order and no new check.
- **Example today:** Made up: `image/hardened-app/image.yaml` with its three tags reversed (full tag first, `0-alpine3.23` last) passes the pin lint, and the line build.yml:440 would read is `ghcr.io/mm-weber/dhc/hardened-app:0-alpine3.23`, an alias.
- **Run or read:** run, `bash scripts/lint-pins.sh .` on the scratch copy, one changed file per run. The last line was computed with a Python stand-in for build.yml:327 piped to `tail -n 1`; build.yml was not run.
  - Unchanged tree: "lint-pins: all pinning conventions satisfied", exit 0; last line `...hardened-app:0.1.1-alpine3.23`.
  - Reversed order: satisfied, exit 0; last line `...hardened-app:0-alpine3.23`.
  - One tag only (`0-alpine3.23`): satisfied, exit 0; last line `...hardened-app:0-alpine3.23`.
  - Four tags (full, major, full again, major.minor): satisfied, exit 0; last line `...hardened-app:0.1-alpine3.23`.
  - Control, `0.1.1-alpine3.22` on hardened-app: "release tag shape: '0.1.1-alpine3.22' is not 0.1.1-alpine3.23 or its major or major.minor alias (0-, 0.1-) (CONVENTIONS Naming)", exit 1.
  - Control, grafana's first tag as `13-debian12-totally-wrong`: "release tag shape: '13-debian12-totally-wrong' is not 13.1.11-alpine3.23 or its major or major.minor alias (13-, 13.1-) (CONVENTIONS Naming)", exit 1.
- **Not checked:** `scripts/lint-pins_test.sh` was not run. What the comparator and `scripts/apply-tags.sh` do with an alias as the full tag was not followed. A base bump through refresh-definition.sh was read, not run.

## F40: The lint does not check which build frontend a definition names
- **Status today:** still open. The pin lint still asks only for a digest on the `# syntax=` line and for that line to be line 1; no check anywhere compares the name.
- **Evidence today:**
  - `scripts/lint-pins.sh:304-310`: "Frontend pin (ADR 0001): any '# syntax=' line carries a digest"; only `${DIGEST_RE}` is matched. No commit in the range, so the lines stand where they were.
  - `lint-pins.sh:312-318`: a definition must have a `# syntax=` line on line 1. No name is compared.
  - `lint-pins.sh:112-113` and `:868-869`: the frontend tag "is the build tool's OS, not the image's, and is not read".
  - `lint-pins.sh:949-953`: the pair parity compares the `# syntax=` line between the two definitions of one repository only.
  - `renovate.json5:96`: `"syntax=(?<depName>dhi\\.io/[^:@\\s]+):..."`, unchanged; `:576-584` groups `dhi.io/build` and `dhi.io/golang` with `automerge: false`, unchanged.
  - `docs/user-manual.md:3479` (was :3257): the trust table row "Build frontend `dhi.io/build`".
  - All seven definitions name `dhi.io/build:2-alpine3.23@sha256:...` on line 1: six with `e77958ff...5905`, grafana with `6a1c7de1...8340`. Of the scripts and workflows, only lint-pins.sh and lint-accounts.sh mention `syntax=` (lint-accounts.sh:14 in a comment); `dhi.io/build` appears in no script, and in workflows only in two comments (build.yml:3, validate.yml:94). Neither `catalogue-policy.yaml` nor its schema holds a frontend key.
- **Changed since 2026-12-08:** nothing that changes the check. b68ecea3 (#560, the update round of 2026-12-18) changed line 1 of six definitions, the frontend's digest from `f0bbf551...b8c2` to `e77958ff...5905`, and left grafana's, so grafana's frontend digest now differs from the other six. The lint judged only that each line carries a digest. 636facb1 (#512) changed one comment of renovate.json5 (:207), not the pattern.
- **Options:**
  - 1: doable as written; no file touched.
  - 2: doable as written, as a slice of its own (cluster 3.12, its named home, is merged, #466). Cost: lint-pins.sh and lint-pins_test.sh, two files (the comment at lint-pins.sh:112-113 that says the line "is not read" is in the first). The variant "a name read from one place, e.g. the policy file" adds `catalogue-policy.yaml` and `catalogue-policy.schema.yaml` (its head, :5-6, asks a new key's line in the same pull request): four files.
- **New since 2026-12-08:**
  - Three new definition lints run beside the pin lint (`lint-definition-registry.sh`, #507; `lint-products.sh`, #516; `lint-smoke.sh`, #531). None reads line 1; all three passed the look-alike (run below).
  - `docs/decisions/rfc-0002-substrate-choice.md:86-88` and `:233-235` still name the gap and the move of the `# syntax=` rule into an adapter's lint; no commit in the range.
- **Example today:**
  - Real, the nearest event: pull request #560 (b68ecea3), a Renovate digest bump of `dhi.io/build`, edited line 1 of six definitions; validate held only that each line still carries a digest. The name stayed right, so the finding did not act.
  - Made up: line 1 of `image/hardened-app/image.yaml` changed to `# syntax=example.com/lookalike/build:2-alpine3.23@sha256:` followed by the same 64 hex passes the pin lint and the three new definition lints.
- **Run or read:** run on the scratch copy, one changed file per run.
  - `example.com/lookalike/build:2-alpine3.23@sha256:e779...5905` on hardened-app: `bash scripts/lint-pins.sh .` "lint-pins: all pinning conventions satisfied", exit 0; `lint-definition-registry.sh`, `lint-products.sh`, `lint-smoke.sh` and `lint-accounts.sh` exit 0 each.
  - `docker/dockerfile:1@sha256:` followed by 64 times `a`: satisfied, exit 0.
  - Control, `dhi.io/build:2-alpine3.23` without a digest: "'# syntax=' must pin the frontend by @sha256 digest (64 hex)", exit 1.
  - The look-alike on `image/valkey/image.yaml` alone: "variant parity (docs/CONVENTIONS.md, Naming): ... must build byte-equal source (frontend pin, vars:, url:, checksum:). They differ:", exit 1. On both valkey and valkey-compat at once: satisfied, exit 0. So a pair is caught only when one side changes.
- **Not checked:** whether the build would fail on another frontend (needs docker and the registry). What Renovate does with a line its pattern no longer matches.

## F56: The README half of the compat decision is unchecked
- **Status today:** still open. No script reads a chart's README for the decision, and `issue:` still takes any text.
- **Evidence today:**
  - `scripts/lint-compat.sh` (191 lines, no commit in the range) opens the base's chart.yaml (:73), the policy file (:91), each chart.yaml (:108) and each image.yaml (:125); "README" appears nowhere in it.
  - No script outside the test suites reads `chart/<name>/README.md` for its text. `scripts/lint-pins.sh:1388` names README.md only in the allowed-files set of a chart directory (see the run: a deleted README passes).
  - `chart/chart.schema.yaml:41`: `issue: str()`; `regex()` is used at :36-37. No commit in the range.
  - `chart/valkey/README.md:76-154`: "## Compat-variant decision (Req 4.5)"; the dated re-decision at :143, "**Re-decided 2026-11-23, for one month.**". Same lines; the file is 163 lines.
  - `chart/valkey/chart.yaml:44-55`: the `compat:` block, `issue: https://github.com/valkey-io/valkey-helm/issues/247` at :53.
  - `docs/CONVENTIONS.md:43-48` (the Variants rule, was :34-39): "Check: `scripts/lint-compat.sh` (a chart deploying a compat variant carries its `compat:` decision; that a `-dev` image is never deployed is read at review)." The README half is not named.
  - `.specs/dhc-catalogue-mvp/requirements.md:203` (Req 4.5, was :181): "and SHALL document that decision in its chart's README."
  - `docs/live-evidence.md:130`, row 4.5: "`lint-compat.sh` on every validate run", the metadata half only.
  - No Markdown file links to the section's anchor (search for `compat-variant-decision` finds only the 2026-12-08 reading's own sentence about it), so the link step at validate.yml:130-136 would not notice the section leaving.
- **Changed since 2026-12-08:** nothing that bears on it. 3e60d269 (#543) changed one row of the valkey README's deviation table (:48, the policy gate's name), outside the compat section. c8c1290e (#507) moved the Variants rule down by 9 lines.
- **Options:**
  - 1: doable as one sentence of its own at CONVENTIONS.md:46-48, one file. The rule's wording for a part left to review is "is read at review" (:41-42, :47-48); `scripts/lint-conventions.sh:108-113` refuses a rule holding both `Check:` and the exact words "Held at review.".
  - 2: doable as written: one regex at chart.schema.yaml:41, one file, plus a case in a suite if one is wanted (lint-compat_test.sh), two.
  - 3: doable as written. The heading is at chart/valkey/README.md:76. Cost: lint-compat.sh, lint-compat_test.sh, chart.schema.yaml and the Check sentence at CONVENTIONS.md:46-48, four files.
- **New since 2026-12-08:** nothing in the tree. One observation from the run: the header of lint-pins.sh (:150) says an adapted chart directory "holds exactly chart.yaml, README.md and config/values-hardened.yaml", but the check refuses extra files only; a chart directory without its README passes.
- **Example today:** Made up: `chart/valkey/chart.yaml` with `issue: n/a`, and `chart/valkey/README.md` without its compat section or deleted outright, pass the two checks of validate.yml:29-33 and the pin lint.
- **Run or read:** run on the scratch copy.
  - `issue: n/a`: `yamale -s chart/chart.schema.yaml chart/valkey/chart.yaml` "Validation success!", exit 0; `bash scripts/lint-compat.sh .` "1 compat decision(s), every review-by date ahead, every deployed compat variant decided", exit 0.
  - README lines 76-154 removed: yamale exit 0, lint-compat the same line, exit 0, `bash scripts/lint-pins.sh .` "lint-pins: all pinning conventions satisfied", exit 0.
  - README deleted: the same three results, exit 0 each.
- **Not checked:** `scripts/lint-compat_test.sh` was not run. A second compat variant was not constructed. lychee was not run on the cut README.

## F61: The none-proof report is not printed on every validation run
- **Status today:** still open. The probe lint and its reader are unchanged, the probe lint now stands 30th in the job, and two of the new earlier steps refuse a new definition's onboarding before it is reached.
- **Evidence today:**
  - `scripts/lint-probes.sh:99`: `echo "lint-probes: ${n}: proof none, ${preason} (Req 5.9)"`. No commit in the range. It runs at `validate.yml:352-353` (was :297-298), a step with no `if:`, the 30th of the job (was the 25th).
  - `lint-probes.sh:48-57`: a malformed active set or proofs map prints the refusal and exits 1 before any line.
  - `scripts/definition-lib.sh:247`: `print("\t".join(str(v) for v in (name, entry.get("kind", ""), entry.get("reason", ""))))`; `lint-probes.sh:61-64` reads the answer line by line. The reason check at definition-lib.sh:243-245 refuses an empty reason only.
  - `catalogue-policy.yaml:145` (was :142): `proofs: {}`.
  - The "every run" sentence, the entry's places today: `requirements.md:225` (Req 5.9, was :203; same text) and `:31`; `design.md:1180`, `:1202`, `:1827`, `:2557` (were :1106, :1128, :1719, :2381); `docs/user-manual.md:644`, `:2831`, `:3543` (were :572, :2680, :3316); `docs/CONVENTIONS.md:415-416` (was :406-407); `validate.yml:349-350` (was :294-295); `lint-probes.sh:25-26`.
  - The three places the 2026-12-08 reading added: `catalogue-policy.yaml:134-135` (was :132-134), `scripts/definition-lib.sh:203-204` (unchanged), `docs/live-evidence.md:149`, row 5.9 (unchanged: "as every validation run since").
- **Changed since 2026-12-08:** nothing that fixes it.
  - a723e16d (#531, the smoke check) changed definition-lib.sh: the refusal of an unknown kind now says "a smoke check is no kind of proof: it is declared under smoke:, beside the proof" (:240-241), and a new reader `smoke_check` was added (:294). `proof_entries` still prints a reason as written.
  - The same commit and c8c1290e (#507), afbfec06 (#516), 9564fe50 (#530) put four new steps between the schema step (5) and the probe lint (30), see F39; 3e60d269 (#543) put a fifth there (16).
  - The documents moved as listed; their sentence is unchanged.
- **Options:**
  - 1: doable as written; no file touched.
  - 2: doable as written; it still depends on F39's option 2 for the main cause. Cost: definition-lib.sh and definition-lib_test.sh, two files. There is now a model in the same file: `smoke_check`'s `one_line` (definition-lib.sh:305-307) refuses a field holding a line break by name, for the same reason (the output is one line per field, :286-293). The schema still passes a reason on several lines (`catalogue-policy.schema.yaml:370-372`, run below).
  - 3: doable as written, but the list is longer than "the eleven places": the entry's list holds twelve today, and with the three places of 2026-12-08 the sentence stands in 15 places in nine files (requirements.md 2, design.md 4, user-manual.md 3, CONVENTIONS.md, validate.yml, lint-probes.sh, catalogue-policy.yaml, definition-lib.sh, live-evidence.md 1 each). Conductor files repeat it too (one new, below), as do `conductor/product-guidelines.md:30` and `docs/decisions/rfc-0003-configuration.md:480` (both older than f127ebf).
- **New since 2026-12-08:**
  - Two new steps before the probe lint refuse exactly the pull request a none proof exists for, an onboarding: step 8 (product record, #516) and step 9 (smoke check, #531) fail an active definition with no record or no check. Such a pull request stops at step 8, and its none line at step 30 is not printed (run below).
  - A new place repeats the sentence: `conductor/tracks/smoke-proof_20261215/spec.md:99` (b1f9962e, #529): "A definition declared `none` is still named on every run".
- **Example today:**
  - Real, recorded while a none proof was declared: validate run 41135329824 on pull request #354 (2026-10-30). `triage/LOG.md:3854-3856`: "The proofs entry for drill-app (`catalogue-policy.yaml`, kind none) stayed; the probe lint runs after the active-set step and was not reached."
  - Made up, for today's tree: an eighth active definition `probe-app` onboarded with `kind: none` and no product record: validate stops at step 8 and no none line appears; with a record, a smoke check and a two-line reason, only the first line is printed.
- **Run or read:** run on the scratch copy with `image/hardened-app` copied to `image/probe-app`, `probe-app` added to `active_set` and a `proofs:` entry for it; restored after.
  - Unchanged tree: `bash scripts/lint-probes.sh .` "7 active definition(s): 7 covered by 4 probe registration(s), each executed once per install, 0 declared none", exit 0.
  - One-line reason: "lint-probes: probe-app: proof none, onboarding: the chart follows the first publish (Req 5.9)", "1 declared none", exit 0.
  - Reason as a block of two lines (`reason: |`): the same line with the first line only; "second line: it will never get a chart" appears nowhere; exit 0. `proof_entries .` printed the entry as two lines. `bash scripts/lint-policy-schema.sh .` on the same file: "catalogue-policy.yaml holds to catalogue-policy.schema.yaml (Req 7.12)", exit 0.
  - Reason folded (`reason: >-`): printed whole on one line, exit 0.
  - The good entry plus `hardened-app: {kind: smoke}`: lint-probes printed the refusal and "the proofs declaration is malformed; nothing checked (Req 5.10)", exit 1, with no line for probe-app; lint-policy-schema.sh "proofs.hardened-app.kind: 'smoke' not in ('chart', 'none') (Req 7.12)", exit 1.
  - The one-line entry with no product record and no smoke check: `lint-definition-registry.sh` exit 0; `lint-products.sh` "probe-app: has no product record under products in catalogue-policy.yaml, so its kind and its proof of origin are declared nowhere (Req 7.16)", exit 1; `lint-smoke.sh` "probe-app: definition 'probe-app' has no smoke check; declare its check under smoke:, with the text its start must print (Req 5.13)", exit 1.
- **Not checked:** run 41135329824 was not read; the LOG's sentence is taken as recorded. Whether other validate runs failed before the probe lint while drill-app's none proof was declared (2026-10-18 to 2026-11-07) was not counted.

## F83: A string permissions block crashes the workflow lint instead of naming the value
- **Status today:** still open. The script grew by three readers since 2026-12-08, but `diff_perms` still calls `.get` on whatever the block holds.
- **Evidence today:**
  - `scripts/lint-workflow-policy.sh:409-416` (was :101-108): `diff_perms` does `actual = actual or {}` (:410) and then `actual.get(k) != wanted.get(k)` (:413). It is called on the workflow's block at :418 (was :110) and on each declared job's at :434 (was :119). The script is 495 lines.
  - `lint-workflow-policy.sh:121-123` (was :47-49), the script's own aim for unparseable YAML: "Catch it here, by name, rather than crashing with a traceback."
  - `docs/lanes.md:184`: "Each fails naming the value, file or entry that differs." Same line.
  - `catalogue-policy.schema.yaml:282-283` (was :231-232): "A block written as one word (GitHub's read-all, write-all) is no map: the reader ends on a Python trace there, and here it fails by its key." The map rule is at :298 and :328 (were :240, :265).
  - No workflow uses the one-word form (search for `permissions:` followed by a word on the same line over `.github/workflows`, no hit). `scripts/lint-workflow-policy_test.sh` holds no case with `write-all`, `read-all` or "not a map".
- **Changed since 2026-12-08:** three commits changed the script, none `diff_perms`.
  - 00ca2968 (#500, the declared addresses): the top-level `env:` block held to its declaration (:175-195).
  - 05e9a828 (#513, each job's runner): every job's `runs-on` held to the declared runner.
  - 4dc48013 (#545, batch 3 pull request B): a variable that steers a tool set only where the policy file declares it (from :197).
  - Together they added 376 lines and removed 10, and moved `diff_perms` down by 308. The closing line now reads "every workflow schedule, dispatch input, environment value, permissions block and job runner matches catalogue-policy.yaml".
- **Options:**
  - 1: doable as written. Cost: lint-workflow-policy.sh and its suite, and the schema comment at :282-283 that states the trace, three files.
  - 2: doable as written; no file touched.
- **New since 2026-12-08:** nothing new repeats or covers it. The schema comment states the crash, as it did.
- **Example today:** Made up: `.github/workflows/e2e.yml` with its block at :25-27 replaced by `permissions: write-all`: the lint ends with a Python traceback and exit 1, and no `::error` line names the file or the value.
- **Run or read:** run, `bash scripts/lint-workflow-policy.sh .` on the scratch copy, restored after each.
  - Unchanged tree: "every workflow schedule, dispatch input, environment value, permissions block and job runner matches catalogue-policy.yaml", exit 0.
  - e2e.yml with `permissions: write-all`: `AttributeError: 'str' object has no attribute 'get'` from `diff_perms`, exit 1, 0 `::error` lines. The same with `read-all`.
  - build.yml's declared job `release` with `permissions: read-all` (its block at :206-210): the same traceback, exit 1, 0 `::error` lines.
  - A job with no declaration (e2e.yml's `affected`) given `permissions: read-all`: named, "job 'affected' carries an explicit permissions block with no declaration (Req 7.10)", exit 1.
  - The policy side, `workflows.e2e.yml.permissions: read-all`: `bash scripts/lint-policy-schema.sh .` "workflows.e2e.yml.permissions: 'read-all' is not a map. (Req 7.12)", exit 1; lint-workflow-policy.sh on the same file ended with the same traceback.
- **Not checked:** `scripts/lint-workflow-policy_test.sh` was not run (read by search only).

## F82: yamllint skips three paths
- **Status today:** still open, and wider. The ignore list holds a fourth path since #543, and `data/` holds YAML since #559, nine of its files YAML that does not parse.
- **Evidence today:**
  - `.yamllint.yaml:17-22` (was :17-20): `ignore: |` with `data/`, `temp/`, `chart/*/templates/`, then a comment, "# upstream's text, carried unedited and held by its checksums (Req 7.14)", and `policies/pod-security-vpol/`.
  - `.github/workflows/validate.yml:22-25`: `yamllint .`, unchanged.
  - `data/` holds 160 files (was 12): 14 `.md`, 37 `.yaml` (was 0), the rest measurement output and its scripts (34 `.json`, 13 `.txt`, 13 `.out`, 9 `.sh`, 8 `.py`, 3 `SHA256SUMS` and smaller groups). All 37 YAML files are under `data/provenance-value-escapes-2026-12-17/kyverno/`.
  - `policies/pod-security-vpol/` holds 21 files, 19 of them YAML: Kyverno's published policies, held by `scripts/lint-carried.sh` (validate.yml:150-151) and read by Kyverno at validate.yml:156-159 through `policies/tests/kyverno-test.yaml:25`.
  - `temp/` is not in the tree; `.gitignore:5` is `temp/`.
  - One chart has templates, `chart/hardened-app/templates/` (`_helpers.tpl`, `deployment.yaml`, `service.yaml`).
  - `.specs/dhc-catalogue-mvp/requirements.md:307` (Req 7.2, was :279; same text): "SHALL run yamllint on changed YAML files".
  - `docs/lanes.md:283` (was :278): "except the `ignore` list in `.yamllint.yaml` (`data/`, `temp/`, `chart/*/templates/`)". Three paths; the fourth is missing. The line's last commit is 1a6c9a41 (#435), before the range.
  - `docs/live-evidence.md:227` (row 7.2, was :221) and `docs/CONVENTIONS.md` (yamllint only at :157, about pins) do not name the skips.
- **Changed since 2026-12-08:**
  - 3e60d269 (#543, the restricted standard as Kyverno's nineteen published policies, carried unedited): added `policies/pod-security-vpol/` and its reason to `.yamllint.yaml` (:21-22). docs/lanes.md was changed by the same commit, but not :283.
  - 08af26ac (#559, a provenance value holding a line separator refused by name, measured first): added the 37 YAML files under `data/provenance-value-escapes-2026-12-17/kyverno/`. Nine of them, the `*-raw.yaml` renderings for U+0085, U+2028 and U+2029, are YAML that PyYAML and yamllint refuse; they are the record of that measurement (`data/provenance-value-escapes-2026-12-17.md:41-42`, :79, :99 and :119 use yamllint as check C4).
  - bc3b7f02 (#517), 628994e0 (#523) and ac3d0c68 (#537) added further measurement files under `data/`, none YAML.
- **Options:**
  - 1: doable as written; no file touched. Each skip still has a reason, and the fourth has its reason written beside it (.yamllint.yaml:21).
  - 2: doable only with a change. It no longer "changes no result": with `data/` taken out of the list, `yamllint .` exits 1 with nine syntax errors, all in the `*-raw.yaml` files of #559 (run below). The option needs a narrower ignore line for that measurement folder (or those nine files) beside the removal; still one file, `.yamllint.yaml`.
  - 3: doable as written, and now also a correction: `docs/lanes.md:283` lists three skips where the file holds four. One file (lanes.md), two with the ledger row 7.2 (live-evidence.md:227).
- **New since 2026-12-08:**
  - A fourth skip, `policies/pod-security-vpol/` (#543), with its reason in the file. Unlike the bare `data/` and `temp/`, it is anchored at the root: a file under `triage/policies/pod-security-vpol/` was listed by `yamllint --list-files .`.
  - The case the sheet called future happened, on purpose: #559 merged nine YAML files that do not parse into `data/`, and validate passed them because of the skip.
  - `docs/lanes.md:283` is now a place that states the skips wrongly (three of four).
- **Example today:** Real: pull request #559 (08af26ac) added `data/provenance-value-escapes-2026-12-17/kyverno/2028/p1-lit-vs-bytes-raw.yaml` and eight files like it; yamllint refuses each ("syntax error: could not find expected ':'"), and `yamllint .` on the tree of b68ecea3 exits 0 because `data/` is skipped. Here the skip does what the measurement wants (the files record a failure on purpose), and it also shows that a malformed file under `data/` merges unseen.
- **Run or read:** run on the scratch copy with yamllint 1.38.0, the version pinned at `.github/requirements-ci.txt:18`.
  - Unchanged tree: `yamllint -f parsable .` exit 0, 0 errors, 195 warnings (line length).
  - `data/` removed from the ignore list: exit 1, 9 errors, all "syntax error: could not find expected ':' (syntax)", in `kyverno/0085`, `2028` and `2029`, files `p1-lit-vs-bytes-raw.yaml` and `p2-lit-vs-payload-raw.yaml` (at 23:10) and `p4-lit-shape-raw.yaml` (at 20:1). A PyYAML pass over the 37 files refused the same nine (ScannerError).
  - `policies/pod-security-vpol/` removed from the ignore list: exit 1, 57 errors in all 19 YAML files (indentation 35, trailing spaces 13, colons 9) and 4 more warnings.
  - A file `triage/policies/pod-security-vpol/x.yaml` holding `key: [unclosed`: listed by `yamllint --list-files .` (count 1), so the fourth pattern does not match at depth; removed after.
- **Not checked:** whether the chart render in chart.yml reads every template file. The 2026-12-08 probes of `temp/` and `chart/*/templates/` were not repeated (the file's lines for them are unchanged).

## Seen on the way
- `docs/lanes.md:168` ("All six required checks green?") and `:180` still name six required checks; `.github/rulesets/main_sec.json:45-69`, `catalogue-policy.yaml:515-521` and `SECURITY.md:180-183` hold seven. "PR body" is the one missing, as on 2026-12-08.
- `scripts/lint-pins.sh:150` says an adapted chart directory "holds exactly" its three files; the check from :1383 refuses other files but not a missing README (F56's run).
