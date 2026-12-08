#!/usr/bin/env bash
# check-pr-body.sh (no arguments; reads PR_BODY and PR_AUTHOR)
#
# Finding F28 (owner's disposition of 2026-11-28; Req 7.4): the pull request
# rules of docs/CONVENTIONS.md ("Pull requests") get a CI check for the two
# that are mechanical:
#   - the body opens with a '## TL;DR' heading: its first non-empty line, or
#     the next one when the first is Renovate's truncation note (below), is
#     exactly '## TL;DR' once blanks and CR (the GitHub web form) are trimmed
#     on both sides ('## TL;DR: x', '##TL;DR' and '# TL;DR' are not it);
#   - the body names a requirement id it serves, in the repository's forms:
#     a requirement as the requirements document numbers it, both numbers
#     ('Req 7.4', 'Req 1.16'; 'Req 7' alone is not one), or a review finding,
#     an uppercase F standing alone with n at least 1 ('F28'; xF28, F28a, F0
#     are not one). A review disposition (D1), a task (task 14.2), an issue
#     (#441) or a commit hash holding F and digits (af28c1d) is not one.
# Before both tests, HTML comments (<!-- ... -->, one line or several; one
# left open runs to the end), fenced code blocks (``` or ~~~, one left open
# runs to the end) and inline code spans are removed (review 3.15, blocker 2):
# an id or a heading only inside them does not count. So a body made from
# .github/PULL_REQUEST_TEMPLATE.md names no id until the author writes one
# outside its comments, and a comment above the heading does not hide it.
# Each missing item is one '::error::check-pr-body: ...' line naming it, and
# the check exits 1. An empty body fails. Otherwise exit 0.
#
# One line may stand above the heading (owner's decision of 2026-12-08):
# Renovate's truncation note, exactly
#   > **Note:** This PR body was truncated due to platform limits.
# Renovate 42 (smartTruncate) puts it above a body it cut for GitHub's size
# limit, so such a body opens with the note and not with the prHeader. When
# the first non-empty line, trimmed like the heading, is that line, it is
# passed over and the next non-empty line must be the heading. The line is
# compared as a literal, so no other text above the heading is passed over,
# and it is passed over once: a second note line is not the heading.
#
# No author is exempt (review 3.15, blocker 1): Renovate runs with the
# owner's PAT (RENOVATE_TOKEN), so its pull requests are opened by mm-weber
# and an exemption for 'renovate[bot]' never fired. Renovate bodies carry a
# '## TL;DR' header naming Req 3.2 (renovate.json5 prHeader) and are checked
# like any other. PR_AUTHOR is still required, and used only in the messages.
#
# The body comes from the environment only (.github/workflows/pr-body.yml
# passes github.event.pull_request.body through env, never into run:; its job
# 'PR body' is a required check), is read as
# data (by python3 from its environment, as bytes) and never echoed: a
# '$(...)' or a backtick in it runs nothing. Any argument, or PR_BODY or
# PR_AUTHOR unset, is a usage error (exit 2).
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

# The body with HTML comments, fenced code blocks and inline code spans
# removed. Fences go first (line by line, as CommonMark opens and closes
# them), then comments and code spans in one left-to-right pass.
body=$(python3 -I - <<'PY'
import os, re, sys
lines = os.environb.get(b"PR_BODY", b"").split(b"\n")
kept, fence = [], None
for line in lines:
    bare = line.rstrip(b"\r")
    if fence is None:
        m = re.match(rb"^ {0,3}(`{3,}|~{3,})", bare)
        if m and not (m.group(1)[:1] == b"`" and b"`" in bare[m.end():]):
            fence = m.group(1)
            continue
        kept.append(line)
    else:
        m = re.match(rb"^ {0,3}(`{3,}|~{3,})[ \t]*$", bare)
        if m and m.group(1)[:1] == fence[:1] and len(m.group(1)) >= len(fence):
            fence = None
text = b"\n".join(kept)
text = re.sub(rb"<!--.*?(?:-->|\Z)|(`+)(?!`).*?(?<!`)\1(?!`)", b"", text, flags=re.S)
sys.stdout.buffer.write(text)
PY
)

# The first non-empty line, CR and surrounding blanks stripped. Renovate's
# truncation note as that line is passed over, once, and the next non-empty
# line is taken (a literal comparison, no pattern).
note='> **Note:** This PR body was truncated due to platform limits.'
first='' passed=0
while IFS= read -r line || [ -n "$line" ]; do
  line=${line%$'\r'}
  trimmed=${line#"${line%%[![:space:]]*}"}
  trimmed=${trimmed%"${trimmed##*[![:space:]]}"}
  if [ "$passed" -eq 0 ] && [ "$trimmed" = "$note" ]; then passed=1; continue; fi
  if [ -n "$trimmed" ]; then first=$trimmed; break; fi
done <<<"$body"

failed=0
if [ "$first" != '## TL;DR' ]; then
  err "the body does not open with a '## TL;DR' heading (its first non-empty line must be '## TL;DR', only Renovate's truncation note may stand above it; docs/CONVENTIONS.md, Pull requests)"
  failed=1
fi
id_re='(^|[^[:alnum:]_])(Req [0-9]+\.[0-9]+|F[1-9][0-9]*)([^[:alnum:]_]|$)'
if ! [[ $body =~ $id_re ]]; then
  err "the body names no requirement id (a requirement such as 'Req 7.4' or a review finding such as 'F28'; docs/CONVENTIONS.md, Pull requests)"
  failed=1
fi
exit "$failed"
