#!/usr/bin/env bash
# lint-rescan-reads.sh [workflow]
#
# Findings F9 and F24 of the requirements check (cluster 3.3, "rescan reads
# fail closed") and F4 (cluster 3.4, "status issue and page"): the rescan
# workflow reads the cve issues, once the open ones as the finding to issue map
# before the re-attestation (step id issues_map) and once, open and closed, as
# the id list before the reporter (step id dedup). Both reads used to
# turn a failed read into an empty answer and carry on green, so an API
# outage looked like "no open issues": the re-attestation ran without the
# map and the reporter filed every finding again. The same workflow writes
# the record of the failed scans (unscanned.tsv) in the scan step and reads
# it back in its last step (F9); a record never written, or never read back,
# is a failed scan that ends green. A third read came with cluster 3.6
# (findings F18 and F19): step id refresh reads the bodies of the open cve
# issues to fill in their EPSS and CISA KEV cells, and is held like the other
# two, so a failed read is never "no open issue to bring up to date". The
# rules this lint holds:
#   R1 step issues_map runs scripts/open-cve-issues.sh map, step dedup
#      runs scripts/open-cve-issues.sh filed (the ids of every cve issue,
#      open or closed; F76, Req 6.65) and step refresh runs
#      scripts/open-cve-issues.sh bodies (the script is the tested read
#      that refuses on a failed read). Example for filed: CVE-2026-100349
#      on kin-openapi in grafana, its issue closed, reported again on a day
#      the lifecycle withholds reopens; read with mode ids (open issues
#      only) a second issue is filed, read with mode filed none is;
#   R2 no line of those run blocks that calls scripts/open-cve-issues.sh
#      carries a fallback (a "||" anywhere on that line);
#   R3 the consumer of each read runs only when its read succeeded: step
#      reattest's if: names steps.issues_map.outcome == 'success' and step
#      report's if: names steps.dedup.outcome == 'success';
#   R4 the run block of step scan creates the record (a line truncating
#      "$OUT/unscanned.tsv") and appends to it (a line with
#      >> "$OUT/unscanned.tsv");
#   R5 the LAST step of the job that holds step scan runs
#      scripts/check-unscanned.sh "$OUT/unscanned.tsv" with no fallback (no
#      "||" on that line). The always() of that step's if: is held by
#      scripts/lint-rescan-steps.sh, not here;
#   R6 step status_previous runs
#      scripts/status-issue.sh "$OUT/status/previous.md" (the tested lookup
#      of the month's status issue, which retries, fails by name and
#      refuses what it cannot judge; F4, F72), that command carries no
#      fallback (no "||" anywhere in it) and, stripped, is exactly
#      answer=$(scripts/status-issue.sh "$OUT/status/previous.md" "$MONTH")
#      (the one-argument call of before F72 is a usage error, exit 2; inside a
#      list such as '... && echo x', or as an argument, a failed call does
#      not fail the step), the run block has a line 'set -e...' (set -e or
#      set -euo pipefail) before the call (the job's shell is 'bash {0}',
#      so only that line makes a failed lookup fail the step), it holds no
#      'gh issue list' and no 'gh issue view' of its own, and step status's
#      if: names steps.status_previous.outcome == 'success'. And (F72, Req
#      6.47, 6.66, 6.67; review of PR B, finding 3) the publish is the tested
#      scripts/status-publish.sh, never inline shell: step status_previous
#      hands the lookup's whole answer on in a file, a line that is exactly
#      printf '%s\n' "$answer" > "$OUT/status/answer.txt", and step
#      status_publish has a command that, stripped, is exactly
#      scripts/status-publish.sh "$OUT/status/answer.txt"
#      "$OUT/status/issue.md" "$MONTH" "$OUT/status/previous.md"
#      >> "$GITHUB_OUTPUT" (no fallback, nothing around it), a 'set -e...'
#      line before it, and no 'gh ' call of its own. Example: the first
#      December run answers 'rollover 151'; the script creates "Catalogue
#      status 2026-12" first, then #151 gets the note, the legacy title and
#      is closed, so a failed create changes nothing and the next run rolls
#      over again. Inline, all nine workflow mutants of that order survived
#      (dropping --rollover, not closing #151, new=${url}). And (F71, Req
#      6.63) the status is built after a failed re-attestation, from its
#      record: in the run block of step status a command calls
#      cmd/rescan-status and every such command carries
#      --reattest-record "$OUT/reattest.jsonl", and a line before the first
#      such command tests [ -s "$OUT/reattest.jsonl" ] (the guard: every
#      line before that command that holds the test)
#      (scripts/reattest.sh's exit 2, unusable inputs, writes no line, and a
#      missing or empty record is refused by name, never read as every
#      digest missing; '[ -e' would let an empty record through). No other
#      step of any job of the workflow calls cmd/rescan-status in its run
#      block (comment lines left out): the status is built by step status
#      alone, behind its guard and with --reattest-record, and a second
#      build (a preview step, say) would publish or preview a status the
#      record never reached. The guard
#      is run, not read: the step's lines from its first through the LAST
#      guard line (and the lines its trailing backslashes continue onto, so
#      a second test of the record after the first, as
#      '[ -s "$OUT/reattest.jsonl" ] && exit 0', is run too), then an
#      echo of a marker word, are run under bash in a temporary folder whose
#      OUT holds made-up copies of the inputs the lines above the guard ask
#      for (GUARD_INPUTS), three times: without reattest.jsonl and with an
#      empty one they must exit non-zero and print a line starting
#      '::error::' that names reattest.jsonl, and with a record of one line
#      they must exit 0 and print the marker (not ending within the
#      timeout, 20 seconds, is a refusal too; LINT_RESCAN_READS_TIMEOUT, a
#      whole number of seconds of at least 1, shortens it for the tests, and
#      on a timeout the run's whole process group is killed, so nothing the
#      lines started lives on). Those lines may read no variable but OUT, which
#      the runs set, and the names the lines above the guard use as their
#      own (GUARD_NAMES, today the loop variable f), and name no other name
#      declared under env: of the workflow, of the job that holds the step
#      or of the step itself, with or without a '$' (bash reads a name bare
#      in '[[ -v NAME ]]' and in '(( ))'); any other is unset in the runs
#      (the env: names of the workflow are not handed to them), so a guard
#      that depends on it is judged for one value only and the lint refuses
#      it by name. Example: '[ "${STATUS_MODE:-}" = rollover ] ||
#      [ -s "$OUT/reattest.jsonl" ] || { echo "::error::..."; exit 1; }'
#      passes the three runs, but on the month's first run STATUS_MODE is
#      rollover and the record is never tested; '[[ -v STATUS_MODE ]] || '
#      in front of the guard holds no '$', yet step status declares
#      STATUS_MODE under env:, so it is set on every run and the record is
#      never tested. Examples, each written
#      after the test: with
#      '|| echo "::error::..."' and no exit, or a group ending in 'exit 0'
#      or a bare 'exit' (it exits with the echo's status, 0), the step
#      prints the refusal and goes on to the build, so the run without a
#      record exits 0 and is refused; with an exit outside the group, as in
#      '|| echo "::error::..."; exit 1', '|| echo "::error::..." && exit 1',
#      '|| { echo "::error::..."; }; exit 1' or
#      '|| { echo "::error::..."; exit 1; }; exit 1', the exit runs on every
#      run, and a '!' before the test runs the group when the record is
#      there, so either way the run with a record does not reach its end
#      (on such a day the status would never be built) and is refused;
#      '|| { : "::error::..."; exit 1; }', a ':' where the echo stood, exits
#      1 but prints nothing, so the step goes red without saying why; its
#      run without a record is refused. Step summary names the digests
#      whose re-attestation failed, read from the record's failed lines, on
#      its line saying 'not re-attested today'.
#      Example: valkey@sha256:1a2b...
#      failed with "compile"; the status is still built, its rows keep their
#      last known clocks, and the summary reads "1 digest(s) not re-attested
#      today: valkey@sha256:1a2b...". That is run, not read, with a record
#      whose last line is cut off (a re-attestation killed while writing
#      leaves one), which the summary outlives: its run block as written,
#      each '${{ ... }}' expression replaced by the fixed word 0, then an
#      echo of the marker word, is run under bash in a temporary folder
#      whose OUT holds only such a record (SUMMARY_RECORD:
#      valkey@sha256:64cbb1870ae4's failed line, then half of grafana's),
#      each name declared under env: of the workflow, of the job or of the
#      step, OUT aside, set to 0, and GITHUB_STEP_SUMMARY an empty file; it
#      must exit 0, print the marker and write into GITHUB_STEP_SUMMARY one
#      line holding 'not re-attested today', the name of the record's
#      failed digest (SUMMARY_FAILED, taken from the record's complete line:
#      the repository's last path part, '@' and the first 19 characters of
#      the digest) and 'the re-attestation record could not be read whole'
#      together (not ending within the timeout is a refusal too). Only what
#      the block writes into that file is judged: on a runner the file is
#      the run's summary page, while what the step prints to stdout goes to
#      the step log only, so stdout is read for the marker alone (and for
#      its last line, quoted when the block stops). Examples: read by jq under
#      'set -euo pipefail' with nothing answering the cut line, the step
#      stopped there and that day's summary lost its status line and every
#      section after it; written to outlive it, the summary's status line
#      names valkey and says the record could not be read whole, and the
#      rest is printed; a status line naming valkey with that note on a
#      later line of its own is taken by its reader for the whole list of
#      digests not re-attested today, and is refused; one echo saying
#      'not re-attested today: see the re-attestation step' names no digest
#      and leaves the reader to search the log, and is refused; a block
#      whose group lost its redirect ('} >> "$GITHUB_STEP_SUMMARY"') prints
#      every line to the step log, leaves the summary page empty and tells
#      nobody which digest failed, and is refused. The block
#      is run a second time the same way with a whole record that holds no
#      failed line (SUMMARY_WHOLE_RECORD: three lines as scripts/reattest.sh
#      writes them on a day nothing failed, a digest it re-attested, a
#      digest it left unchanged and a digest it skipped for a missing scan
#      report); it must exit 0, print the marker and claim neither: no line
#      it writes into GITHUB_STEP_SUMMARY holds 'not re-attested today' or
#      says 'the re-attestation record could not be read whole'. Example:
#      an ordinary day, grafana re-attested, valkey
#      unchanged, cert-manager-controller skipped and the record whole; a
#      summary that sets that note on every run, or prints
#      '0 digest(s) not re-attested today', tells the reader of a record not
#      read whole or a failed digest that is not there, and on the day there
#      is one it no longer stands out; a name typed into the step is printed
#      on that day too, and is refused; a summary whose read names every
#      digest neither re-attested nor skipped lists the unchanged valkey as
#      not re-attested today, and on most days every unchanged digest, and
#      is refused. And (Req 6.54; track per-digest-lifecycle_20261218, FR-2
#      to FR-4) the issue lifecycle's decision is handed the record: step
#      lifecycle runs cmd/rescan-lifecycle after the re-attestation, and
#      every command of it (comment lines left out, continuation lines
#      joined) that calls cmd/rescan-lifecycle carries
#      --reattest-record "$OUT/reattest.jsonl", the file step reattest
#      writes, and a step lifecycle that calls it nowhere is refused. The
#      command reads the record itself, through inputs.LoadReattestRecord,
#      which refuses a line cut off by file and line, and it refuses to run
#      without --reattest-record and writes no action then; what this lint
#      used to run in step lifecycle_apply (its jq read of the record, with
#      a record whose last line is cut off and with a whole one) is held
#      there now, by the Go tests TestLoadReattestRecord_RefusesALineCutOff
#      and TestRescanLifecycle_ReadsTheRecordAndTheEarlierReports, and the job
#      lifecycle-apply, which applies the decision, reads no record. Example: an edit rewraps the call
#      and drops the argument; the command then refuses to run every day, so
#      no close or reopen is ever decided, and the lint names it before a
#      run does; a call handed another file
#      (--reattest-record "$OUT/reattest.old.jsonl") decides on a record
#      the day's re-attestation did not write, and is refused too. And
#      (slice 1.5e-L2) step lifecycle comes after step reattest among the
#      steps of the job that holds step reattest: the decision reads the
#      record the day's re-attestation writes, so a step lifecycle placed
#      before it reads the record left from the day before (or none, and
#      the command refuses), and is refused, as is one in another job.
#      Example: an edit moves the lifecycle steps up beside step
#      issues_map; a close or a hold of the day then rests on yesterday's
#      attestation outcome. And (slice 1.5e-L4, FR-3) the list of every cve
#      issue the decision reads asks for each issue's filing time: a command
#      of step lifecycle_evidence (comment lines left out) lists the issues
#      with 'gh issue list' and a --json field list holding createdAt. The
#      decision counts an earlier attested scan report only when its
#      vulnerability database was updated on or after the day the issue was
#      filed, and gives an issue whose filing time is unknown no earlier
#      report at all (fail closed), so a list without createdAt lets no
#      earlier report ever count, and nothing fails. Example: #22
#      (CVE-2026-27145 on stdlib in cert-manager), on a day cert-manager's
#      re-attestation fails and its earlier attested report agrees with a
#      database new enough; listed without createdAt, #22 is kept every
#      such day.
#      And (Req 6.68; PR G, item 42) the status is handed the removed list:
#      every command of step status that calls cmd/rescan-status carries
#      --removed "$OUT/status/removed.txt", as it carries --reattest-record,
#      and a line before the first such command is exactly
#      removed_unpublished . > "$OUT/status/removed.txt"
#      (scripts/definition-lib.sh's reader of the repositories on
#      catalogue-policy.yaml's removed list that no current definition
#      publishes to, one a line; a list removed_pairs refuses is its exit 2
#      with its '::error' line, which fails the step there by name). An empty
#      or missing list would silently keep every removed repository's rows
#      among the open findings, so a call without the argument or naming
#      another file, no such line, the line only after the call, the list
#      written another way (': > "$OUT/status/removed.txt"') and anything
#      behind the line ('|| true', which hands a refused list on empty and
#      lets the step go on) are each refused. And the line stands under
#      errexit: a line 'set -e...' (set -e or set -euo pipefail) comes
#      before it with no 'set +e' line between the two (the job's shell is
#      'bash {0}', so only that line makes a list removed_unpublished
#      refuses fail the step; without it the file is left empty and the step
#      goes on), and a run block without that line, or with a 'set +e'
#      there, is refused. And the list handed on is the one
#      removed_unpublished wrote (review of PR G, finding 4): no command of
#      step status but that line and the commands calling cmd/rescan-status
#      names the list's file (the text status/removed.txt), so a line that
#      empties, removes, replaces or appends to it (': >', 'rm -f', 'touch',
#      'echo ... >>', 'cp /dev/null'), below the write or above it, is
#      refused; a comment line naming the file is no command. Example: the
#      real step truncates definitions.tsv with
#      ': > "$OUT/status/definitions.tsv"'; the same idiom copied below the
#      write hands the build an empty list. Example: drill-app's
#      CVE-2025-30204, undecided since 2026-10-18 under a ceiling of 90
#      days, would count as over ceiling from 2027-01-17 on; with the list
#      its row reads removed and leaves the numbers.
#      And (Req 6.47, 6.61, 6.62, 6.66, 6.67; task 26.1) the status data is
#      read from the status branch and committed there, by the tested
#      scripts/status-branch.sh. Each line below is exact and carries no
#      fallback:
#      (a) step status_store has, after its 'set -e...' line,
#          branch=$(scripts/triage-policy.sh . status-branch), then
#          store=$(scripts/status-branch.sh fetch "$branch" "$OUT/status/previous")
#          and, in the group that writes GITHUB_OUTPUT,
#          echo "store=${store%% *}". A failed fetch read as "absent" would
#          restart every clock on an outage. Its if: is exactly always() and
#          it lies before step lifecycle in that step's job: the decision
#          reads the fetched record of the versions seen (Req 6.79). And step
#          status_previous has under env: exactly
#          STORE: ${{ steps.status_store.outputs.store }}, the line
#          [ "$STORE" = present ] || [ "$STORE" = absent ] || { ... exit 1; }
#          as STORE_KNOWN below holds it, so a failed fetch builds no status,
#          and, in the group that writes GITHUB_OUTPUT, echo "store=${STORE}";
#      (b) every command of step status that calls cmd/rescan-status carries
#          --previous-dir "$OUT/status/previous", given once, and
#          --previous-body "$OUT/status/previous.md";
#      (c) step status_publish's if: names
#          steps.status_previous.outputs.store == 'present': on the run that
#          finds no status branch the issue holds the only copy of the clocks
#          and is left alone; the next run rewrites it as a summary;
#      (d) the job status-data needs rescan, its if: is exactly
#          always() && needs.rescan.outputs.generated != '', and one of its
#          steps runs
#          scripts/status-branch.sh commit "$branch" status-data "$MESSAGE"
#          after the same read of the branch's name;
#      (e) no other step calls scripts/status-branch.sh, step status_previous
#          included.
#      And (Req 6.71; task 26.5) that job pushes with a deploy key, which no
#      other job can read, and no job pushes with the workflow token:
#      (f) the permissions of status-data are contents: read and nothing
#          else (its checkout reads);
#      (g) it names environment: status-data, as that text or as a mapping
#          with that name: the environment holds the key;
#      (h) its first step is the checkout (actions/checkout@...) with
#          ssh-key: ${{ secrets.STATUS_DATA_DEPLOY_KEY }}, exactly, and
#          persist-credentials is left out or true: the script pushes with
#          the key the checkout leaves;
#      (i) no job, status-data included, has contents: write or write-all,
#          declared by the job or taken from the workflow's permissions;
#      (j) no other job names the environment status-data, and the text
#          STATUS_DATA_DEPLOY_KEY stands in no other key or value of the
#          workflow, in a job or at the top level. Upper and lower case are
#          the same here, as they are to GitHub; a comment does not count.
#          Example: a job preview with 'env: KEY: ${{
#          secrets.STATUS_DATA_DEPLOY_KEY }}' is refused.
#      And (Req 6.72; task 26.4) a close or reopen is applied after the commit
#      that holds its evidence, by a job of its own, since its comment links
#      the evidence file at that commit:
#      (k) every command of step lifecycle that calls cmd/rescan-lifecycle
#          carries --evidence-dir "$OUT/status/data", given once: the folder
#          step status_upload uploads. Elsewhere the comment links a file the
#          commit does not hold;
#      (l) status-data has the output commit: ${{ steps.commit.outputs.commit }},
#          and its step that commits has id: commit and, after the commit
#          command, the line
#          echo "commit=$(cut -d' ' -f2 "${RUNNER_TEMP}/status-commit.txt")" >> "$GITHUB_OUTPUT"
#          so a failed commit, which ends the step, leaves the output empty;
#      (m) the job lifecycle-apply needs exactly rescan and status-data, its
#          if: is exactly
#          always() && needs.rescan.outputs.lifecycle == 'success' (it also
#          runs when the commit failed, to name what was not applied), and
#          one of its steps has under env:, exactly,
#          COMMIT: ${{ needs.status-data.outputs.commit }} and runs exactly
#          scripts/lifecycle-apply.sh lifecycle "$COMMIT" > "${RUNNER_TEMP}/lifecycle-counts.txt" || rc=$?
#          Example: github.sha there is a commit of main, and every link is
#          dead;
#      (n) its permissions are contents: read and issues: write and nothing
#          else: it reads its checkout and writes issues;
#      (o) no other step calls scripts/lifecycle-apply.sh, and no run block
#          holds 'gh issue close' or 'gh issue reopen': a close made there
#          could come before the commit. scripts/status-publish.sh closes the
#          month's issue inside the script;
#      (p) the step that calls the script has the line rc=0 before the call
#          and exit "$rc" as its last command, so a failed apply writes its
#          summary line and still makes the job red;
#      (q) the decided actions reach that job: rescan has the output
#          lifecycle: ${{ steps.lifecycle_upload.outcome }}; its step
#          lifecycle_upload, after step lifecycle, uses
#          actions/upload-artifact with name: lifecycle-actions, its if:
#          naming steps.lifecycle.outcome == 'success'; and lifecycle-apply
#          has a step actions/download-artifact with name: lifecycle-actions
#          and path: lifecycle before the call.
#      The if:
#      of step status_previous (it runs after a successful or failed
#      re-attestation) is held by scripts/lint-rescan-steps.sh;
#   R7 the fill-in is handed the ids the EPSS lookup asked for (cluster
#      3.6, second review): step enrich runs scripts/epss-lookup.sh
#      "$OUT/cves.txt" "$OUT/epss.json", and in the run block of step
#      refresh a command sets --epss "$OUT/epss.json" and every command
#      that does carries --asked "$OUT/cves.txt" too. Without --asked no
#      EPSS cell of an open issue is ever filled in;
#   R8 (time rule review of 2026-12-01, finding 5) the run block of step
#      scan calls scripts/compile-vex.sh, that command carries no fallback
#      (no "||" anywhere in it) and it starts with 'if ! ' (env assignments
#      are allowed before the script path): a failed VEX compile is a branch
#      the step takes by name, never an empty VEX directory that the scan
#      reads as "nothing to say", which would show every finding decided
#      not_affected as open again;
#   R9 (finding F25, cluster 3.7) the definition of a digest is read, never
#      taken from the repository's name (two definitions can publish to one
#      repository): in the run block of step scan a command calls
#      scripts/definition-of.sh, each such command starts with 'if ! ',
#      carries no fallback (no "||" anywhere in it) and, stripped, is exactly
#      if ! definition=$(scripts/definition-of.sh "$repo" "$digest"); then
#      (the two arguments and no third, nothing appended inside the command
#      substitution); every command calling
#      scripts/compile-vex.sh carries "$definition" "$digest" and not
#      "$name" "$digest"; a command calls scripts/scan-image.sh and every
#      such command carries "$ref" "$definition" and not "$ref" "$name". The
#      repository's short name stays the key of the files only. And the
#      workflow file never holds the text REATTEST_DEFINITION_OF, in a
#      comment either: scripts/reattest.sh asks the same helper as step
#      scan, and a replaced helper there would make the two disagree.
#   R10 (finding F58, Req 4.10) the rescan summary never prints 0 for a
#      compat check not made: in the run block of step authenticity a
#      command calls scripts/check-authenticity.sh and every such command
#      keeps its output with | tee "$OUT/authenticity.txt"; a command writes
#      lapsed= and every such command greps the script's closing line
#      ('^check-authenticity: ... lapsed compat review-by date') in
#      "$OUT/authenticity.txt", so lapsed stays empty when the script exited
#      before it (the active-set read refused, say); a command writes
#      compat_unevaluated= as the count of the compat records with
#      ok == null. In the run block of step summary no line naming
#      steps.authenticity.outputs.lapsed carries a fallback ("||"), the text
#      'compat review-by dates: not evaluated' is there and
#      steps.authenticity.outputs.compat_unevaluated is named. Example: a
#      run whose active-set read refused printed "0 lapsed"; it reads "not
#      evaluated".
#   R11 (finding F47, Req 7.7) the release switches are read as plain
#      assignments: in the run block of step switches every command calling
#      scripts/release-policy.sh for a switch is, stripped, exactly an
#      assignment of that call, as page=$(scripts/release-policy.sh . page),
#      so the script's exit code is the command's. A workflow without a step
#      switches passes: the rule asks for no such step. Example:
#      catalogue-policy.yaml says 'page: yes'; the script refuses it with
#      exit 2, but read inside
#      echo "page=$(scripts/release-policy.sh . page)" >> "$GITHUB_OUTPUT"
#      that exit code is lost, also under 'set -euo pipefail': the echo exits
#      0, the output page is empty and the step stays green.
#   R12 (Req 6.76) the new cve issues are filed by the tested
#      scripts/file-cve-issues.sh, never by a shell loop over gh, which no
#      test runs and which one refused issue ended with the rest unfiled. In
#      the run block of step file_issues a command calls
#      scripts/file-cve-issues.sh "$OUT/issues.json" and ends '|| rc=$?', the
#      block holds no other "||", its last command is exit "$rc", so a refused
#      issue makes the job red after the counts are handed on, and it holds no
#      'gh issue create' and no 'gh label create' of its own.
#   R13 (Req 6.78) the scanner is asked before the decision: a close on
#      absence is graded only on its answers, and a close without one is
#      held. A step lifecycle_control comes after step lifecycle_earlier and
#      before step lifecycle in the job of step lifecycle. In its run block a
#      command calls cmd/rescan-lifecycle with --control-plan, which writes
#      the documents to ask about, before the commands calling
#      scripts/control-check.sh, which asks them, and none of those carries a
#      "||". Step lifecycle reads the answers: every command of it calling
#      cmd/rescan-lifecycle carries --control-dir once, naming the same
#      directory, as the same text, as the --control-dir of each
#      --control-plan call and the second argument of each call of the
#      script. And the if: of step lifecycle is exactly
#      always() && steps.lifecycle_evidence.outcome == 'success': one that
#      skips it after a red check would leave the held closes unnamed, and
#      nothing decided. Example: the check's directory renamed in step
#      lifecycle_control alone; the decision finds no answer, holds every
#      close on absence, day after day, and the job stays green.
#   R14 (Req 6.79) the record of the versions each finding was reported on is
#      handed to the decision, written into the status data and never lost.
#      Step lifecycle has under env: exactly
#      STORE: ${{ steps.status_store.outputs.store }}, and before its call of
#      cmd/rescan-lifecycle the line
#      if [ "$STORE" = present ] || [ "$STORE" = absent ]; then seen=(--seen-previous "$OUT/status/previous/seen-versions.json"); fi
#      which is its only line naming --seen-previous: after a failed fetch
#      there is no file, and no file reads as "no record yet". Every command
#      of the step calling cmd/rescan-lifecycle carries
#      ${seen[@]+"${seen[@]}"} and
#      --seen-out "$OUT/status/data/seen-versions.json", each once: the job
#      status-data commits that folder. And step status has, before its call
#      of cmd/rescan-status, the four lines of SEEN_CARRY below, which copy
#      the fetched record there when the decision wrote none, else the commit
#      would drop it. Example: the decision holds because the record does not
#      parse and writes nothing; without the copy that day's commit removes
#      the file, and the next run reads "no record yet".
# A call and its backslash-continued lines are one command, so "that line" in
# R2, R5, R6, R7, R8, R9, R10, R11, R12, R13 and R14 is the whole command and a "||" counts wherever it
# sits in it.
# Comment lines are dropped before the joining, so a comment is never a call.
#
# What this lint does not hold: it reads text, not shell, except the lines
# of step status through the last line of its guard and the run block of
# step summary (R6, F71), which it runs.
#   For R1 to R5: a fallback written as 'if ! ...; then', or a ';' followed
#   by a second command, is not found. (R6's exact-command check does refuse
#   both for the status read.)
#   For every rule: continue-on-error on a step, a shell: override on the
#   step, and an if: that names the right step inside a larger expression
#   (one that is true without it) are not found.
#   For R6 also: a 'set +e' between the set -e line and the call, the call
#   inside a function that is invoked with a fallback, the variable
#   overwritten after the call, a gh call of the step's own other than
#   'gh issue list' and 'gh issue view' (gh api, for example), and the
#   conditions of steps other than 'status' (inactive, status_publish) are
#   not found. For the F71 part: the guard is found by its text (each line
#   before the call that holds the test). The lines from the step's first
#   through the last of them are run in a temporary folder with inputs the
#   lint makes up, not on a runner with the day's files. The variables they read
#   are found in their text ('$NAME', '${NAME...}'), not as bash expands
#   them, and a name declared under env: is found with or without a '$'
#   (as a word), so a name inside single quotes or after a backslash, or an
#   env: name as a word of a message, is refused although bash would not
#   read it (a loud false alarm, never a pass); a name the runner sets on
#   its own (GITHUB_*, RUNNER_*) read without a '$', and a guard that
#   depends on a command's output (date, printenv), are still judged for
#   the lint's run only. A process the lines start that leaves the run's
#   process group on its own (setsid, or nohup in a session of its own) is
#   not stopped on a timeout, and a process they put in the background with
#   its output sent elsewhere ('sleep 300 > /dev/null 2>&1 &') lives on when
#   the run ends normally: the group is killed only on a timeout. A function
#   or an alias named like the test command ('[') above the guard is not
#   found: the guard is still found by its text, and the runs judge it as
#   the function makes it behave there. A guard that depends on a file in
#   the working directory or in HOME (a relative path, '~/...') is judged
#   for the lint's temporary folder only, which the runs take for both. A
#   guard inside a block its line does not
#   close (an 'if' whose 'fi' comes after the last guard line) is refused,
#   because the cut lines do not parse. What the step does after the LAST
#   line that tests the record before the call is not run (that the build
#   reads the record is read from its --reattest-record). The summary's names are held for the two runs'
#   records only (one failed line, then a cut one; one re-attested line):
#   that a summary names every failed line of a longer record is not found,
#   nor is a name written into the step that is printed only when the record
#   holds a failed line (a name not read from that line); neither is that
#   the record handed on is the one step reattest wrote. The
#   summary's run block is run with each '${{ ... }}'
#   expression replaced by 0, so what an expression evaluates to on a run
#   (another step's output or outcome) is not held, and a branch that hangs
#   on one is taken for 0 only; and with an OUT holding only the record, so
#   its other sections print their "not there" branches (no enumeration, no
#   VEX reports, no smoke or portability block) and what they print from
#   those files is not run. What the summary writes is judged as the raw
#   text of GITHUB_STEP_SUMMARY, not as the page GitHub draws from it, so a
#   line inside an HTML comment ('<!-- ... -->'), which the page does not
#   show, still counts. For the lifecycle part: the argument is found by
#   its text on each command of step lifecycle that calls
#   cmd/rescan-lifecycle, its order after step reattest by the steps'
#   places in the job's list, and nothing of the step is run. Not found
#   are: a second --reattest-record after the first on the call (the
#   command reads the last); the call inside a branch not taken or a
#   function never invoked; a call of cmd/rescan-lifecycle in another
#   step; and that the record handed on is the one step reattest wrote
#   that day. For the issue list: createdAt is found by its text in the
#   --json field list of a 'gh issue list' command of step
#   lifecycle_evidence, and nothing of the step is run. Not found are: that
#   this list is the file the decision reads (its --issues), and a second
#   list without createdAt written over it.
#   For the removed list (Req 6.68): the line writing it is found by its
#   text, a whole line before the first call, and is not run, and so are
#   the 'set -e...' and 'set +e' lines before it and the other commands
#   naming its file (found by the text status/removed.txt). Not found are:
#   the write line inside a branch not taken (an 'if' around it), or inside
#   a function, group or subshell left of '||' (errexit is off there, so a
#   refused list is left empty and the step goes on); a second --removed
#   after the first on the call; errexit switched off in its long spelling
#   ('set +o errexit') or on the set -e line itself
#   ('set -euo pipefail; set +e'); a function named removed_unpublished
#   defined in the step, which the write line then calls instead of the
#   reader of scripts/definition-lib.sh; a truncation of the file joined to
#   the call of cmd/rescan-status itself with ';' or '&&'
#   (': > "$OUT/status/removed.txt" && go ... ./cmd/rescan-status ...'), for
#   a command that calls cmd/rescan-status is exempt as a whole, so the
#   build is handed an empty list; and the same file spelled another way
#   ('"$d/removed.txt"' with d="$OUT/status", or 'status/./removed.txt'),
#   for the file is found by the text status/removed.txt alone.
#   In step status_publish the order is the order of the lines, not of
#   execution (a close inside a function defined above the create
#   and called after it would be refused; one defined below and called
#   before it is not found); that each closed issue first gets its comment,
#   that only the legacy issue is retitled, and what the branches taken
#   on a failed comment, retitle or close do are not read.
#   For the deploy key (Req 6.71): the secret and the environment are found
#   by their names as text. Not found are: a name put together by an
#   expression, all secrets handed on at once (toJSON(secrets),
#   'secrets: inherit'), and what the token may do where neither the job nor
#   the workflow declares permissions (the repository's default).
#   For the job lifecycle-apply (Req 6.72): not found are an if: on one of
#   its steps, a second rc=0 or an 'exit 0' between the call and the last
#   command, a close or reopen spelled another way (gh api) or made inside
#   another script, and which files step lifecycle_upload uploads (its path:).
#   For R7 also: it holds that the two file names sit on the lines named,
#   not that the reporter is then called with that argument.
#   For R8 also: what the 'if ! ' branch does (the ::error:: line, the
#   append of each platform manifest to the record, the counter, the
#   'continue') is not read, so a branch that names nothing and scans on is
#   not found; neither is a ';' followed by a second command inside the
#   condition.
#   For R9 also: what the 'if ! ' branch of the definition read does is not
#   read, as for R8; that the read comes before the compile and the scan,
#   and that nothing overwrites the variable between them are not found.
#   For R10 also: that the grep sits in the condition of the lapsed write
#   (and not beside it), that the summary's branches are in the right order
#   and print the right outputs, and that rc is taken from the pipeline are
#   not found; the closing line's wording is held by
#   scripts/check-authenticity_test.sh, not here.
#   For R11 also: that a 'set -e...' line stands before the assignments, that
#   the variable is then written to GITHUB_OUTPUT, a call spelled other than
#   'scripts/release-policy.sh . <switch>', a read of a switch in another
#   step, and a swapped switch, one read into the other's variable
#   ('page=$(scripts/release-policy.sh . provenance)'), are not found.
#   For R12 also: the script's second argument, the lines rc=0 and 'set -e...',
#   the counts handed to GITHUB_OUTPUT, an exit or a second write of rc before
#   the last command, an issue or label created another way (gh api) or in
#   another step, are not found.
#   For R13 also: the if: of step lifecycle_control, its 'set -e...' line, a
#   command after the script's call that swallows its exit code, the script's
#   first and third argument, that the two calls of cmd/rescan-lifecycle pass
#   the same inputs (where they differ the documents differ, and each such
#   close is held by name), a --control-plan on the deciding call, and a
#   directory written over between the two steps are not found.
#   For R14 also: the line seen=() and the array set or emptied again without
#   naming --seen-previous, the carrying lines placed inside another
#   condition, and a later line that removes the written or carried file are
#   not found.
# The always() of the last step's if: is held by scripts/lint-rescan-steps.sh.
#
# Why a lint: the workflow itself is not run by any test, so nothing else
# would notice a fallback put back or a consumer keyed on another step.
#
# Reads the workflow as YAML (PyYAML, the validate job's dependency); an
# unreadable file or a missing step id the rules need is a refusal by name,
# not a vacuous pass. R6 runs lines of the workflow under bash, the summary
# step's with jq, grep, sort and paste, so each of those must be on PATH: a
# missing one is refused by name before the workflow is judged, never blamed
# on a step. Exit 1 on any violation; exit 2, before the workflow is
# judged, when LINT_RESCAN_READS_TIMEOUT is set to anything but a whole
# number of seconds of at least 1.
set -euo pipefail

