I found three medium findings, five low ones and some document errors. The refusal works for its own target: with real Trivy 0.77.0 offline, `TRIVY_SKIP_DIRS` is refused by name and Trivy never starts, and the drill and control runs say what the log says. The gaps are Trivy starts outside the two scripts, non-`TRIVY_` routes, F66 accepting citations that only mention the CVE, and tests that wrong code passes. The repository is untouched (HEAD 4b12851, clean status). Raw outputs are in `/workspace/tmp/dhc-lows-batch3-a-20261215/review2/results.txt`, and the probes I wrote are beside it (`probe.sh`, `bin/trivy`, `xcopy.py`).

## Medium

**1. The attestation conversion still reads a root `trivy.yaml` and `TRIVY_SEVERITY`.**
- **Where:** `.github/workflows/build.yml:1338` (release attestation) and `scripts/reattest.sh:223` (the rescan's re-attestation, run from the checkout root). Neither passes `--config ''` or `--severity`, and neither has the refusal.
- **Input:** `trivy convert --format cosign-vuln` on a 22-finding report.
- **Output:** 22 vulnerabilities in the attested predicate as control. 6 with `TRIVY_SEVERITY=CRITICAL`, and 6 with `severity: [CRITICAL]` in a `trivy.yaml` in the working directory.
- **Fix measured:** adding `--severity CRITICAL,HIGH`, or `--config ''`, gives 22 again.
- **Scope:** `TRIVY_IGNORE_STATUS`, `TRIVY_IGNORE_UNFIXED`, `TRIVY_VEX` and `TRIVY_PKG_TYPES` did not change the count.
- **Change:** pass `--config '' --severity "$APERTURE"` to both converts and apply the same refusal in those steps. This is outside the wording of Req 6.70 ("a scan of an image") but inside the track's F65 line "every Trivy run".

**2. F66 accepts a citation of the level-1 heading, which covers the whole LOG.**
- **Where:** `scripts/lint-log-anchors.sh:83` (`section_text`) with `:100` and `:178`. `# Triage log` at LOG line 1 is the only level-1 heading, so its section is the entire file.
- **Input:** all six statements re-pointed to `triage/LOG.md#triage-log`.
- **Output:** `rc=0 lint-log-anchors: 15 statement citation(s) resolve to LOG.md headings`. The evidence-kind check (F22) passes too.
- **Change:** refuse a citation of a level-1 heading, or read only sections of level 2 and below.

**3. `XDG_CACHE_HOME`, not a `TRIVY_` name, empties the scan.**
- **Input:** HEAD's `scan-image.sh` run against real Trivy offline, without cache flags. `XDG_CACHE_HOME` points at a 16 KB empty database whose `metadata.json` says the next update is due in 2099.
- **Output:** `rc=0 total=0`. The control, pointing at the real database copy, gives `total=22`. Trivy logged no warning.
- **Side effect:** `trivy version --format json` then reports `"UpdatedAt":"2026-12-15T00:00:00Z"` from that file, which is what `fill-scanner-db.sh` attests.
- **Not measured:** `HOME`, Go's fallback when `XDG_CACHE_HOME` is unset.
- **Change:** the script passes its own `--cache-dir`, or refuses a set `XDG_CACHE_HOME`. This is the owner's call, since 6.70 names Trivy variables only.

## Low

**4. F66 checks that a section names the CVE, not that the section is about it.**
- **Cross-copies:** of the 30 possible copies of one real statement's citation into another, 10 pass. Example: CVE-2026-100352 given CVE-2026-100351's citation passes, though that section (LOG:2462-2464) says CVE-2026-100352 sits in the linked `openapi3` schema code.
- **Dated citations:** CVE-2026-100352 cited as `triage/LOG.md 2026-10-21` passes (rc=0). All three entries of that day name it only in their "the other" paragraphs.
- **Documents that say otherwise:** `triage/README.md:562` and `LOG:6043-6048` say a statement pointed at an unrelated entry is refused. `docs/user-manual.md:3656` names "a citation copied from another statement" as the usual cause.
- **Change:** either narrow the documents, or require the id in the cited heading itself (for a dated citation, in the entry under the day). Put it to the owner as a refinement of option 2.

**5. Aliases are not checked, and an alias is also something Trivy suppresses on.**
- **Any word works:** aliases `["grafana"]` with an unrelated citation gives rc=0.
- **A string works too:** aliases `"GHSA-4f8q-9m2v-c7xw"` (not a list) is split into single characters; rc=0. Trivy refuses such a document (`FATAL ... unable to decode VEX`), so a scan that compiles the statement fails.
- **Suppression:** a statement named CVE-2099-0001 with alias CVE-2022-28346 suppressed CVE-2022-28346 in Trivy 0.77.0. The advice at `user-manual.md:3656` to "list that id under the statement's aliases" does not say this.
- **No other check:** no other lint reads `aliases`.
- **Crash path:** a `vulnerability.name` that is not a string now ends in a traceback (`TypeError` in `re.escape`, exit 1) instead of a named error.
- **Change:**
  - count only id-shaped aliases from a list (`CVE-`, `GHSA-`, `GO-`);
  - refuse an alias that is another statement's name;
  - say in the manual that an alias widens what Trivy suppresses;
  - name a non-string `vulnerability.name` instead of crashing.

**6. Bash's own environment switches the refusal off.**
- **Input:** `BASH_ENV=<file containing: compgen() { :; }>` plus `TRIVY_SKIP_DIRS=/usr/lib/python3`. Separately, `BASH_FUNC_compgen%%='() { :; }'` with the same variable.
- **Output:** `rc=0 total=0` in both cases (`scan-image.sh:73`, and `vex-consumer.sh:81` uses the same check).
- **Change:** a fix inside bash is partial, because `BASH_ENV` runs before the script does. Either document it as a limit, or take option 4 of decision B (lint the job and step `env:` blocks).

**7. `TRIVY_DB_REPOSITORY` passes with any value.**
- **Lint gap:** `lint-workflow-policy.sh` does not see a step writing `printf '%s\n' 'TRIVY_DB_REPOSITORY<<E' 'example.invalid/trivy-db:2' 'E' >> "$GITHUB_ENV"`. Its output: "every workflow schedule, dispatch input, environment value, permissions block and job runner matches catalogue-policy.yaml". The `echo TRIVY_DB_REPOSITORY=... >> "$GITHUB_ENV"` form is caught. The lint's header already documents this limit.
- **Change:** compare the value with `feeds.trivy-db` (`triage-policy.sh` has no query for it today), or pass `--db-repository` from the policy file.

**8. Wrong implementations pass the tests.** Each mutation below was run on a scratch copy.
- **Refusing only the four measured names** (or only `TRIVY_SKIP_DIRS` in `vex-consumer.sh`): "all scan-image tests passed", "all vex-consumer tests passed".
- **Refusing only when `--remote` is absent:** all scan-image, vex-consumer and consumer-smoke tests passed. Every caller except the pull request gate passes `--remote`:
  - the release scan, `build.yml:1282`;
  - the rescan's scan, `rescan.yml:313`;
  - the consumer smoke step, `consumer-smoke.sh:160` and `:235`.

  The live drill exercised only the pull request path.
- **Refusing only on the `--vex-dir` path, not `--vex-oci`:** passed.
- **Matching the id as a plain substring:** passed. The input that separates the two: the statement renamed `CVE-2026-10035` and citing CVE-2026-100352's entry. The real code refuses it under F66; the substring version does not.
- **Reading only the heading line:** the suite passes. Only the real-tree lint step in validate catches it (it refuses CVE-2026-42151).
- **A wrong summary count:** passed, and the summary then reads "1 citation(s) do not resolve".
- **Change:** add these cases:
  - a second variable, `TRIVY_VEX` or an arbitrary `TRIVY_FOO`;
  - a `--remote` case in both suites;
  - a `--vex-oci` case;
  - the prefix-id case;
  - an assertion on the summary line.

## Document errors (Low)
- `docs/live-evidence.md:220`: "the files and the five variables each hid a finding without the flags and none with them". The measurement covered two files and three variables (`TRIVY_CONFIG`, `TRIVY_IGNOREFILE`, `TRIVY_IGNORE_POLICY`). The four others hid findings even with the flags given.
- `triage/LOG.md:6031`: "Req 6.70 was reworded first, in #539". At 22:27Z the API shows #539 open and not merged. This branch's `requirements.md` still has the old 6.70 while its ledger row 6.70 describes the new wording, so #539 has to merge first.
- `plan.md:105`: slice 59 is still unticked. The commits name slices 60 to 62 and RED/GREEN 196, 196b, 197 and 197b, which the plan does not list.
- `LOG:5973`: the header says "Images: grafana (the drill's build)", but the decision-B drill and control built and scanned hardened-app.
- `LOG:6040`: "as every workflow sets it". Only `build.yml` and `rescan.yml` set it.
- `user-manual.md:3657`: the consumer smoke step does not print the refusal on a line of its own. The measured output is `::error::consumer-smoke: the authoritative consumer (trivy) could not be run on <ref>: ::error::vex-consumer: the environment sets TRIVY_SKIP_DIRS, ...`, cut at 200 characters (`consumer-smoke.sh:259`).

## Checked and sound
- **Suites at HEAD:** lint-log-anchors, scan-image, vex-consumer, consumer-smoke and portability-step suites pass. `lint-log-anchors.sh all` on the real tree passes, and so does `lint-live-evidence.sh`. Validate run 49660665654 on 4b12851 succeeded.
- **Refusal shapes:**
  - `TRIVY_SKIP_DIRS` is refused by name and no report is written.
  - Lowercase and mixed-case names are not refused, and Trivy does not read them either (22 findings, the baseline).
  - `compgen -e` lists the exported names, which is what Trivy's process receives. A `$GITHUB_ENV` write and a parent's export land there too.
  - A shell variable that is not exported never reaches Trivy.
- **Callers:** every step that runs either script (build: pull request scan, portability, release scan; rescan: scan, portability, consumer smoke) has only the top-level `TRIVY_DB_REPOSITORY`. No job or step sets a `TRIVY_` variable, no step writes one to `$GITHUB_ENV`, and no Trivy action is used. The consumers are trivy and grype, so the trivy branch of `vex-consumer.sh` is reached only through `consumer-smoke.sh`.
- **Runs, read without a token:**
  - 49656576035: head d9e7c05, failure at step 16 "Trivy scan (VEX + accepted risk)" of "build hardened-app". The annotation is word for word the log's text.
  - Validate 49656575988 on d9e7c05: success.
  - 49658482179: head 0f315d5, success, step 16 success.
  - `build.yml` at HEAD is identical to origin/main.
- **The grafana example:** grafana 13.1.11 with the 2026-10-15 database has 2 HIGH or CRITICAL findings, both in `usr/share/grafana/bin/grafana`, and `--skip-dirs usr/share/grafana` leaves 0. This matches the test comment and the 6.70 note.
- **F66 on the real statements:** all six pass for the right reason. Five cite their own entry, whose heading names the CVE. CVE-2026-42151 cites the day 2026-07-26, whose sub-entry for CVE-2026-42151 holds its evidence. None of the six has aliases. An unrelated section is refused, naming the citation and the CVE. The id boundaries are right (a prefix id is refused), and non-string items in an alias list are skipped.

The one decision for you: whether the fix for findings 1 and 3, a Trivy start outside the two scripts and a cache path set by a non-`TRIVY_` variable, goes into #536 or into a follow-up under the owner's reading of 6.70.
