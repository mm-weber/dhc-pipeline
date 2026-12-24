# The nine readings, raw

Each file is the output of one read-only reader agent of phase 1.1, saved exactly as the agent wrote it, unedited (the owner's call of 2026-11-23: the readings are kept raw). Commit read: `b8f18441f873115a7c43f720a2b27989e3bc7e84`. `SHA256SUMS` holds each file's checksum as saved.

| File | Scope |
|---|---|
| [r1.md](./r1.md) | Requirement 1 (all its criteria) |
| [r2.md](./r2.md) | Requirement 2 (all its criteria) |
| [r3.md](./r3.md) | Requirement 3 (all its criteria) |
| [r4.md](./r4.md) | Requirement 4 (all its criteria) |
| [r5.md](./r5.md) | Requirement 5 (all its criteria) |
| [r6a.md](./r6a.md) | Requirement 6, criteria numbered 1 to 30 only |
| [r6b.md](./r6b.md) | Requirement 6, criteria numbered 31 and above only |
| [r7.md](./r7.md) | Requirement 7 (all its criteria) |
| [r9.md](./r9.md) | Requirement 9 (all its criteria) |

| File | Second reader over |
|---|---|
| [recheck-r1-r4-r5.md](./recheck-r1-r4-r5.md) | the findings of r1, r4, r5 |
| [recheck-r2.md](./recheck-r2.md) | the findings of r2 |
| [recheck-r3-r7.md](./recheck-r3-r7.md) | the findings of r3, r7 |
| [recheck-r6a.md](./recheck-r6a.md) | the findings of r6a |
| [recheck-r6b.md](./recheck-r6b.md) | the findings of r6b |
| [recheck-r9.md](./recheck-r9.md) | the findings of r9 |
| [recheck-r6a-4.md](./recheck-r6a-4.md) | r6a.4 alone, which the first extraction of titles missed; this re-checker saw the finding's first line, which carries its evidence, not only its title |

The re-checkers saw only each finding's title and verified it from the code themselves. These are claims of one reader each. The independent re-check (phase 1.2) is saved beside them as `recheck-*.md`, also raw, unedited; `../review.md` is the reviewed result, and where it differs from a reading, the re-check says why.

## The low findings read again, 2026-12-08 to 2026-12-10

[lows-2026-12-08/](./lows-2026-12-08/SHA256SUMS) holds the re-reading of the 36 low findings of batches 3 to 7 in [../low-findings.md](../low-findings.md), before the owner decided batch 3. `SHA256SUMS` in that folder holds each file's checksum as saved; the checksums are those the files had when written, before they entered the repository.

| File | What it is |
|---|---|
| [batch3.md](./lows-2026-12-08/batch3.md) to [batch7.md](./lows-2026-12-08/batch7.md) | One read-only reader agent per batch, against main `f127ebf` on 2026-12-08, saved as the agent wrote it, unedited (a final newline added) |
| [commits-since-7c6024e.txt](./lows-2026-12-08/commits-since-7c6024e.txt) | The commits from the sheet's earlier reading (`7c6024e`) to `f127ebf`, the range those readers were given |
| [batch3-recheck-20261210.txt](./lows-2026-12-08/batch3-recheck-20261210.txt) | Batch 3 measured again by hand by the session, against `183a90f`, not an agent reading |
| [f67-recheck-20261210.txt](./lows-2026-12-08/f67-recheck-20261210.txt) | F67 read in govulncheck v1.6.0's source and test, by hand; F67 then went to its own track, `go-function-presence_20261210` |
| [batch3-open-picks-recheck-20261210.txt](./lows-2026-12-08/batch3-open-picks-recheck-20261210.txt) | F64, F68, F73 and F74 measured by hand against `c8c1290`, the facts behind the owner's last four picks of batch 3 |

## The low findings of batches 4 to 7 read again, 2026-12-18

[lows-2026-12-18/](./lows-2026-12-18/SHA256SUMS) holds the re-reading of the 28 low findings of batches 4 to 7 in [../low-findings.md](../low-findings.md), before the owner decided batch 4. `SHA256SUMS` in that folder holds each file's checksum as written; the files are byte for byte as the agents wrote them.

| File | What it is |
|---|---|
| [batch4.md](./lows-2026-12-18/batch4.md) to [batch7.md](./lows-2026-12-18/batch7.md) | One read-only reader agent per batch, against main `b68ecea3` on 2026-12-18, each given its batch's entries in the sheet and its reading of 2026-12-08; saved as the agent wrote it, unedited |
| [commits-since-f127ebf.txt](./lows-2026-12-18/commits-since-f127ebf.txt) | The commits from the previous reading (`f127ebf`) to `b68ecea3`, the range those readers were given |

## The review of batch 4's documents pull request, 2026-12-18

[batch4-docs-review-2026-12-18/](./batch4-docs-review-2026-12-18/SHA256SUMS) holds the read-only review of commit `56f32b25` (batch 4's documents), saved as the agent wrote it, unedited. Its findings and what was done with each are in the pull request's description.

## The review of batch 5's documents pull request, 2026-12-19

[batch5-docs-review-2026-12-19/](./batch5-docs-review-2026-12-19/SHA256SUMS) holds the read-only review of commit `d6c173dc` (batch 5's documents), saved as the agent wrote it, unedited. Its findings and what was done with each are in the pull request's description.

## The review of batch 6's documents pull request, 2026-12-21

[batch6-docs-review-2026-12-21/](./batch6-docs-review-2026-12-21/SHA256SUMS) holds the read-only review of commit `e5368cca` (batch 6's requirements and decisions), saved as the agent wrote it, unedited. Its findings and what was done with each are in the pull request's description.

## The review of batch 6's code pull request, 2026-12-21

[batch6-code-review-2026-12-21/](./batch6-code-review-2026-12-21/SHA256SUMS) holds the read-only review of commit `b94fcc11` (batch 6's code), saved as the agent wrote it, unedited. Its findings and what was done with each are in the pull request's description.

## The review of batch 7's documents pull request, 2026-12-24

[batch7-docs-review-2026-12-24/](./batch7-docs-review-2026-12-24/SHA256SUMS) holds the read-only review of commit `98fcd9c8` (batch 7's requirements and decisions), saved as the agent wrote it, unedited. Its findings and what was done with each are in the pull request's description.

## The review of batch 7's code pull request, 2026-12-24

[batch7-code-review-2026-12-24/](./batch7-code-review-2026-12-24/SHA256SUMS) holds the read-only review of commit `2f02c011` (batch 7's code), saved as the agent wrote it, unedited. Its findings and what was done with each are in the pull request's description.

## The low findings read a last time, 2026-12-24

[lows-2026-12-24/](./lows-2026-12-24/SHA256SUMS) holds the reading of the 30 low findings in [../low-findings.md](../low-findings.md) whose status line did not say fixed, before the track closed. One read-only reader agent per file, against main `cb8c83bb` on 2026-12-24, saved as the agent wrote it, unedited. `SHA256SUMS` in that folder holds each file's checksum.

## The review of the closing pull request, 2026-12-24

[close-review-2026-12-24/](./close-review-2026-12-24/SHA256SUMS) holds the read-only review of commit `31fec275` (the track's closing), saved as the agent wrote it, unedited. Its findings and what was done with each are in the pull request's description.