WF="${1:-$(cd "$(dirname "$0")/.." && pwd)/.github/workflows/rescan.yml}"
[ -f "$WF" ] || { echo "::error::lint-rescan-reads: ${WF} does not exist"; exit 1; }
for tool in bash jq grep sort paste; do
  command -v "$tool" >/dev/null || { echo "::error::lint-rescan-reads: ${tool} is not on PATH; rule R6 runs lines of the workflow under bash, the summary step's with jq, grep, sort and paste, and without ${tool} the lint would blame the workflow for a tool missing here"; exit 1; }
done

python3 - "$WF" <<'PY'
import json, os, re, signal, subprocess, sys, tempfile, yaml
path = sys.argv[1]
SCRIPT = "scripts/open-cve-issues.sh"
READS = {"issues_map": "map", "dedup": "filed", "refresh": "bodies"}  # step id -> mode (R1, R2)
CONSUMERS = {"reattest": "issues_map", "report": "dedup"}  # step id -> its read (R3)
SCAN = "scan"                                          # step id writing the record (R4)
RECORD = '"$OUT/unscanned.tsv"'
CHECK = "scripts/check-unscanned.sh"                   # the read back of the record (R5)
ENRICH, FILL = "enrich", "refresh"                     # the EPSS lookup and the fill-in (R7)
LOOKUP = 'scripts/epss-lookup.sh "$OUT/cves.txt" "$OUT/epss.json"'
EPSS_ARG, ASKED_ARG = '--epss "$OUT/epss.json"', '--asked "$OUT/cves.txt"'
STATUS_READ = "status_previous"                        # step id reading the status issue (R6)
STATUS = "status"                                      # step id consuming that read (R6)
STATUS_SCRIPT = "scripts/status-issue.sh"
STATUS_CALL = 'answer=$(scripts/status-issue.sh "$OUT/status/previous.md" "$MONTH")'  # the whole command (R6, F72)
PUBLISH = "status_publish"                             # step id creating, editing and closing the status issues (R6, F72)
PUBLISH_SCRIPT = "scripts/status-publish.sh"
PUBLISH_CALL = 'scripts/status-publish.sh "$OUT/status/answer.txt" "$OUT/status/issue.md" "$MONTH" "$OUT/status/previous.md" >> "$GITHUB_OUTPUT"'  # the whole command (R6, F72)
ANSWER_WRITE = 'printf \'%s\\n\' "$answer" > "$OUT/status/answer.txt"'  # status_previous hands the answer on (R6, F72)
STATUS_TOOL = "cmd/rescan-status"                      # the status build of step status (R6, F71)
RECORD_ARG = '--reattest-record "$OUT/reattest.jsonl"'  # the re-attestation record handed to it (R6, F71)
RECORD_TEST = '[ -s "$OUT/reattest.jsonl" ]'           # the refusal of a missing or empty record before it (R6, F71)
REMOVED_ARG = '--removed "$OUT/status/removed.txt"'    # the removed list handed to it (R6, Req 6.68)
REMOVED_WRITE = 'removed_unpublished . > "$OUT/status/removed.txt"'  # the whole line writing that list before it (R6, Req 6.68)
REMOVED_FILE = "status/removed.txt"                    # the text naming that list's file, on no other command of step status (R6, Req 6.68)
STORE_SCRIPT = "scripts/status-branch.sh"              # the reader and writer of the status branch (R6, task 26.1)
BRANCH_READ = "branch=$(scripts/triage-policy.sh . status-branch)"  # the whole line before each call of it (R6, task 26.1)
STORE_FETCH = 'store=$(scripts/status-branch.sh fetch "$branch" "$OUT/status/previous")'  # the whole command (R6, task 26.1)
STORE_OUT = 'echo "store=${store%% *}"'                # present or absent, handed on (R6, task 26.1)
STORE_READ = "status_store"                            # step id fetching the status branch before the decision (R6, Req 6.79)
STORE_IF = "always()"                                  # its whole if: (R6, Req 6.79)
STORE_ENV = "${{ steps.status_store.outputs.store }}"  # STORE under env: of steps lifecycle and status_previous (R6, R14)
STORE_KNOWN = '[ "$STORE" = present ] || [ "$STORE" = absent ] || { echo "::error::catalogue status: the status branch was not fetched (the step that fetches it reports why); no status is built on a guess (Req 6.47)"; exit 1; }'  # the whole line of status_previous (R6)
STORE_HANDED = 'echo "store=${STORE}"'                 # status_previous hands that word on (R6)
SEEN_GUARD = 'if [ "$STORE" = present ] || [ "$STORE" = absent ]; then seen=(--seen-previous "$OUT/status/previous/seen-versions.json"); fi'  # the whole line (R14)
SEEN_PREVIOUS = re.compile(r'(?<![\w-])--?seen-previous(?![\w-])')  # the flag, on no other line of step lifecycle (R14)
SEEN_ARGS = '${seen[@]+"${seen[@]}"}'                  # how the command takes it (R14)
SEEN_OUT_ARG = '--seen-out "$OUT/status/data/seen-versions.json"'  # the day's record, in the folder that is committed (R14)
SEEN_CARRY = ['if [ ! -e "$OUT/status/data/seen-versions.json" ] && [ -e "$OUT/status/previous/seen-versions.json" ]; then',
              'mkdir -p "$OUT/status/data"',
              'cp "$OUT/status/previous/seen-versions.json" "$OUT/status/data/seen-versions.json"',
              'fi']                                    # step status, before the build (R14)
