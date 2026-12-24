# Open items

The live task list: what is still open, one decision each, the owner's.
Closed items and the older plans are archived in
[docs/archive/todo-until-2026-11-21.md](../docs/archive/todo-until-2026-11-21.md)
(the file as it stood on 2026-11-21); each piece of work runs as a conductor
track (`conductor/tracks.md`).

## Carried from the SLSA track (task group 18, closed 2026-11-20)

- [ ] CARRIED, a read: the first scheduled release read: it waits for the first day
      a scheduled rebuild differs from the released digest (the
      scheduled build of 2026-11-19, run 44538564027, found all
      seven unchanged and published nothing)
- [ ] CARRIED, a read: the first scheduled rescan in the mode `report`
      after #426, its status line "21 of 21" (FR-3's last criterion;
      its smoke test is also the provenance step's first daily run)
- [ ] CARRIED, the owner's: remove the spike's scratch package
      `ghcr.io/mm-weber/slsa-spike` (the workspace token cannot), close
      #401 unmerged, delete the branch `slsa-spike` (ADR 0005 and the LOG
      keep the record). Its condition, Kyverno's read of the first
      released digest through the spike workflow, is met (spike run
      44411812054).
- [ ] Candidate, the owner's idea of 2026-11-13, not started: reshape
      the pipeline into local composite actions where a group of steps
      is one unit (the provenance trio a first candidate). Its own
      track: the lints (`lint-release-steps.sh`,
      `lint-workflow-policy.sh`) read `build.yml`'s steps and would
      have to follow a `uses: ./...` step into the action first.

## Open items

- [x] The documentation consolidated, task group 19 (opened 2026-11-20, conductor
      track docs-consolidation_20261120): the owner's calls of that day, Mermaid
      graphs in the Markdown, working notes to `docs/archive/`,
      overlapping documents merged into fewer, the SLSA lane drawn first.
      Seven pull requests by the plan; phase 0 is the track itself.
- [x] The comment on line 4 of `image/valkey-compat/image.yaml` still names
      `docs/concepts.md`, merged into the manual's Part VI on 2026-11-22
      ("The variant taxonomy"). Repoint it with that definition's next real
      change: a change to a definition file alone rebuilds and republishes
      its image.
      DONE 2026-12-08 with the bump to valkey 9.2.1 (the update round in
      one pull request): the comment names `docs/user-manual.md`.
