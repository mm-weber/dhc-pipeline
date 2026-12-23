#!/usr/bin/env bash
# lifecycle-apply.sh <dir> <commit>
#
# Applies what the issue lifecycle decided (Req 6.52, 6.53, 6.56, 6.57,
# 6.72): creates the declared labels, then closes, reopens and relabels
# issues with gh, then prints the issues it kept open. It decides nothing
# itself. Tested with a stub gh (scripts/lifecycle-apply_test.sh).
#
# Arguments:
#   <dir>     holds actions.json (cmd/rescan-lifecycle) and labels.json
#             (scripts/triage-policy.sh resolved-labels); each comment is
#             also written there, as comment-<number>.md;
#   <commit>  the full sha of the status branch commit that holds the
#             evidence files.
#
# Before gh is asked: exactly two arguments, neither empty (else exit 2), and
# both files hold the JSON expected (else exit 1). A gh call on an issue that
# fails ends the run with gh's exit code and prints no counts; a label that
# cannot be created does not.
#
# Output: closed=N, reopened=N and relabelled=N on stdout, once everything is
# applied (the caller appends stdout to GITHUB_OUTPUT). Everything else
# (progress, kept issues, ::error:: lines) goes to stderr. gh reads its token
# from the environment (GH_TOKEN) only.
set -euo pipefail

usage="usage: lifecycle-apply.sh <dir> <commit>"
if [ $# -ne 2 ] || [ -z "$1" ] || [ -z "$2" ]; then echo "::error::lifecycle-apply: $usage" >&2; exit 2; fi
# <commit> is only checked for being given; nothing uses it yet.
dir=$1
actions="$dir/actions.json" labels="$dir/labels.json"
die() { echo "::error::lifecycle-apply: $1" >&2; exit 1; }

jq -e '[.close, .reopen, .relabel, .kept] | all(type == "array")' "$actions" > /dev/null 2>&1 \
  || die "the decided actions ${actions} cannot be read (close, reopen, relabel and kept must be lists); nothing applied"
jq -e 'type == "object"' "$labels" > /dev/null 2>&1 \
  || die "the declared labels ${labels} cannot be read; nothing applied"

# The labels exist before use, as the policy file declares them (Req 6.56).
# One that exists already makes gh fail, which is fine.
jq -r 'to_entries[] | "\(.value.name)\t\(.value.color)\t\(.value.description)"' "$labels" \
  | while IFS=$'\t' read -r name color desc; do
      gh label create "$name" --color "$color" --description "$desc" > /dev/null 2>&1 || true
    done

closed=0 reopened=0 relabelled=0
# Order: the state change first, the label second, so a failure in between
# never leaves an open issue wearing a resolved label; a closed issue without
# its label is repaired by the comment's "Label:" line and by the next run's
# relabel pass. A reopen sheds its label first, for the same reason.
while read -r action; do
  number=$(jq -r '.number' <<<"$action"); label=$(jq -r '.label' <<<"$action")
  jq -r '.comment' <<<"$action" > "$dir/comment-${number}.md"
  echo "closing #${number} as ${label}" >&2
  gh issue close "$number" --comment "$(cat "$dir/comment-${number}.md")" > /dev/null
  remove=$(jq -r '(.remove_labels // []) | join(",")' <<<"$action")
  [ -z "$remove" ] || gh issue edit "$number" --remove-label "$remove" > /dev/null
  gh issue edit "$number" --add-label "$label" > /dev/null
  closed=$((closed + 1))
done < <(jq -c '.close[]' "$actions")
while read -r action; do
  number=$(jq -r '.number' <<<"$action")
  jq -r '.comment' <<<"$action" > "$dir/comment-${number}.md"
  echo "reopening #${number}" >&2
  remove=$(jq -r '(.remove_labels // []) | join(",")' <<<"$action")
  [ -z "$remove" ] || gh issue edit "$number" --remove-label "$remove" > /dev/null
  gh issue reopen "$number" --comment "$(cat "$dir/comment-${number}.md")" > /dev/null
  reopened=$((reopened + 1))
done < <(jq -c '.reopen[]' "$actions")
while read -r action; do
  number=$(jq -r '.number' <<<"$action")
  remove=$(jq -r '(.remove_labels // []) | join(",")' <<<"$action")
  echo "open #${number} sheds ${remove}: $(jq -r '.reason' <<<"$action")" >&2
  [ -z "$remove" ] || gh issue edit "$number" --remove-label "$remove" > /dev/null
  relabelled=$((relabelled + 1))
done < <(jq -c '.relabel[]' "$actions")
jq -r '.kept[] | "kept open #\(.number) \(.id): \(.reason)"' "$actions" >&2

echo "closed=${closed}"
echo "reopened=${reopened}"
echo "relabelled=${relabelled}"