STORE_PRESENT = f"steps.{STATUS_READ}.outputs.store == 'present'"  # in the if: of step status_publish (R6, task 26.1)
PREVIOUS_DIR_ARG = '--previous-dir "$OUT/status/previous"'  # the fetched files handed to the build (R6, task 26.1)
PREVIOUS_BODY_ARG = '--previous-body "$OUT/status/previous.md"'  # the issue, read while there is no branch (R6, task 26.1)
DATA_JOB, DATA_NEEDS = "status-data", "rescan"         # the job that commits the status data, and the job it needs (R6, task 26.1)
DATA_IF = "always() && needs.rescan.outputs.generated != ''"  # its whole if: (R6, task 26.1)
DATA_COMMIT = 'scripts/status-branch.sh commit "$branch" status-data "$MESSAGE"'  # the whole command (R6, task 26.1)
DATA_ENV = "status-data"                               # the environment that holds the deploy key (R6, task 26.5)
DATA_CHECKOUT = "actions/checkout@"                    # the first step of that job (R6, task 26.5)
DATA_SECRET = "STATUS_DATA_DEPLOY_KEY"                 # the deploy key the job pushes with (R6, task 26.5)
DATA_KEY = "${{ secrets." + DATA_SECRET + " }}"        # the checkout's whole ssh-key: (R6, task 26.5)
EVIDENCE_ARG = '--evidence-dir "$OUT/status/data"'     # the evidence files, written beside the status data (R6, Req 6.72)
DATA_COMMIT_ID = "commit"                              # the id of the step of DATA_JOB that commits (R6, Req 6.72)
COMMIT_OUTPUT = "${{ steps.commit.outputs.commit }}"   # the whole output commit of DATA_JOB (R6, Req 6.72)
COMMIT_LINE = 'echo "commit=$(cut -d\' \' -f2 "${RUNNER_TEMP}/status-commit.txt")" >> "$GITHUB_OUTPUT"'  # the whole line writing it (R6, Req 6.72)
APPLY_JOB = "lifecycle-apply"                          # the job that applies the decision (R6, Req 6.72)
APPLY_IF = "always() && needs.rescan.outputs.lifecycle == 'success'"  # its whole if: (R6, Req 6.72)
APPLY_COMMIT = "${{ needs.status-data.outputs.commit }}"  # its applying step's whole COMMIT (R6, Req 6.72)
APPLY_SCRIPT = "scripts/lifecycle-apply.sh"
APPLY_CALL = 'scripts/lifecycle-apply.sh lifecycle "$COMMIT" > "${RUNNER_TEMP}/lifecycle-counts.txt" || rc=$?'  # the whole command (R6, Req 6.72)
APPLY_EXIT = 'exit "$rc"'                              # that step's last command (R6, Req 6.72)
ISSUE_STATE = re.compile(r'(?<![\w-])gh\s+issue\s+(close|reopen)(?![\w-])')  # a close or reopen made inline (R6, Req 6.72)
UPLOAD = "lifecycle_upload"                            # step id uploading the decided actions (R6, Req 6.72)
UPLOAD_OUTPUT = "${{ steps.lifecycle_upload.outcome }}"  # the whole output lifecycle of the job rescan (R6, Req 6.72)
UPLOAD_IF = "steps.lifecycle.outcome == 'success'"     # in the if: of that step (R6, Req 6.72)
ACTIONS_NAME, ACTIONS_DIR = "lifecycle-actions", "lifecycle"  # the artifact, and the folder it is downloaded to (R6, Req 6.72)
# The inputs under OUT that the lines of step status above its guard ask
# for in the real workflow (.github/workflows/rescan.yml, step id status:
# the files its loop tests with '[ -e' and the folder it tests with '[ -d');
# the run of those lines gets a made-up copy of each, a name ending in '/'
# being a folder. A new check above the guard that asks for another input
# fails this rule until the input is added here (R6, F71).
GUARD_INPUTS = ("enumeration.tsv", "kev.json", "revocations.json", "status/previous.md", "reattest/")
# The variables those lines may read: OUT, which the runs set, and the names
# the lines use as their own in the real workflow (f, the loop variable of
# its input check above the guard). Any other is unset in the runs, so a
# guard that depends on it would be judged for one value only. A new
# variable above the guard fails this rule until it is added here, and
# adding one is a statement that the guard's outcome does not hang on a
# value the lint cannot know (R6, F71).
GUARD_NAMES = ("OUT", "f")
GUARD_RECORD = '{"repository": "ghcr.io/example/valkey", "digest": "sha256:1a2b"}\n'  # a re-attestation record of one line (R6, F71)
GUARD_MARKER = "lint-rescan-reads-reached-the-end"     # echoed after the guard: the lines ran through it (R6, F71)
# Seconds; a run of the lines that does not end within them is refused and
# its whole process group killed. LINT_RESCAN_READS_TIMEOUT, a whole number
# of seconds of at least 1, sets them (the tests' seam); unset or empty, 20.
# Anything else is a usage error, exit 2 (R6, F71)
timeout_text = os.environ.get("LINT_RESCAN_READS_TIMEOUT") or "20"
if not re.fullmatch(r"[0-9]+", timeout_text) or int(timeout_text) < 1:
    print(f"::error::lint-rescan-reads: LINT_RESCAN_READS_TIMEOUT is '{timeout_text}', not a whole number of seconds of at least 1")
    sys.exit(2)