- [x] (closed 2026-12-24) The requirements checked against the code (the owner's call of
      2026-11-21): a track of its own, right after task group 19. A
      read-only review holds every criterion of
      `.specs/dhc-catalogue-mvp/requirements.md` against the code and the
      ledger and lists what it finds; each fix is its own decision and pull
      request, code test-first. It reads the consolidated documents and
      lands before the successor is seeded (task 12.1). Track
      requirements-check_20261122, task group 20 (opened 2026-11-22).
      Input already found while the lanes were drawn (phase 5 of the
      documentation track, 2026-11-22; each read in the code, none yet in
      a run; docs/lanes.md draws what the code does today):
      - The code: the refresh-definition.sh task is keyed on the
        github-tags datasource only (renovate.json5:416), which the
        github-actions manager also uses, so an Actions bump would run it
        on .github/workflows and fail; no Actions bump pull request has
        ever opened, and the Dependency Dashboard (#5) holds ten Actions
        updates under "Other Branches"; the one read, actions/checkout,
        has no branch. The published
        verify recipe had no pipefail, so a failed cosign|jq pipe exited 0
        for a consumer (render-verification.sh; the smoke test added
        pipefail itself); fixed 2026-11-30 (#453): the recipe opens with
        `set -euo pipefail` and the smoke test adds no option of its own.
        The tag step writes every tag before checking
        any (build.yml:1229-1238). rescan.yml:102-104 cannot fail on a
        malformed switch. A KEV file that downloads but does not parse
        still yields an issue set (Req 6.60; fixed in cluster 3.6: the
        reporter ends on a KEV file it cannot use, and a file that parses
        without its list is refused too). The build portability step
        and consumers.gating can stay green on a failed consumer. No
        workflow step checks that main_sec.json requires the gates
        (Req 9.8). A pull request changing only the gate's scripts builds
        nothing; one changing only test/go.mod runs no e2e leg.
      - The documents: Req 2.5 ("no artifacts from that run") against
        fail-fast: false; Decision 2 and CONVENTIONS.md say every built-in
        Renovate manager is off (two are on); Decision 6's --recursive
        attest and its retired Req citations; Decision 10 names the
        manual's recipe (the README's runs); the manual's scan gate list
        lacks the KEV tiers step, its cron table names one publish reason
        of five, its tag line says a mismatch leaves tags untouched, its
         smoke summary claimed exit codes (reworded 2026-11-30, #453);
         design.md's error table files an issue on a Trivy outage (none is
         filed; the row reworded in cluster 3.3); triage/README.md says
        feed failures soft-fail (KEV fails the run), "one issue per CVE"
        (GHSA ids too; both reworded in cluster 3.6, which also made a
        failed EPSS lookup say so in the issue) and that vex/ and
        accepted-risk/ start empty;
        SECURITY.md says no digest has been revoked (the drill entry,
        2026-11-05) and dates its advisory line 2026-09-07.
- [x] (2026-12-17, closed by task 22.7: every policy is of the new kinds and
      the pin is 1.20.0) Kyverno's `kyverno.io/v1` ClusterPolicy is deprecated (seen by 18.2,
      2026-11-11): Kyverno 1.19.2 prints on every `kyverno apply` that the
      kind "will be removed in a future release" in favour of its newer
      policy kinds (ImageValidatingPolicy for image verification). The four
      published policies, the rendered verification policy among them, are
      of that kind, and ADR 0005 measured the 2.28 rule in that kind only.
      Kyverno 1.20.0 (2026-11-12) dropped it: its command line refuses
      the kind at load and has no switch for it (measured 2026-12-09), and
      Renovate's bump #411 waits on that. Decided by the owner on
      2026-12-09: migrate now, the 2.28 rule in the new kind too. Taken up
      as task group 22, conductor track kyverno-policy-kinds_20261209;
      this item closes with that track's last pull request.
- [ ] A rebuilt digest's statements restart their clock (seen by 16.9,
      2026-10-28): the release-time compile in build.yml reads no previous
      document, so the document of a rebuilt digest carries the release
      scan's time as every statement's `timestamp`, while the status carries
      the finding's first-seen date across the definition's digests from its
      own data (drill-app: 2026-10-28T11:43:23Z in the document, 2026-10-18
      on the status). Req 6.40 names the timestamp as first seen for life;
      either hand the previous digest's attested document to the release
      compile or state that the document's clock is per digest; the owner's
      call.
- [ ] One ceiling, three readers (found by 16.5, 2026-10-27):
      `triage.ceilings` is the clock undecided findings are measured against
      (status, Req 6.47), the tier every unexpired exception's span must fit
      (`check-exceptions.sh`, Req 6.50, 6.51) and the lint's outer bound
      (`lint-accepted-risk.sh`, Req 6.11), so the decision clock cannot be
      tightened without re-tiering every standing exception (grafana's nine
      transfers run 60 days). Either declare a separate decision ceiling per
      severity for the status, or accept the coupling and say so in the
      policy file's comment; a requirements amendment either way, the owner's
      call.
