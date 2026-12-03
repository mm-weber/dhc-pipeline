#!/usr/bin/env bash
# check-pr-body.sh (no arguments; reads PR_BODY and PR_AUTHOR)
#
# Finding F28 (owner's disposition of 2026-11-28; Req 7.4): the pull request
# rules of docs/CONVENTIONS.md ("Pull requests") get a CI check for the two
# that are mechanical:
#   - the body opens with a '## TL;DR' heading: its first non-empty line,
#     level 2, CR line ends (the GitHub web form) and trailing blanks ignored;
#   - the body names a requirement id it serves, in the repository's forms:
#     a requirement as the requirements document numbers it ('Req 7.4',
#     'Req 1.16') or a review finding ('F28'). A review disposition (D1), a
#     task (task 14.2), an issue (#441) or a commit hash holding F and digits
#     (af28c1d) is not one.
# Each missing item is one '::error::check-pr-body: ...' line naming it, and
# the check exits 1. An empty body fails. Otherwise exit 0.
#
# Exempt: a pull request whose author is exactly 'renovate[bot]' (owner's
# decision for F28). renovate.json5 sets no prHeader or prBodyTemplate, so its
# pull requests carry Renovate's own body; they exit 0 with one notice line.
# A login that only looks like it ('renovate', 'Renovate[bot]', one with a
# blank) is checked like any other. The login comes from the event payload.
#
# The body comes from the environment only (validate.yml passes
# github.event.pull_request.body through env, never into run:), is read as
# data and never echoed: a '$(...)' or a backtick in it runs nothing. Any
# argument, or PR_BODY or PR_AUTHOR unset, is a usage error (exit 2).
set -euo pipefail

err() { printf '::error::check-pr-body: %s\n' "$1" >&2; }

if [ "$#" -ne 0 ]; then
  err "usage: PR_BODY=... PR_AUTHOR=... check-pr-body.sh (no arguments; the body is never read from argv)"
  exit 2
fi
if [ -z "${PR_BODY+set}" ]; then
  err "usage: PR_BODY is not set"
  exit 2
fi
if [ -z "${PR_AUTHOR+set}" ]; then
  err "usage: PR_AUTHOR is not set"
  exit 2
fi

if [ "$PR_AUTHOR" = 'renovate[bot]' ]; then
  printf '%s\n' "::notice::check-pr-body: renovate[bot] pull request, body not checked (CONVENTIONS Pull requests: bot PRs carry Renovate's own body)"
  exit 0
fi

# The first non-empty line, CR and surrounding blanks stripped.
first=''
while IFS= read -r line || [ -n "$line" ]; do
  line=${line%$'\r'}
  trimmed=${line#"${line%%[![:space:]]*}"}
  trimmed=${trimmed%"${trimmed##*[![:space:]]}"}
  if [ -n "$trimmed" ]; then first=$trimmed; break; fi
done <<<"$PR_BODY"

failed=0
if [ "$first" != '## TL;DR' ]; then
  err "the body does not open with a '## TL;DR' heading (its first non-empty line must be '## TL;DR'; docs/CONVENTIONS.md, Pull requests)"
  failed=1
fi
id_re='(^|[^[:alnum:]_])(Req [0-9]+\.[0-9]+|F[0-9]+)([^[:alnum:]_]|$)'
if ! [[ $PR_BODY =~ $id_re ]]; then
  err "the body names no requirement id (a requirement such as 'Req 7.4' or a review finding such as 'F28'; docs/CONVENTIONS.md, Pull requests)"
  failed=1
fi
exit "$failed"