GUARD_TIMEOUT = int(timeout_text)
WITHIN = f"within {GUARD_TIMEOUT} second" + ("" if GUARD_TIMEOUT == 1 else "s")  # for the messages
NOT_REATTESTED = "not re-attested today"               # the summary's words for the digests whose re-attestation failed (R6, F71)
# A re-attestation record whose last line is cut off, with no final new line
# (the re-attestation killed while writing): one complete failed line, then
# half of the next. Step summary is run with it (R6, F71).
SUMMARY_RECORD = ('{"repository":"ghcr.io/mm-weber/dhc/valkey","digest":"sha256:64cbb1870ae42729c1ed2db42256edba17c6a1147271d8eae5df7281adc98078","failed":"compile"}\n'
                  '{"repository":"ghcr.io/mm-weber/dhc/grafana","dig')
RECORD_CUT = "the re-attestation record could not be read whole"  # what step summary says, on its line naming the failed digest, when jq fails on a line of the record (R6, F71)
# The name step summary prints, on a line with NOT_REATTESTED, for the failed
# digest of SUMMARY_RECORD's complete line: the repository's last path part,
# '@' and the first 19 characters of the digest (R6, F71)
FAILED_LINE = json.loads(SUMMARY_RECORD.splitlines()[0])
SUMMARY_FAILED = FAILED_LINE["repository"].rsplit("/", 1)[-1] + "@" + FAILED_LINE["digest"][:19]
# A whole re-attestation record that holds no failed line, as on an ordinary
# day: three lines, each with its final new line, one of every kind
# scripts/reattest.sh writes on a day nothing failed, each for a different
# made-up digest and in its shape, every key in its order: a digest it
# re-attested (grafana) and a digest it left unchanged (valkey: "reattested"
# false, "differs" false, "wrong_count" false, "rekor_retained" empty, as
# for a digest it did not attest), both from its 'jq -cn' after "5. the
# record", and a digest it skipped whole for a missing scan report
# (cert-manager-controller: "skipped" and "openvex_before" only), from its
# 'jq -cn' under "0. every platform manifest needs today's report". Neither
# the unchanged nor the skipped digest failed, so neither is named as not
# re-attested today. The summary's re-attestation table reads
# reports_attested, previous_documents, openvex_before.index.openvex,
# differs, reattested, wrong_count and rekor_retained from every line that
# is neither skipped nor failed; such a line without rekor_retained makes
# that jq fail ("Cannot iterate over null") and print RECORD_CUT, which
# would be this lint's fault. Step summary is run with it too (R6, F71).
SUMMARY_WHOLE_RECORD = ('{"repository":"ghcr.io/mm-weber/dhc/grafana","digest":"sha256:03d315ad717961a6ecfea757d72d1a8ef33a9d15a23f3564e655628e8feba17b",'
                        '"status":"supported","tags":["12.3.1"],"manifests":["sha256:18cf284f9205657a111b17febf3d7c974ef8dffae8ef128a9ea5d7385784e06b"],'
                        '"reports_attested":1,"previous_documents":1,"retries":0,'
                        '"openvex_before":{"index":{"openvex":1,"rekor":[512345678]},"manifests":{"sha256:18cf284f9205657a111b17febf3d7c974ef8dffae8ef128a9ea5d7385784e06b":{"openvex":1,"rekor":[512345679]}}},'
                        '"differs":true,"wrong_count":false,"reattested":true,"dry_run":false,'
                        '"openvex_after":{"index":{"openvex":1,"rekor":[512399999]}},"rekor_retained":[{"logIndex":512345678,"retained":true}],'
                        '"compiled":{"statements":14,"affected":1,"under_investigation":0,"lapsed":0}}\n'
                        '{"repository":"ghcr.io/mm-weber/dhc/valkey","digest":"sha256:2c386242c61e807b1edd0408a6813d0070b7507faae4910e379194c1c4d1b402",'
                        '"status":"supported","tags":["9.1.2"],"manifests":["sha256:a24463ae961675dc01f507086c43088c87dffaab9b2de2ea941f97c601ff5b46"],'
                        '"reports_attested":1,"previous_documents":1,"retries":0,'
                        '"openvex_before":{"index":{"openvex":1,"rekor":[512345680]},"manifests":{"sha256:a24463ae961675dc01f507086c43088c87dffaab9b2de2ea941f97c601ff5b46":{"openvex":1,"rekor":[512345681]}}},'
                        '"differs":false,"wrong_count":false,"reattested":false,"dry_run":false,'
                        '"openvex_after":{"index":{"openvex":1,"rekor":[512345680]}},"rekor_retained":[],'
                        '"compiled":{"statements":9,"affected":0,"under_investigation":0,"lapsed":0}}\n'
                        '{"repository":"ghcr.io/mm-weber/dhc/cert-manager-controller","digest":"sha256:b7d78028f684b773d34e9199a52da8c6d2c4f20686f4f13f6350b595e9c82f90",'
                        '"skipped":"missing report: sha256:98c73f3aaea2ec7fce9cd38b0382819856774904e00c71973314631a489adf60 (linux/amd64)",'
                        '"openvex_before":{"index":{"openvex":1,"rekor":[512345682]}}}\n')
LIFECYCLE = "lifecycle"                                # step id deciding the issue lifecycle, after the re-attestation (R6, Req 6.54)
LIFECYCLE_TOOL = "cmd/rescan-lifecycle"                # the decision of step lifecycle, handed RECORD_ARG (R6, Req 6.54)
REATTEST = "reattest"                                  # step id writing that record, before step lifecycle in its job (R6, Req 6.54)
LIFECYCLE_EVIDENCE = "lifecycle_evidence"              # step id listing every cve issue the decision reads (R6, Req 6.54)
ISSUE_LIST = re.compile(r'(^|[\s;|&(])gh\s+issue\s+list\s')  # its gh call listing the issues (R6, Req 6.54)
JSON_FIELDS = re.compile(r'\s--json[\s=]+([^\s;|&>]+)')  # the field list of a gh call's --json (R6, Req 6.54)
FILED_FIELD = "createdAt"                              # each issue's filing time, among those fields (R6, Req 6.54)
# a gh call: the word gh followed by a blank, at a line's start or after a
# blank, ';', '|', '&' or '(' (R6, F72)
GH_CALL = re.compile(r'(^|[\s;|&(])gh\s')
COMPILE = "scripts/compile-vex.sh"                     # the VEX compile of step scan (R8)
DEFINITION = "scripts/definition-of.sh"                # the definition of a digest in step scan (R9)
IMAGE_SCAN = "scripts/scan-image.sh"
COMPILE_ARGS, COMPILE_GUESS = '"$definition" "$digest"', '"$name" "$digest"'
SCAN_ARGS, SCAN_GUESS = '"$ref" "$definition"', '"$ref" "$name"'
DEFINITION_CALL = 'if ! definition=$(scripts/definition-of.sh "$repo" "$digest"); then'  # the whole command (R9)
OVERRIDE = "REATTEST_DEFINITION_OF"                    # the re-attestation's helper seam, the tests' only (R9)
AUTH, SUMMARY = "authenticity", "summary"              # the compat check and the summary line it feeds (R10)
AUTH_SCRIPT = "scripts/check-authenticity.sh"
AUTH_TEE = '| tee "$OUT/authenticity.txt"'
AUTH_TXT = '"$OUT/authenticity.txt"'
CLOSING = "lapsed compat review-by date"               # the script's closing line, which the lapsed write greps (R10)
UNEVAL_COUNT = 'select(.class == "compat" and .ok == null)'
LAPSED_OUT = "steps.authenticity.outputs.lapsed"
UNEVAL_OUT = "steps.authenticity.outputs.compat_unevaluated"
NOT_EVALUATED = "compat review-by dates: not evaluated"
SWITCHES = "switches"                                  # step id reading the release switches, held only when it is there (R11)
SWITCH_CALL = re.compile(r'scripts/release-policy\.sh \. ([a-z-]+)')  # one read, its switch captured (R11)
SWITCH_READ = re.compile(r'[A-Za-z_][A-Za-z0-9_]*=\$\(' + SWITCH_CALL.pattern + r'\)')  # the whole command (R11)
FILING = "file_issues"                                 # step id filing the new cve issues (R12)
FILING_CALL = 'scripts/file-cve-issues.sh "$OUT/issues.json"'  # the tested script, handed the reporter's list (R12)
FILING_KEPT = '|| rc=$?'                               # how that command ends, the step's one "||" (R12)
FILING_OWN = re.compile(r'(?<![\w-])gh\s+(issue|label)\s+create(?![\w-])')  # a create of the step's own (R12)
CONTROL = "lifecycle_control"                          # step id asking the scanner before step lifecycle decides (R13)
EARLIER = "lifecycle_earlier"                          # the step it comes after (R13)
CONTROL_SCRIPT = "scripts/control-check.sh"
CONTROL_PLAN = re.compile(r'(?<!\S)--?control-plan(?=[\s;&|]|$)')  # the call writing the documents to be asked (R13)
CONTROL_DIR = re.compile(r'(?<!\S)--?control-dir(?:\s+|=)([^\s;&|>]+)')  # the folder of a call of LIFECYCLE_TOOL (R13)
CONTROL_ASKS = re.compile(re.escape(CONTROL_SCRIPT) + r'\s+[^\s;&|>]+\s+([^\s;&|>]+)')  # the script's second argument, the folder (R13)
CONTROL_IF = f"always() && steps.{LIFECYCLE_EVIDENCE}.outcome == 'success'"  # the whole if: of step lifecycle (R13)
# 'if ! ', then any env assignments, then the script path (R8)
COMPILE_IF = re.compile(r'''\s*if ! (?:[A-Za-z_][A-Za-z0-9_]*=(?:"[^"]*"|'[^']*'|[^\s"'])*\s+)*''' + re.escape(COMPILE) + r'(?:\s|;|$)')
try:
    wf = yaml.safe_load(open(path))
except Exception as e:  # noqa: BLE001
    print(f"::error file={path}::lint-rescan-reads: not parseable YAML: {e}")
    sys.exit(1)
by_id = {}
steps_of = {}  # step id -> the steps of the job that holds it
job_of = {}    # step id -> the job that holds it
for job in ((wf or {}).get("jobs") or {}).values():
    for s in ((job or {}).get("steps") or []):
        if s.get("id"):
            by_id[s["id"]] = s
            steps_of[s["id"]] = job["steps"]
            job_of[s["id"]] = job
def run_lines(step):
    # comment lines dropped first, then a line ending in a backslash is joined
    # with the next: a call and its continuation lines are one command
    out, cur = [], ""
    for l in str(step.get("run") or "").splitlines():
        if l.lstrip().startswith("#"):
            continue
        l = cur + (l.lstrip() if cur else l)
        if l.rstrip().endswith("\\"):
            cur = l.rstrip()[:-1].rstrip() + " "
            continue
        out.append(l)
        cur = ""
    if cur:
        out.append(cur)
    return out
def guard_prefix(step):
    # the step's run block as written, from its first line through the LAST
    # line holding RECORD_TEST before the first line calling STATUS_TOOL, with
    # the lines its trailing backslashes continue onto, so every line that
    # tests the record before the build is run (a second test after the
    # first, as '... && exit 0', is never left out); comment lines are
    # neither the test nor the call. Returns (those lines, the guard for the
    # messages: each line holding RECORD_TEST, from the first to the last,
    # joined with its continuation lines into one line, the lines quoted
    # one after the other), or None when there is no such line (R6, F71)
    raw = str(step.get("run") or "").splitlines()
    def code(l):
        return not l.lstrip().startswith("#")
    def through(i):
        # line i and the lines its trailing backslashes continue onto
        while i + 1 < len(raw) and raw[i].rstrip().endswith("\\"):
            i += 1
        return i
    call = next((i for i, l in enumerate(raw) if code(l) and STATUS_TOOL in l), len(raw))
    tests = [i for i, l in enumerate(raw[:call]) if code(l) and RECORD_TEST in l]
    if not tests:
        return None
    quoted, end = [], -1
    for i in tests:
        if i > end:  # a test on a line another test continues onto is quoted with it
            end = through(i)
            quoted.append(" ".join(l.strip() for l in raw[i:end + 1]))
    return raw[:end + 1], "', then '".join(quoted)
def env_names(sid):
    # the names declared under env: of the workflow, of the job that holds
    # step sid and of the step itself (R6, F71)
    return {str(k) for h in (wf, job_of[sid], by_id[sid]) if isinstance(h.get("env"), dict) for k in h["env"]}
def names_in(sid, lines):
    # the variables lines of step sid name, comment lines left out: what they
    # read with a '$' ('$NAME', '${NAME...}', '${#NAME}' and '${!NAME}';
    # '$$' is taken whole, the word after it is no name, and '$1', '$?',
    # '$#', '$@' are no names), and each name declared under env: of the
    # workflow, of the job that holds the step or of the step itself that
    # stands in them as a word, with or without a '$' (bash reads a name
    # bare in '[[ -v NAME ]]' and in '(( ))') (R6, F71)
    code = [l for l in lines if not l.lstrip().startswith("#")]
    read = {m.group(1) for l in code
            for m in re.finditer(r'\$\$|\$(?:\{[#!]?)?([A-Za-z_][A-Za-z0-9_]*)', l) if m.group(1)}
    named = {n for n in env_names(sid) if any(re.search(r'\b' + re.escape(n) + r'\b', l) for l in code)}
    return read | named
def run_in_folder(lines, inputs, names=(), step_summary=False):
    # runs the lines, then an echo of GUARD_MARKER, as 'bash <file>' in a
    # fresh temporary folder (the cwd and HOME) whose OUT holds inputs (a
    # name under OUT and its text; a name ending in '/' is a folder). The
    # environment is each of names set to the fixed word 0, then PATH, HOME
    # and OUT, and with step_summary GITHUB_STEP_SUMMARY, an empty file in
    # the folder; stdin is closed. Returns (exit code, stdout and stderr
    # together, the text of GITHUB_STEP_SUMMARY or ""), the exit code None
    # when the run did not end within GUARD_TIMEOUT. bash starts a process
    # group of its own; on the timeout the whole group is killed, so nothing
    # the lines started lives on, and a process they put in the background
    # that keeps the output open counts as not ended (R6, F71)
    with tempfile.TemporaryDirectory() as tmp:
        out = os.path.join(tmp, "OUT")
        os.makedirs(out)
        for name, text in inputs.items():
            p = os.path.join(out, name)
            if name.endswith("/"):
                os.makedirs(p, exist_ok=True)
                continue
            os.makedirs(os.path.dirname(p), exist_ok=True)
            with open(p, "w") as f:
                f.write(text)
        script = os.path.join(tmp, "run.sh")
        with open(script, "w") as f:
            f.write("\n".join(lines + [f"echo {GUARD_MARKER}"]) + "\n")
        env = {n: "0" for n in names}
        env.update({"PATH": os.environ.get("PATH", os.defpath), "HOME": tmp, "OUT": out})
        summary = os.path.join(tmp, "step-summary.md")
        if step_summary:
            open(summary, "w").close()
            env["GITHUB_STEP_SUMMARY"] = summary
        with subprocess.Popen(["bash", script], cwd=tmp, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, text=True, errors="replace", start_new_session=True) as p:
            try:
                stdout, _ = p.communicate(timeout=GUARD_TIMEOUT)
            except subprocess.TimeoutExpired:
                os.killpg(p.pid, signal.SIGKILL)
                p.wait()
                return None, "", ""
        written = ""
        if step_summary and os.path.isfile(summary):
            with open(summary, errors="replace") as f:
                written = f.read()
        return p.returncode, stdout, written