- [x] The two expiry clocks (found by 16.3, seen live by 16.4 on
      2026-10-26): Trivy drops an ignore entry at midnight UTC of its
      `expired_at`; `lint-accepted-risk.sh`, `check-exceptions.sh` and
      `compile-vex.sh` keep the entry live through that day. For one day the
      gate and the scan count the finding while the lint warns `0 days`, the
      page says lapsing and the attested document carries the generic
      uncovered note instead of the lapse note (run 40328859055). Either
      align the three scripts to Trivy's clock (the expiry date is the first
      day without coverage) or document the expiry day as such in the
      exception lane's notes; test-first, its own pull request, the owner's
      call.
      STILL OPEN after the time rule of 2026-12-01 (branch
      `fix-status-issue`): that rule fixed how a day is written and read
      (a plain `YYYY-MM-DD` through `scripts/days.py`, a time of day
      refused by name, the `DHC_TODAY` seam) and did not decide which day
      counts as expired; the three scripts still keep an entry live through
      its `expired_at`. The comment on `expired()` in `compile-vex.sh`
      called that reading "Trivy's rule and the lint's" and was corrected
      on that branch. It is the lint's, not Trivy's: the LOG entries of
      2026-10-25 and 2026-10-26 (task 16.4, "The two clocks, as observed")
      record that Trivy drops an entry once midnight UTC of its `expired_at`
      is before now (`pkg/result/ignore.go`, `Prune`), so for Trivy the
      date is the first day without coverage.
      DECIDED by the owner on 2026-12-01, done on branch `fix-status-issue`:
      Trivy's reading holds product wide. `expired_at` is the first day
      without coverage; an exception is live while today < `expired_at` and
      expired when today >= `expired_at`. The comparison is written once,
      `expired()` in `scripts/days.py`, and `lint-accepted-risk.sh`,
      `check-exceptions.sh` and `compile-vex.sh` call it. The lint's error
      now reads "has lapsed: expired_at DATE is the first day without
      coverage" and the status reads "accepted risk, expires DATE";
      requirements 6.9 and 6.41 and the Terms say "reached its expiry date".
- [x] `review_by` keeps its own reading (2026-12-01): a chart's compat
      `review_by` is a deadline, it still passes on its own day and fails
      the day after (`lint-compat.sh`, Req 4.8), so it was left out of the
      expiry decision above. That is the session's recommendation: no
      outside tool reads the date, and flipping it would cost valkey one day
      (2026-12-24) for uniformity alone. It awaits the owner's confirmation.
      CONFIRMED by the owner on 2026-12-01: review_by stays a deadline that
      passes on its own day.
- [ ] `check-authenticity.sh` outside the time rule (spike of 2026-12-01): it
      reads `DHC_TODAY` unvalidated and compares `review_by` to today as
      text (line 161), not through `scripts/days.py`.
- [ ] A second seam name (spike of 2026-12-01): `refresh-definition.sh` and
      `refresh-grafana.sh` set their day with `REFRESH_TODAY`, not `DHC_TODAY`.
- [ ] Statement instants are Trivy's raw `CreatedAt` (spike of 2026-12-01):
      `compile-vex.sh` copies it into each statement's `timestamp` and
      `last_updated` (nanoseconds, possibly an offset); only the document
      `timestamp` is written to the second. Changing it touches published
      statements; the owner's call.
- [ ] The compiler's wall-clock fallback has no seam (spike of 2026-12-01): a
      document without dated statements takes its `timestamp` from now.
- [x] The rescan's compile ends in `|| true` (rescan.yml:198, spike of
      2026-12-01): a compile refused for a malformed day (validate blocks it
      before merge) would leave an image scanned without its VEX.
      FIXED on branch `fix-status-issue` (2026-12-01, time rule review,
      finding 5; the owner chose option A): the compile runs inside
      `if ! ` with no fallback. A failed compile prints one error line
      naming the digest, none of that digest's platform manifests is
      scanned, each is recorded in `unscanned.tsv` and counted as failed,
      and the job's last step (`check-unscanned.sh`) fails the run by
      their names. `lint-rescan-reads.sh` holds the shape of the call as
      rule R8.
- [ ] Req 7.4 messages in the log only (found by 16.15, 2026-10-26): the
      revocation record's schema check (yamale) and the chart gate (kyverno
      apply) fail their step and print what they refused to the log, with no
      GitHub annotation; wrap their output in `::error::` lines naming the
      entry, the field or the policy. Small; its own pull request. Also
      noted: the pin lint does not read a chart's split repository/tag/digest
      values (its scope note says so); the Renovate manager fixture step
      refused the two malformed chart pins instead.
