#!/usr/bin/env bash
# apply-tags.sh
#
# Moves a release leg's tags onto the signed digest one at a time (cluster
# 3.17b of the requirements check, Req 2.34, 2.35 and 2.36). Called by
# build.yml's step "apply definition-derived tags".
#
# Reads from the environment:
#   IMAGE   the repository, e.g. ghcr.io/mm-weber/valkey
#   DIGEST  the signed digest, sha256: and 64 lowercase hex digits
#   TAGS    the tags as full references, one per line, each IMAGE:<tag>
#           (blank lines skipped)
#   NAME    the definition's name, for the messages
#   RUN_SHA the commit the leg was built from, 40 lowercase hex digits
#   GITHUB_SERVER_URL, GITHUB_REPOSITORY  the repository main is read from
#   GITHUB_API_URL  the API the compare is read from (Req 2.34)
#   GITHUB_TOKEN    optional, the token the compare is read with
#   GITHUB_RUN_ID   this leg's run, digits (set by the runner); compared with
#                   the run id of a tag's build of the same commit (Req 2.34)
# A missing one, a malformed DIGEST, RUN_SHA or GITHUB_RUN_ID, or a TAGS line that is not
# IMAGE:<tag> (the meta step always writes that; a bare '9.1.3' would name
# Docker Hub's library/9.1.3) ends the run with exit 2 naming it, before
# anything is read or written.
#
# No tag moves when a newer commit on main changes this definition's inputs
# (Req 2.34, the owner's decision B of 2026-12-03). Before any crane call main's
# tip is read with 'git ls-remote <server>/<repo> refs/heads/main' (the
# repository is public, no token), tried again as definition-lib.sh sets it
# (retry_total, retry_rest; DHC_RETRY_RESTS). When the tip is not RUN_SHA the
# files changed between the two are read from GitHub's compare API,
# GET <GITHUB_API_URL>/repos/<repo>/compare/<RUN_SHA>...<tip>, with read_origin
# (retried the same way); GITHUB_TOKEN, when set, goes to curl in a header file
# (-H @file), never in its arguments. This definition's inputs are what a push
# to main picks it by, push_selection in definition-lib.sh, the same function
# build.yml's job "affected definitions" calls. When a changed file is one of
# them, the tip's own push run releases NAME, and no tag is moved:
# '::notice::<NAME>: not tagged: built from <RUN_SHA short>, main is now at
# <tip short>, which changes <NAME>: <first such path> (Req 2.34)' is printed
# and appended to GITHUB_STEP_SUMMARY, exit 0. A re-run of an older nightly
# after a newer bump merged would otherwise move the aliases back to the older
# build. When none is, the tags move as below and '<NAME>: built from <RUN_SHA
# short>, main moved to <tip short> without changing <NAME> (Req 2.34)' is
# appended to the summary: a docs-only merge during the nightly does not hold
# a security fix back to the next nightly. When the tip cannot be read, or
# lists no main, or the compare cannot be read, or its answer may be
# incomplete (a status other than ahead, so RUN_SHA is not an ancestor of the
# tip; no files list; 300 files or more, GitHub's limit), no tag is moved and
# the run exits 1 with an ::error:: line naming the reason: never tag on an
# unknown tip or an unknown change set.
#
# No tag moves back to an older build either (Req 2.34, the backwards-move
# hole of decision B): after the tip check and before any write, each tag is
# read with 'crane manifest IMAGE:<tag>'. A tag not there yet
# (MANIFEST_UNKNOWN) is a first publish; any other failed read moves no tag,
# exit 1. A tag on another digest than DIGEST (the sha256 of the bytes read)
# has its build commit read from BuildKit's provenance record: the index's
# entries annotated vnd.docker.reference.type == attestation-manifest, in each
# the layer annotated in-toto.io/predicate-type ==
# https://slsa.dev/provenance/v1 (crane manifest, crane blob), the statement's
# .predicate.runDetails.metadata.buildkit_metadata.vcs.revision, else
# .predicate.buildDefinition.internalParameters.github_workflow_sha (40 hex
# digits; any other value is ignored). A crane manifest or crane blob that
# fails while reading the record moves no tag, exit 1: '::error::<NAME>: the
# build record of <tag> could not be read; no tag moved (Req 2.34)'. A digest
# whose record was read and names no commit (published before provenance
# mode=max) is treated as older: '::warning::<NAME>: <tag> has no build
# record (published before provenance mode=max), treated as older'. When
# that commit is RUN_SHA, the record's
# .predicate.buildDefinition.internalParameters.github_run_id is compared
# with GITHUB_RUN_ID as integers: a later run moves no tag,
# '::notice::<NAME>: not tagged: <tag> already serves a later build of the
# same commit (run <id>, this is run <GITHUB_RUN_ID>) (Req 2.34)' is printed
# and appended to GITHUB_STEP_SUMMARY, exit 0; the same or an earlier run
# lets the tags move; a record with no run id is treated as older, with a
# warning. Otherwise GET <GITHUB_API_URL>/repos/<repo>/compare/<RUN_SHA>...<commit> is
# read as above: 'ahead' (the tag's build is newer) moves no tag,
# '::notice::<NAME>: not tagged: <tag> already serves a build of <commit
# short>, newer than <RUN_SHA short> (Req 2.34)' is printed and appended to
# GITHUB_STEP_SUMMARY, exit 0; 'behind' or 'identical' lets the tags move;
# 'diverged' ('is diverged: neither build is newer'), any other status ('is
# <status>') or an answer whose status cannot be read ('is unreadable') moves
# no tag, exit 1 with an ::error:: line naming it; so does a compare that
# cannot be read.
#
# The order (Req 2.35): the full version tag first, then major.minor, then
# major, counted by the dot-separated parts of the version before the first
# '-' (9.1.3-alpine3.23, then 9.1-alpine3.23, then 9-alpine3.23), whatever the
# order of TAGS; a variant suffix (-compat) keeps that order within its set.
# Tags with the same number of parts keep their input order.
#
# Each tag is written with 'crane tag IMAGE@DIGEST <tag>' (the bare tag),
# which copies the signed manifest's bytes, then read back with
# 'crane digest <ref>' before the next is written. A read-back that is not
# DIGEST, or a write or read that fails, moves no further tag and exits 1
# with an ::error:: line naming the tag and the tags not moved (Req 2.36);
# the step summary then lists the tags moved (a tag that read back another
# digest was written, so it is among them) and the tags not moved, no tag on
# both lines. On
# success one line per tag is printed and '<NAME>: published <n> tag(s) on
# <DIGEST>' is appended to GITHUB_STEP_SUMMARY.
#
# Nothing is rolled back after a stop: with this order the tags written are
# the full version first, and the aliases not written stay on the last good
# release.
set -euo pipefail

