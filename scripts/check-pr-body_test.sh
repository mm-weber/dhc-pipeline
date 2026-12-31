#!/usr/bin/env bash
# Tests for scripts/check-pr-body.sh (finding F28, owner's disposition of
# 2026-11-28; docs/CONVENTIONS.md, "Pull requests"): a pull request's body
# opens with a '## TL;DR' heading (its first non-empty line) and names the
# requirement ids it serves, or validate fails naming what is missing.
#
# The check reads the body from PR_BODY and the author's login from
# PR_AUTHOR, never from its arguments; an argument, or either variable unset,
# is a usage error (exit 2). An empty body fails.
#
# No author is exempt (review 3.15, blocker 1): all 38 Renovate pull requests
# among the last 100 were opened by mm-weber, since Renovate ran with the
# owner's PAT until task 34.13, so a 'renovate[bot]' exemption never fired.
# Renovate bodies instead carry a '## TL;DR' header naming Req 3.2
# (renovate.json5 prHeader). PR_AUTHOR is still required, for the message only.
#
# Before both tests, HTML comments (one line or several), fenced code blocks
# and inline code spans are removed (review 3.15, blocker 2): an id or a
# TL;DR heading found only inside them does not count. So a body made from
# .github/PULL_REQUEST_TEMPLATE.md, whose comment holds 'e.g. "Req 3.2, Req
# 4.7"', names no id until the author writes one, and a comment above the
# heading does not hide it.
#
# The heading line is exactly '## TL;DR' once blanks and CR are trimmed on
# both sides: '## TL;DR: x' and '##TL;DR' are not it.
#
# One note may stand above the heading (owner's decision of 2026-12-08):
# Renovate's truncation note, which it puts above a body it cut for GitHub's
# size limit, in one of the two forms it writes: '> **Note:** This PR body was
# truncated due to platform limits.' (Renovate 42), or the line '> [!NOTE]' and
# directly under it '> This PR body was truncated due to platform limits.'
# (Renovate 45). As the first non-empty line or lines it is passed over, and
# the next non-empty line must be the heading. Each line is compared as a
# literal (a note that differs in a word, a mark or the case of a letter is
# another line), trimmed like the heading, and the note is passed over once:
# any other line above the heading fails, a second note included.
#
# The ids that count: a requirement as the requirements document numbers it,
# both numbers ('Req 7.4', 'Req 1.16'; 'Req 7' alone is not one) and a review
# finding ('F28': an uppercase F standing alone, n at least 1; xF28, F28a and
# F0 are not one). A review disposition (D1), a task number (task 14.2), an
# issue number (#441) or a commit hash that happens to hold F and digits
# (af28c1d) is not one.
#
# Fixtures: the bodies of #467 and #468 (the last two merged pull requests,
# read from the GitHub API on 2026-12-03) must pass as they are.
#
# The last cases read the real workflows and ruleset (review 3.15, point 4):
# the check runs in its own workflow, .github/workflows/pr-body.yml ('PR
# body'), on pull_request opened, edited, synchronize and reopened, with the
# body and the login passed through env and contents: read only, so a body
# edit re-runs this one job and not validate's three (9 to 15 minutes). The
# validate workflow no longer runs the check and its pull_request trigger
# takes GitHub's default types again, but still runs this suite; the main_sec
# ruleset requires 'PR body', eight checks in all.
# shellcheck disable=SC2016  # the injection payloads are single-quoted on purpose
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
CHECK="$HERE/check-pr-body.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
expect() { local name="$1" want="$2" rc="$3" out="$4"; shift 4
  if [ "$rc" -ne "$want" ]; then fail "$name" "exit=$rc, wanted $want" "$out"; return; fi
  local n; for n in "$@"; do grep -qF -- "$n" <<<"$out" || { fail "$name" "missing '$n'" "$out"; return; }; done
  pass "$name"; }
fresh() { SB=$(mktemp -d); }
run() { # body, author: the check run in the sandbox with exactly these two set
  OUT=$(cd "$SB" && env PR_BODY="$1" PR_AUTHOR="$2" timeout 30 "$CHECK" </dev/null 2>&1); RC=$?
}