- [ ] The e2e runner pin (2026-11-02): `e2e.yml`'s suite job runs on
      `ubuntu-24.04` while GitHub moves `ubuntu-latest` to 26.04 (Docker 29,
      the containerd image store), whose `docker save` kind 0.33.0's
      `load docker-image` cannot import (kind issue 3795): the probe load
      failed on every chart-deploying run from 2026-10-28 04:57Z, last pass
      2026-10-27 20:33Z, nothing in the repo changed between. A label pins
      the OS line, not the image (no hash exists for a hosted runner), so
      `scripts/check-runner-image-store.sh` runs before the load: it names
      the image the job got (`ImageOS`/`ImageVersion`) in a notice and the
      step summary, and fails by name on the containerd image store. Lift
      the pin when a kind release loads from that store, or move the step
      to `docker save --platform linux/amd64` + `kind load image-archive`
      (verified locally to produce a single-manifest archive); its own pull
      request, the owner's call.
- [ ] The status keeps a retired definition's rows (found by 16.16,
      2026-11-08): drill-app's three finding rows and the HIGH's clock
      (21 / 90) stay in the status issue and the page, carried from the
      previous data, after the definition left the catalogue. Drop or mark
      rows whose repository no definition declares; its own pull request.
- [ ] The 13.1.9 repackage bump (2026-11-10): unlimited on the dependency
      dashboard, so Renovate creates it on its next run. It fixes the server's
      toolchain finding and retires the first entry of the 2026-11-10 round.
      Renovate must supply the per-build tarball URL and both per-arch
      checksums, which this environment cannot fetch.
- [ ] Grafana's 2026-12-12 sitting (set 2026-11-10): sixteen entries come due
      at once, the nine of 2026-10-13 and the seven of 2026-11-10. With one
      finding fixable only outside the lane and two resting on prebuilt plugin
      binaries nobody here can rebuild, the question is whether this image keeps
      its tags or takes a step down the retirement table. The owner's call.
- [ ] Transient external failures need a human to re-run (three on 2026-11-10):
      a GitHub release-asset 504, a buildx cache 503 on the valkey build of
      #349, and a CISA KEV feed outage on the grafana build of #394 each failed
      a run that nothing in the change had caused. The rerun-failed-jobs
      endpoint answers 403 to this repository's token, so each one needs the
      owner, and an empty commit does not re-trigger a pull request's checks:
      GitHub registered no synchronize for one on 2026-11-10. Read what the KEV
      fetch's retry actually does before adding another (Req 6.59, 6.60), and
      decide whether a documented re-run path or a narrower retry is the answer.
      Its own pull request.
- [ ] The tool-pin lane stalls silently (found 2026-11-10): a pinned-executable
      bump needs a hand-added checksum commit, which Renovate reads as an edit
      and stops rebasing, so the pull request sits behind main until someone
      ticks its rebase box. Four had sat since 2026-10-31 and nothing surfaced
      it. Options: have the refresh tooling record the checksum so the branch
      stays Renovate's, or report stalled bumps in the daily run. Its own pull
      request.
- [ ] Grafana reactivated, the follow-ups (track
      `reactivate-grafana_20261110`, 2026-11-10): the first active day read
      (the rebuild's package-set comparison, the digest and tags it publishes,
      the release-time scan's uncovered count, the end-to-end suite's grafana
      component and its `http-health` probe); the bot's bump to the current
      13.1.x and the finding set its gate reports, which is the evidence the
      three undecided findings wait on (#300, #338 go-jose 4.1.6, #375 x/net
      0.62.0); the nine transfers of 2026-10-13 re-decided on 2026-12-12 with
      their exit restored, the stdlib halves fixed by a 13.1.9 build and the
      plugin halves whatever that tarball bundles. What a 13.1.9 tarball
      carries in its two prebuilt plugin binaries is unmeasured here: the
      download host is outside the allowlist, the gate is the measurement.
