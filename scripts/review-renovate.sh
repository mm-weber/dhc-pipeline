#!/usr/bin/env bash
# review-renovate.sh <owner/repo> <number> <verdict file>
#
# Writes or withdraws the approving review of a Renovate pull request, as the
# verdict file says (Req 3.18, 3.19). The approving token is in APPROVE_TOKEN,
# the approving identity's login in APPROVE_LOGIN.
#
# The verdict file: {"verdict": "approve" or "not-admitted", "head": "<commit>",
# "reasons": [{"file", "line", "reason"}]}.
#
# Not written yet.
exit 0