BODY467=$(cat <<'BODY467'
## TL;DR

**What:** Renovate stops failing every GitHub Actions bump, the Go version waits three days like other bumps, and a GitHub Actions security alert can no longer go unseen. Cluster 3.13 of the requirements check: F12, F13, F14, your decisions of 2026-11-24.

**F12, by example**
- **Before:** #441 (`actions/checkout` v7.0.1) and #442 ran `refresh-definition.sh .github/workflows`, which fails ("no image.yaml"), and carried a failed `renovate/artifacts` status.
- **Now:** the refresh task runs only for files under `image/`. After the merge Renovate rebases #441 and #442 once `main` moves, and the new commits carry no failed status. The old "Artifact update problem" comment stays until someone deletes it (read in Renovate's code).

**F13, by example**
- **Before:** a bump of the `go` line in `test/go.mod` opened at once.
- **Now:** it waits three days like other third-party bumps.
- **Still exempt, with their reasons now written into Req 3.7:**
  - alert fixes (Req 3.14, speed wins);
  - the probe image and versioned runners (no release timestamp, so they would never update);
  - our own catalogue digests;
  - the build layer.
- **Guard:** a test pins exactly which sources wait, and fails if one is added or dropped silently.

**F14, by example**
- **Renovate's token:** after each Renovate run, `check-alert-read.sh` asks GitHub for the alerts with `RENOVATE_TOKEN`. A token rotated without "Dependabot alerts: read" now turns the run red. A rate limit is retried and named as one, not as a missing permission.
- **Actions alerts:** Renovate opens no fix for them. The daily rescan now files one issue per advisory, so an advisory on `actions/checkout` in six workflow files gives one issue listing all six. A failed read fails by name, never "no alerts".
- **Which token reads them:** the workflow token with `vulnerability-alerts: read`, which GitHub documents since 2026-04-23. **Not yet measured:** the first rescan after the merge is the measurement. If GitHub refuses, the step goes red naming the permission, and the fallback is one line (`RENOVATE_TOKEN`).
- **Tokens stay hidden:** both scripts pass the token on stdin, never in the process list.

**Review (read-only, mutation testing):** two medium findings, both fixed: duplicate issues per workflow file, and a wrong claim that the workflow token can't read alerts. Smaller test gaps closed.

**Verified:** every script suite, `managers.test.mjs` and the Renovate config validator (Renovate 41.173.1, the version validate pins) pass locally, and the workflow lints pass. **Not run:** any step on GitHub.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
BODY467
)
BODY468=$(cat <<'BODY468'
## TL;DR

**What:** every program CI runs is now pinned and checked, and the trust table names everything the catalogue depends on. This is cluster 3.14 of the requirements check: F29, F30 and F36, as you decided on 2026-11-28 and 2026-11-29.

**F29, the validator's npm tree**
- **Before:** `npm install renovate@41.173.1 json5@2.2.3` resolved about 830 packages fresh on every run.
- **Now:**
  - `test/renovate/package-lock.json` fixes every package and its sha512.
  - validate runs `npm ci`, then `npm audit signatures`.
  - Renovate keeps the lockfile current.
- **Guard:** lint-pins refuses `npm install`, `npx`, `yarn`, `pnpm`, and a signature check that cannot fail the job (for example `npm audit signatures || true`).

**F30, programs picked by action defaults**
- **BuildKit and binfmt:** pinned by digest. `moby/buildkit:v0.35.1@sha256:baf6…` and `tonistiigi/binfmt:qemu-v10.2.3@sha256:400a…` replace the moving `buildx-stable-1` and `latest` tags.
- **The Renovate bot image:** pinned as `41.173.1@sha256:e998…`. lint-pins fails if this version differs from the lockfile's renovate.
- **Go:** each go.mod has a `toolchain go1.26.11` (or `go1.25.14`) line. `setup-go` installs only the starter Go named by the `go` line, and the go command fetches the toolchain through the Go proxy, checked against the checksum database.
  - **Found on the way:** `setup-go` itself sets `GOTOOLCHAIN=local` for every later step (its `src/main.ts:190-195`). So each Go job sets `GOTOOLCHAIN` back right after it.
  - **Proof in CI:** a `go version` step fails unless it prints the pinned toolchain.
- **Renovate rules:** every new pin has one, with the usual three-day wait.
  - A Go release moves go.mod and the workflows in one PR.
  - A Renovate release moves the lockfile and the bot image in one PR.
  - The bot image's release date is read from Docker Hub (`renovate/renovate`, the same digest as ghcr for 41.173.1), because Renovate gets release dates only from Docker Hub.
- **Not covered:** govulncheck still runs on the runner's preinstalled Go. The documents say so, as before (F84).

**F36, the trust-boundary table**
- **New rows:** the KEV feed, the EPSS API, the Trivy and Grype databases, the Actions, images, install-tool tools, CI Python packages and the npm tree.
- **New lint:** `lint-trust-table.sh` collects every dependency from where it is declared and fails if one has no row.
  - **Example:** a new `uses: docker/foo-action@…` without a row turns validate red.
  - It already found two images nobody had listed: `registry:2` in build.yml and the curl probe image.

**Your action before merging:** apply the ruleset. The rescan tool's Go checks moved into their own job, so the required checks change from "go modules (e2e + rescan tool)" to "go module (e2e)" and "go module (rescan tool)".
- **Settings page:** Settings, Rules, Rulesets, `main_sec`, "Require status checks to pass".
- **Or by command:** `gh api -X PUT repos/mm-weber/dhc-pipeline/rulesets/20716271` with `.github/rulesets/main_sec.json`.
- Until then this PR waits on the old check name, which no longer reports.

**Review:** a read-only review with 45 mutants found two blockers. Both are fixed test-first:
- the `GOTOOLCHAIN=local` override;
- a Renovate rule that would have disabled the validator's own npm dependencies.

It also found evasion and parse gaps; all of them are closed.

**Not yet measured, first CI run:** `npm audit signatures` (blocked by the local firewall) and the Go toolchain switch.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
BODY468
)
# Renovate's default body (before renovate.json5 sets a prHeader)
RENOVATE=$(cat <<'RENOVATE'
This PR contains the following updates:

| Package | Change | Age | Confidence |
|---|---|---|---|
| [actions/checkout](https://github.com/actions/checkout) | `v7.0.0` -> `v7.0.1` | 3 days | high |

---

### Configuration

📅 **Schedule**: Branch creation - At any time (no schedule defined).
RENOVATE
)
# The opening of #411's body (kyverno 1.20.0, read from the GitHub API on
# 2026-12-08): Renovate's truncation note, a blank line, then the prHeader
BODY411_OPENING=$(cat <<'BODY411_OPENING'
> **Note:** This PR body was truncated due to platform limits.

## TL;DR

Dependency update by Renovate (Req 3.2): the table below names each update, its source and age.

This PR contains the following updates:

| Package | Update | Change |
|---|---|---|
| [kyverno/kyverno](https://redirect.github.com/kyverno/kyverno) | minor | `1.19.2` → `1.20.0` |
BODY411_OPENING
)

# 1, 2: the last two merged pull requests pass as they are
fresh; run "$BODY467" mm-weber
expect "the body of #467 passes" 0 "$RC" "$OUT"
fresh; run "$BODY468" mm-weber
expect "the body of #468 passes" 0 "$RC" "$OUT"

# 3: a requirement id alone counts, in the Req form
fresh; run $'## TL;DR\n\nThe frozen-definition check names the chart too (Req 1.16).' mm-weber
expect "a Req id alone passes" 0 "$RC" "$OUT"

# 4: a review finding id alone counts
fresh; run $'## TL;DR\n\nA PR-body check for the TL;DR, as decided for F28.' mm-weber
expect "a finding id alone passes" 0 "$RC" "$OUT"

# 5: blank lines before the heading are not the first non-empty line
fresh; run $'\n\n## TL;DR\n\nReq 7.4.' mm-weber
expect "leading blank lines before the heading pass" 0 "$RC" "$OUT"

# 6: a body as the GitHub web form writes it, lines ending in CRLF
fresh; run "$(printf '%s\n' "$BODY467" | sed 's/$/\r/')" mm-weber
expect "the body of #467 with CRLF line ends passes" 0 "$RC" "$OUT"

# 7: no TL;DR heading at all fails, naming it
fresh; run $'This pull request ships F28.\n\nReq 7.4.' mm-weber
expect "no TL;DR heading fails naming it" 1 "$RC" "$OUT" "::error::check-pr-body: " "TL;DR"

# 8: the heading below another first line fails: the body opens with it
fresh; run $'Cluster 3.15 of the requirements check.\n\n## TL;DR\n\nF28.' mm-weber
expect "a TL;DR heading that is not the first line fails" 1 "$RC" "$OUT" "::error::check-pr-body: " "TL;DR"

# 9: the heading is level 2
fresh; run $'# TL;DR\n\nF28.' mm-weber
expect "a level-1 TL;DR heading fails" 1 "$RC" "$OUT" "::error::check-pr-body: " "## TL;DR"

# 10: no requirement id fails, naming it
fresh; run $'## TL;DR\n\nTidies the README.' mm-weber
expect "no requirement id fails naming it" 1 "$RC" "$OUT" "::error::check-pr-body: " "requirement id"

# 11: a disposition, a task, an issue and a commit hash are not requirement ids
fresh; run $'## TL;DR\n\nAs decided in D1 for task 14.2, see #441, fixed in af28c1d.' mm-weber
expect "D1, task 14.2, #441 and af28c1d are not requirement ids" 1 "$RC" "$OUT" "::error::check-pr-body: " "requirement id"

# 12: both missing: both named
fresh; run 'Bumps a pin.' mm-weber
expect "both missing fails naming both" 1 "$RC" "$OUT" "TL;DR" "requirement id"
[ "$(grep -c '^::error::check-pr-body: ' <<<"$OUT")" -ge 2 ] && pass "both missing: one error line each" \
  || fail "both missing: one error line each" "$OUT"

# 13: an empty body fails
fresh; run '' mm-weber
expect "an empty body fails" 1 "$RC" "$OUT" "::error::check-pr-body: "

# 14: no author is exempt (review 3.15 blocker 1; replaces the renovate[bot]
# exemption cases): Renovate's default body fails for every login, the bot's
# own included, and prints no notice
for who in 'renovate[bot]' 'mm-weber' 'renovate' 'renovate-bot' 'Renovate[bot]' 'renovate[bot] ' ' renovate[bot]'; do
  fresh; run "$RENOVATE" "$who"
  expect "login '$who' with Renovate's default body fails" 1 "$RC" "$OUT" "::error::check-pr-body: " "TL;DR" "requirement id"
  grep -qF '::notice::' <<<"$OUT" && fail "login '$who' prints no notice" "$OUT" || pass "login '$who' prints no notice"
done
fresh; run '' 'renovate[bot]'
expect "renovate[bot] with an empty body fails" 1 "$RC" "$OUT" "::error::check-pr-body: "
# 14b: a Renovate body with the prHeader passes on its body, whoever opened it
RENOVATE_HEADED="## TL;DR"$'\n\n'"Dependency update by Renovate (Req 3.2)."$'\n\n'"$RENOVATE"
for who in 'mm-weber' 'renovate[bot]'; do
  fresh; run "$RENOVATE_HEADED" "$who"
  expect "login '$who' with Renovate's body under the prHeader passes" 0 "$RC" "$OUT"
done

# 14c: HTML comments, fenced code blocks and inline code spans do not count
# (review 3.15 blocker 2)
fresh; run $'## TL;DR\n\nTidies the README.\n\n<!-- Req 3.2 -->' mm-weber
expect "an id only inside a one-line HTML comment fails" 1 "$RC" "$OUT" "::error::check-pr-body: " "requirement id"
fresh; run $'## TL;DR\n\nTidies the README.\n\n<!-- Req IDs this PR serves,\n     e.g. "Req 3.2, Req 4.7". -->' mm-weber
expect "an id only inside a multi-line HTML comment fails" 1 "$RC" "$OUT" "::error::check-pr-body: " "requirement id"
fresh; run $'## TL;DR\n\nTidies the README.\n\n```\nsee F28\n```' mm-weber
expect "an id only inside a fenced code block fails" 1 "$RC" "$OUT" "::error::check-pr-body: " "requirement id"
fresh; run $'## TL;DR\n\nTidies the README, see `Req 7.4` and `F28`.' mm-weber
expect "an id only inside inline code spans fails" 1 "$RC" "$OUT" "::error::check-pr-body: " "requirement id"
fresh; run $'```\n## TL;DR\n```\n\nF28.' mm-weber
expect "a TL;DR heading only inside a fenced code block fails" 1 "$RC" "$OUT" "::error::check-pr-body: " "TL;DR"
fresh; run $'<!-- ## TL;DR -->\n\nF28.' mm-weber
expect "a TL;DR heading only inside an HTML comment fails" 1 "$RC" "$OUT" "::error::check-pr-body: " "TL;DR"
fresh; run $'<!-- One logical change per PR.\n     Bumps and charts do not mix. -->\n\n## TL;DR\n\n**What:** a check (F28)' mm-weber
expect "a multi-line comment above the heading is stripped and the body passes" 0 "$RC" "$OUT"
fresh; run $'<!-- note -->\r\n\r\n## TL;DR\r\n\r\nF28.\r\n' mm-weber
expect "a comment above the heading, CRLF line ends, passes" 0 "$RC" "$OUT"
fresh; run $'## TL;DR\n\nSee `af28c1d` and the block below (Req 7.4).\n\n```\nx\n```' mm-weber
expect "an id outside code and comments still counts" 0 "$RC" "$OUT"

# 14d: the heading line is exactly '## TL;DR' after trimming blanks and CR
fresh; run $'## TL;DR: ships F28\n\nF28.' mm-weber
expect "'## TL;DR: x' fails" 1 "$RC" "$OUT" "::error::check-pr-body: " "TL;DR"
fresh; run $'##TL;DR\n\nF28.' mm-weber
expect "'##TL;DR' fails" 1 "$RC" "$OUT" "::error::check-pr-body: " "TL;DR"
fresh; run $'  ## TL;DR \t\r\n\nF28.' mm-weber
expect "'## TL;DR' with blanks and CR around it passes" 0 "$RC" "$OUT"

# 14e: the id forms: both numbers of a Req, an F standing alone with n >= 1
for body in 'Req 7 alone.' 'see xF28.' 'see F28a.' 'see F0.' 'see f28.' 'Req 7. only'; do
  fresh; run "## TL;DR"$'\n\n'"$body" mm-weber
  expect "'$body' names no requirement id" 1 "$RC" "$OUT" "::error::check-pr-body: " "requirement id"
done
for body in '(F1)' 'F28.' 'Req 1.16,' 'F100'; do
  fresh; run "## TL;DR"$'\n\n'"$body" mm-weber
  expect "'$body' is a requirement id" 0 "$RC" "$OUT"
done

# 14f: the real pull request template opens with '## TL;DR'; a body made from
# it names no id until the author writes one, and passes once one is written
TEMPLATE="$ROOT/.github/PULL_REQUEST_TEMPLATE.md"
first_line=$(head -n 1 "$TEMPLATE" | tr -d '\r')
[ "$first_line" = '## TL;DR' ] && pass "the template's first line is '## TL;DR'" \
  || fail "the template's first line is '## TL;DR'" "it is: $first_line"
fresh; run "$(cat "$TEMPLATE")" mm-weber
expect "a body that is the bare template fails only on the id" 1 "$RC" "$OUT" "::error::check-pr-body: " "requirement id"
grep -qF "'## TL;DR' heading" <<<"$OUT" && fail "the bare template passes the heading test" "$OUT" \
  || pass "the bare template passes the heading test"
fresh; run "$(cat "$TEMPLATE")"$'\n\nServes Req 7.4.' mm-weber
expect "the template with an id written outside its comments passes" 0 "$RC" "$OUT"

# 14g: Renovate's truncation note above the heading is passed over (owner's
# decision of 2026-12-08). Renovate 42 (smartTruncate in its platform utils)
# puts this one line above a body it cut for GitHub's size limit; under
# Renovate 41 the same cut came without a note. The fixture is the opening of
# #411 as read from the GitHub API on 2026-12-08
fresh; run "$BODY411_OPENING" mm-weber
expect "the opening of #411, Renovate's truncation note above the heading, passes" 0 "$RC" "$OUT"

# 14h: only that literal line, once, as the first non-empty line, is passed
# over. The exception is for the one line Renovate writes: a line that only
# resembles it, a second note, and a note that is not the first non-empty
# line or not followed by the heading leave the body opening with something
# else than '## TL;DR'. Each opening below fails on the heading and on
# nothing else (the body names Req 7.4 under it): another quoted note; the
# note twice; the note with words after it, without its full stop, without
# the quote marker, without the bold markers, in other letter case, quoted
# twice; other text between the note and the heading; other text above the
# note; the note with no heading; the note above another heading
NOTE='> **Note:** This PR body was truncated due to platform limits.'
for opening in \
  $'> **Note:** This PR body was shortened.\n\n## TL;DR' \
  "$NOTE"$'\n\n'"$NOTE"$'\n\n## TL;DR' \
  "$NOTE"$' See the release notes.\n\n## TL;DR' \
  $'> **Note:** This PR body was truncated due to platform limits\n\n## TL;DR' \
  $'**Note:** This PR body was truncated due to platform limits.\n\n## TL;DR' \
  $'> Note: This PR body was truncated due to platform limits.\n\n## TL;DR' \
  $'> **NOTE:** this pr body was truncated due to platform limits.\n\n## TL;DR' \
  $'> > **Note:** This PR body was truncated due to platform limits.\n\n## TL;DR' \
  "$NOTE"$'\n\nBumps kyverno to 1.20.0.\n\n## TL;DR' \
  $'Bumps kyverno to 1.20.0.\n\n'"$NOTE"$'\n\n## TL;DR' \
  "$NOTE" \
  "$NOTE"$'\n\n## Summary'; do
  fresh; run "$opening"$'\n\nReq 7.4.' mm-weber
  shown=${opening//$'\n'/\\n} # the opening on one line, for the name
  expect "the opening '$shown' fails on the heading" 1 "$RC" "$OUT" "::error::check-pr-body: " "TL;DR"
  grep -qF 'requirement id' <<<"$OUT" && fail "the opening '$shown' passes the id test" "$OUT" \
    || pass "the opening '$shown' passes the id test"
done

# 14i: the note is trimmed like the heading, since it is found the same way,
# as the first non-empty line with CR and blanks stripped on both sides: the
# opening of #411 with CRLF line ends (as the GitHub web form writes a body,
# case 6), the note with blanks around it on its line, and the note with
# blank lines above it and several below it all pass
fresh; run "$(printf '%s\n' "$BODY411_OPENING" | sed 's/$/\r/')" mm-weber
expect "the opening of #411 with CRLF line ends passes" 0 "$RC" "$OUT"
fresh; run "  $NOTE"$' \t\n\n## TL;DR\n\nReq 7.4.' mm-weber
expect "the truncation note with blanks around it on its line passes" 0 "$RC" "$OUT"
fresh; run $'\n\n'"$NOTE"$'\n\n\n\n## TL;DR\n\nReq 7.4.' mm-weber
expect "blank lines above the truncation note and several below it pass" 0 "$RC" "$OUT"

# 14j: the note as Renovate 45 writes it (task 36.3), two lines of a GitHub
# note block, is passed over like the one line of Renovate 42, which stays:
# #528 and #637, open on 2026-12-31, carry that one. Both forms are held to
# the pinned Renovate by test/renovate/managers.test.mjs. The two lines stand
# directly under each other; CRLF, blanks and blank lines around them change
# nothing
NOTE45=$'> [!NOTE]\n> This PR body was truncated due to platform limits.'
BODY45="$NOTE45"$'\n\n## TL;DR\n\nDependency update by Renovate (Req 3.2).'
fresh; run "$BODY45" mm-weber
expect "Renovate 45's two-line truncation note above the heading passes" 0 "$RC" "$OUT"
fresh; run "$(printf '%s\n' "$BODY45" | sed 's/$/\r/')" mm-weber
expect "Renovate 45's note with CRLF line ends passes" 0 "$RC" "$OUT"
fresh; run $'\n\n  > [!NOTE] \t\n > This PR body was truncated due to platform limits. \n\n\n## TL;DR\n\nReq 7.4.' mm-weber
expect "Renovate 45's note with blanks and blank lines around it passes" 0 "$RC" "$OUT"

# 14k: and nothing that resembles it: another text in the note block, the
# block's first or second line alone, a blank line between the two, a third
# line, another kind of block, either note after the other, no heading
for opening in \
  $'> [!NOTE]\n> This PR body was shortened.\n\n## TL;DR' \
  $'> [!NOTE]\n\n## TL;DR' \
  $'> [!NOTE]\n## TL;DR' \
  $'> This PR body was truncated due to platform limits.\n\n## TL;DR' \
  $'> [!NOTE]\n\n> This PR body was truncated due to platform limits.\n\n## TL;DR' \
  "$NOTE45"$'\n> See the release notes.\n\n## TL;DR' \
  $'> [!WARNING]\n> This PR body was truncated due to platform limits.\n\n## TL;DR' \
  "$NOTE45"$'\n\n'"$NOTE45"$'\n\n## TL;DR' \
  "$NOTE45"$'\n\n'"$NOTE"$'\n\n## TL;DR' \
  "$NOTE"$'\n\n'"$NOTE45"$'\n\n## TL;DR' \
  "$NOTE45" \
  "$NOTE45"$'\n\n## Summary'; do
  fresh; run "$opening"$'\n\nReq 7.4.' mm-weber
  shown=${opening//$'\n'/\\n}
  expect "the opening '$shown' fails on the heading" 1 "$RC" "$OUT" "::error::check-pr-body: " "TL;DR"
done

# 15, 16: the body is inert: command substitution, backticks and expansions
# in it run nothing, in a passing body and in a failing one
fresh; run '## TL;DR'$'\n\n''F28 $(touch '"$SB"'/pwned) `touch '"$SB"'/pwned2` ${HOME} $((1+1))' mm-weber
expect "a passing body with \$( ) and backticks" 0 "$RC" "$OUT"
[ ! -e "$SB/pwned" ] && [ ! -e "$SB/pwned2" ] && pass "a passing body runs nothing" || fail "a passing body runs nothing" "$(ls "$SB")"
fresh; run 'Opens with $(touch '"$SB"'/pwned) and `touch '"$SB"'/pwned2`; no heading, no id.' mm-weber
expect "a failing body with \$( ) and backticks" 1 "$RC" "$OUT" "::error::check-pr-body: "
[ ! -e "$SB/pwned" ] && [ ! -e "$SB/pwned2" ] && pass "a failing body runs nothing" || fail "a failing body runs nothing" "$(ls "$SB")"
fresh; run '$(touch '"$SB"'/pwned)'$'\n''## TL;DR' mm-weber
expect "a body whose first line is a command substitution" 1 "$RC" "$OUT" "TL;DR"
[ ! -e "$SB/pwned" ] && pass "a command substitution on the first line runs nothing" || fail "a command substitution on the first line runs nothing" "$(ls "$SB")"

# 17: usage errors exit 2: the body never comes from argv, both variables are required
fresh
OUT=$(cd "$SB" && env PR_BODY=$'## TL;DR\n\nF28.' PR_AUTHOR=mm-weber timeout 30 "$CHECK" $'## TL;DR\n\nF28.' </dev/null 2>&1); RC=$?
expect "an argument is a usage error" 2 "$RC" "$OUT"
OUT=$(cd "$SB" && env -u PR_BODY PR_AUTHOR=mm-weber timeout 30 "$CHECK" </dev/null 2>&1); RC=$?
expect "PR_BODY unset is a usage error" 2 "$RC" "$OUT" "PR_BODY"
OUT=$(cd "$SB" && env -u PR_AUTHOR PR_BODY=$'## TL;DR\n\nF28.' timeout 30 "$CHECK" </dev/null 2>&1); RC=$?
expect "PR_AUTHOR unset is a usage error" 2 "$RC" "$OUT" "PR_AUTHOR"

# 18: the real validate.yml no longer runs the check, takes GitHub's default
# pull_request types again (no 'edited'), and still runs this suite (replaces
# the case that pinned the step in the conventions job and the 'edited' type)
OUT=$(python3 - "$ROOT/.github/workflows/validate.yml" <<'PY' 2>&1
import sys, yaml
wf = yaml.safe_load(open(sys.argv[1]))
on = wf.get("on", wf.get(True)) or {}
bad = []
if "pull_request" not in on:
    bad.append("validate.yml has no pull_request trigger")
pr = on.get("pull_request") or {}
if "types" in pr:
    bad.append(f"validate.yml's pull_request lists types {pr.get('types')!r}: an edited body would re-run all of validate, want GitHub's defaults (no types: list)")
steps = [s for j in (wf.get("jobs") or {}).values() for s in (j.get("steps") or [])]
runs = [s for s in steps if "scripts/check-pr-body.sh" in str(s.get("run", ""))]
if runs:
    bad.append(f"{len(runs)} step(s) of validate.yml run scripts/check-pr-body.sh, want 0 (it moved to pr-body.yml)")
if not any(str(s.get("run", "")).strip() == "scripts/check-pr-body_test.sh" for s in steps):
    bad.append("no step of validate.yml runs scripts/check-pr-body_test.sh")
for b in bad:
    print(b)
sys.exit(1 if bad else 0)
PY
); RC=$?
expect "validate.yml runs no check-pr-body.sh, lists no pull_request types, runs this suite" 0 "$RC" "$OUT"

# 19: the real pr-body.yml: its own workflow and job 'PR body', on the four
# pull_request types only, contents: read only, a pinned checkout without
# persisted credentials, and the check with body and login through env
OUT=$(python3 - "$ROOT/.github/workflows/pr-body.yml" "$ROOT/.github/workflows/validate.yml" <<'PY' 2>&1
import os, re, sys, yaml
if not os.path.isfile(sys.argv[1]):
    print(f"{sys.argv[1]} does not exist"); sys.exit(1)
wf = yaml.safe_load(open(sys.argv[1])) or {}
val = yaml.safe_load(open(sys.argv[2]))
bad = []
if wf.get("name") != "PR body":
    bad.append(f"the workflow's name is {wf.get('name')!r}, want 'PR body'")
on = wf.get("on", wf.get(True)) or {}
if not isinstance(on, dict) or set(on) != {"pull_request"}:
    bad.append(f"the workflow's triggers are {sorted(on) if isinstance(on, dict) else on!r}, want pull_request only")
else:
    pr = on.get("pull_request") or {}
    types = pr.get("types") or []
    if sorted(types) != sorted(["opened", "edited", "synchronize", "reopened"]):
        bad.append(f"pull_request types are {types!r}, want exactly opened, edited, synchronize, reopened")
if wf.get("permissions") != {"contents": "read"}:
    bad.append(f"the workflow's permissions are {wf.get('permissions')!r}, want contents: read only")
jobs = wf.get("jobs") or {}
if len(jobs) != 1:
    bad.append(f"{len(jobs)} job(s), want 1")
for jid, job in jobs.items():
    if job.get("name") != "PR body":
        bad.append(f"job {jid}'s name is {job.get('name')!r}, want 'PR body' (the required check)")
    if "permissions" in job and job.get("permissions") != {"contents": "read"}:
        bad.append(f"job {jid} widens permissions to {job.get('permissions')!r}")
    steps = job.get("steps") or []
    want_co = next(s["uses"] for s in val["jobs"]["conventions"]["steps"] if str(s.get("uses", "")).startswith("actions/checkout@"))
    co = [k for k, s in enumerate(steps) if str(s.get("uses", "")).startswith("actions/checkout@")]
    if len(co) != 1:
        bad.append(f"{len(co)} checkout step(s) in job {jid}, want 1")
    else:
        s = steps[co[0]]
        if s.get("uses") != want_co or not re.fullmatch(r"actions/checkout@[0-9a-f]{40}", str(s.get("uses"))):
            bad.append(f"checkout is {s.get('uses')!r}, want {want_co!r} as validate.yml pins it")
        if (s.get("with") or {}).get("persist-credentials") is not False:
            bad.append("the checkout does not set persist-credentials: false")
    runs = [k for k, s in enumerate(steps) if "scripts/check-pr-body.sh" in str(s.get("run", ""))]
    if len(runs) != 1:
        bad.append(f"{len(runs)} step(s) of job {jid} run scripts/check-pr-body.sh, want 1")
    else:
        s = steps[runs[0]]
        if co and runs[0] < co[0]:
            bad.append("the check runs before the checkout")
        env = s.get("env") or {}
        if str(env.get("PR_BODY", "")).replace(" ", "") != "${{github.event.pull_request.body}}":
            bad.append(f"PR_BODY is {env.get('PR_BODY')!r}")
        if str(env.get("PR_AUTHOR", "")).replace(" ", "") != "${{github.event.pull_request.user.login}}":
            bad.append(f"PR_AUTHOR is {env.get('PR_AUTHOR')!r}")
        if "${{" in str(s.get("run", "")):
            bad.append("the step's run: interpolates an expression")
for b in bad:
    print(b)
sys.exit(1 if bad else 0)
PY
); RC=$?
expect "pr-body.yml runs the check alone, on the four pull_request types, contents: read, env only" 0 "$RC" "$OUT"

# 20: the real main_sec ruleset requires 'PR body', eight checks in all
OUT=$(python3 - "$ROOT/.github/rulesets/main_sec.json" <<'PY' 2>&1
import json, sys
rs = json.load(open(sys.argv[1]))
got = [c.get("context") for r in rs.get("rules", []) if r.get("type") == "required_status_checks"
       for c in (r.get("parameters") or {}).get("required_status_checks", [])]
want = ["yamllint, pin lint, policy tests", "go module (e2e)", "go module (rescan tool)",
        "one image gate", "render + policy gate", "e2e gate", "build gate", "PR body"]
if sorted(got) != sorted(want):
    print(f"required checks are {got!r}, want the eight {want!r}"); sys.exit(1)
PY
); RC=$?
expect "the main_sec ruleset requires 'PR body', eight checks in all" 0 "$RC" "$OUT"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all check-pr-body tests passed"