def run_guard(lines, record):
    # runs the lines through run_in_folder with OUT holding a made-up copy of
    # each of GUARD_INPUTS and, unless record is None, reattest.jsonl holding
    # record; no env: name is set (the lines may read none, GUARD_NAMES).
    # Returns (exit code, stdout and stderr together) (R6, F71)
    inputs = {name: "made up by lint-rescan-reads\n" for name in GUARD_INPUTS}
    if record is not None:
        inputs["reattest.jsonl"] = record
    rc, out, _ = run_in_folder(lines, inputs)
    return rc, out
def run_summary(step, names, record):
    # runs the step's run block as written, each '${{ ... }}' expression
    # (the shortest match, within one line) replaced by the fixed word 0,
    # through run_in_folder with OUT holding only record as reattest.jsonl,
    # each of names set to 0 and GITHUB_STEP_SUMMARY a file. Returns (exit
    # code, stdout and stderr together, the text of GITHUB_STEP_SUMMARY)
    # (R6, F71)
    lines = [re.sub(r'\$\{\{.*?\}\}', "0", l) for l in str(step.get("run") or "").splitlines()]
    return run_in_folder(lines, {"reattest.jsonl": record}, names, step_summary=True)
violations = 0
def err(msg):
    global violations
    print(f"::error file={path}::lint-rescan-reads: {msg}")
    violations += 1
for sid in list(READS) + list(CONSUMERS) + [SCAN, ENRICH, STATUS_READ, STATUS, PUBLISH, AUTH, SUMMARY, LIFECYCLE, LIFECYCLE_EVIDENCE, FILING]:
    if sid not in by_id:
        err(f"no step with `id: {sid}` in any job; the rules are measured on it")
if violations:
    print(f"lint-rescan-reads: {violations} violation(s)")
    sys.exit(1)
for sid, mode in READS.items():
    calls = [l for l in run_lines(by_id[sid]) if SCRIPT in l]
    want = f"{SCRIPT} {mode}"
    if not any(want in l for l in calls):
        err(f"step '{sid}' does not run '{want}'; the read of the cve issues goes through the tested script, which refuses on a failed read (F24, R1), and step 'dedup' reads every filed issue, open or closed, so a finding whose issue was closed is not filed again (F76, Req 6.65)")
    for l in calls:
        if "||" in l:
            err(f"step '{sid}' calls {SCRIPT} with a fallback ('||') on the line '{l.strip()}'; a failed read fails the step, it is never an empty answer (F24, R2)")
for sid, read in CONSUMERS.items():
    want = f"steps.{read}.outcome == 'success'"
    cond = str(by_id[sid].get("if") or "")
    if want not in cond:
        what = "declares no if:" if not cond else f"has if: '{cond}'"
        err(f"step '{sid}' {what}, which does not name {want}; it consumes that read and runs only when the read succeeded (F24, R3)")
scan_lines = run_lines(by_id[SCAN])
if not any(re.search(r'(?<!>)>\s*' + re.escape(RECORD), l) for l in scan_lines):
    err(f"step '{SCAN}' has no line truncating {RECORD} ('> {RECORD}'); the record of the failed scans starts empty on every run (F9, R4)")
if not any(f">> {RECORD}" in l for l in scan_lines):
    err(f"step '{SCAN}' has no line appending to the record ('>> {RECORD}'); a failed scan that is not recorded is not seen by the job's last step (F9, R4)")
compiles = [l for l in scan_lines if COMPILE in l]
if not compiles:
    err(f"step '{SCAN}' does not call {COMPILE}; the VEX of each digest is compiled before its platform manifests are scanned (time rule review, finding 5, R8)")
for l in compiles:
    if "||" in l:
        err(f"step '{SCAN}' calls {COMPILE} with a fallback ('||') in the command '{l.strip()}'; a failed compile is named and its platform manifests are not scanned, it is never an empty VEX directory (time rule review, finding 5, R8)")
    elif not COMPILE_IF.match(l):
        err(f"step '{SCAN}' calls {COMPILE} in the command '{l.strip()}', which does not start with 'if ! ' (env assignments allowed before the script path); a failed compile is a branch the step takes by name, the run block has no 'set -e' (time rule review, finding 5, R8)")
definitions = [l for l in scan_lines if DEFINITION in l]
if not definitions:
    err(f"step '{SCAN}' does not call {DEFINITION}; the definition of a digest is read from its build record, never taken from the repository's name (F25, R9)")
for l in definitions:
    if "||" in l:
        err(f"step '{SCAN}' calls {DEFINITION} with a fallback ('||') in the command '{l.strip()}'; a definition that cannot be read is named and the digest is not compiled or scanned, it is never a guessed name (F25, R9)")
    elif not l.lstrip().startswith("if ! "):
        err(f"step '{SCAN}' calls {DEFINITION} in the command '{l.strip()}', which does not start with 'if ! '; a failed read is a branch the step takes by name, the run block has no 'set -e' (F25, R9)")
    elif l.strip() != DEFINITION_CALL:
        err(f"step '{SCAN}' calls {DEFINITION} in the command '{l.strip()}', which is not exactly '{DEFINITION_CALL}'; the helper is asked with \"$repo\" \"$digest\" and nothing else, and nothing is appended inside the command substitution (F25, R9)")
if not any(IMAGE_SCAN in l for l in scan_lines):
    err(f"step '{SCAN}' does not call {IMAGE_SCAN}; the scan of each platform manifest is handed the definition {DEFINITION} read ({SCAN_ARGS}) (F25, R9)")
if OVERRIDE in open(path).read():
    err(f"the workflow names {OVERRIDE}; it replaces the helper of scripts/reattest.sh, which then no longer asks {DEFINITION} as step '{SCAN}' does, so the two could compile for different definitions (F25, R9)")
for script, want, guess in ((COMPILE, COMPILE_ARGS, COMPILE_GUESS), (IMAGE_SCAN, SCAN_ARGS, SCAN_GUESS)):
    for l in (l for l in scan_lines if script in l):
        if want not in l or guess in l:
            err(f"step '{SCAN}' calls {script} in the command '{l.strip()}', which does not carry {want} (or carries {guess}); the script is handed the definition {DEFINITION} read, the repository's name is the key of the files only (F25, R9)")
last = steps_of[SCAN][-1]
last_name = last.get("name") or last.get("id") or "(unnamed)"
checks = [l for l in run_lines(last) if CHECK in l]
want = f"{CHECK} {RECORD}"
if not any(want in l for l in checks):
    err(f"the last step of the job that holds step '{SCAN}', '{last_name}', does not run '{want}'; the record of the failed scans is read back last, after everything else has run (F9, R5)")
for l in checks:
    if "||" in l:
        err(f"step '{last_name}' calls {CHECK} with a fallback ('||') on the line '{l.strip()}'; a recorded failed scan fails the run (F9, R5)")
status_lines = run_lines(by_id[STATUS_READ])
status_calls = [l for l in status_lines if STATUS_SCRIPT in l]
want = f'{STATUS_SCRIPT} "$OUT/status/previous.md"'
if not any(want in l for l in status_calls):
    err(f"step '{STATUS_READ}' does not run '{want}'; the read of the one open status issue goes through the tested script, which retries, fails by name and refuses more than one marked issue (F4, R6)")
for l in status_calls:
    if "||" in l:
        err(f"step '{STATUS_READ}' calls {STATUS_SCRIPT} with a fallback ('||') on the line '{l.strip()}'; a failed lookup fails the step, it is never \"no status issue yet\" (F4, R6)")
    elif l.strip() != STATUS_CALL:
        err(f"step '{STATUS_READ}' calls {STATUS_SCRIPT} in the command '{l.strip()}', which is not exactly '{STATUS_CALL}'; inside a list or as an argument a failed lookup does not fail the step (F4, R6)")
first_call = next((i for i, l in enumerate(status_lines) if STATUS_SCRIPT in l), len(status_lines))
if not any(re.match(r'\s*set\s+-[A-Za-z]*e', l) for l in status_lines[:first_call]):
    err(f"step '{STATUS_READ}' has no line 'set -e...' (set -e or set -euo pipefail) before the call of {STATUS_SCRIPT}; the job's shell is 'bash {{0}}', so only that line makes a failed lookup fail the step (F4, R6)")
for own in ("gh issue list", "gh issue view"):
    if any(own in l for l in status_lines):
        err(f"step '{STATUS_READ}' holds a '{own}' of its own; the status issue is read by {STATUS_SCRIPT} alone (F4, R6)")
want = f"steps.{STATUS_READ}.outcome == 'success'"
cond = str(by_id[STATUS].get("if") or "")
if want not in cond:
    what = "declares no if:" if not cond else f"has if: '{cond}'"
    err(f"step '{STATUS}' {what}, which does not name {want}; it consumes the status issue read and runs only when the read succeeded (F4, R6)")
build_lines = run_lines(by_id[STATUS])
builds = [i for i, l in enumerate(build_lines) if STATUS_TOOL in l]
if not builds:
    err(f"step '{STATUS}' does not call {STATUS_TOOL}; the status is built by the tested tool, handed the re-attestation record as {RECORD_ARG} (F71, Req 6.63, R6)")
for i in builds:
    if RECORD_ARG not in build_lines[i]:
        err(f"step '{STATUS}' calls {STATUS_TOOL} in the command '{build_lines[i].strip()}' without {RECORD_ARG}; each digest's attestation, and the last known clocks of a digest not re-attested today, are read from that record (F71, Req 6.63, R6)")
    if REMOVED_ARG not in build_lines[i]:
        err(f"step '{STATUS}' calls {STATUS_TOOL} in the command '{build_lines[i].strip()}' without {REMOVED_ARG}; the rows of a repository on the policy file's removed list that no current definition publishes to read removed from that list, and without it they stay among the open findings for ever, silently (Req 6.68, R6)")
write_at = next((i for i, l in enumerate(build_lines[:builds[0]]) if l.strip() == REMOVED_WRITE), None) if builds else None
if builds and write_at is None:
    err(f"step '{STATUS}' has no line that is exactly '{REMOVED_WRITE}' before its call of {STATUS_TOOL}; the list handed on as {REMOVED_ARG} is written by that line alone, so a list removed_pairs refuses fails the step there by name, while an empty or missing list (': >', a write after the call, '|| true' behind the line) would silently keep every removed repository's rows among the open findings (Req 6.68, R6)")
elif write_at is not None:
    # the write stands under errexit: the last 'set -e...' line before it,
    # with no 'set +e' between the two (R6, Req 6.68)
    sets = [i for i, l in enumerate(build_lines[:write_at]) if re.match(r'\s*set\s+-[A-Za-z]*e', l)]
    unset = [l for l in build_lines[sets[-1] + 1:write_at] if re.match(r'\s*set\s+\+[A-Za-z]*e', l)] if sets else []
    why = f"the job's shell is 'bash {{0}}', so only a 'set -e...' line in force at the write makes a list removed_unpublished refuses (exit 2, its '::error' line, nothing printed) fail the step; otherwise the file is left empty, the step goes on and every removed repository's rows stay among the open findings (Req 6.68, R6)"
    if not sets:
        err(f"step '{STATUS}' has no line 'set -e...' (set -e or set -euo pipefail) before its line '{REMOVED_WRITE}'; {why}")
    elif unset:
        err(f"step '{STATUS}' has the line '{unset[0].strip()}' (a 'set +e') between its 'set -e...' line and its line '{REMOVED_WRITE}'; {why}")
    # no command of the step names the list's file but the write line and the
    # calls of STATUS_TOOL, wherever it stands; a step without the write line
    # is refused for that alone, above (R6, Req 6.68)
    for l in build_lines:
        if REMOVED_FILE in l and l.strip() != REMOVED_WRITE and STATUS_TOOL not in l:
            err(f"step '{STATUS}' names the removed list's file ({REMOVED_FILE}) in the command '{l.strip()}', which is neither its line '{REMOVED_WRITE}' nor a call of {STATUS_TOOL}; the list handed to {STATUS_TOOL} as {REMOVED_ARG} is the one removed_unpublished wrote: nothing may empty, replace or add to it, wherever the line stands, since an empty or missing list keeps every removed repository's rows among the open findings without a word, and a line added to it takes a repository the policy file does not remove out of the numbers (Req 6.68, R6)")
# the status is built by step status alone: any other step of any job whose
# run lines call STATUS_TOOL is refused, named by its id, else its name (R6,
# F71)
for jid, job in ((wf or {}).get("jobs") or {}).items():
    for n, s in enumerate((job or {}).get("steps") or [], 1):
        if s is by_id[STATUS] or not any(STATUS_TOOL in l for l in run_lines(s)):
            continue
        who = s.get("id") or s.get("name")
        who = f"step '{who}'" if who else f"step {n}"
        err(f"{who} of job '{jid}' calls {STATUS_TOOL}; the status is built by step '{STATUS}' alone, behind its refusal of a missing or empty re-attestation record and with {RECORD_ARG}, and a second build would publish or preview a status the record never reached (F71, Req 6.63, R6)")
found = guard_prefix(by_id[STATUS])
if found is None:
    err(f"step '{STATUS}' has no line testing {RECORD_TEST} before its call of {STATUS_TOOL}; scripts/reattest.sh's exit 2 (unusable inputs) writes no line, so a missing or empty record is refused by name, never read as every digest missing ('[ -e' lets an empty record through) (F71, Req 6.63, R6)")