- [ ] Dashboard usability amendment (owner liked the direction, parked on
      2026-10-08): a legend for the four statuses; on fixed rows, the version
      and component change that fixed them; a release line per definition;
      "fix available upstream" on open transfers; the superseded set as a
      table; header with expiring-soon and scanner versions. Spec amendment
      first (Req 6.61 criteria, one design decision, tasks), then one pull
      request per section.
- [ ] Upstream valkey-helm: PR 263 rebased onto their main (head 10854ee,
      mergeable, DCO green) awaiting sgissi's answer on the three-point
      Sentinel plan; #264 fixed by their #266 (unreleased, Chart.yaml still
      0.12.0); the chart.yaml comment beside our pin and the check script
      verify the fix when the 0.13 bump arrives. Nothing goes to valkey-io
      without the owner's explicit approval.
- [ ] The TL;DR rule's enforcement: `docs/CONVENTIONS.md` and the pull
      request template (#278) state it; no lint enforces it, and Renovate's
      pull requests would need an exemption first. The owner's call.
- [ ] The pull request scan image's name against the VEX product (seen
      2026-12-01 while taking the inventory of cluster 3.7, finding F25;
      not verified, not fixed): `build.yml` tags the pull request scan image
      as `localhost:5000/<namespace>/<definition>:scan`, while
      `compile-vex.sh` stamps the product from the published repository
      (`valkey` for valkey-compat). On a pull request the compiled VEX may
      therefore not match the valkey-compat scan image, and the gate would
      apply no statement to it. To verify first: one pull request build of
      valkey-compat with a statement that should suppress.
- [x] A definition deleted while it is the only publisher of its repository
      makes the repository vanish from the rescan silently (found
      2026-12-01 by the second review of cluster 3.7, finding F25, by reading;
      it was so before that cluster, not fixed):
      `enumerate-catalogue.sh` takes its repositories from
      `image/*/image.yaml`, so the repository is no longer enumerated and
      its digests are neither scanned nor refused, with no error line. A
      changed `image:` line does the same. The manual says to keep the
      directory ("Deactivate a definition"); nothing enforces it.
      Closed 2026-12-01 (cluster 3.8, finding F8): a published pair leaves
      the tree only with an entry in the `removed:` list of
      `catalogue-policy.yaml` (`lint-removed.sh` in validate, on a pull
      request and on a push to `main`, Req 2.31), and
      the daily `check-removed.sh` fails the rescan while a removed
      repository serves tags (Req 2.32).
- [ ] If grafana is reactivated, re-measure CVE-2026-84445 first (2026-12-02,
  owner: option A of the evidence-kind labels, F22). Its claim is versionless
  ("no binary in this image constructs an xDS server in any version") but its
  evidence is a measurement of the 13.1.5 binaries (`go tool nm` on the
  server, package paths of the two plugins; kind `function-table`, no script
  saved). Before the first release of a reactivated grafana, repeat that
  measurement on the new binaries: `NewGRPCServer` and the xDS server package
  must still be absent. If one appears, append a correction (Req 6.39) and
  decide anew. Example: a grafana 13.2 that starts an xDS server would
  otherwise stay hidden by the old claim.
- [ ] Grype reads a VEX history the other way round (2026-12-01, owner: note it,
  build no wrapper now). Trivy 0.76.1 takes the newest matching statement,
  Grype 0.120.1 the oldest (`findMatchingStatement`, `stmts[0]`; the same line
  in 0.122.1), so after `not_affected` then `under_investigation` or
  `affected` in one document a Grype user still sees the finding hidden.
  Read in code, not run. Options later: report it upstream, or keep only the
  newest statement before Grype reads the document. Since the correction rule
  (finding F23, 2026-12-01) this is the case of every corrected claim: a Grype
  user still sees it hiding the finding.
