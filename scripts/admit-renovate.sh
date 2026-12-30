#!/usr/bin/env bash
# admit-renovate.sh <clone> <base commit> <head commit> <verdict file>
#
# Decides whether a Renovate pull request changes nothing but digest lines of
# the catalogue's own images under chart/, each the digest the registry states
# for its tag (Req 3.18, 3.19; task 34.8). RENOVATE_AUTHOR is the e-mail address
# Renovate's commits carry as author.
#
# The verdict file: {"verdict": "approve" or "not-admitted", "head": "<commit>",
# "reasons": [{"file", "line", "reason"}]}. "not-admitted" is written before
# anything is read and "approve" last, so a crash never leaves an approval.
# Exit 0 with either verdict, 1 when the registry states another digest, 2 when
# something could not be read.
#
# The clone holds both commits as data: blobs are read from git, never from the
# checkout, and no file of it is run.
#
# Built so far: one commit by RENOVATE_AUTHOR that replaces digests in blocks of
# the lines repository, tag and digest is approved (Req 3.18). Everything else
# ends "not-admitted" with one reason for the whole change, without file and
# line. The registry is asked once for each line, without a retry.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"

[ $# -eq 4 ] || {
  echo "::error::admit-renovate: usage: admit-renovate.sh <clone> <base commit> <head commit> <verdict file>" >&2
  exit 2
}
CLONE="$1" BASE="$2" HEAD="$3" VERDICT="$4"

write_verdict() { # <verdict> [reason] -> the verdict file
  jq -n --arg v "$1" --arg h "$HEAD" --arg r "${2:-}" '{verdict: $v, head: $h,
    reasons: (if $r == "" then [] else [{file: null, line: null, reason: $r}] end)}' > "$VERDICT" ||
    { echo "::error::admit-renovate: $VERDICT: the verdict cannot be written" >&2; exit 2; }
}
stop() { # <exit code> <reason> -> "not-admitted" with the reason, and the end
  write_verdict not-admitted "$2"
  if [ "$1" -eq 0 ]; then echo "admit-renovate: not admitted: $2"
  else echo "::error::admit-renovate: $2 (Req 3.19)" >&2; fi
  exit "$1"
}

write_verdict not-admitted "the check did not finish"
[ -n "${RENOVATE_AUTHOR:-}" ] || stop 2 "RENOVATE_AUTHOR is unset or empty"
# A full commit id cannot move between two reads, as a branch name can.
for id in "$BASE" "$HEAD"; do
  [[ "$id" =~ ^[0-9a-f]{40}$ ]] || stop 2 "$id is no full commit id"
done
WORK=$(mktemp -d) || stop 2 "a temporary directory could not be created"
trap 'rm -rf "$WORK"' EXIT

from=$(git -C "$CLONE" merge-base "$BASE" "$HEAD") || stop 2 "the merge base of $BASE and $HEAD cannot be read"
commits=$(git -C "$CLONE" rev-list --parents -n 1 "$HEAD") || stop 2 "$HEAD cannot be read"
author=$(git -C "$CLONE" show -s --format=%ae "$HEAD") || stop 2 "$HEAD: the author cannot be read"
[ "$commits" = "$HEAD $from" ] && [ "$author" = "$RENOVATE_AUTHOR" ] ||
  stop 0 "the change is not one commit by $RENOVATE_AUTHOR"

(cd "$CLONE" && "$HERE/pr-change.sh" "$from" "$HEAD") > "$WORK/record" || stop 2 "the change cannot be read"
# The namespace is the base commit's: a pull request cannot widen it for itself.
git -C "$CLONE" cat-file blob "$BASE:catalogue-policy.yaml" > "$WORK/policy" ||
  stop 2 "catalogue-policy.yaml cannot be read in $BASE"

# Prints "<image>:<tag> <digest>" for each changed line; exit 3 when any part of
# the change is not recognised. -I: no module is loaded from the working directory.
python3 -I - "$CLONE" "$from" "$HEAD" "$WORK" > "$WORK/pins" <<'PY'
import re, subprocess, sys, yaml
clone, base, head, work = sys.argv[1:]
def need(held):
    if not held:
        sys.exit(3)
def lines(commit, path):
    blob = subprocess.run(["git", "-C", clone, "cat-file", "blob", f"{commit}:{path}"],
                          check=True, stdout=subprocess.PIPE).stdout
    return blob.split(b"\n")
namespace = yaml.safe_load(open(f"{work}/policy", "rb"))["verification"]["registry"]
if not isinstance(namespace, str) or not namespace:
    sys.exit("catalogue-policy.yaml: verification.registry is no text")

# A path that holds a line break could pass for a second header, so a path
# named twice, or one without a changed line, is refused below.
headers = [l for l in open(f"{work}/record", "rb").read().split(b"\n") if l and l[:1] not in b"+-"]
paths = []
for header in headers:
    m = re.fullmatch(rb"modified (100[0-7]{3}) \1 (chart/.+/(?:config/values-hardened|values)\.yaml)", header)
    need(m and m[2].isascii())
    paths.append(m[2].decode())
need(paths and len(set(paths)) == len(paths))

# The blobs are compared, not the record: a line keeps its place in the file.
part = rb"[a-z0-9]+(?:[._-]+[a-z0-9]+)*"  # no "..", which could leave the namespace
for path in paths:
    old, new = lines(base, path), lines(head, path)
    need(len(old) == len(new))
    changed = [n for n in range(len(new)) if old[n] != new[n]]
    need(changed)
    for n in changed:
        need(n >= 2)
        digest = re.fullmatch(rb'( *)digest: +("?)sha256:([0-9a-f]{64})\2 *', new[n])
        need(digest)
        start, end = digest.span(3)
        need(re.fullmatch(rb"[0-9a-f]{64}", old[n][start:end]))
        need(old[n][:start] == new[n][:start] and old[n][end:] == new[n][end:])
        indent = digest[1]
        image = re.fullmatch(indent + rb"repository: +(" + part + rb"(?:/" + part + rb")+) *", new[n - 2])
        tag = re.fullmatch(indent + rb'tag: +("?)([A-Za-z0-9_][A-Za-z0-9_.-]*)\1 *', new[n - 1])
        need(image and tag and image[1].decode().startswith(namespace + "/"))
        print(f"{image[1].decode()}:{tag[2].decode()} sha256:{digest[3].decode()}")
PY
case $? in
  0) [ -s "$WORK/pins" ] || stop 2 "the changed lines cannot be read" ;;
  3) stop 0 "the change is not digest lines of the catalogue's own images alone" ;;
  *) stop 2 "the changed lines cannot be read" ;;
esac

while read -r ref written; do
  stated=$(crane digest "$ref" < /dev/null) && [[ "$stated" =~ ^sha256:[0-9a-f]{64}$ ]] ||
    stop 2 "$ref: origin not read"
  [ "$stated" = "$written" ] || stop 1 "$ref: the change writes $written, the registry states $stated"
done < "$WORK/pins"

write_verdict approve
echo "admit-renovate: $HEAD is admitted"