else:
    # the guard, found by its text, is run: the lines from the step's first
    # through its last line, without a record, with an empty one and with
    # one of one line (R6, F71)
    lines, guard = found
    unknown = sorted(names_in(STATUS, lines) - set(GUARD_NAMES))
    if unknown:
        err(f"step '{STATUS}' names the variable(s) {', '.join(unknown)} in its lines from its first through the guard '{guard}' (read with a '$', or declared under env: and standing there as a word, which bash reads without a '$' in '[[ -v NAME ]]' and '(( ))'); the lint's runs of those lines give each one the lint's value only (unset, or the runs' own PATH and HOME), so on a run where it is set or holds another value the record may never be tested; make the refusal independent of it, or, when the name is the lines' own (as the loop variable f above the guard), add it to GUARD_NAMES in this lint (F71, Req 6.63, R6)")
    inputs = ", ".join(GUARD_INPUTS)
    def ran(what):
        return f"the step's lines from its first through the last line holding this test, run under bash {what} in a temporary folder whose OUT holds made-up copies of {inputs},"
    for what, record in (("without a re-attestation record", None), ("with an empty re-attestation record", "")):
        rc, out = run_guard(lines, record)
        named = any(l.startswith("::error::") and "reattest.jsonl" in l for l in out.splitlines())
        if rc is None:
            happened = f"do not end {WITHIN}"
        elif rc == 0:
            happened = "exit 0" + ("" if named else " and print no line starting '::error::' that names reattest.jsonl")
        elif not named:
            happened = f"exit {rc} and print no line starting '::error::' that names reattest.jsonl"
        else:
            continue
        err(f"step '{STATUS}' tests {RECORD_TEST} before its call of {STATUS_TOOL} in '{guard}'; {ran(what)} {happened}; a missing or empty record fails the step and is named in an '::error::' line that names reattest.jsonl, since scripts/reattest.sh's exit 2 (unusable inputs) writes no line and a red step that does not say why is not a refusal by name (F71, Req 6.63, R6)")
    rc, out = run_guard(lines, GUARD_RECORD)
    if rc != 0 or GUARD_MARKER not in out.splitlines():
        last_out = (out.strip().splitlines() or [""])[-1]
        if rc is None:
            happened = f"do not end {WITHIN}"
        else:
            happened = f"exit {rc} without reaching their end" + (f", their last line of output '{last_out}'" if last_out else "")
        err(f"step '{STATUS}' tests {RECORD_TEST} before its call of {STATUS_TOOL} in '{guard}'; {ran('with a re-attestation record of one line')} {happened}; on a day the record is there the guard lets the step go on to the build, else the status is never built (a check above the guard that asks for an input the lint does not make up is added to GUARD_INPUTS in this lint) (F71, Req 6.63, R6)")
prev_lines = run_lines(by_id[STATUS_READ])
if not any(l.strip() == ANSWER_WRITE for l in prev_lines):
    err(f"step '{STATUS_READ}' has no line '{ANSWER_WRITE}'; the publish step reads the lookup's whole answer (its close and legacy lines) from that file (F72, R6)")
pub_lines = run_lines(by_id[PUBLISH])
pub_calls = [i for i, l in enumerate(pub_lines) if PUBLISH_SCRIPT in l]
if not pub_calls:
    err(f"step '{PUBLISH}' does not run '{PUBLISH_CALL}'; the publish (create first, then note, legacy title and close) is the tested script, never inline shell (F72, review of PR B finding 3, R6)")
for i in pub_calls:
    l = pub_lines[i]
    if "||" in l:
        err(f"step '{PUBLISH}' calls {PUBLISH_SCRIPT} with a fallback ('||') in the command '{l.strip()}'; a failed publish fails the step by name (F72, R6)")
    elif l.strip() != PUBLISH_CALL:
        err(f"step '{PUBLISH}' calls {PUBLISH_SCRIPT} in the command '{l.strip()}', which is not exactly '{PUBLISH_CALL}'; the script is handed the answer file, the new body, the month and the previous body, and its url= line goes to GITHUB_OUTPUT (F72, R6)")
if pub_calls:
    first = pub_calls[0]
    if not any(re.match(r'\s*set\s+-[A-Za-z]*e', l) for l in pub_lines[:first]):
        err(f"step '{PUBLISH}' has no line 'set -e...' before its call of {PUBLISH_SCRIPT}; the job's shell is 'bash {{0}}', so only that line makes a failed publish fail the step (F72, R6)")
for l in pub_lines:
    if GH_CALL.search(l):
        err(f"step '{PUBLISH}' runs '{l.strip()}', a gh call of its own; every create, edit, note and close of the status issues is made by {PUBLISH_SCRIPT}, where its order is tested (F72, review of PR B finding 3, R6)")
# the status branch (R6, task 26.1)
def holds_branch_read(who, lines, end):
    # the branch's name is read by the exact line BRANCH_READ before line end
    if any(l.strip() == BRANCH_READ for l in lines[:end]):
        return
    near = next((l.strip() for l in lines if BRANCH_READ in l and l.strip() != BRANCH_READ), None)
    what = f"has '{near}'" + (" (a fallback, '||')" if "||" in near else "") + ", which is not exactly" if near else "does not have"
    err(f"{who} {what} the line '{BRANCH_READ}' before its call of {STORE_SCRIPT}; the branch's name is read from the policy file, and a refused read fails the step (Req 6.47, R6)")
def holds_store_call(who, lines, call, why):
    # every command naming STORE_SCRIPT is exactly call, and there is one.
    # Returns the index of the first command naming it, or None
    found = [i for i, l in enumerate(lines) if STORE_SCRIPT in l]
    if not found:
        err(f"{who} does not run '{call}'; {why} (Req 6.47, 6.67, R6)")
        return None
    for i in found:
        l = lines[i].strip()
        if l != call:
            err(f"{who} calls {STORE_SCRIPT} in the command '{l}'" + (" with a fallback ('||')" if "||" in l else "") + f", which is not exactly '{call}'; {why} (Req 6.47, 6.67, R6)")
    return found[0]
# (a) the fetch, in a step of its own before the decision, which reads what
# it fetches (Req 6.79)
def handed_on(lines, line):
    # line stands in a group '{ ... } >> "$GITHUB_OUTPUT"'
    group = None
    for l in (x.strip() for x in lines):
        if l == "{":
            group = []
        elif l.startswith("}"):
            if group is not None and line in group and l == '} >> "$GITHUB_OUTPUT"':
                return True
            group = None
        elif group is not None:
            group.append(l)
    return False
store_step = by_id.get(STORE_READ)
if store_step is None:
    err(f"no step with `id: {STORE_READ}` in any job; it fetches the status branch before step '{LIFECYCLE}' decides, and the later steps read from it whether the branch was there (Req 6.47, 6.79, R6)")
else:
    who = f"step '{STORE_READ}'"
    store_lines = run_lines(store_step)
    fetch_at = holds_store_call(who, store_lines, STORE_FETCH, "a failed fetch fails the step, since read as 'absent' it would restart every clock on an outage")
    if fetch_at is not None:
        holds_branch_read(who, store_lines, fetch_at)
        set_at = next((i for i, l in enumerate(store_lines) if re.match(r'\s*set\s+-[A-Za-z]*e', l)), len(store_lines))
        if any(STORE_SCRIPT in l or l.strip() == BRANCH_READ for l in store_lines[:set_at]):
            err(f"{who} has no line 'set -e...' (set -e or set -euo pipefail) before its read of the branch's name and its call of {STORE_SCRIPT}; the job's shell is 'bash {{0}}', so only that line makes a failed fetch fail the step (Req 6.47, R6)")
        if not handed_on(store_lines[fetch_at + 1:], STORE_OUT):
            err(f"{who} has no line '{STORE_OUT}' after the fetch, inside the group '{{ ... }} >> \"$GITHUB_OUTPUT\"'; the later steps read from it whether the status branch was there (Req 6.47, R6)")
    cond = str(store_step.get("if") or "")
    if cond != STORE_IF:
        what = "declares no if:" if not cond else f"has if: '{cond}'"
        err(f"{who} {what}, which is not exactly '{STORE_IF}'; the decision and the status read what it fetches, also after a red step (Req 6.47, 6.79, R6)")
    job_steps = steps_of[LIFECYCLE]
    decision_at = next(i for i, s in enumerate(job_steps) if s is by_id[LIFECYCLE])
    if not any(s is store_step for s in job_steps[:decision_at]):
        err(f"step '{STORE_READ}' does not come before step '{LIFECYCLE}' in the job of step '{LIFECYCLE}'; the decision reads the record of the versions seen from the fetched branch (Req 6.79, R6)")
who = f"step '{STATUS_READ}'"
if (by_id[STATUS_READ].get("env") or {}).get("STORE") != STORE_ENV:
    err(f"{who} does not have 'STORE: {STORE_ENV}' under env:, exactly; whether the status branch was there is what step '{STORE_READ}' fetched (Req 6.47, R6)")
if not any(l.strip() == STORE_KNOWN for l in prev_lines):
    err(f"{who} has no line '{STORE_KNOWN}'; after a failed fetch STORE is empty, and that line alone keeps a status from being built without the previous one (Req 6.47, R6)")
if not handed_on(prev_lines, STORE_HANDED):
    err(f"{who} has no line '{STORE_HANDED}' inside the group '{{ ... }} >> \"$GITHUB_OUTPUT\"'; the later steps read from it whether the status branch was there (Req 6.47, R6)")
# (b) the build
for i in builds:
    l = build_lines[i]
    if PREVIOUS_DIR_ARG not in l or len(re.findall(r'(?<!\S)--?previous-dir(?=[\s=]|$)', l)) != 1:
        err(f"step '{STATUS}' calls {STATUS_TOOL} in the command '{l.strip()}', which does not carry {PREVIOUS_DIR_ARG} exactly once; the clocks are read from the files fetched there, and of two the last one wins (Req 6.47, 6.67, R6)")
    if PREVIOUS_BODY_ARG not in l:
        err(f"step '{STATUS}' calls {STATUS_TOOL} in the command '{l.strip()}' without {PREVIOUS_BODY_ARG}; on the run that finds no status branch the issue holds the only copy of the clocks (Req 6.47, 6.67, R6)")
# (c) the publish
cond = str(by_id[PUBLISH].get("if") or "")
if STORE_PRESENT not in cond:
    what = "declares no if:" if not cond else f"has if: '{cond}'"
    err(f"step '{PUBLISH}' {what}, which does not name {STORE_PRESENT}; on the run that finds no status branch the issue holds the only copy of the clocks and is left alone (Req 6.47, 6.66, R6)")
def environment_of(job):
    # the name of the job's environment, given as text or as a mapping, or None
    env = job.get("environment")
    return env.get("name") if isinstance(env, dict) else env
def texts(node, at=()):
    # every key and value below node as (where it stands, its text)
    if isinstance(node, dict):
        for k, v in node.items():
            yield at + (k, "key"), str(k)
            yield from texts(v, at + (k,))
    elif isinstance(node, list):
        for i, v in enumerate(node):
            yield from texts(v, at + (i,))
    else:
        yield at, str(node)
# (d) the job that commits
jobs = wf.get("jobs") or {}
data_job = jobs.get(DATA_JOB)
data_step = None  # the one step of the workflow that may commit
if not data_job:
    err(f"no job '{DATA_JOB}'; it commits the day's status data to the status branch, where the next run reads it (Req 6.47, 6.67, R6)")
else:
    who = f"job '{DATA_JOB}'"
    needs = data_job.get("needs") or []
    if DATA_NEEDS not in ([needs] if isinstance(needs, str) else needs):
        err(f"{who} does not name {DATA_NEEDS} under needs:; it commits the data that job generated (Req 6.47, R6)")
    cond = str(data_job.get("if") or "")
    if cond != DATA_IF:
        what = "declares no if:" if not cond else f"has if: '{cond}'"
        err(f"{who} {what}, which is not exactly '{DATA_IF}'; the day's status is committed whenever it was generated, also when the rescan is red for another reason, and never without data (Req 6.47, R6)")
    # (f) its token only reads
    if data_job.get("permissions") != {"contents": "read"}:
        what = f"has the permissions {json.dumps(data_job['permissions'])}" if "permissions" in data_job else "declares no permissions"
        err(f"{who} {what}, not exactly contents: read; its checkout reads, and it pushes with the deploy key (Req 6.71, R6)")
    # (g) the environment that holds the key
    if environment_of(data_job) != DATA_ENV:
        what = f"has the environment {json.dumps(data_job['environment'])}" if "environment" in data_job else "declares no environment"
        err(f"{who} {what}, not environment: {DATA_ENV}; that environment holds the deploy key it pushes with (Req 6.71, R6)")
    data_steps = data_job.get("steps") or []
    # (h) the checkout that leaves the key
    first = data_steps[0] if data_steps else {}
    if not str(first.get("uses") or "").startswith(DATA_CHECKOUT):
        err(f"{who} does not have the checkout ({DATA_CHECKOUT}...) as its first step; the script pushes with the key that checkout leaves (Req 6.71, R6)")
    else:
        given = first.get("with") or {}
        if given.get("ssh-key") != DATA_KEY:
            what = f"ssh-key: {given['ssh-key']}" if "ssh-key" in given else "no ssh-key:"
            err(f"{who} has a checkout with {what}, not exactly 'ssh-key: {DATA_KEY}'; the script pushes with the key the checkout leaves (Req 6.71, R6)")
        if str(given.get("persist-credentials", True)).lower() != "true":
            err(f"{who} has a checkout with persist-credentials: {given['persist-credentials']}; the key is then gone before the script pushes with it (Req 6.71, R6)")
    data_step = (next((s for s in data_steps if any(l.strip() == DATA_COMMIT for l in run_lines(s))), None)
                 or next((s for s in data_steps if any(STORE_SCRIPT in l for l in run_lines(s))), None))
    data_lines = run_lines(data_step or {})
    commit_at = holds_store_call(who, data_lines, DATA_COMMIT, "the tested script makes the commit, and a rejected push fails the job")
    if commit_at is not None:
        holds_branch_read(who, data_lines, commit_at)
# (e) one writer, (i) no job that pushes with the workflow token, (j) one job in the environment
for jid, job in jobs.items():
    job = job or {}
    perms = job["permissions"] if "permissions" in job else wf.get("permissions")
    if perms == "write-all" or (isinstance(perms, dict) and perms.get("contents") == "write"):
        err(f"job '{jid}' has contents: write; no job pushes with the workflow token, the job '{DATA_JOB}' alone pushes, with its deploy key (Req 6.67, 6.71, R6)")
    if jid != DATA_JOB and str(environment_of(job) or "").lower() == DATA_ENV:
        err(f"job '{jid}' names the environment {DATA_ENV}; the job '{DATA_JOB}' alone may, since that environment holds the deploy key (Req 6.71, R6)")
    for n, s in enumerate(job.get("steps") or [], 1):
        if s is store_step or s is data_step or not any(STORE_SCRIPT in l for l in run_lines(s)):
            continue
        who = s.get("id") or s.get("name")
        who = f"step '{who}'" if who else f"step {n}"
        err(f"{who} of job '{jid}' calls {STORE_SCRIPT}; step '{STORE_READ}' alone fetches the status branch and one step of the job '{DATA_JOB}' alone commits to it (Req 6.67, R6)")
# (j) the secret, named once: on the ssh-key line of (h)
KEY_LINE = ("jobs", DATA_JOB, "steps", 0, "with", "ssh-key")
named_in = [at for at, text in texts(wf) if DATA_SECRET.lower() in text.lower() and not (at == KEY_LINE and text == DATA_KEY)]
for place in dict.fromkeys(f"job '{at[1]}'" if at[0] == "jobs" else f"the top-level key '{at[0]}'" for at in named_in):
    err(f"{place} names the secret {DATA_SECRET} outside the ssh-key: line of the checkout of the job '{DATA_JOB}'; that line alone may read the deploy key (Req 6.71, R6)")