for v in IMAGE DIGEST TAGS NAME RUN_SHA GITHUB_SERVER_URL GITHUB_REPOSITORY GITHUB_API_URL GITHUB_RUN_ID; do
  if [ -z "${!v:-}" ]; then
    echo "apply-tags.sh: ${v} is not set" >&2
    exit 2
  fi
done
if ! [[ "$DIGEST" =~ ^sha256:[0-9a-f]{64}$ ]]; then
  echo "apply-tags.sh: DIGEST '${DIGEST}' is not a digest (sha256: and 64 lowercase hex digits)" >&2
  exit 2
fi
if ! [[ "$RUN_SHA" =~ ^[0-9a-f]{40}$ ]]; then
  echo "apply-tags.sh: RUN_SHA '${RUN_SHA}' is not a commit (40 lowercase hex digits)" >&2
  exit 2
fi
if ! [[ "$GITHUB_RUN_ID" =~ ^[0-9]+$ ]]; then
  echo "apply-tags.sh: GITHUB_RUN_ID '${GITHUB_RUN_ID}' is not a run id (digits)" >&2
  exit 2
fi
while IFS= read -r ref; do
  [ -n "$ref" ] || continue
  tag="${ref#"${IMAGE}:"}"
  if [ "$tag" = "$ref" ] || [ -z "$tag" ] || [[ "$tag" == *[/:]* ]]; then
    echo "apply-tags.sh: TAGS line '${ref}' is not ${IMAGE}:<tag>" >&2
    exit 2
  fi
