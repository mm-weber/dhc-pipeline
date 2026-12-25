# Track specification: A second reason at the cut, a row carried to the successor

## Overview

**Track ID:** cut-reasons_20261225
**Type:** feature
**Priority:** medium (no clock; task 12.1, the successor's cut, waits for the check this track changes)
**Created:** 2026-12-25
**Author:** the owner, drafted by the agent
**Spec source:** the owner's word of 2026-12-25 on the twelve ledger rows the cut check fails, and the go of that day for a third opening; requirements check finding F31 with the owner's option 1 of 2026-11-28 (the cut check); `.specs/dhc-catalogue-mvp/tasks.md` task 12.1 and task group 28

### Description

The ledger, `docs/live-evidence.md`, holds one row per criterion and says where its mechanism was seen working live. A row never seen live says why, and its reason starts with one of two fixed openings. `scripts/lint-live-evidence.sh` holds that on every pull request, and task 12.1 asks that it passes with `--cut` before the successor is cut.

| Opening | Means | With `--cut` |
| --- | --- | --- |
| `awaiting: <event>` | not seen yet, the row waits for the event | fails |
| `harms consumers: <why>` | never induced, because inducing it hurts users | passes |

**Where that stands,** read on 2026-12-25 on main b2bdbeee: 191 criteria, 178 exercised, 1 defect, 12 unexercised. All twelve say `awaiting:`, so the cut check fails twelve times. No row says `harms consumers:`.

**Why two openings are one too few.** Some rows wait for an event this repository cannot bring about, or one that lies behind the cut. Neither opening says so truthfully:

- Row 4.9 waits for a day a compat review-by date has passed, and the next is valkey's 2027-03-20. Written `harms consumers:` it would pass the cut and say that a lapsed date hurts users, which is false.
- Row 2.28 waits for "the successor's first daily proof" (the row's own words, from task 12.1). The cut check can never see it, since the event comes after the cut.

A third opening, tried on a copy of the tree on 2026-12-25, is refused at once: `row 4.9 unexercised reason names neither 'harms consumers: <why>' nor 'awaiting: <event>'`.

**The owner's word of 2026-12-25:** 4.9 "not a blocker, a new repo might not even track valkey"; 3.15 "ignore, remove"; 2.28 "remove"; for the others "make it happen or scratch it". Asked whether to build a third opening or to strike the cut check from task 12.1, the owner took the third opening.

### What changes for whom

- **The owner at the cut:** a row can go to the successor unexercised by a decision of the owner's that the log records. The cut check lets it pass and still fails every row that only waits.
- **A reader of the ledger:** a carried row says so in its first words, keeps the event it waits for, and cites the log entry of the decision.
- **The successor:** it inherits each carried row as an open one (open question 2).
- **The criteria:** none is retired. Each keeps its mechanism and its tests, and a carried row counts as unexercised.

### The design, as drafted

1. **A third opening:** `carried to the successor: <event>`, accepted with `--cut` and without it, with text after it as the other two ask.
2. **The decision is cited** (open question 1): a carried row cites a heading of `triage/LOG.md`, and the check resolves it as it does for an exercised row.
3. **The refusal names all three openings.**
4. **`awaiting:` stays as it is:** allowed until the cut, failed by `--cut`.
5. **The twelve rows** are split by the owner's word (the table under FR-4).

## Functional requirements (EARS)

### FR-1: The third reason is admitted (Req 7.11)

WHEN that ledger check reads an unexercised row whose reason starts with `carried to the successor:` followed by text THE CI Pipeline SHALL accept that row, with `--cut` and without it.

**Acceptance criteria:**

- [x] One case in `scripts/lint-live-evidence_test.sh`: a carried row passes without `--cut` and with it, seen failing first
- [x] One case: `carried to the successor:` with nothing after it fails by row id, as the other two kinds do
- [x] One case: the kind behind other words is no kind (`see carried to the successor: x`), as case 21 holds for the other two
- [x] Case 17 stays as it is: an `awaiting:` row fails at the cut by id, naming its event

### FR-2: The refusal names all three reasons (Req 7.11)

IF an unexercised row's reason starts with none of its three kinds THEN THE CI Pipeline SHALL fail validation naming that row and all three kinds.

**Acceptance criteria:**

- [x] Cases 15 and 21 expect the new line, seen failing first
- [x] The manual's row for that line quotes it as the check prints it

### FR-3: A carried row cites its decision (Req 7.11; open question 1)

IF a carried row cites no heading of triage/LOG.md, or cites one that resolves to no dated entry, THEN THE CI Pipeline SHALL fail validation naming that row.

**Acceptance criteria:**

- [x] One case: a carried row without a citation fails by row id, seen failing first
- [x] One case: a carried row whose citation resolves to no heading fails by row id, naming it
- [x] A `harms consumers:` row and an `awaiting:` row are asked for no citation, as today (cases 14 and 1)

### FR-4: The twelve rows, by the owner's word (Req 7.11)

THE Repository SHALL record in triage/LOG.md, for every ledger row it carries to that successor or marks as harm to consumers, a maintainer's decision with its date and its reason.

| Row | Waits for | The owner's word | Drafted | Why |
| --- | --- | --- | --- | --- |
| 2.26 | a release-time scan that leaves a platform manifest without a report | make it happen or scratch it | carried | Inducing it needs a failure switch in the release path of `build.yml`, which design Decision 13 does not allow today |
| 2.28 | the successor's first daily proof under `release.provenance: required` | remove | carried | The event lies behind the cut, by task 12.1's own text |
| 2.31 | a pull request or a push to main that takes a published pair out of the tree | make it happen or scratch it | shown live | A pull request that is never merged can show it (FR-5) |
| 2.34 | a release leg that must hold its tags, because a newer commit changed its definition or a tag serves a newer build | make it happen or scratch it | carried | Inducing it takes two merges to one definition within one release run, and each publishes a real rebuild |
| 2.36 | a tag that reads back another digest than the signed one | make it happen or scratch it | `harms consumers:` | Inducing it moves a published tag to a digest the catalogue did not sign, for every pull by tag in that moment |
| 3.13 | a daily re-verification that cannot read an origin after its retries | make it happen or scratch it | carried | An upstream's outage; a switch for it would be a code path production does not take |
| 3.15 | the owner dismissing a real vulnerability alert with a reason | ignore, remove | carried | An owner action on a real alert, which the owner leaves |
| 4.9 | a daily rescan on a day a compat review-by date has passed, the next valkey's 2027-03-20 | not a blocker, a new repo might not even track valkey | carried | A date in 2027 |
| 4.10 | a day a compat decision cannot be read | make it happen or scratch it | carried | Inducing it needs a `chart.yaml` on main that does not parse, or a switch |
| 6.64 | a day a digest's scan fails | make it happen or scratch it | carried | A failure of the scanner or the registry on the daily run; no switch induces one |
| 6.65 | a day a reopen is held for missing evidence while a finding with a closed issue is reported | make it happen or scratch it | carried | Two rare events on one day |
| 6.72 | the first close or reopen on main after task 26.4 merges | not named | stays `awaiting:` | Task 26.4 is open in this repository and closes with that event; task 12.1 runs after it |

**Acceptance criteria:**

- [x] One LOG entry dated 2026-12-25 with a line per row: the event, the decision, the reason
- [x] Each carried row keeps its text; its opening changes and that entry is cited
- [x] Row 2.36 says `harms consumers:` with the harm named
- [x] `scripts/lint-live-evidence.sh --cut` fails on row 6.72 alone

### FR-5: Row 2.31 seen on a drill pull request (Req 2.31, 7.11)

THE Repository SHALL record one live exercise of criterion 2.31 from a drill pull request that is never merged.

**Acceptance criteria:**

- [x] A draft pull request takes one published pair out of its tree with no entry in the policy file's `removed` list: validate red, naming that pair
- [x] The same pull request with that entry added: the step green
- [x] The pull request closed without a merge, with a comment; its branch kept, as #323 and #595 were
- [x] Ledger row 2.31 `exercised` with the run ids; what stays unseen named there (the comparison on a push to main)

### FR-6: Seen live and recorded (Req 7.11)

THE Repository SHALL record that check's first live run over a carried row in its ledger row 7.11 and in triage/LOG.md.

**Acceptance criteria:**

- [x] Validate green on the pull request that carries the rows; its step "live-evidence ledger covers every criterion (Req 7.11)" is that first run (run 51826192556 on #601, commit dfc073df, 132 steps green)
- [x] Ledger row 7.11 names the third kind and that run; the ledger's legend, the manual's rows for the check and the check's own header say three kinds

## Scope

### In scope

- `scripts/lint-live-evidence.sh` and its suite; the ledger's legend and rows; the manual's rows for the check; task 12.1's line on the cut; one LOG entry; one drill pull request

### Out of scope

- Retiring a criterion: none goes
- `harms consumers:` as it is read today: it is asked for no citation
- New failure switches for rows 2.26, 3.13, 4.10, 6.64 and 6.65: each would be a track of its own
- The successor's ledger itself: task 12.1 seeds it
- The adopter's name, the seed file and the preflight (RFC 0003, steps 5 to 7)

## Dependencies

- Phase 1 branches from main once phase 0 is merged
- Row 6.72 closes with task 26.4, outside this track

## Risks

| Risk | What holds it |
| --- | --- |
| A label that passes the cut becomes the easy way out of a drill | The citation: no row is carried without a dated LOG entry, and the pull request that writes it is reviewed by the owner |
| The drill of 2.31 changes a real definition's files | On a branch that is never merged; a pull request publishes nothing |
| A carried row is forgotten in the successor | Open question 2: task 12.1 says what it becomes there |

## Open questions (the owner's calls)

1. **Must a carried row cite the log entry of its decision?**
   - **A, yes (drafted):** the check resolves the citation as it does for an exercised row. Example, row 4.9 as it would read: `carried to the successor: a daily rescan on a day a compat review-by date has passed (the next is valkey's 2027-03-20 unless re-decided first). Same event as 4.8; the daily step runs with nothing lapsed. The owner's decision, LOG 2026-12-25.` Without its last sentence the check would say: `row 4.9 carried to the successor cites no LOG <date> heading for its decision (Req 7.11)`. Cost: about six lines in the check and two cases.
   - **B, no:** the opening and a reason are enough, as for `harms consumers:` today. One line in the check. Nothing then ties the word "carried" to a decision anyone can read.
2. **What becomes of a carried row in the successor?**
   - **A, it starts there as `awaiting:` its event (drafted):** one sentence in task 12.1. Example: the successor's row 4.9 reads `awaiting: a daily rescan on a day a compat review-by date has passed`; a successor that tracks no valkey drops that row with its criterion at the seed's renumbering.
   - **B, nothing is said here:** the successor's ledger is decided at its seed.
3. **Is the split of the rows the owner did not name right?** The table under FR-4 is the draft: 2.36 as harm, 2.31 shown live, 6.72 left waiting, the other six carried. Example for the one row marked as harm, 2.36: to induce it, something must move a published tag to another digest while a release leg runs, and for that moment every pull by tag gets an image the catalogue did not sign. Example for a carried one, 2.34: two pull requests to one definition merged about five minutes apart, each published as a real rebuild, to see the first leg hold its tags.

## References

- `scripts/lint-live-evidence.sh` (`KINDS`, the citations it hands to the resolver), `scripts/lint-live-evidence_test.sh` (cases 14 to 17 and 21), `scripts/lint-log-anchors.sh` (the resolver)
- `docs/live-evidence.md`: "How to read a row" and the twelve rows; `docs/user-manual.md`: the script table's row for the check and the three rows of its failures
- `.specs/dhc-catalogue-mvp/requirements.md` Req 7.11 and its note of 2026-12-25; `design.md` Decision 13; `tasks.md` task 12.1
- `scripts/lint-removed.sh` (rule V1) and the `removed` list of `catalogue-policy.yaml`, for the drill of row 2.31
- Drill pull requests #323 and #595, closed without a merge, as the form the drill takes