# a close or reopen is applied after the commit that holds its evidence (R6,
# Req 6.72, task 26.4)
# (k) the evidence files lie beside the status data
for l in (l for l in run_lines(by_id[LIFECYCLE]) if LIFECYCLE_TOOL in l):
    if EVIDENCE_ARG not in l or len(re.findall(r'(?<!\S)--?evidence-dir(?=[\s=]|$)', l)) != 1:
        err(f"step '{LIFECYCLE}' calls {LIFECYCLE_TOOL} in the command '{l.strip()}', which does not carry {EVIDENCE_ARG} exactly once; the commit holds the files of that folder only, and a comment links its evidence file at that commit (Req 6.72, R6)")
# (l) the commit handed on
if data_job:
    who = f"job '{DATA_JOB}'"
    if (data_job.get("outputs") or {}).get("commit") != COMMIT_OUTPUT:
        err(f"{who} does not have the output 'commit: {COMMIT_OUTPUT}', exactly; the job '{APPLY_JOB}' links each comment to the commit that holds its evidence (Req 6.72, R6)")
    if commit_at is not None:
        if data_step.get("id") != DATA_COMMIT_ID:
            err(f"{who} commits in a step without id: {DATA_COMMIT_ID}; its output commit reads that step, and would stay empty for ever (Req 6.72, R6)")
        if not any(l.strip() == COMMIT_LINE for l in data_lines[commit_at + 1:]):
            err(f"{who} has no line '{COMMIT_LINE}' after its commit command; the output names the commit made, and a failed commit leaves it empty (Req 6.72, R6)")
# (m) the job that applies
apply_job = jobs.get(APPLY_JOB)
apply_step = None  # the one step of the workflow that may apply
if not apply_job:
    err(f"no job '{APPLY_JOB}'; it applies the decided closes and reopens after the commit that holds their evidence (Req 6.72, R6)")
else:
    who = f"job '{APPLY_JOB}'"
    needs = apply_job.get("needs") or []
    needs = [needs] if isinstance(needs, str) else needs
    if sorted(needs) != sorted([DATA_NEEDS, DATA_JOB]):
        what = f"has needs: {', '.join(needs)}" if needs else "declares no needs:"
        err(f"{who} {what}, not exactly {DATA_NEEDS} and {DATA_JOB}; the one decided the actions, the other committed their evidence (Req 6.72, R6)")
    cond = str(apply_job.get("if") or "")
    if cond != APPLY_IF:
        what = "declares no if:" if not cond else f"has if: '{cond}'"
        err(f"{who} {what}, which is not exactly '{APPLY_IF}'; it runs whenever actions were decided, also when the commit failed or was skipped, to name what was not applied (Req 6.72, R6)")
    # (n) its token reads the checkout and writes issues
    if apply_job.get("permissions") != {"contents": "read", "issues": "write"}:
        what = f"has the permissions {json.dumps(apply_job['permissions'])}" if "permissions" in apply_job else "declares no permissions"
        err(f"{who} {what}, not exactly contents: read and issues: write; it reads its checkout and writes issues, nothing else (Req 6.72, R6)")
    apply_steps = apply_job.get("steps") or []
    apply_step = (next((s for s in apply_steps if any(l.strip() == APPLY_CALL for l in run_lines(s))), None)
                  or next((s for s in apply_steps if any(APPLY_SCRIPT in l for l in run_lines(s))), None))
    apply_lines = run_lines(apply_step or {})
    calls = [i for i, l in enumerate(apply_lines) if APPLY_SCRIPT in l]
    if not calls:
        err(f"{who} does not run '{APPLY_CALL}'; the tested script applies the decision (Req 6.72, R6)")
    for i in calls:
        l = apply_lines[i].strip()
        if l != APPLY_CALL:
            err(f"{who} calls {APPLY_SCRIPT} in the command '{l}', which is not exactly '{APPLY_CALL}'; the script is handed the commit that holds the evidence, and its exit code is kept (Req 6.72, R6)")
    if calls:
        given = apply_step.get("env") or {}
        if given.get("COMMIT") != APPLY_COMMIT:
            what = f"COMMIT: {given['COMMIT']}" if "COMMIT" in given else "no COMMIT"
            err(f"{who} calls {APPLY_SCRIPT} in a step with {what} under env:, not exactly 'COMMIT: {APPLY_COMMIT}'; each comment links its evidence at that commit, and an empty one applies nothing (Req 6.72, R6)")
        # (p) a failed apply makes the job red
        if not any(l.strip() == "rc=0" for l in apply_lines[:calls[0]]):
            err(f"{who} calls {APPLY_SCRIPT} in a step without the line 'rc=0' before its call; the call sets rc only when the script fails (Req 6.72, R6)")
        last_line = next((l.strip() for l in reversed(apply_lines) if l.strip()), "")
        if last_line != APPLY_EXIT:
            err(f"{who} calls {APPLY_SCRIPT} in a step that ends with '{last_line}', without '{APPLY_EXIT}' as its last command; the step goes on after a failed apply, and only that command makes the job red (Req 6.72, R6)")
        # (q) the download, before the call
        def downloads(s):
            given = s.get("with") or {}
            return str(s.get("uses") or "").startswith("actions/download-artifact@") and given.get("name") == ACTIONS_NAME and given.get("path") == ACTIONS_DIR
        apply_at = next(i for i, s in enumerate(apply_steps) if s is apply_step)
        if not any(downloads(s) for s in apply_steps[:apply_at]):
            err(f"{who} has no step actions/download-artifact with name: {ACTIONS_NAME} and path: {ACTIONS_DIR} before the step that calls {APPLY_SCRIPT}; the script reads the decided actions from that folder (Req 6.72, R6)")
# (o) nothing else applies a decision
for jid, job in jobs.items():
    for n, s in enumerate((job or {}).get("steps") or [], 1):
        who = s.get("id") or s.get("name")
        who = f"step '{who}'" if who else f"step {n}"
        lines = run_lines(s)
        if s is not apply_step and any(APPLY_SCRIPT in l for l in lines):
            err(f"{who} of job '{jid}' calls {APPLY_SCRIPT}; one step of the job '{APPLY_JOB}' alone applies the decision, after the commit that holds its evidence (Req 6.72, R6)")
        for verb in dict.fromkeys(v for l in lines for v in ISSUE_STATE.findall(l)):
            err(f"{who} of job '{jid}' runs gh issue {verb} itself; a cve issue is closed and reopened by {APPLY_SCRIPT} alone, after the commit that holds its evidence (Req 6.72, R6)")
# (q) the upload of the decided actions, and its outcome handed on
rescan_job = jobs.get(DATA_NEEDS) or {}
if (rescan_job.get("outputs") or {}).get("lifecycle") != UPLOAD_OUTPUT:
    err(f"job '{DATA_NEEDS}' does not have the output 'lifecycle: {UPLOAD_OUTPUT}', exactly; the job '{APPLY_JOB}' runs only when that output says the decided actions were uploaded (Req 6.72, R6)")
rescan_steps = rescan_job.get("steps") or []
upload_at = next((i for i, s in enumerate(rescan_steps) if s.get("id") == UPLOAD), None)
if upload_at is None:
    err(f"no step '{UPLOAD}' in the job '{DATA_NEEDS}'; it uploads the decided actions for the job '{APPLY_JOB}' (Req 6.72, R6)")
else:
    upload = rescan_steps[upload_at]
    who = f"step '{UPLOAD}'"
    if not str(upload.get("uses") or "").startswith("actions/upload-artifact@"):
        err(f"{who} does not use actions/upload-artifact; the job '{APPLY_JOB}' downloads the decided actions as an artifact (Req 6.72, R6)")
    if (upload.get("with") or {}).get("name") != ACTIONS_NAME:
        err(f"{who} does not upload under name: {ACTIONS_NAME}, the artifact the job '{APPLY_JOB}' downloads (Req 6.72, R6)")
    cond = str(upload.get("if") or "")
    if UPLOAD_IF not in cond:
        what = "declares no if:" if not cond else f"has if: '{cond}'"
        err(f"{who} {what}, which does not name {UPLOAD_IF}; without a decision there is nothing to apply (Req 6.72, R6)")
    if not any(s is by_id[LIFECYCLE] for s in rescan_steps[:upload_at]):
        err(f"{who} does not come after step '{LIFECYCLE}' in the job '{DATA_NEEDS}'; before it there are no decided actions to upload (Req 6.72, R6)")
if not any(LOOKUP in l for l in run_lines(by_id[ENRICH])):
    err(f"step '{ENRICH}' does not run '{LOOKUP}'; the list the EPSS lookup asks is the one step '{FILL}' hands the reporter as {ASKED_ARG} (F18, R7)")
epss_lines = [l for l in run_lines(by_id[FILL]) if EPSS_ARG in l]
if not epss_lines:
    err(f"step '{FILL}' has no line setting {EPSS_ARG} together with {ASKED_ARG}; without the asked ids no EPSS cell of an open issue is filled in (F18, R7)")
for l in epss_lines:
    if ASKED_ARG not in l:
        err(f"step '{FILL}' sets {EPSS_ARG} without {ASKED_ARG} on the line '{l.strip()}'; the reporter fills in an EPSS cell only for an id the lookup asked, and that list is cves.txt (F18, R7)")
auth_lines = run_lines(by_id[AUTH])
auth_calls = [l for l in auth_lines if AUTH_SCRIPT in l]
if not auth_calls:
    err(f"step '{AUTH}' does not call {AUTH_SCRIPT}; the compat review-by dates are read from its records and its closing line (F58, Req 4.10, R10)")
for l in auth_calls:
    if AUTH_TEE not in l:
        err(f"step '{AUTH}' calls {AUTH_SCRIPT} in the command '{l.strip()}' without '{AUTH_TEE}'; the script's output is kept so the lapsed write can grep its closing line (F58, Req 4.10, R10)")
lapsed_writes = [l for l in auth_lines if re.search(r'(?<![A-Za-z_])lapsed=', l)]
if not lapsed_writes:
    err(f"step '{AUTH}' writes no lapsed= output; the summary reads it (F58, Req 4.10, R10)")
for l in lapsed_writes:
    if not ("grep" in l and "^check-authenticity: " in l and CLOSING in l and AUTH_TXT in l):
        err(f"step '{AUTH}' writes lapsed= in the command '{l.strip()}', which does not grep the script's closing line ('^check-authenticity: ... {CLOSING}(s)') in {AUTH_TXT}; written unguarded, a script that exited before its compat loop reads as 0 lapsed (F58, Req 4.10, R10)")
if not any("compat_unevaluated=" in l and UNEVAL_COUNT in l for l in auth_lines):
    err(f"step '{AUTH}' writes no compat_unevaluated= output counting the compat records not evaluated ({UNEVAL_COUNT}); a chart.yaml that does not parse would read as 0 lapsed (F58, Req 4.10, R10)")
summary_lines = run_lines(by_id[SUMMARY])
for l in summary_lines:
    if LAPSED_OUT in l and "||" in l:
        err(f"step '{SUMMARY}' names {LAPSED_OUT} with a fallback ('||') on the line '{l.strip()}'; an empty lapsed is a compat check not made, never 0 lapsed (F58, Req 4.10, R10)")
if not any(NOT_EVALUATED in l for l in summary_lines):
    err(f"step '{SUMMARY}' never prints '{NOT_EVALUATED}'; a compat check not made is said by name (F58, Req 4.10, R10)")
if not any(UNEVAL_OUT in l for l in summary_lines):
    err(f"step '{SUMMARY}' does not name {UNEVAL_OUT}; the charts whose compat review-by date was not evaluated are counted, never 0 lapsed (F58, Req 4.10, R10)")
# the summary is run, not read, twice, and judged on what it writes into
# GITHUB_STEP_SUMMARY, the file a runner shows as the run's summary (its
# stdout goes to the step log only, and is read for the marker and for the
# last line quoted when a run stops). With a record whose first line says a
# digest failed and whose last line is cut off: it reaches its end and one
# line of the file names that digest with NOT_REATTESTED and RECORD_CUT
# together. With a whole record of a re-attested, an unchanged and a skipped
# digest, as on an ordinary day: it reaches its end and the file claims
# neither. A run that does not reach its end is refused for that alone (R6,
# F71)
def ran_summary(holding):
    # what was run, for the messages; holding is what OUT held (R6, F71)
    return "its run block, run under bash in a temporary folder with each ${{ }} expression replaced by 0 and an OUT holding " + holding
def stopped(rc, out):
    # how a run of the summary did not reach its end (R6, F71)
    if rc is None:
        return f"it does not end {WITHIN}"
    last_out = (out.strip().splitlines() or [""])[-1]
    return f"it exits {rc} without reaching its end" + (f", its last line of output '{last_out}'" if last_out else "")
summary_names = sorted(env_names(SUMMARY) - {"OUT"})
rc, out, written = run_summary(by_id[SUMMARY], summary_names, SUMMARY_RECORD)
ended = rc == 0 and GUARD_MARKER in out.splitlines()
ran = ran_summary("a reattest.jsonl whose last line is cut off")
naming = [l for l in written.splitlines() if NOT_REATTESTED in l and SUMMARY_FAILED in l]
if not ended:
    err(f"step '{SUMMARY}' does not outlive a re-attestation record whose last line is cut off: {ran}, {stopped(rc, out)}; the re-attestation killed while writing leaves such a line, and a summary that stops there loses the status line and every section after it (F71, Req 6.63, R6)")
elif not naming:
    err(f"step '{SUMMARY}' does not name the digest whose failed line it read: {ran}, reaches its end, but no line in GITHUB_STEP_SUMMARY (the file a runner shows as the run's summary; what the step prints to stdout goes to the step log only, which the reader of the summary does not open) names '{SUMMARY_FAILED}' with '{NOT_REATTESTED}', although the record's first line says it failed; the summary names the digests from the record's failed lines, so the reader does not have to search the log of the re-attestation step for the one that failed (F71, Req 6.63, R6)")
elif not any(RECORD_CUT in l for l in naming):
    err(f"step '{SUMMARY}' names the digest whose failed line it read on a line that does not say the record could not be read whole: {ran}, reaches its end and writes '{naming[0].strip()}' into GITHUB_STEP_SUMMARY, which names '{SUMMARY_FAILED}' with '{NOT_REATTESTED}' but does not say '{RECORD_CUT}', although the read stopped before the record's end; the reader of the status line takes its list of digests for complete, while the line jq could not read may name another digest that failed (F71, Req 6.63, R6)")
rc, out, written = run_summary(by_id[SUMMARY], summary_names, SUMMARY_WHOLE_RECORD)
ran = ran_summary("a whole reattest.jsonl of three lines, a digest re-attested, a digest unchanged and a digest skipped for a missing scan report")
claimed = [l for l in written.splitlines() if NOT_REATTESTED in l or RECORD_CUT in l]
if rc != 0 or GUARD_MARKER not in out.splitlines():
    err(f"step '{SUMMARY}' does not reach its end on an ordinary day: {ran}, {stopped(rc, out)}; on a day no digest fails and the record is whole, a summary that stops loses the status line and every section after it (F71, Req 6.63, R6)")
