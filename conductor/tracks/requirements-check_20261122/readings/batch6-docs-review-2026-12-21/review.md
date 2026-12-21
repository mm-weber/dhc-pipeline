# Review of e5368cca (lows batch 6, documents first)

Read at HEAD e5368cca on 98a0263e (origin/main fetched 2026-12-21, unmoved). Read-only; no file of the worktree changed. Read and lints run; no workflow, chart render or cluster was run.

## Blocking

None.

## Should fix

1. **.specs/dhc-catalogue-mvp/requirements.md:154 (Req 2.16): the trigger does not cover the case the new clause is about.** The WHEN has two cases: the package set "differs from that of a published digest", or no published digest carries the tag. If the only list, or every list, is unreadable, no difference is established, so neither the publish nor "the reason for each platform whose list cannot be read" is required. The code publishes there (scripts/package-set-diff.sh:174-177; header :40-43 calls it Req 2.16). The gap in the publish half is older; the new reason clause depends on it. Suggest: "whose resolved package set is not shown equal, under criterion 2.15, to that of a published digest ...".

2. **requirements.md:154: differing platform sets are not covered.** A rebuilt platform the published index lacks has no published list at all, so it falls under neither "can be read" nor, clearly, "cannot be read". A platform only the published side has is not "a platform it rebuilt", yet the second half ("each platform whose list cannot be read") is not limited to rebuilt ones. spec.md:528 decides "named by the two sets and has no difference"; the criterion does not say it, so a test of slice 74 has no sentence to rest on. Suggest adding: "and, where the platform sets differ, both sets".

3. **spec.md:532 (F57): the follow-up pull request does not prove what the text says.** It says the next pull request removes `ExtraArgs` and "That run then proves the overlay alone". That change is in test/e2e/components_test.go only. e2e.yml:79-86 selects cert-manager only for chart/cert-manager/ or one of its definitions; a test/e2e/ change adds only `$simplest` (:89-91), which is hardened-app (:62). So cert-manager would not run. State how it is run: a dispatch of e2e.yml with component cert-manager on that branch, or a change under chart/cert-manager/ in the same pull request.

4. **The follow-up has no box, and three texts disagree on the number of pull requests.** spec.md:511 says "Two pull requests"; spec.md:532 and plan.md:134 need a third. plan.md:134 puts the removal inside slice 77's box, which could be ticked with it undone. spec.md:506 and low-findings.md:724 say the e2e drops the argument, without the delay. Give the removal its own box and say three.

5. **The new pairing check has no criterion that requires it.** Decision F86 has validate refuse an unpaired drill option or address. Req 7.7 (requirements.md:314) only says what the file SHALL declare. 7.10 (:317) covers a workflow differing from the file, 7.12 (:319) the schema's keys and values; neither covers two sections of the file disagreeing. The amendment note (:102) calls the drill half "specified before they are built", but the declaration half already holds (catalogue-policy.yaml:314-316 against :446); only the check is missing, and it is not specified. Add a failing-validation clause to 7.7 or 7.10, or have the note say the check enforces 7.7.

6. **low-findings.md:13: the counts leave batch 6 out.** The line lists decided findings for batches 4 and 5; #568 extended it for batch 5. The status text at :7 now says batch 6 is decided. Add the seven (F45, F47, F48, F57, F62, F85, F86), decided 2026-12-21.

7. **docs/live-evidence.md, row 7.7: "awaiting batch 6's code pull request and its drill".** No drill is planned: spec.md:524-533 and plan.md:126-135 list none for slices 75 and 76. Plan one (for example a commit on the code pull request removing `kev-synthetic` from `triage.drills`, as row 7.10's drills did) or drop "and its drill".

## Nits

8. **requirements.md:313 (Req 7.6): "a new major version SHALL wait" makes the version the subject**, not a system, so the exception is not in EARS form. 3.4 (:183) has the right one. Suggest: "SHALL open a pull request updating that pin, or, for a new major version, SHALL stage it behind Dependency Dashboard approval under criterion 3.4". Meaning agrees with the decision and 3.4.

9. **requirements.md:102: "already follows 3.4 for every dependency" may be too wide.** The major rule has no scope (renovate.json5:402-407), but `vulnerabilityAlerts` (:57-59) is forced over the rules (:52-53). From memory, not checked here, Renovate's default for that object turns dashboard approval off; the batch 6 reading also lists this as not measured. "for every dependency's ordinary updates" is safe.

10. **low-findings.md:463: "rescan.yml:163-167"** starts at the `id:` line; the named step starts at :162.

11. **spec.md:526: "build.yml:1244-1253"** cuts `smokerel` one line short; its last line, `exit "$rc"`, is :1254.

12. **spec.md:528: a shared platform that is unreadable when the platform sets differ.** It fixes the reason word (`platform-set-differs`) but not that the platform is still named with its own reason, which 2.16 and the decision ask for. Say so, so slice 74 tests it.

## Checked and right

- F45, F47, F48, F62, F85 and F86 say what the owner's decisions say; 2.15, 2.17, 3.4 and 7.10 are not contradicted. No item of 7.7's old list is lost.
- Code claims: package-set-diff.sh:128-133, :152-155, :159-189; lint-release-steps.sh:128-139, :255-275 (nine steps after relscan); rescan.yml:165-167; build.yml:105-107, :284, :285, :289, :1245, :1262; e2e.yml:66-68, :89; triage-policy.sh:98-99; validate.yml:237; renovate.json5:402-407; CONVENTIONS.md:904; lanes.md:592, :817; user-manual.md:658. The examples match readings/lows-2026-12-18/batch6.md.
- What is not built is marked as coming with the code pull request in the note, the ledger and the spec.
- design.md states none of the three old rules (:183-187, :2708).
- #565 (78aa5357, 2026-12-18), #568 (b6105afd, 2026-12-19 UTC) and #410 (2026-11-18, exactly test/go.mod and test/go.sum) are right.
- Ledger: the rows stay `exercised`, each cites a LOG heading, and lint-live-evidence passes (186 criteria).
- lints-docs.sh: every lint exits 0, lychee 0 errors, 0 em-dashes added.