- [ ] The status page recognises a lapsed exception by the wording of the
  compiler's note (2026-12-01, finding F23; by reading). `readDigest` in
  `triage/rescan/status.go` reads the compiler's `under_investigation`
  naming the lapse before the latest correction, and `namesLapse` finds it
  by text: `status_notes` starting `accepted-risk exception (` and holding
  `) expired on `, the words `compile-vex.sh` writes (Req 6.41). If that
  wording changes, nothing fails: the status page reads the correction in
  place of the lapse note, the wrong statement. A field the compiler sets on
  the lapse statement, or one constant both read, would be firmer.
- [x] `consumer-smoke.sh` can never flag a missing suppression (2026-12-01,
  finding F23; read in code, not run). It joins the attested document's
  subcomponents, versionless by Req 6.19 (`pkg:golang/github.com/getkin/kin-openapi`),
  against the consumer's keys from `vex-consumer.sh`, which carry the
  version (`pkg:golang/stdlib@1.26.4`). No pair matches, so every
  `not_affected` or `fixed` lands in "nothing to suppress", none in
  "suppressed" or "missing", and Req 9.13's check cannot fail. Once the join
  is fixed, every corrected claim must be left out: its finding is reported
  by design, so it would count as missing and fail the run, a false Req 9.13
  failure.
  FIXED on branch `smoke-match` (2026-12-02; the owner chose option A): a
  statement is matched to a finding by OpenVEX's own rule (go-vex v0.2.9
  `PurlMatches`): type, namespace and name equal, a version compared only
  when the statement names one, the statement's qualifiers on the finding.
  So the statement on CVE-2026-100349 about
  `pkg:golang/github.com/getkin/kin-openapi` matches the finding at
  `@v0.133.0`. Of the statements matching one finding the newest decides,
  so a corrected claim is not counted as missing. `vex-consumer.sh`'s key
  for comparing scanners is unchanged. Cases 14 to 17 of
  `consumer-smoke_test.sh`; the first rescan after the merge is the first
  run on real data.
- [ ] The "statements scoped to another release" list grows with every bump
  (2026-12-01, cluster 3.8, finding F23; by reading, not run). Since a bump
  appends a claim and leaves the old one, `rescan.yml`'s summary (step
  "summary", the block "VEX compilation") lists one line per drop of kind
  `tag`: for every digest it compiles, superseded ones too, each claim about
  that image whose tag the digest does not carry. So every newer digest lists
  every old-version claim, every older digest every newer one, and the list
  grows with bumps times claims; the line a reader should see (a claim that
  ought to apply) drowns in it, and "every statement for these images applied"
  no longer appears once one claim is at another tag. `build.yml`'s release
  summary lists none of them, it shows one number, "products dropped", which
  grows with each bump and counts the claims of other images too; the pull
  request gate prints each drop only in its step log. To decide: list one line per claim
  that applied to no scanned digest, and only count the rest (Req 6.33 wants
  them reported).
- [ ] What the VEX lints read more narrowly or loosely than they should
  (2026-12-01, cluster 3.8, finding F23). `published_tags`
  (`scripts/definition-lib.sh`) reads fewer spellings of `tags:` than YAML:
  `tags: # x` and a quoted key read as no list, a comment at column 0 ends
  the list; a duplicate key is read as a union. `lint-pins.sh` should refuse
  these, as it refuses a flow-style list. A4 of `lint-vex-append.sh` compares
  the product's last name segment only, not its `repository_url` with the
  publisher's `image:` line. A product spelled with a namespace or an
  upper-case type is inert and passes both lints.
- [ ] `build.yml` and `e2e.yml` fetch the base with `--depth=1` (found
      2026-12-01 in cluster 3.8; `validate.yml` had it too and now fetches
      the base whole). It marks the base's tip as a commit without parents
      in the full clone, so once the base has moved past the commit the
      pull request was merged onto, the merge base can be unresolvable and
      `git diff origin/<base>...HEAD` fails. The job then fails, it does
      not pass. The fix is to drop `--depth=1` in each.