elif claimed:
    err(f"step '{SUMMARY}' claims a failed digest or a record not read whole on an ordinary day: {ran}, reaches its end and writes '{claimed[0].strip()}' into GITHUB_STEP_SUMMARY, although no line of the record failed and the record is whole; the summary says '{NOT_REATTESTED}' only for a failed line, never for a digest unchanged or skipped, and '{RECORD_CUT}' only when jq fails on a line of the record, else on an ordinary day it tells the reader of a failed digest or a record not read whole that is not there, and the real ones no longer stand out (F71, Req 6.63, R6)")
# the issue lifecycle's decision is handed the record: every command of step
# lifecycle that calls LIFECYCLE_TOOL carries RECORD_ARG, and a step that
# calls it nowhere is refused; the command reads the record itself and
# refuses to run without it (R6, Req 6.54)
decide_lines = run_lines(by_id[LIFECYCLE])
decides = [l for l in decide_lines if LIFECYCLE_TOOL in l]
if not decides:
    err(f"step '{LIFECYCLE}' does not call {LIFECYCLE_TOOL}; the issue lifecycle is decided by the tested tool after the re-attestation, handed the record as {RECORD_ARG}, which it reads itself (Req 6.54, R6)")
for l in decides:
    if RECORD_ARG not in l:
        err(f"step '{LIFECYCLE}' calls {LIFECYCLE_TOOL} in the command '{l.strip()}' without {RECORD_ARG}; the command reads each digest's attestation from that record, the file step 'reattest' writes, and refuses to run without --reattest-record, so no close or reopen would ever be decided, while a record read from another file is one the day's re-attestation did not write (Req 6.54, R6)")
# the decision runs after the re-attestation: step lifecycle is among the
# steps after step reattest in the job that holds step reattest (R6, Req 6.54)
attest_steps = steps_of[REATTEST]
after_attest = attest_steps[next(i for i, s in enumerate(attest_steps) if s is by_id[REATTEST]) + 1:]
if not any(s is by_id[LIFECYCLE] for s in after_attest):
    err(f"step '{LIFECYCLE}' does not come after step '{REATTEST}' in the steps of the job that holds step '{REATTEST}'; the decision reads the record the day's re-attestation writes ({RECORD_ARG}), so placed before it, it reads the record left from the day before (or none, and the command refuses), and a close or a hold of the day rests on yesterday's attestation outcome (Req 6.54, R6)")
# the decision knows each issue's filing time: a command of step
# lifecycle_evidence lists the issues with a --json field list holding
# FILED_FIELD (R6, Req 6.54; track per-digest-lifecycle, FR-3)
listed = [f.strip("'\"").split(",") for l in run_lines(by_id[LIFECYCLE_EVIDENCE]) if ISSUE_LIST.search(l) for f in JSON_FIELDS.findall(l)]
if not any(FILED_FIELD in fields for fields in listed):
    err(f"step '{LIFECYCLE_EVIDENCE}' has no 'gh issue list' whose --json fields ask for {FILED_FIELD}, the filing time of each cve issue the decision reads; {LIFECYCLE_TOOL} counts an earlier attested scan report only when its vulnerability database was updated on or after the day the issue was filed, and gives an issue whose filing time is unknown no earlier report at all, so without {FILED_FIELD} no earlier report ever stands in and the issue is kept every day its re-attestation fails, silently (Req 6.54, R6)")
# each release switch is read by a plain assignment, whose exit code is the
# script's; a workflow without step switches has nothing to hold (R11, F47)
for l in run_lines(by_id.get(SWITCHES) or {}):
    if SWITCH_READ.fullmatch(l.strip()):
        continue
    for switch in SWITCH_CALL.findall(l):
        err(f"step '{SWITCHES}' reads the switch '{switch}' in the command '{l.strip()}', not as a plain assignment; there the exit code of scripts/release-policy.sh can be lost, so a malformed switch leaves the step green with an empty output; write '{switch.replace('-', '_')}=$(scripts/release-policy.sh . {switch})' on a line of its own, then echo the variable (F47, Req 7.7, R11)")
# the new cve issues are filed by the tested script, whose exit code the step
# keeps and ends with (R12, Req 6.76)
filing_lines = [l.strip() for l in run_lines(by_id[FILING]) if l.strip()]
if not any(FILING_CALL in l and l.endswith(FILING_KEPT) for l in filing_lines):
    err(f"step '{FILING}' has no command that calls '{FILING_CALL}' and ends '{FILING_KEPT}'; the new cve issues are filed by the tested script, and its exit code is kept until the counts are handed on (Req 6.76, R12)")
for l in filing_lines:
    rest = l[:-len(FILING_KEPT)] if FILING_CALL in l and l.endswith(FILING_KEPT) else l
    if "||" in rest:
        err(f"step '{FILING}' has a fallback ('||') in the command '{l}'; the one '||' of the step is the '{FILING_KEPT}' that ends the script's call, any other lets a failure pass for success (Req 6.76, R12)")
    for noun in FILING_OWN.findall(l):
        err(f"step '{FILING}' runs gh {noun} create itself in the command '{l}'; the labels and the issues are created by scripts/file-cve-issues.sh, which its suite runs and where one refused issue stops none of the others (Req 6.76, R12)")
last_line = filing_lines[-1] if filing_lines else ""
if last_line != APPLY_EXIT:
    err(f"step '{FILING}' ends with '{last_line}', without '{APPLY_EXIT}' as its last command; only that command makes the job red when an issue was not filed (Req 6.76, R12)")
# the scanner is asked before the decision, which reads its answers and runs
# whether or not it got them (R13, Req 6.78)
control = by_id.get(CONTROL)
plans, asks, control_lines = [], [], []
if control is None:
    err(f"no step with `id: {CONTROL}` in any job; it asks the scanner about the versions a close rests on before step '{LIFECYCLE}' decides, and without its answers every close on absence is held (Req 6.78, R13)")
else:
    job_steps = steps_of[LIFECYCLE]
    place = {s.get("id"): n for n, s in enumerate(job_steps)}
    if not (EARLIER in place and CONTROL in place and place[EARLIER] < place[CONTROL]):
        err(f"step '{CONTROL}' does not come after step '{EARLIER}' in the job of step '{LIFECYCLE}'; the documents to ask about are planned from the earlier attested reports that step reads (Req 6.78, R13)")
    if not (CONTROL in place and place[CONTROL] < place[LIFECYCLE]):
        err(f"step '{CONTROL}' does not come before step '{LIFECYCLE}' in the job of step '{LIFECYCLE}'; the decision reads the answers of the day, and finds none when they are asked for later (Req 6.78, R13)")
    control_lines = run_lines(control)
    plans = [i for i, l in enumerate(control_lines) if LIFECYCLE_TOOL in l and CONTROL_PLAN.search(l)]
    asks = [i for i, l in enumerate(control_lines) if CONTROL_SCRIPT in l]
    if not plans:
        err(f"step '{CONTROL}' has no call of {LIFECYCLE_TOOL} with --control-plan; that call writes the documents {CONTROL_SCRIPT} asks, and without it none is asked (Req 6.78, R13)")
    if not asks:
        err(f"step '{CONTROL}' does not call {CONTROL_SCRIPT}; it asks the scanner the documents the --control-plan call writes (Req 6.78, R13)")
    elif plans and asks[0] < plans[0]:
        err(f"step '{CONTROL}' calls {CONTROL_SCRIPT} before its call of {LIFECYCLE_TOOL} with --control-plan; the script then asks before the documents are written (Req 6.78, R13)")
    for i in asks:
        if "||" in control_lines[i]:
            err(f"step '{CONTROL}' calls {CONTROL_SCRIPT} with a fallback ('||') in the command '{control_lines[i].strip()}'; a check that got no answer makes the step red, it never reads green (Req 6.78, R13)")
for l in decides:
    given = CONTROL_DIR.findall(l)
    if len(given) != 1:
        err(f"step '{LIFECYCLE}' calls {LIFECYCLE_TOOL} in the command '{l.strip()}', which does not carry --control-dir exactly once; the scanner's answers are read from that folder, and without them every close on absence is held (Req 6.78, R13)")
        continue
    for i, pattern, what in [(i, CONTROL_DIR, "--control-plan call") for i in plans] + [(i, CONTROL_ASKS, f"call of {CONTROL_SCRIPT}") for i in asks]:
        if pattern.findall(control_lines[i]) != given:
            err(f"step '{LIFECYCLE}' reads the answers with --control-dir {given[0]}, which is not the directory of the {what} of step '{CONTROL}', the command '{control_lines[i].strip()}'; the documents, the answers and the decision share one folder, else every close on absence is held (Req 6.78, R13)")
cond = str(by_id[LIFECYCLE].get("if") or "")
if cond != CONTROL_IF:
    what = "declares no if:" if not cond else f"has if: '{cond}'"
    err(f"step '{LIFECYCLE}' {what}, which is not exactly '{CONTROL_IF}'; it runs also after a red step '{CONTROL}', to hold and name each close that got no answer and to decide the rest (Req 6.78, R13)")
# the record of the versions seen is handed over, written and carried (R14,
# Req 6.79)
if (by_id[LIFECYCLE].get("env") or {}).get("STORE") != STORE_ENV:
    err(f"step '{LIFECYCLE}' does not have 'STORE: {STORE_ENV}' under env:, exactly; the fetched record is handed over only when step '{STORE_READ}' says the fetch answered (Req 6.79, R14)")
first_decide = next((i for i, l in enumerate(decide_lines) if LIFECYCLE_TOOL in l), len(decide_lines))
if not any(l.strip() == SEEN_GUARD for l in decide_lines[:first_decide]):
    err(f"step '{LIFECYCLE}' has no line '{SEEN_GUARD}' before its call of {LIFECYCLE_TOOL}; --seen-previous is set by that line alone, since after a failed fetch there is no file, and no file reads as no record yet (Req 6.79, R14)")
for l in decide_lines:
    if SEEN_PREVIOUS.search(l) and l.strip() != SEEN_GUARD:
        err(f"step '{LIFECYCLE}' names --seen-previous in the command '{l.strip()}', outside its guard; the command takes it as {SEEN_ARGS} only (Req 6.79, R14)")
for l in decides:
    if l.count(SEEN_ARGS) != 1:
        err(f"step '{LIFECYCLE}' calls {LIFECYCLE_TOOL} in the command '{l.strip()}', which does not carry {SEEN_ARGS} exactly once; --seen-previous reaches the command through it, and without the record every close that needs it is held (Req 6.79, R14)")
    if SEEN_OUT_ARG not in l or len(re.findall(r'(?<!\S)--?seen-out(?=[\s=]|$)', l)) != 1:
        err(f"step '{LIFECYCLE}' calls {LIFECYCLE_TOOL} in the command '{l.strip()}', which does not carry {SEEN_OUT_ARG} exactly once; the commit holds the files of that folder only, so a record written elsewhere, or not at all, is lost (Req 6.79, R14)")
before_build = [l.strip() for l in (build_lines[:builds[0]] if builds else build_lines)]
if not any(before_build[i:i + len(SEEN_CARRY)] == SEEN_CARRY for i in range(len(before_build))):
    carry = " / ".join(SEEN_CARRY)
    err(f"step '{STATUS}' does not carry seen-versions.json: it lacks, before its call of {STATUS_TOOL}, the lines '{carry}'; on a day the decision wrote none, the commit would drop the record (Req 6.79, R14)")
if violations:
    print(f"lint-rescan-reads: {violations} violation(s)")
    sys.exit(1)
print(f"lint-rescan-reads: {len(READS)} read(s) of the cve issues go through {SCRIPT} with no fallback, {len(CONSUMERS)} consumer(s) are keyed on their read's success, the record of the failed scans is held (written by step '{SCAN}', read back by the job's last step through {CHECK}), the status issue is read by step '{STATUS_READ}' through {STATUS_SCRIPT} with no fallback, as the exact assignment after a 'set -e...' line, step '{STATUS}' keyed on its success and refusing a missing or empty re-attestation record by name (a line testing {RECORD_TEST}; the lines through the last such line, naming no variable but {', '.join(GUARD_NAMES)}, run under bash, exit non-zero with an '::error::' line naming reattest.jsonl without a record and with an empty one, and run to their end with a record of one line) before it calls {STATUS_TOOL} with {RECORD_ARG} (no other step calls it) and with {REMOVED_ARG}, written before the first call by the exact line '{REMOVED_WRITE}' after a 'set -e...' line with no 'set +e' between and named ({REMOVED_FILE}) by no other command of the step but the calls, step '{STATUS_READ}' hands the answer on in a file and step '{PUBLISH}' runs exactly '{PUBLISH_CALL}' with no gh call of its own, the status data is fetched from the status branch by step '{STORE_READ}' ('{STORE_FETCH}', if: {STORE_IF}) before step '{LIFECYCLE}', its word present or absent refused when it is another and handed on by step '{STATUS_READ}', the files handed to {STATUS_TOOL} with {PREVIOUS_DIR_ARG} and committed by the job '{DATA_JOB}' alone, which pushes with the deploy key {DATA_SECRET} of the environment {DATA_ENV}, named nowhere else, while no job has contents: write, the decided closes and reopens, their evidence written with {EVIDENCE_ARG}, are applied by the job '{APPLY_JOB}' alone, through {APPLY_SCRIPT} with the commit '{DATA_JOB}' made, step '{FILL}' hands the reporter the ids step '{ENRICH}' asked ({ASKED_ARG} beside {EPSS_ARG}), and step '{SCAN}' calls {COMPILE} with no fallback inside 'if ! ', reads the definition of a digest through {DEFINITION} as the exact command '{DEFINITION_CALL}' and hands it to {COMPILE} ({COMPILE_ARGS}) and {IMAGE_SCAN} ({SCAN_ARGS}), the workflow never names {OVERRIDE}, and step '{SUMMARY}' says '{NOT_EVALUATED}' for a compat check step '{AUTH}' did not finish or count (no fallback on {LAPSED_OUT}), and, run with a record whose last line is cut off, reaches its end and writes into GITHUB_STEP_SUMMARY a line naming {SUMMARY_FAILED}, the digest of the record's failed line, with '{NOT_REATTESTED}' and '{RECORD_CUT}', and, run with a whole record of a re-attested, an unchanged and a skipped digest, reaches its end writing neither there, and step '{LIFECYCLE}', after step '{REATTEST}' in its job, calls {LIFECYCLE_TOOL} with {RECORD_ARG}, and step '{LIFECYCLE_EVIDENCE}' lists the cve issues with {FILED_FIELD}, and a step '{SWITCHES}', where there is one, reads each release switch as a plain assignment, and step '{FILING}' files the new cve issues through {FILING_CALL}, its exit code kept and ending the step, with no gh create of its own, and step '{CONTROL}', after step '{EARLIER}' and before step '{LIFECYCLE}', plans with --control-plan and then calls {CONTROL_SCRIPT} with no fallback, on the folder step '{LIFECYCLE}' reads as --control-dir, whose if: is exactly '{CONTROL_IF}', and the record of the versions seen is handed to the decision only after a fetch that answered, written as {SEEN_OUT_ARG} and carried by step '{STATUS}' when none was written (R14)")
PY
