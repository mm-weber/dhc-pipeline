# Track specification: What a copy carries: a seed without this catalogue's records, and a closing notice for the catalogue that stops

## Overview

**Track ID:** seed-tree_20261230
**Type:** feature
**Priority:** medium (no clock; task 12.1, the successor's cut, is its first use, and that cut waits today on 18 ledger rows of other tracks)
**Created:** 2026-12-30
**Author:** the owner, drafted by the agent
**Spec source:** the owner's go of 2026-12-30 (asked "Shall I open the spec pull request for a new track in dhc-pipeline that defines what a copy carries?", the owner answered "sure"); the owner's question of 2026-12-26 ("the new copied version of dhc pipeline will bootstrap new images completely and as such the images/packages in the archived repo will be no longer updated nor copied to the new. Is this part already built into all that?"); `.specs/dhc-catalogue-mvp/tasks.md` task 12.1 ("seed it from this repository's cleaned tree at a chosen commit"); the notes "What a copy carries" of track catalogue-name_20261225 and "What else a new catalogue's tree carries" of track seed-positions_20261226, both left to task 12.1; the owner's three answers of 2026-12-28 on the successor's README (branch `successor-readme`, bf85953c, not merged); the owner's word of 2026-12-31 on the files that start empty ("leave commented one, max two examples that show the shape of how things should look like")

### Description

**The question.** Task 12.1 starts the successor "from this repository's cleaned tree". No file says what is cleaned. Which files does a new catalogue start with, which stay behind, and what does the catalogue that stops say on its last day?

**A word used below.** A seed is the tree a new catalogue starts from: this repository's files without this catalogue's own records, under the new catalogue's two names.

**Today, measured on 2026-12-30 on main 0b15105b.** A scratch copy was written by `scripts/one-image-copy.sh off` and renamed by `scripts/rename-catalogue.sh globex/images ghcr.io/globex/hardened <copy>`. Both names are made up (the manual's example), and nothing was pushed. That copy says about itself:

| Where | What the copy holds | True of the copy |
| --- | --- | --- |
| `README.md`, its top | "this repository will be archived soon" and "the catalogue it publishes under `ghcr.io/globex/hardened` is archived with it" | no: it has published nothing |
| `SECURITY.md` | "Its promise machinery has run in full since 2026-09-01" | no |
| `docs/live-evidence.md` | 192 of 221 rows `exercised`, each citing runs and pull requests of `mm-weber/dhc-pipeline` | no: the copy has run nothing |
| `triage/LOG.md` | 121 entries in 8,291 lines | they are this catalogue's |
| `triage/vex/` | 12 files of statements about images under `ghcr.io/mm-weber/dhc` | this catalogue's decisions |
| `triage/revocations.yaml` | one revoked digest of `ghcr.io/mm-weber/dhc/drill-app` | the copy never published it |
| `catalogue-policy.yaml`, `removed:` | one pair, `ghcr.io/mm-weber/dhc/drill-app` | the copy never published it |
| `catalogue-policy.yaml`, `verification.control` | `ghcr.io/globex/hardened/grafana@sha256:46607ae2...`: a digest the new registry does not hold, of an image the copy has switched off | no |
| `conductor/tracks/` | 48 folders, 273 files, of work done here | not the copy's work |

- **What the manual asks of a person today** ("Operator setup", the list "Five things stay a person's"): the removed list, deleting `triage/vex/*.json` and the exception files, the chart pins, who reviews, and the provenance mode. Of `triage/revocations.yaml` it says it "stays as it is". It does not speak of the ledger, the log or the README.
- **The renamed copy does not pass validation.** `scripts/lint-vex-product.sh` names 23 violations: each statement under `triage/vex/` names a repository under the former registry (the manual counted 21 on 2026-12-26). With the statements and the exception file deleted by hand, as the manual asks, that check passes.
- **Leaving the records out by hand breaks the tree.** A second scratch copy had the decisions deleted, the log cut to its opening text, and `conductor/tracks/`, `data/`, `docs/archive/` and `tasks/` removed. `scripts/lint-live-evidence.sh` then names 271 errors, rows that cite log entries no longer there. The link check names 156 broken links: 144 in `conductor/index.md` and `conductor/tracks.md`, and 12 in files that stay (7 from `SECURITY.md` and three decision records to `data/`, 4 from the README and the manual to `docs/archive/`, 1 from `docs/lanes.md` to a track).
- **One list already names the records.** `records-and-fixtures.yaml` (task 29.3) names 11 records of past events and 2 kinds of fixture, 718 files in all, which the rename command leaves as written. It says what the rename does with a record. It does not say what a seed does with one. Two kinds of triage data are in no list: the exception files under `triage/accepted-risk/` (1 today, grafana's) and the hand-written Go advisories under `triage/go-advisories/` (1 today, openfga's functions).
- **The catalogue that stops says so in one place.** This repository's README says it "will be archived soon". Its catalogue page says "The catalogue as the daily rescan saw it, generated" and a time. `SECURITY.md` rests promises on the daily rescan ("The daily rescan asserts that the channel stays enabled and fails by name when it is not"). Archiving stops the rescan, and neither the page nor that policy says since when.

### What changes for whom

- **Whoever starts a catalogue from this one** (the owner at the cut, an adopter later): one command writes the starting tree into a new directory. It carries the machine, and no statement about an image the new catalogue never published.
- **A reader of the new catalogue:** its ledger says of every mechanism "not shown here yet", until the new catalogue has shown it.
- **A reader of this catalogue after it stops:** the README, `SECURITY.md`, the status issue and every page say since when nothing is updated, and where the successor is.
- **This repository:** one list gains a word per record, one command with its suite, one more rehearsal copy in validate, two texts a seed starts with, one declared closing. Nothing changes for the images published today.

### The design, as drafted

1. **Three kinds of file.**
   - **The machine** (workflows, scripts, tests, policies, definitions, charts, the manual): carried and renamed.
   - **A statement about an image, or an event of this catalogue:** never carried.
   - **A record of why the machine is built as it is** (decisions, requirements, design): carried as written, under this repository's name, as the rename command leaves it today.
2. **Each record's treatment in a seed is declared** in `records-and-fixtures.yaml`, one word per record: `keep`, `start-empty` or `leave-out`. Validation fails on a record without one.
3. **One command,** `scripts/seed-catalogue.sh <new directory> <owner>/<repository> <registry namespace> [root]`. It writes only into the new directory, which must not exist, so it cannot rewrite the repository it sits in. It builds on the two commands that exist: the copy with one image switched on (`scripts/one-image-copy.sh off`, the owner's decision of 2026-12-28) and the rename.
4. **What the command resets or leaves out:**

   | Thing | In a seed |
   | --- | --- |
   | `triage/LOG.md` | its opening text and one entry: the source repository, the source commit, the day, and what a first release still has to make |
   | `docs/live-evidence.md` | every row `unexercised` with `awaiting:` its first exercise in the new catalogue, naming the day this catalogue exercised it |
   | `triage/vex/*.json`, the exception files under `triage/accepted-risk/` | none |
   | `triage/revocations.yaml`, `removed:` in the policy file | an empty list, and below it one example of an entry, at most two, commented out (item 5) |
   | `release.provenance` | `required` (task 12.1, the owner's call of 2026-10-28), the rendered policy and the consumer recipe following |
   | `README.md`, `SECURITY.md` | the two texts this repository keeps for a seed (item 6) |
   | `conductor/tracks/`, `tasks/`, `docs/archive/` | left out; `conductor/tracks.md` and `conductor/index.md` start with no track and one commented example of an entry (item 5) |
   | `docs/decisions/`, `data/`, `.specs/`, `triage/upstream/` | kept as written |
   | A link from a carried file to a file the seed leaves out (3 today: 2 in the manual, 1 in `docs/lanes.md`) | written as that file's address in the source repository at the source commit |

5. **A file that starts empty still shows its shape** (the owner's word of 2026-12-31). Below each list a seed starts empty stands one example of an entry, at most two, commented out and marked as made up.
   - **Where:** `triage/revocations.yaml` (two examples, one for each of its shapes), `removed:` in the policy file (one), `conductor/tracks.md` and `conductor/index.md` (one each).
   - **The values are made up** and stand under the seed's own two names, so no example is a statement about a real image.
   - **Each example is held to its list's own check:** the command's suite takes the comment marks away and runs the check a real entry meets.
   - **Where a seed has no file, the guide shows the shape:** a seed has no statement under `triage/vex/` and no exception file. `triage/README.md`, which a seed keeps, shows an exception entry ("Authoring an exception") and how a statement is made ("Authoring a statement").
   - **Measured on 2026-12-31** in a scratch copy, with the made-up names `globex/images` and `ghcr.io/globex/hardened`: the two texts below pass `yamale -s triage/revocations.schema.yaml triage/revocations.yaml` and `scripts/lint-policy-schema.sh` as written, and again with the comment marks taken away. The reader of the removed list returns no pair for the first form and one pair for the second.

   ```yaml
   # triage/revocations.yaml in a seed, below its head comment
   revocations: []
   # Two examples of an entry, made up, one for each shape. A real entry stands
   # under `revocations:` without the comment marks, and `[]` goes.
   #
   #  - image: ghcr.io/globex/hardened/hardened-app
   #    digest: sha256:1111111111111111111111111111111111111111111111111111111111111111
   #    reason: "example: built with a leaked key, the fix published through the release path"
   #    replacement: sha256:2222222222222222222222222222222222222222222222222222222222222222
   #    advisory: https://github.com/globex/images/security/advisories/GHSA-xxxx-xxxx-xxxx
   #    date: 2027-01-15
   #
   #  - image: ghcr.io/globex/hardened/hardened-app
   #    digest: sha256:3333333333333333333333333333333333333333333333333333333333333333
   #    reason: "example: published by mistake, nothing replaces it"
   #    replacement: none
   #    withdrawal: delete-version
   #    advisory: https://github.com/globex/images/security/advisories/GHSA-yyyy-yyyy-yyyy
   #    date: 2027-02-03
   ```

   ```yaml
   # catalogue-policy.yaml in a seed
   removed: []
   # An example of an entry, made up. A real entry stands under `removed:`
   # without the comment marks, and `[]` goes.
   #
   #  - definition: example-app
   #    repository: ghcr.io/globex/hardened/example-app
   #    date: 2027-01-15
   #    reason: replaced by example-service, pull request 12
   ```

6. **The seed's two texts live in this tree** under `seed/`: `seed/README.md` and `seed/SECURITY.md`. The README is the draft of branch `successor-readme`. The command puts them in place of this repository's own two.
7. **The rehearsal.** Validate writes a seed of every pull request's tree under a made-up name and runs every check and suite on it, as it does for the two one-image copies since #634. Its job joins the required check `one image gate`.
8. **The closing.** `catalogue-policy.yaml` gains `release.closed`, absent today: a date and the successor's address. While it is set, validation fails unless the README and `SECURITY.md` state both, and the status issue and every page of the catalogue page open with the notice. The last rescan before archiving renders it.
9. **What stays a person's,** named in the seed's first log entry: the first release's control digest (Req 2.24), the chart pins, who reviews (`CODEOWNERS`), and the secrets and settings GitHub keeps, which `scripts/preflight.sh` reads.

## Functional requirements (EARS)

### FR-1: Each record's treatment declared (Req 7.36 and 7.37, both new)

THE Repository SHALL declare in its committed list of records and fixtures, for each record of past events that list names, what a seed, the tree a new catalogue starts from, does with that record: keeps it as written, starts it empty or leaves it out.

IF a record of past events in that list carries no such treatment, or one other than those three, THEN THE CI Pipeline SHALL fail validation naming that record.

**Acceptance criteria:**

- [x] Each record of `records-and-fixtures.yaml` on this tree carries one of the three words (11 records today; `conductor/` is split, since its tracks, its two registries and its other files are treated differently); the 2 fixture kinds carry none, since a seed keeps every fixture. As built (#649): 21 records, since `conductor/` became nine entries and two kinds of file were entered; 11 kept, 5 started empty, 5 left out
- [x] The exception files are entered in the list and left out of a seed, as the manual asks of a person today (`triage/accepted-risk/*.yaml`, 1 file)
- [x] The hand-written Go advisory is entered with a treatment the owner chooses in that pull request, shown with its example: it states a fact about openfga's fix and not about an image, and a new catalogue's verdicts would rest on it once grafana is switched on. Drafted in #649 as kept, with the other choice shown beside it
- [x] Seen failing first, each: a record without a treatment; a record with a word that is none of the three; a fixture kind with a treatment. Four more behaviours were held the same way: an entry that says no kind, an entry with no path, a run that judged nothing (exit 2), and the passing line that counts
- [x] The rename command reads the list as before: its suite passes unchanged (16 of 16), and two scratch copies renamed with the former and the new list had the same 66 files written

### FR-2: The seed command (Req 7.38, new)

WHEN a maintainer runs this repository's seed command with a new directory, a new repository and a new registry namespace THE Repository SHALL write into that directory, changing nothing outside it, a seed under those two names that holds one active definition, every other definition switched off, each record of past events treated as that list declares, and, in place of its own README and security policy, those this repository keeps for a seed.

**Acceptance criteria:**

- [x] `scripts/seed-catalogue.sh <new directory> <owner>/<repository> <registry namespace> [root]` writes the seed and prints one line that counts what it kept, emptied and left out
- [x] The root's own files are only read: after a run, `git status` in the root is as before. As built (#657): a root whose `git status` is not empty is refused, since the copy takes the working tree as it stands, files git does not track among them
- [ ] On the seed, `scripts/one-image-checks.sh` runs every step of validation that needs no base and none fails. Open after task 35.3 (#657): in the devcontainer 158 steps ran, 146 passed and 12 failed, none for a reason of the seed: the yamllint step's `pip install` and the Renovate signature check cannot run there, and 10 Go steps could not reach Go's checksum host; run by hand through a relay to that host, the 10 pass on the seed. The job of task 35.5 runs every step on GitHub
- [x] `release.provenance` is `required` in the seed, and `scripts/render-verification.sh --check` passes there
- [x] No tracked file of the seed outside the kept records names `mm-weber/dhc-pipeline` or `ghcr.io/mm-weber/dhc` (the rename's own check, Req 7.20). As built (#657): the rename's check passes. Three files outside the records, `README.md`, `docs/lanes.md` and `docs/user-manual.md`, name the source in 5 links to what the seed leaves out, as FR-3 asks, beside the addresses of past events the rename leaves as written

### FR-3: No statement about an image, no event of the source (Req 7.39, new)

THE Repository SHALL write into a seed no triage decision, no revoked digest, no entry of that catalogue policy file's removed list, no ledger row with a status other than unexercised, and no entry of triage/LOG.md other than one that names that seed's source repository and source commit, and SHALL leave below each list that seed starts empty one example of an entry, and at most two, commented out and marked as made up.

**Acceptance criteria:**

- [x] In the seed: `triage/vex/` holds no statement, `triage/accepted-risk/` no exception file, `triage/revocations.yaml` and `removed:` an empty list
- [x] Below each list a seed starts empty (the revocation record, the removed list, the two track registries) stands one example of an entry, at most two, commented out and marked as made up; seen failing first: a list started empty without an example, a third example, and an example its list's own check refuses once the comment marks are taken away
- [x] In the seed's ledger every row reads `unexercised` and `awaiting:`, the day this catalogue exercised it named in the row; a row carried to the successor (Req 7.11, task group 28) keeps the event it waits for. As built (#657): 230 of 231 rows read `awaiting:`; row 2.36 keeps `harms consumers:` and its reason, which holds in any catalogue
- [x] The seed's log has one entry, with the source repository, the source commit and the list of design item 9
- [x] The seed's `conductor/tracks.md` and `conductor/index.md` name no track; a link from a carried file to a file left out is written as that file's address in the source repository at the source commit, and the link check (Req 9.20) passes on the seed
- [x] Measured and recorded: what the daily admission proof says of a control digest the new registry does not hold (Risks, row 2). As measured (LOG 2027-01-01): Kyverno's verdict is `error`, which the proof does not take for a rejection, so it fails by name until the new catalogue names a digest of its own

### FR-4: Refusals (Req 7.40, new)

IF that new directory exists already, or a record of past events in that list has no declared treatment, THEN THE Repository SHALL refuse that run before it writes anything, naming the cause.

**Acceptance criteria:**

- [x] Seen failing first, each: a directory that exists; a file in its place; a new directory inside the root; a record without a treatment; a registry namespace on another host than the source's (the rename's own refusal). As built (#657), also: a record to start empty with no empty form, a file that two entries treat differently, and a root that differs from its own commit
- [x] A refusal ends with a result distinct from a failed write, and leaves nothing behind

### FR-5: The rehearsal in validate (Req 7.41 and 7.42, both new)

WHEN a pull request opens or gains commits THE CI Pipeline SHALL write a seed of its tree and SHALL run on that seed every check and every test suite of validation that needs no base to compare with.

IF a check or a test suite fails on that seed THEN THE CI Pipeline SHALL fail validation naming that seed and that check or suite.

**Acceptance criteria:**

- [ ] One job of `validate.yml` writes the seed under a made-up name and runs `scripts/one-image-checks.sh` on it
- [ ] The job is one of the jobs the required check `one image gate` waits for; the ruleset needs no change
- [ ] A drill pull request, never merged: a suite that asks this repository's own name fails on the seed and is named

### FR-6: The closing notice (Req 9.22, 9.23 and 6.80, all new)

WHERE that catalogue policy file declares this catalogue closed, with its closing date and its successor's address, THE Repository SHALL state at the top of its README and of its security policy that date, that address, and that no digest, tag, scan, statement or status of this catalogue follows that date.

IF that catalogue policy file declares this catalogue closed and its README or its security policy lacks that date, that address or that statement, THEN THE CI Pipeline SHALL fail validation naming that document.

WHERE that catalogue policy file declares this catalogue closed THE Scan Pipeline SHALL state at the head of its status issue and on every page of its catalogue page that closing date, its successor's address, and that nothing shown there was read after that date.

**Acceptance criteria:**

- [ ] `release.closed` with `date` and `successor` in the policy file's schema; absent on this tree until the cut
- [ ] Seen failing first, each: the key set and the README without the date; without the address; `SECURITY.md` without either
- [ ] The status tool's two templates open with the notice while the key is set, and print nothing of it while it is absent (test-first, in `triage/rescan`)
- [ ] The manual names the cut's order: the closing merged, one last rescan, then the archive

### FR-7: The evidence (Req 7.11)

**Acceptance criteria:**

- [ ] Ledger rows 7.36 to 7.42, 9.22, 9.23 and 6.80, each `awaiting:` its event from this pull request on
- [ ] One LOG entry per phase that runs something, with the lines the command printed
- [ ] Rows 9.22, 9.23 and 6.80 are settled before the cut: exercised on the last day, or named under Req 7.11's first reason (a closing notice on the live page of an open catalogue tells its readers it has stopped)

## Out of scope

- **Creating the successor's repository, its first release and the archive of this one:** task 12.1's operator steps
- **Anything GitHub keeps outside the tree:** issues, packages, the status branch, secrets and settings. Nothing of it is copied; `scripts/preflight.sh` reads the last two
- **The chart pins and the control digest of a first release:** a person's, named in the seed's first log entry
- **The renumbering of the rulebook** that task 12.1 and `requirements.md` name (open question 4)
- **A wider aperture for a new catalogue** (branch `wider-aperture`, not merged): the seed carries the aperture this tree declares
- **The successor's name:** the command takes it as an argument

## Dependencies

- None open. Task groups 29 (the rename), 31 (a new catalogue's positions), 32 (the preflight) and 33 (one image) are merged
- Phase 3 takes the README of branch `successor-readme` as its start; that branch is another session's work, so phase 3 begins by asking the owner whether it is still current

## Risks

| Risk | What holds it |
| --- | --- |
| The seed drops a file a check or a suite reads | FR-2: every step of validation runs on the seed, in the command's own suite and on every pull request (FR-5) |
| A control digest the registry does not hold is read as "rejected", so the daily proof passes for the wrong reason | Measured in phase 2 before the command is called done; the schema asks for a digest, so the line cannot be emptied |
| The command is run against the repository it sits in | It writes only into a new directory and refuses one that exists; the root is read alone |
| A seed's ledger with every row `awaiting:` fails a check that counts on exercised rows | Phase 2 runs `scripts/lint-live-evidence.sh` on the seed; `--cut` is this repository's check and not run there |
| What GitHub does to an archived repository (workflows, the page, issues) is not measured here | Read from GitHub's documentation by the owner, or measured on a throwaway repository, before phase 5 is built |
| The seed's two texts fall behind this repository's own | They stand in the tree, and the rehearsal runs the link check and the statement checks on the seed with them in place |

## Open questions (the owner's calls)

Each is drafted to its recommendation. A merge without a comment leaves the drafts standing.

1. **What does a seed's ledger say of the 192 mechanisms this catalogue has exercised?**
   - **Today (real, the renamed copy):** row 7.21 reads `exercised | 2026-12-30`, "run at 2026-12-30T11:14:02Z on commit ca743149 with the devcontainer's token". The copy never ran that command.
   - **A, every row reset (drafted):** `unexercised`, `awaiting: its first exercise in this catalogue; exercised in mm-weber/dhc-pipeline on 2026-12-30`. The new catalogue's ledger fills as it runs: 147 of the 221 rows name its ordinary operation as what exercises them, the other 74 a pull request, the owner, a switch or a drill.
   - **What you give up:** on its first day the new catalogue shows 0 mechanisms exercised, where this one shows 192. The 22 rows that need a switch or a drill stay open until someone induces them again.
   - **B, a fifth status, "exercised in the predecessor":** the ledger then looks fuller, and a reader has to know that the word does not speak of this repository's wiring: secrets, rulesets and settings are new in a copy, and that wiring is what a live exercise proves. Not recommended.
2. **Does a seed carry the history of the work done here?**
   - **Today (real):** `conductor/tracks/` holds 48 folders with 273 files, `docs/archive/` 38 files, `tasks/` 2. A copy's `conductor/tracks.md` lists 48 tracks it never worked on.
   - **A, left out (drafted):** the registries start with no track. The archived repository keeps every file, and the seed's first log entry names it. `docs/decisions/`, `data/` and `.specs/` stay, since files of the seed link to them (7 links measured into `data/`) and the code cites criteria and tasks by number. The 3 links from the manual and `docs/lanes.md` into the folders left out become addresses in the archived repository.
   - **What you give up:** a reader of the new catalogue who wants a track's spec opens the archived repository.
   - **B, kept as written:** 313 more files in every new catalogue, about work done elsewhere. Not recommended.
3. **Where do a seed's README and `SECURITY.md` come from?**
   - **Today (real, the renamed copy):** its README says "this repository will be archived soon". The successor's README is drafted on branch `successor-readme` and cannot merge there, since it would replace this repository's own.
   - **A, two files in this tree under `seed/` (drafted):** the command puts them in place. They are reviewed like any file, and every pull request's rehearsal checks them where they will stand.
   - **What you give up:** two more texts to keep current. A change to this repository's `SECURITY.md` that also holds for a new catalogue is written twice.
   - **B, written by hand at the cut:** nothing to keep current, and the first commit of the successor holds two texts no check has read. Not recommended.
4. **The renumbering of the rulebook.**
   - **Today (real):** `requirements.md` says "The successor's seed renumbers contiguously once, with a recorded mapping (task 12.1)". 15 numbers are retired, for example 6.2 and 6.48, so criterion 6.79 would become 6.70. Tracked files cite a criterion by number 10,622 times in 577 files.
   - **A, not built by this track, the seed keeps the numbers (drafted):** "Req 6.79" means the same in the archived repository, in its issues and attestations, and in the successor.
   - **What you give up:** the successor's rulebook keeps its gaps, and that sentence of `requirements.md` stays unbuilt until you decide it.
   - **B, the command renumbers and writes the mapping:** contiguous numbers, 10,622 citations rewritten, and every citation in the archived repository then names another criterion than the successor's of that number. Not recommended; if you want it, it is a phase of its own.
5. **How does the catalogue that stops say so?**
   - **Today (real):** the README says "will be archived soon". The catalogue page says "The catalogue as the daily rescan saw it, generated" and a time, and shows the last day's counts.
   - **A, a declared closing, `release.closed` with a date and the successor's address (drafted):** validation holds the README and `SECURITY.md` to it, and the status issue and every page open with it. A new catalogue inherits the mechanism for its own last day.
   - **What you give up:** one more key, one lint and two template lines for an event that happens once per catalogue.
   - **B, three texts edited by hand on the last day:** less to build, and nothing fails when one of the three is forgotten. Not recommended.
6. **Does a seed carry the revoked digests and the removed list?**
   - **Today (real):** `triage/revocations.yaml` holds one digest, `ghcr.io/mm-weber/dhc/drill-app@sha256:cf147012...`, withdrawn in drill 16.12 ("nothing was compromised"). `removed:` holds one pair, that same drill fixture. The rename command leaves both as written, and the manual says the revocation record "stays as it is".
   - **A, both start empty, each with its commented examples (drafted; the examples are the owner's word of 2026-12-31, design item 5):** the new catalogue's page shows no revocation of an image it never published, its daily rescan does not ask the former registry for the tag list of `drill-app` (Req 2.32 asks that of every repository on the removed list), and each file shows how an entry looks.
   - **What you give up:** a digest revoked here is not refused by name in the new catalogue. If the same bytes were ever published there, no check would say so. After a real compromise, a person carries that entry over by hand.
   - **B, both kept as written:** the refusal by name stays, the new catalogue's page lists a drill's revocation under another catalogue's name, and its daily run depends on reading a repository of the archived registry. Not recommended.