- [ ] The tier check's gate mode skips a scan report that is not readable
  JSON (`scripts/check-exceptions.sh`, `severities()`): the exception is
  tiered by the largest ceiling, exit 0. Older than cluster 3.7, which
  closed the same hole in rescan mode (2026-12-01); cluster 3.9 (scan
  evidence fails by name) is the place for it.
- [x] (2026-12-16, closed without the bump: task 22.5 carries Kyverno's
      published policies, which pin no Kubernetes version; review F16's
      dated note) Raise the Pod Security Standard version in
      `policies/require-nonroot.yaml` from v1.32 to v1.37, the Kubernetes
      version the kind e2e runs, once the pinned Kyverno accepts v1.37
      (cluster 3.10, finding F16; on 2026-12-02 v1.32 is the newest Kyverno
      1.18 and 1.19 accept). Re-run `kyverno test policies/tests/` and the
      four rendered charts against the new version before the bump merges.

## Calendar (owner-side)

- 2026-10-20 07:26Z: `.keys/90d_dhc_classic_readpackages.txt` expires (a
  classic PAT, read:packages). No script or workflow reads it and every dhc
  package answers anonymous reads: let it lapse or delete the file.
  `.keys/90d_hardened-app.txt` (2026-07-19) expired on 2026-10-19; nothing
  reads it either, the hardened-app clone uses its own key (below). Dates
  measured 2026-10-19 from the API's expiry header, never from a token.
- 2026-10-22: register row M5, re-measure cosign v3 with the current kyverno
  and trivy. Done 2026-12-05 (LOG 2026-12-05, stay on v2); the next date,
  2027-03-01, is in the row and `scripts/lint-register-dates.sh` holds it
  (validate fails once it passes, the rescan warns 14 days ahead), so this
  line is redundant.
- 2026-10-29: the valkey-helm fork PAT expires (`/workspace/repos/valkey-helm/.keys/fork.pat`).
- 2027-03-20: the valkey compat decision's review-by date (re-decided
  2026-12-18 from 2026-12-24, 92 days, the ceiling, while upstream #263
  waits for the maintainer; 4.8 lapses the day after unless renewed).
- 2026-12-05: the hardened-app clone's PAT expires
  (`/workspace/repos/hardened-app/.keys/90d_hardened_app.pat`).
- 2026-12-11: the last covered day of the 16 grafana exceptions (nine
  decided 2026-10-13, seven decided 2026-11-10; all with `expired_at`
  2026-12-12). Noted 2026-12-01 with the expiry decision: `expired_at` is
  the first day without coverage, so validate fails on every pull request
  from 2026-12-12 (one day earlier than before that change, when it
  failed from 2026-12-13) until they are re-decided or removed. Removed on
  2026-12-10 with the bump to grafana 13.1.11, which fixes all sixteen
  findings (triage/LOG.md 2026-12-10).
- 2026-12-12: the nine grafana transfers of 2026-10-13 re-decided. Done the
  same way on 2026-12-10: grafana is active again since 2026-11-10, and
  13.1.11 fixes them.
- 2027-01-13: the drill-app clone's PAT expires
  (`/workspace/repos/drill-app/.keys/90d_drill_app.pat`).
- 2027-01-14: the ninety-day clocks of the five kin-openapi findings in
  grafana 13.1.7, all decided not affected (#274, #276 and #287 on
  2026-10-21, closed on evidence 2026-10-22; #275 and #277 recorded
  2026-10-23, closed on evidence the same day by run 39959263177).
