# Implementation plan: What a copy carries: a seed without this catalogue's records, and a closing notice for the catalogue that stops

**Track ID:** seed-tree_20261230
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-30
**Status:** [~] in progress (phase 0 merged as #643 and phase 1 as #649, both on 2026-12-31; phase 2 is #657, open)

## Overview

Six phases, six pull requests. Phase 0 is this pull request: the track, Req 7.36 to 7.42, 9.22, 9.23 and 6.80, and task group 35; the owner confirms by merging and answers the six open questions by review, or leaves them as drafted. Phases 1 to 5 are written for the drafted answers. Each phase is one pull request and can stop after itself: after phase 2 a seed can be written by hand with one command, and phases 3 to 5 each add one thing to it.

## Phase 0: the track and the criteria (task 35.1, this pull request)

- [x] **0.1** Measured before writing, on four scratch copies of main 0b15105b under the made-up names `globex/images` and `ghcr.io/globex/hardened`: what a renamed copy says about itself; what the checks name when the records are left out by hand; which files of a seed link into the records
- [x] **0.2** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`
- [x] **0.3** Req 7.36 to 7.42, 9.22, 9.23 and 6.80 with their note; the design's paragraph and error-handling rows; task group 35 with its coverage; ledger rows for the ten criteria, each `awaiting:`
- [x] **0.4** Before the merge, the owner's word of 2026-12-31 written in: below each list a seed starts empty stands one example of an entry, at most two, commented out (Req 7.39 amended, the spec's design item 5). The two drafted examples measured in a scratch copy: they pass the revocation record's schema and the policy file's schema as written and with the comment marks taken away. Main 866ec919 merged in
- [x] **0.5** The pull request; the owner merges (checkpoint): #643, merged on 2026-12-31 as 6373895d

## Phase 1: each record's treatment declared (task 35.2, one pull request)

Dependency: phase 0 merged.

### Tasks

- [x] **1.1 RED and GREEN, one slice per behaviour:** a record without a treatment fails; a word that is none of the three fails; a fixture kind with a treatment fails (FR-1). Built: 9afe2e8a the passing line that counts, eda752fd a record without a treatment, 62667820 a word that is none of the three, ee6129f8 a fixture with a treatment; then 637e77e4 an entry that says no kind, 0d481d83 an entry with no path, 6c3ad3f2 a run that judged nothing (exit 2); e6c9b398 six cases written after their behaviour, each seen red on a scratch copy of the script broken in one line. 82 checks
- [x] **1.2** The treatments of this tree's records, `conductor/` split into its tracks, its two registries and its other files; the exception files entered and left out; the hand-written Go advisory entered with the treatment the owner chooses, put with its example in this pull request; the rename command's suite unchanged (c479c725: 21 records, 11 kept, 5 started empty, 5 left out; the Go advisory drafted as kept)
- [x] **1.3** One validate step; the manual's row; ledger rows 7.36 and 7.37; one LOG entry (3afd2d0a the two steps, the manual's row and the design note; the ledger rows and the LOG entry cite the runs of #649 and of the drill #650)
- [x] **1.4** The pull request; the owner merges (checkpoint): #649, merged on 2026-12-31 as 63d66e8e; its drill #650 closed without a merge

## Phase 2: the seed command (task 35.3, one pull request)

Dependency: phase 1 merged.

### Tasks

- [x] **2.1 RED and GREEN, one slice per thing of the design's table:** the log; the ledger's rows, a carried row among them; the decisions; the revocation record and the removed list, each started empty with its commented examples (one, at most two, each held to the list's own check once the comment marks are taken away); the provenance mode with the rendered policy and recipe; the tracks and the two registries; the folders left out (FR-2, FR-3). Slices 1 to 9: d323e03d, c6a3d9f2, 206bd22b, c4d51079, 11be02ea, c320722a, 5c2c39fa, bef685ae, d6cf07c1; b32a953f for the policy schema suite
- [x] **2.2 RED and GREEN:** each refusal of FR-4, nothing left behind. dd893c82, edbd2ff0, a40fcd6e, 31c226d1, 3437766e, 7429268c, a4307587, d705e02f, 22cf8830, 60d7721c
- [x] **2.3 RED and GREEN:** the root is read alone; a link from a carried file to a file left out is written as that file's address in the source repository at the source commit. 3520bf39, ec3e4f8d, 7fe97268, d5149721, b6e4aa72, c44d2857
- [x] **2.4** Measured (LOG 2027-01-01): `scripts/one-image-checks.sh` on a seed of this tree, every step; what the daily admission proof says of a control digest the registry does not hold (Risks, row 2)
- [x] **2.5** (07332f7a, 8ab2c0c6) One validate step for the suite; the manual's paragraph on a copy rewritten around the command, its five things by hand down to those that stay a person's; the script table's row
- [x] **2.6** Ledger rows 7.38 to 7.40; one LOG entry with the lines the command printed. Rows 7.39 and 7.40 read `exercised`; row 7.38 stays `unexercised` until the seed holds its own two texts (phase 3)
- [~] **2.7** The pull request; the owner merges (checkpoint). #657

Until phase 3, the command leaves this repository's own README and `SECURITY.md` in the seed and says so in its line.

## Phase 3: the seed's two texts (task 35.4, one pull request)

Dependency: phase 2 merged. Begins by asking the owner whether the README of branch `successor-readme` is still current.

### Tasks

- [ ] **3.1** `seed/README.md` from that branch, its notes for the cut resolved or left as named gaps
- [ ] **3.2** `seed/SECURITY.md`: this repository's policy without its own history (the legacy stratum, the dates its promises began), with the epoch as the seed's first release and the Build level task 12.1 names (Req 9.19)
- [ ] **3.3 RED and GREEN:** the command puts both in place; a seed without either is refused
- [ ] **3.4** The pull request; the owner merges (checkpoint)

## Phase 4: the rehearsal in validate (task 35.5, one pull request)

Dependency: phase 3 merged.

### Tasks

- [ ] **4.1** One job of `validate.yml` that writes the seed and runs `scripts/one-image-checks.sh` on it; the job among those `one image gate` waits for (FR-5)
- [ ] **4.2** The drill pull request, never merged: red on the seed, naming the suite
- [ ] **4.3** Ledger rows 7.41 and 7.42; the manual's rows; one LOG entry
- [ ] **4.4** The pull request; the owner merges (checkpoint)

## Phase 5: the closing notice (task 35.6, one pull request)

Dependency: phase 0 merged; independent of phases 1 to 4. Before it starts: what GitHub does to an archived repository, read from its documentation by the owner or measured on a throwaway repository (Risks, row 5).

### Tasks

- [ ] **5.1 RED and GREEN:** `release.closed` in the schema; the README and `SECURITY.md` held to it (FR-6)
- [ ] **5.2 RED and GREEN, in `triage/rescan`:** the status issue and the page open with the notice while the key is set, and print nothing of it while it is absent
- [ ] **5.3** The manual: the cut's order (the closing merged, one last rescan, the archive); which sentences of `SECURITY.md` rest on the daily rescan and what each says after the closing
- [ ] **5.4** Ledger rows 9.22, 9.23 and 6.80 settled as FR-7 says; one LOG entry
- [ ] **5.5** The pull request; the owner merges (checkpoint)

### Verification

- [ ] The suites of every phase pass; validate green on each pull request
- [ ] A seed of this tree passes every step of validation that needs no base
- [ ] Each phase's LOG entry holds the lines its command printed

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-30 | 0.1 | The rulebook is not renumbered, where task 12.1 and `requirements.md` say the seed renumbers it once | 15 numbers are retired and tracked files cite a criterion by number 10,622 times in 577 files; a number would then mean one criterion in the archived repository and another in the successor | Open question 4, drafted to "not built by this track"; the sentence in `requirements.md` stays until the owner decides |
| 2026-12-30 | 0.1 | The control digest is not reset, where FR-3 lets a seed hold no statement about an image | The policy file's schema asks for a digest, so the line cannot be emptied | Named in the seed's first log entry as the first thing a release replaces; what the daily proof says of it is measured in phase 2 |
| 2026-12-31 | 1.1 | Seven behaviours are held, where this plan names three | On main's list the first slices read "0 records" and passed, since no entry said what it was; an entry with no path was named `None`; a missing list ended in a Python traceback | Each built test-first as a slice of its own, and named in #649 |
| 2026-12-31 | 1.1 | An entry says its `kind`, a key the spec does not name | The spec lets a fixture carry no treatment and asks that a fixture with one fails; without a marker a record that lost its treatment reads as a fixture | `kind: record` or `kind: fixture` on every entry; the rename command reads past it |
| 2026-12-31 | 1.2 | `conductor/` became nine entries, where the spec speaks of three parts | Its eight context files are kept as written, and no pattern names them without naming the two registries too | Each entered by its path with `keep`; a file that is new under `conductor/` needs an entry of its own, said in the list's head comment; the other choice, off the list and renamed, is shown in #649 |
| 2026-12-31 | 1.1 | The drill has two commits, where task 35.2 names one fault | The second half of Req 7.37, a word that is none of the three, would otherwise be shown by the suite alone | #650: 234c141b takes a treatment away, fb4671cd gives another record a word that is none of the three |
| 2027-01-01 | 2.2 | A root that differs from its own commit is refused, a refusal FR-4 does not name | `scripts/one-image-copy.sh` copies the working tree, files git does not track among them, so a seed of such a root said "at commit X" of bytes that commit does not hold | Case 23 (60d7721c): exit 2 naming the first path `git status` names; ignored files are no obstacle |
| 2027-01-01 | 2.2 | Three more refusals than FR-4 names, and three mistakes left to the tool that finds them | A record to start empty with no empty form, a file under two treatments and a new directory taken while the run works would each make the command guess; a day that is none, a missing parent directory and a root that is no git repository already end with nothing written and a message that names the cause | Cases 15, 20 and 21; the three mistakes named in the script's head and in the pull request text |
| 2027-01-01 | 2.1 | Ledger row 2.36 keeps `harms consumers:`, where FR-3 says every row reads `awaiting:` | Its reason holds in any catalogue: inducing it moves a published tag to an unsigned digest | 230 of 231 rows read `awaiting:`; said in the spec's box and in the pull request text |
| 2027-01-01 | 2.3 | Three files outside the records name the source, where FR-2 says none does | FR-3 asks that a link to a file left out leads to the source at its commit, and 5 of the 8 such links stand in `README.md`, `docs/lanes.md` and `docs/user-manual.md` | The links kept; said in the spec's box and in the pull request text |
| 2027-01-01 | 2.1 | `scripts/lint-policy-schema_test.sh` is changed, a suite this plan does not name | It took its removed entry from the tree's own policy file, and a seed's removed list is empty, so the suite failed on a seed | The suite brings an entry of its own (b32a953f): 103 of 103 on this tree and on a tree with `removed: []` |
| 2027-01-01 | 2.4 | FR-2's box on every step of validation stays open | In the devcontainer 158 steps ran, 146 passed and 12 failed, none for a reason of the seed: the yamllint step's `pip install` and the Renovate signature check cannot run there, and 10 Go steps could not reach Go's checksum host; run by hand through a relay to that host, the 10 pass on the seed. | The job of task 35.5 runs every step on GitHub; ledger row 7.38 stays `unexercised` |
