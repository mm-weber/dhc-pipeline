#!/usr/bin/env bash
# lifecycle-apply.sh <dir> <commit>
#
# Applies what the issue lifecycle decided (Req 6.52, 6.53, 6.56, 6.57,
# 6.72): prints the issues it kept open, creates the declared labels, then
# closes, reopens and relabels issues with gh. It decides nothing itself.
# Tested with a stub gh (scripts/lifecycle-apply_test.sh).
#
# Arguments:
#   <dir>     holds actions.json (cmd/rescan-lifecycle) and labels.json
#             (scripts/triage-policy.sh resolved-labels); each comment is
#             also written there, as comment-<number>.md. Each close and
#             reopen names its evidence file: evidence_file {path, sha256};
#   <commit>  the full sha of the status branch commit that holds the
#             evidence files, 40 lowercase hex characters; empty when the
#             status data was not committed.
#
# Each close and reopen comment is the decided comment, a blank line and a link
# to the evidence file at <commit>, with its checksum (Req 6.72).
#
# With an empty <commit> there is nothing to link, so nothing is applied and gh
# is not called, not even for labels: each decided close, reopen and relabel is
# named in an ::error:: line, the kept issues are printed, the counts are 0, and
# the run ends with exit 1, or 0 when nothing was decided.
#
# Before gh is asked: exactly two arguments, <dir> not empty, and <commit> empty
# or a full sha (else exit 2); GITHUB_SERVER_URL and GITHUB_REPOSITORY, which
# name the link's URL (the runner sets both), are set, and both files hold the
# JSON expected (else exit 1; with an empty <commit> labels.json is not read).
# A close or reopen without its evidence file's path or checksum is refused
# before gh is asked about that issue. A refused issue, or one a gh call fails
# on, is named in an ::error:: line, the other issues are still applied, and the
# run ends with exit 1. A label that cannot be created is not an error.
#
# Output: closed=N, reopened=N and relabelled=N on stdout, once every issue was
# tried or named; only issues applied whole are counted, also when the run
# exits 1 (the caller appends stdout to GITHUB_OUTPUT). Everything else
# (progress, kept issues, ::error:: lines) goes to stderr. gh reads its token
# from the environment (GH_TOKEN) only.
set -euo pipefail