done <<<"$TAGS"
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/definition-lib.sh
. "$HERE/definition-lib.sh"

# Main's tip, read before any crane call (Req 2.34).
url="${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}"
attempt=1; total=$(retry_total)
while :; do
  if listing=$(git ls-remote "$url" refs/heads/main 2>&1); then
    tip=$(awk '$2 == "refs/heads/main" { print $1; exit }' <<<"$listing")
    [ -n "$tip" ] && break
    reason="no refs/heads/main listed"
  else
    reason=$(tr '\n' ' ' <<<"$listing")
  fi
  if ! rest=$(retry_rest "$attempt"); then
    echo "::error::${NAME}: main's tip could not be read (git ls-remote ${url} refs/heads/main: ${reason%% }, after ${attempt} attempts); no tag moved (Req 2.34)"
    exit 1
  fi
  attempt=$((attempt + 1))
  echo "retrying git ls-remote ${url} refs/heads/main in ${rest%%|*}s (attempt ${attempt} of ${total}): ${reason%% }" >&2
  sleep "${rest%%|*}"
done
# The headers of every compare read (Req 2.34); the token never in curl's arguments.
headers=$(mktemp); served=$(mktemp); served_err=$(mktemp)
trap 'rm -f "$headers" "$served" "$served_err"' EXIT
{
  echo "Accept: application/vnd.github+json"
  [ -z "${GITHUB_TOKEN:-}" ] || printf 'Authorization: Bearer %s\n' "$GITHUB_TOKEN"
} >"$headers"
if [ "$tip" != "$RUN_SHA" ]; then
  # What changed between RUN_SHA and the tip, from GitHub's compare API.
  compare="${GITHUB_API_URL}/repos/${GITHUB_REPOSITORY}/compare/${RUN_SHA}...${tip}"
  if ! answer=$(read_origin "$compare" -H "@${headers}"); then
    echo "::error::${NAME}: the change from ${RUN_SHA:0:7} to main's tip ${tip:0:7} could not be read (${answer}); no tag moved (Req 2.34)"
    exit 1
  fi
  # The changed paths, one per line, or "!<reason>" when the answer may not
  # name every change.
  changed=$(python3 -I -c '
import json, sys
try:
    o = json.load(sys.stdin)
except ValueError:
    print("!the compare answer is not JSON"); sys.exit()
if not isinstance(o, dict):
    print("!the compare answer is not an object"); sys.exit()
status = o.get("status")
if status != "ahead":
    print(f"!the compare status is {status}, not ahead: the build commit is not an ancestor of the tip of main"); sys.exit()
files = o.get("files")
if not isinstance(files, list):
    print("!the compare answer carries no files list"); sys.exit()
if len(files) >= 300:
    print(f"!the compare lists {len(files)} files, 300 or more, the most GitHub lists, so the change set may be cut short"); sys.exit()
for f in files:
    name = f.get("filename") if isinstance(f, dict) else None
    if not isinstance(name, str) or not name:
        print("!a compare file entry carries no filename"); sys.exit()
    print(name)
' <<<"$answer") || changed="!the compare answer could not be read"
  if [ "${changed:0:1}" = "!" ]; then
    echo "::error::${NAME}: ${changed#!} (${compare}); no tag moved (Req 2.34)"
    exit 1
  fi
  hit=$(printf '%s\n' "$changed" | push_selection | awk -F'\t' -v n="$NAME" '$1 == n { print $2; exit }')
  if [ -n "$hit" ]; then
    skip="${NAME}: not tagged: built from ${RUN_SHA:0:7}, main is now at ${tip:0:7}, which changes ${NAME}: ${hit} (Req 2.34)"
    echo "::notice::${skip}"
    echo "$skip" >>"$SUMMARY"
    exit 0
  fi
  moved_on="${NAME}: built from ${RUN_SHA:0:7}, main moved to ${tip:0:7} without changing ${NAME} (Req 2.34)"
  echo "::notice::${moved_on}"
  echo "$moved_on" >>"$SUMMARY"
fi

# Order: most version parts first, input order kept among equals.
mapfile -t tags < <(
  i=0
  while IFS= read -r ref; do
    [ -n "$ref" ] || continue
    tag="${ref##*:}"
    version="${tag%%-*}"
    dots="${version//[^.]/}"
    printf '%d\t%d\t%s\n' "${#dots}" "$i" "$ref"
    i=$((i + 1))
  done <<<"$TAGS" | sort -t $'\t' -k1,1nr -k2,2n | cut -f3-
)

# pick index|attestation|statement: from the JSON on stdin, the digests of
# the index's attestation manifests, the digests of an attestation manifest's
# SLSA v1 provenance layers, or the build commit a provenance statement
# names followed by its run id (empty when it names none); nothing where it
# names no commit.
pick() {
  python3 -I -c '
import json, re, sys
try:
    o = json.load(sys.stdin)
except ValueError:
    sys.exit()
def get(o, *keys):
    for k in keys:
        o = o.get(k) if isinstance(o, dict) else None
    return o
mode = sys.argv[1]
if mode == "index":
    for m in get(o, "manifests") or []:
        if get(m, "annotations", "vnd.docker.reference.type") == "attestation-manifest" and isinstance(get(m, "digest"), str):
            print(m["digest"])
elif mode == "attestation":
    for l in get(o, "layers") or []:
        if get(l, "annotations", "in-toto.io/predicate-type") == "https://slsa.dev/provenance/v1" and isinstance(get(l, "digest"), str):
            print(l["digest"])
else:
    run = get(o, "predicate", "buildDefinition", "internalParameters", "github_run_id")
    run = str(run) if isinstance(run, (str, int)) and not isinstance(run, bool) and re.fullmatch("[0-9]+", str(run)) else ""
    for c in (get(o, "predicate", "runDetails", "metadata", "buildkit_metadata", "vcs", "revision"),
              get(o, "predicate", "buildDefinition", "internalParameters", "github_workflow_sha")):
        if isinstance(c, str) and re.fullmatch("[0-9a-f]{40}", c):
            print(c, run); break
' "$1" 2>/dev/null || true
}
# build_record: '<commit> <run id>' of the index in $served, from BuildKit's
# provenance record attested to it; nothing when the record names no commit;
# status 1 when a crane manifest or crane blob of it fails.
build_record() {
  local att layer manifest blob record
  for att in $(pick index <"$served"); do
    manifest=$(crane manifest "${IMAGE}@${att}" 2>/dev/null) || return 1
    for layer in $(pick attestation <<<"$manifest"); do
      blob=$(crane blob "${IMAGE}@${layer}" 2>/dev/null) || return 1
      record=$(pick statement <<<"$blob")
      [ -z "$record" ] || { echo "$record"; return 0; }
    done
  done
}

# No tag moves back to an older build (Req 2.34): each tag already on another
# digest has that build's commit compared with RUN_SHA before any write.
declare -A checked=()
for ref in "${tags[@]}"; do
  tag="${ref#"${IMAGE}:"}"
  if ! crane manifest "$ref" >"$served" 2>"$served_err"; then
    grep -q MANIFEST_UNKNOWN "$served_err" && continue # a first publish
    echo "::error::${NAME}: what ${tag} serves could not be read ($(tr '\n' ' ' <"$served_err")); no tag moved (Req 2.34)"
    exit 1
  fi
  digest="sha256:$(sha256sum "$served" | cut -d' ' -f1)"
  [ "$digest" != "$DIGEST" ] || continue
  if ! record=$(build_record); then
    echo "::error::${NAME}: the build record of ${tag} could not be read; no tag moved (Req 2.34)"
    exit 1
  fi
  if [ -z "$record" ]; then
    echo "::warning::${NAME}: ${tag} has no build record (published before provenance mode=max), treated as older"
    continue
  fi
  read -r commit run_id <<<"$record"
  if [ "$commit" = "$RUN_SHA" ]; then
    # The same commit: the later run is the newer build (a package fix).
    if [ -z "${run_id:-}" ]; then
      echo "::warning::${NAME}: ${tag} serves a build of the same commit whose record names no run id, treated as older"
      continue
    fi
    if python3 -I -c 'import sys; sys.exit(0 if int(sys.argv[1]) > int(sys.argv[2]) else 1)' "$run_id" "$GITHUB_RUN_ID"; then
      hold="${NAME}: not tagged: ${tag} already serves a later build of the same commit (run ${run_id}, this is run ${GITHUB_RUN_ID}) (Req 2.34)"
      echo "::notice::${hold}"
      echo "$hold" >>"$SUMMARY"
      exit 0
    fi
    continue
  fi
  [ -z "${checked[$commit]:-}" ] || continue
  checked[$commit]=1
  compare="${GITHUB_API_URL}/repos/${GITHUB_REPOSITORY}/compare/${RUN_SHA}...${commit}"
  if ! answer=$(read_origin "$compare" -H "@${headers}"); then
    echo "::error::${NAME}: ${tag} serves a build of ${commit:0:7}, whose order against ${RUN_SHA:0:7} could not be read (${answer}); no tag moved (Req 2.34)"
    exit 1
  fi
  status=$(python3 -I -c '
import json, sys
try:
    o = json.load(sys.stdin)
except ValueError:
    sys.exit()
s = o.get("status") if isinstance(o, dict) else None
print(s if isinstance(s, str) else "")
' <<<"$answer") || status=""
  case "$status" in
    ahead)
      hold="${NAME}: not tagged: ${tag} already serves a build of ${commit:0:7}, newer than ${RUN_SHA:0:7} (Req 2.34)"
      echo "::notice::${hold}"
      echo "$hold" >>"$SUMMARY"
      exit 0 ;;
    behind|identical) ;;
    *)
      why="${status:-unreadable}"
      [ "$status" != diverged ] || why="diverged: neither build is newer"
      echo "::error::${NAME}: ${tag} serves a build of ${commit:0:7}; the compare status against ${RUN_SHA:0:7} is ${why} (${compare}); no tag moved (Req 2.34)"
      exit 1 ;;
  esac
done

moved=()
stop() { # stop <index of the tag that failed> <message>
  local rest=("${tags[@]:$(($1 + 1))}")
  echo "::error::${NAME}: $2; stopped before ${rest[*]:-no further tag} (Req 2.36)"
  {
    echo "${NAME}: stopped at ${tags[$1]}, the tags after it not written (Req 2.36)"
    echo "moved: ${moved[*]:-none}"
    echo "not moved: ${tags[*]:${#moved[@]}}"
  } >>"$SUMMARY"
  exit 1
}

for i in "${!tags[@]}"; do
  ref="${tags[$i]}"
  crane tag "${IMAGE}@${DIGEST}" "${ref#"${IMAGE}:"}" || stop "$i" "writing tag ${ref} from ${IMAGE}@${DIGEST} failed"
  got=$(crane digest "$ref") || stop "$i" "reading tag ${ref} back failed"
  if [ "$got" != "$DIGEST" ]; then
    moved+=("$ref")
    stop "$i" "tag ${ref} resolves to ${got}, not the signed digest ${DIGEST}"
  fi
  moved+=("$ref")
  echo "${ref} -> ${DIGEST}"
done

echo "${NAME}: published ${#tags[@]} tag(s) on ${DIGEST}" >>"$SUMMARY"
