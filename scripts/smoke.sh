#!/usr/bin/env bash
# smoke.sh <root> <definition> <image reference> <platform>
#
# The start every image of an active definition is put through once before it
# is published (Req 5.11, 5.12; task 17.5). The definition's check is read
# from <root>/catalogue-policy.yaml through smoke_check of definition-lib.sh,
# the smoke map's one reader, which the lint uses too: the text the start must
# print, the arguments it is started with, and the entrypoint where the check
# names one. The definition's version is vars.VERSION of
# <root>/image/<definition>/image.yaml, read as written (1.10 stays 1.10, as
# lint-pins.sh reads it), and replaces ${VERSION} in the text, so the check
# also says the image runs the version its tags will claim.
#
# The image is started detached, with no network, a read-only root filesystem
# and no capabilities, under its own user and working directory, and under its
# own entrypoint unless the check names one (grafana's own starts the server):
#   docker run -d --network none --read-only --cap-drop ALL
#     --security-opt no-new-privileges --platform <platform>
#     [--entrypoint <first part>] <image reference>
#     [<further entrypoint parts>] <args...>
# docker takes one program in --entrypoint, so a check's further parts follow
# the reference, ahead of its arguments.
# Its output, standard output and standard error together (cert-manager logs
# to standard error), is read with docker logs until the text appears, the
# container has stopped, or SMOKE_LIMIT seconds pass (60 when unset). Whether
# it still runs is read before its output, so the last read of a stopped
# container holds all it printed. The exit code is not judged: the three
# cert-manager images exit 1 without a cluster, hardened-app does not exit.
# The container, once docker run has made one, is then removed (docker rm
# -f), whatever happened, its id kept off standard output.
#
# Exit 0: the text appeared. One line on standard output, read back through
# GitHub's API as the start's evidence:
#   ::notice title=smoke::<definition> <platform>: started, printed '<the output line holding the text>' (Req 5.11)
# The text is searched in the output split at carriage returns as well as
# line breaks, and the notice quotes the one piece that holds it: the runner
# may end a line at a carriage return, so a piece of the image's text after
# one would stand at a line's start, where '::' opens a workflow command.
# Exit 1: it did not. One ::error title=smoke:: line naming the definition,
# the platform and the text expected (Req 5.12), then the last 20 lines of
# the container's output, standard output and standard error together, in
# the order the last docker logs read held them, so the reason (a missing
# library, say) stands under the error. Each of those lines is shown behind
# the mark '| ': they are text the image prints, which nobody here wrote, and
# the runner reads a line of a step's output that opens with '::' as a
# workflow command, so an unmarked line could add an annotation of its own or
# mask text in the log. A carriage return counts as a line break here, since
# the runner may end a line at one too, so every piece stands behind the mark
# and the last 20 are the last 20 pieces. The same when docker run itself
# refuses (no manifest for the reference, say) and no container exists: the
# error names the reference, and the last 20 pieces of docker run's standard
# error stand under it behind the mark; on a start that succeeds, that
# standard error (the pull's progress) goes on to this script's.
# Exit 2: a usage error, a definition smoke_check refuses (its own line on
# standard error), or an image.yaml without vars.VERSION.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=definition-lib.sh
. "$HERE/definition-lib.sh"

if [ "$#" -ne 4 ]; then
  echo "::error::usage: smoke.sh <root> <definition> <image reference> <platform>" >&2
  exit 2
fi
ROOT="${1%/}"; DEF="$2"; REF="$3"; PLATFORM="$4"
LIMIT="${SMOKE_LIMIT:-60}"

check=$(smoke_check "$ROOT" "$DEF")
text=""; args=(); entrypoint=()
while IFS= read -r line; do
  case "$line" in
    text$'\t'*) text="${line#text$'\t'}" ;;
    arg$'\t'*) args+=("${line#arg$'\t'}") ;;
    entrypoint$'\t'*) entrypoint+=("${line#entrypoint$'\t'}") ;;
  esac
done <<<"$check"

version=$(python3 - "$ROOT/image/$DEF/image.yaml" <<'PY'
import sys, yaml
doc = yaml.load(open(sys.argv[1]), Loader=yaml.BaseLoader) or {}
version = (doc.get("vars") or {}).get("VERSION")
if not version:
    print(f"::error file={sys.argv[1]}::smoke: no vars.VERSION to put in the smoke text (Req 5.12)", file=sys.stderr)
    sys.exit(2)
print(version)
PY
)
# shellcheck disable=SC2016  # ${VERSION} is the check's own placeholder
placeholder='${VERSION}'
text=${text//"$placeholder"/"$version"}

before=(); after=()
if [ "${#entrypoint[@]}" -gt 0 ]; then
  before=(--entrypoint "${entrypoint[0]}"); after=("${entrypoint[@]:1}")
fi
runerr=$(mktemp)
if ! cid=$(docker run -d --network none --read-only --cap-drop ALL --security-opt no-new-privileges \
  --platform "$PLATFORM" "${before[@]}" "$REF" "${after[@]}" "${args[@]}" 2>"$runerr"); then
  echo "::error title=smoke::${DEF} ${PLATFORM}: docker could not start ${REF}, so it never printed '${text}' (Req 5.12)"
  tr '\r' '\n' <"$runerr" | tail -n 20 | sed 's/^/| /'
  rm -f "$runerr"
  exit 1
fi
cat "$runerr" >&2; rm -f "$runerr"
trap 'docker rm -f "$cid" >/dev/null || true' EXIT

deadline=$((SECONDS + LIMIT))
while :; do
  running=$(docker inspect --format '{{.State.Running}}' "$cid")
  output=$(docker logs "$cid" 2>&1)
  if hit=$(grep -m1 -F -- "$text" <<<"${output//$'\r'/$'\n'}"); then
    echo "::notice title=smoke::${DEF} ${PLATFORM}: started, printed '${hit}' (Req 5.11)"
    exit 0
  fi
  if [ "$running" != true ] || [ "$SECONDS" -ge "$deadline" ]; then break; fi
  sleep 1
done

echo "::error title=smoke::${DEF} ${PLATFORM}: did not print '${text}' (Req 5.12)"
tr '\r' '\n' <<<"$output" | tail -n 20 | sed 's/^/| /'
exit 1