usage="usage: lifecycle-apply.sh <dir> <commit>"
if [ $# -ne 2 ] || [ -z "$1" ]; then echo "::error::lifecycle-apply: $usage" >&2; exit 2; fi
dir=$1 commit=$2
if [ -n "$commit" ] && ! [[ $commit =~ ^[0-9a-f]{40}$ ]]; then
  echo "::error::lifecycle-apply: the commit '${commit}' is not a full sha (40 lowercase hex characters); nothing applied" >&2; exit 2
fi
actions="$dir/actions.json" labels="$dir/labels.json"
die() { echo "::error::lifecycle-apply: $1" >&2; exit 1; }
[ -n "${GITHUB_SERVER_URL:-}" ] && [ -n "${GITHUB_REPOSITORY:-}" ] \
  || die "GITHUB_SERVER_URL and GITHUB_REPOSITORY must both be set (they name the evidence link's URL); nothing applied"

jq -e '[.close, .reopen, .relabel, .kept] | all(type == "array")' "$actions" > /dev/null 2>&1 \
  || die "the decided actions ${actions} cannot be read (close, reopen, relabel and kept must be lists); nothing applied"
jq -r '.kept[] | "kept open #\(.number) \(.id): \(.reason)"' "$actions" >&2

# Without the commit no comment could link its evidence (Req 6.72).
if [ -z "$commit" ]; then
  undone=$(jq -r '(.close[] | .do = "close"), (.reopen[] | .do = "reopen"), (.relabel[] | .do = "relabel")
    | "::error::lifecycle-apply: #\(.number): the \(.do) of \(.id) is not applied: its evidence was not committed; the next run decides again"' "$actions")
  printf 'closed=0\nreopened=0\nrelabelled=0\n'
  [ -n "$undone" ] || exit 0
  echo "$undone" >&2; exit 1
fi

jq -e 'type == "object"' "$labels" > /dev/null 2>&1 \
  || die "the declared labels ${labels} cannot be read; nothing applied"

# The labels exist before use, as the policy file declares them (Req 6.56).
# One that exists already makes gh fail, which is fine.
jq -r 'to_entries[] | "\(.value.name)\t\(.value.color)\t\(.value.description)"' "$labels" \
  | while IFS=$'\t' read -r name color desc; do
      gh label create "$name" --color "$color" --description "$desc" > /dev/null 2>&1 || true
    done

closed=0 reopened=0 relabelled=0 rc=0
# Names an issue and what failed on it; the run goes on and ends with exit 1.
failed() { echo "::error::lifecycle-apply: #$1: $2" >&2; rc=1; }
# edit_labels <number> <--add-label|--remove-label> <labels>: no labels, no call.
# Callers test the result, which switches set -e off in here.
edit_labels() {
  [ -n "$3" ] || return 0
  gh issue edit "$1" "$2" "$3" > /dev/null || { failed "$1" "gh issue edit $2 $3 failed"; return 1; }
}
# write_comment <number> <action>: comment-<number>.md, the decided comment and
# the link to its evidence file. $(...) drops the comment's last newline, so one
# blank line follows either way. Callers test the result, as above.
write_comment() {
  local comment path sha256
  path=$(jq -r '.evidence_file.path // ""' <<<"$2"); sha256=$(jq -r '.evidence_file.sha256 // ""' <<<"$2")
  [ -n "$path" ] && [ -n "$sha256" ] \
    || { failed "$1" "its evidence file has no path or no sha256; the issue is not touched"; return 1; }
  comment=$(jq -r '.comment' <<<"$2")
  # shellcheck disable=SC2016  # Markdown backticks, not shell expansion
  printf '%s\n\nWhole evidence: [%s](%s), SHA-256 `%s`\n' "$comment" "$path" \
    "${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}/blob/${commit}/${path}" "$sha256" > "$dir/comment-$1.md" \
    || { failed "$1" "its comment cannot be written; the issue is not touched"; return 1; }
}
# Order: the state change first, the label second, so a failure in between
# never leaves an open issue wearing a resolved label. A closed issue left
# without its label is named, and no later run repairs it (the relabel pass is
# for open issues): the comment's "Label:" line says which one to set by hand.
# A reopen sheds its label first, so an open issue never wears one.
while read -r action; do
  number=$(jq -r '.number' <<<"$action"); label=$(jq -r '.label' <<<"$action")
  write_comment "$number" "$action" || continue
  echo "closing #${number} as ${label}" >&2
  gh issue close "$number" --comment "$(cat "$dir/comment-${number}.md")" > /dev/null \
    || { failed "$number" "gh issue close failed; its labels are not touched"; continue; }
  remove=$(jq -r '(.remove_labels // []) | join(",")' <<<"$action")
  # The new label is added even when the old one stays.
  whole=1
  edit_labels "$number" --remove-label "$remove" || whole=0
  edit_labels "$number" --add-label "$label" || whole=0
  closed=$((closed + whole))
done < <(jq -c '.close[]' "$actions")
while read -r action; do
  number=$(jq -r '.number' <<<"$action")
  write_comment "$number" "$action" || continue
  echo "reopening #${number}" >&2
  remove=$(jq -r '(.remove_labels // []) | join(",")' <<<"$action")
  edit_labels "$number" --remove-label "$remove" || continue # it stays closed
  gh issue reopen "$number" --comment "$(cat "$dir/comment-${number}.md")" > /dev/null \
    || { failed "$number" "gh issue reopen failed"; continue; }
  reopened=$((reopened + 1))
done < <(jq -c '.reopen[]' "$actions")
while read -r action; do
  number=$(jq -r '.number' <<<"$action")
  remove=$(jq -r '(.remove_labels // []) | join(",")' <<<"$action")
  echo "open #${number} sheds ${remove}: $(jq -r '.reason' <<<"$action")" >&2
  edit_labels "$number" --remove-label "$remove" || continue
  relabelled=$((relabelled + 1))
done < <(jq -c '.relabel[]' "$actions")

echo "closed=${closed}"
echo "reopened=${reopened}"
echo "relabelled=${relabelled}"
exit "$rc"