- 2027-01-19: the ninety-day clock of CVE-2026-111943 (#300) runs out on all
  six images, grafana included.
- 2027-01-17: `.keys/90d-pat.txt` expires (extended 2026-10-19; the agent's
  git and gh access); rotate and replace the file. RENOVATE_TOKEN was
  regenerated on 2026-10-19 after expiring that day (Renovate down from
  04:02Z to 21:17Z, two runs failed at startup). DHI_TOKEN stopped being
  accepted on 2026-10-20 (the nightly 39402331027 failed at every dhi.io
  login, nothing built); rotated by the owner the same day, the re-run of
  20:45Z green. The new expiries are unknown here (secrets API 403): note
  them beside this line.
- 2027-02-08: CVE-2026-137181's transfer expires (openfga in grafana's
  server, #460; triage/LOG.md 2026-12-11). Decide it again before, unless a
  13.1.x release carrying openfga v1.23.0 or later has dropped it; the
  backport is asked in grafana/grafana#140218.
- 2027-03-04: register row M6, re-verify the DHI terms memo. The
  2026-11-21 re-verification was done on 2026-12-04
  (`data/dhi-terms-2026-12-04.md`, finding F92); the product page and FAQ
  were not re-read then, so they are read at this one. Redundant since
  2026-12-05: `scripts/lint-register-dates.sh` holds the date in row M6.

## Working rules the owner set (apply in every session)

- One decision at a time, framed as pull requests; state the goal before the
  mechanism; ask one question, then stop. Plain language with one example per
  concept in conversation; the formal register stays inside repo artifacts.
- Amend the spec before implementing (EARS validator:
  `node .claude/skills/ears-notation/scripts/ears-validator.js .specs/dhc-catalogue-mvp/requirements.md`);
  criteria never reuse retired numbers. Each piece of work is a conductor
  track (`conductor/workflow.md`): an EARS spec, a phased plan, progress in
  the plan, one pull request per phase.
- TDD: the failing test first, watched red; RED and GREEN as separate agents,
  the orchestrator commits; every script has a `_test.sh` and both are
  enumerated in validate.yml (the completeness check).
- Every triage call is the owner's; reach order mitigate, not_affected,
  transfer, accept, avoid; one finding at a time, evidence first.
- Every pull request body opens with a `## TL;DR` section, updated whenever a
  review comes in with each finding's disposition (rule of 2026-10-16,
  `docs/CONVENTIONS.md`); the pull request text is part of the change.
- Nothing to upstream projects without the owner's explicit approval; fork
  commits carry no `#N` (cross-references the parent's issue).
- No em dashes anywhere; no session URLs in pull requests or commits; tokens
  only in `.keys/` files; `gh` runs with `GH_TOKEN=$(cat .keys/90d-pat.txt)`.
- GitHub quirks learned: the PAT has Actions read only, so `gh run rerun`
  reports "cannot be rerun; its workflow file may be broken" (a 403); re-runs
  are the owner's from the Actions tab. "The job was not acquired by Runner of
  type hosted" is GitHub's runner capacity, not the workflow. Local gh 2.23.0
  mangles `\u` escapes in JSON; read issue bodies with curl. grype's database
  host is outside the devcontainer allowlist (trivy's is on ghcr.io); the
  cisa.gov KEV feed is blocked too (github.com/cisagov/kev-data mirrors it).
  The ruleset puts every open pull request "behind" after each merge: rebase
  with `--force-with-lease`, the rebase re-signs.

## Regenerating the ledger's evidence (if the seed is ever questioned)

- Steps per run: `gh api repos/mm-weber/dhc-pipeline/actions/runs/<id>/jobs`
  (job and step names with conclusions); tally first success and first
  failure per step over all runs of build.yml and rescan.yml.
- Which step refused a pull request, and when first:
  `.../actions/workflows/<wf>/runs?event=pull_request&status=failure` then the
  jobs of each; the earliest runs need `&created=2026-07-18..2026-07-31`
  because listings cap at the newest runs.
- Automerges: a merge whose timestamp falls inside a Renovate run's
  `created_at..updated_at` window (`.../workflows/renovate.yml/runs?created=<date>`).
- Registry state: `cosign verify`, `verify-attestation --type openvex|vuln|spdxjson`
  with `--trusted-root trusted_root.json --offline` (the root from
  `repos/sigstore/root-signing/contents/targets/trusted_root.json`), on the
  platform manifest digests (scan reports and VEX are attested per manifest).

---
