#!/usr/bin/env bash
# Tests for scripts/apply-tags.sh (cluster 3.17b of the requirements check,
# Req 2.34, 2.35 and 2.36): no tag is moved when a newer commit on main
# changes the definition's inputs (main's tip read with git ls-remote before
# any crane call) or a tag already serves a newer build (of a newer commit, or
# of the same commit by a later run, GITHUB_RUN_ID); otherwise the release
# leg's tags are moved one at a time, the full
# version tag first, then major.minor, then major, each copied from the signed
# digest with crane and read back with crane before the next is written; a
# read-back that names another digest, or a write that fails, stops the run
# with the tags not yet written left where they were. Every TAGS line names
# IMAGE's own repository (IMAGE:<tag>); any other line is refused before any
# crane call.
# crane is stubbed, a directory stands in for the registry: registry/<tag>
# holds the digest the tag resolves to. docker is stubbed too, only to see
# that it is never called (no docker buildx imagetools). git is stubbed: its
# ls-remote answers main's tip from the sandbox's file tip.
# When main's tip is not RUN_SHA (Req 2.34, the owner's decision B of
# 2026-12-03) the script asks GitHub's compare API which files changed between
# RUN_SHA and the tip, and skips only when the tip's own push run will release
# this definition anyway, that is when build.yml's job "affected definitions"
# picks it on a push to main from these changed files (today: a change to
# image/<name>/image.yaml; build.yml, VEX and accepted-risk files select a
# definition only on pull requests); a tip moved by anything else is tagged,
# the move named in the summary, so nothing is held back; a compare answer
# that cannot be read or is incomplete moves no tag. The script must reuse
# build.yml's push-time selection (one shared definition of it, called by
# both), never a second copy of the list; this suite holds no copy of it
# beyond the fixtures of case 18. curl is
# stubbed: it answers the compare url from the sandbox's file compare.json
# and logs its arguments, so the token is seen never to be in them.
# A tag already on a build of a newer commit is never moved back (Req 2.34,
# the backwards-move hole of decision B): before any tag is written, each tag
# that exists on a digest other than DIGEST has that digest's build commit
# read from BuildKit's provenance record (the index's attestation-manifest
# entry, its layer of predicate type https://slsa.dev/provenance/v1, the
# statement's .predicate.runDetails.metadata.buildkit_metadata.vcs.revision,
# else .predicate.buildDefinition.internalParameters.github_workflow_sha),
# and RUN_SHA...<that commit> is read through the same compare: ahead (the
# tag's build is newer) moves no tag, exit 0, the notice naming it; behind
# or identical moves the tags; diverged moves none, exit 1. A tag not there
# yet is a first publish; a digest whose record was read and names no commit
# is treated as older, with a warning; a record that cannot be read (a failed
# crane manifest or crane blob) moves no tag, exit 1. When the served build's
# commit is RUN_SHA, the record's github_run_id is compared with GITHUB_RUN_ID
# as numbers: a later run holds every tag, exit 0; the same or an earlier run
# moves them; no run id moves them with a warning. crane manifest and crane
# blob read the sandbox's manifests/<digest> and blobs/<digest>; the curl stub
# answers compare/<base>...<head> from compares/<head>.json where the case
# wrote one.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
APPLY="$HERE/apply-tags.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

# Every sandbox lives under this one directory, removed when the suite ends.
# Without it the suite ends here: with $TOP empty the sandboxes would be made
# in /
TOP=$(mktemp -d) || { echo "FAIL the directory for the suite's sandboxes could not be made: the suite ends here"; exit 1; }
trap 'rm -rf "$TOP"' EXIT

IMAGE="ghcr.io/mm-weber/valkey"
SIGNED="sha256:$(printf 'a%.0s' $(seq 64))"
OTHER="sha256:$(printf 'b%.0s' $(seq 64))"
OLD="sha256:$(printf 'c%.0s' $(seq 64))"
# commits: main's tip as the stub lists it, and an older commit of main
TIP="4a12e725a55a520476eac1a4c123e8461024bbef"
BEHIND="5076ef4694884edd1d0c12ae890bf96bec08d528"
# the commit the last good release (OLD) was built from, older than both
OLDSHA="91c3b07d2e4f5a6b8c9d0e1f2a3b4c5d6e7f8091"
SERVER="https://github.com"; REPO="mm-weber/dhc-pipeline"
API="https://api.github.com"; TOKEN="ghs_stubtoken0123456789abcdefSECRET"
FULL="$IMAGE:9.1.3-alpine3.23"
MINOR="$IMAGE:9.1-alpine3.23"
MAJOR="$IMAGE:9-alpine3.23"

fresh() {
  # the one place where a sandbox is made, under $TOP; without one the suite
  # ends here, the stub would be laid down in /bin
  SB=$(mktemp -d "$TOP/sandbox.XXXXXX") \
    || { echo "FAIL a sandbox for the case could not be made under '$TOP': the suite ends here"; exit 1; }
  mkdir -p "$SB/bin" "$SB/registry" "$SB/divert" "$SB/fail-write" "$SB/fail-read" "$SB/fail-manifest" "$SB/manifests" "$SB/blobs" "$SB/compares"
  : > "$SB/crane.log"; : > "$SB/summary"; : > "$SB/events"
  # crane, every call logged as written ('crane <args>') and as an event:
  #   'write <tag> from <source>' for 'crane tag <source> <tag>' (crane's
  #   syntax: the second argument is a bare tag, not a reference: one holding
  #   '/' or ':' is refused with exit 2, so a reference given there fails);
  #   'crane copy' is not expected (exit 2); the tag then resolves to the
  #   source's digest (the part after '@'), or, where the case put a file
  #   divert/<tag>, to the digest in that file (another writer moved the tag
  #   right after the write); where the case made a file fail-write/<tag> the
  #   write fails the way crane does (a line on stderr, exit 1) and the tag
  #   stays where it was.
  #   'read <tag>' for 'crane digest <ref>': prints the digest the tag
  #   resolves to, or fails with MANIFEST_UNKNOWN where nothing is there;
  #   where the case made a file fail-read/<tag> the read fails the way crane
  #   does without the registry (a line on stderr, nothing on stdout, exit 1).
  #   'crane manifest <image>@<digest>' (or <image>:<tag>, resolved through
  #   registry/<tag>) prints manifests/<digest>, 'crane blob <image>@<digest>'
  #   prints blobs/<digest>; either fails with MANIFEST_UNKNOWN or
  #   BLOB_UNKNOWN where the file is not there. Neither is an event. Where the
  #   case made a file fail-manifest/<tag>, 'crane manifest <image>:<tag>'
  #   fails the way crane does on a registry outage (503, exit 1); a file
  #   fail-manifest-at makes every 'crane manifest <image>@<digest>' fail so,
  #   a file fail-blob every 'crane blob'.
  # Flags (words beginning '-') are left out of the reading.
  cat > "$SB/bin/crane" <<'STUB'
#!/usr/bin/env bash
SB="$(cd "$(dirname "$0")/.." && pwd)"
printf 'crane %s\n' "$*" >> "$SB/crane.log"
args=(); for a in "$@"; do case "$a" in -*) ;; *) args+=("$a") ;; esac; done
case "${args[0]}" in
  tag)
    src="${args[1]}"; tag="${args[2]}"
    case "$tag" in */*|*:*) echo "stub: crane tag takes a bare tag, got '$tag'" >&2; exit 2 ;; esac
    printf 'write %s from %s\n' "$tag" "$src" >> "$SB/events"
    if [ -e "$SB/fail-write/$tag" ]; then
      echo "Error: PUT https://ghcr.io/v2/.../manifests/$tag: unexpected status code 503 Service Unavailable" >&2; exit 1
    fi
    if [ -f "$SB/divert/$tag" ]; then cp "$SB/divert/$tag" "$SB/registry/$tag"
    else printf '%s\n' "${src##*@}" > "$SB/registry/$tag"; fi ;;
  digest)
    ref="${args[1]}"; tag="${ref##*:}"
    printf 'read %s\n' "$tag" >> "$SB/events"
    if [ -e "$SB/fail-read/$tag" ]; then
      echo "Error: GET https://ghcr.io/v2/.../manifests/$tag: unexpected status code 502 Bad Gateway" >&2; exit 1
    fi
    if [ ! -f "$SB/registry/$tag" ]; then
      echo "Error: GET https://ghcr.io/v2/.../manifests/$tag: MANIFEST_UNKNOWN: manifest unknown" >&2; exit 1
    fi
    cat "$SB/registry/$tag" ;;
  manifest)
    ref="${args[1]}"; dig=""
    case "$ref" in
      *@*) [ -e "$SB/fail-manifest-at" ] && { echo "Error: GET https://ghcr.io/v2/.../manifests/${ref##*@}: unexpected status code 503 Service Unavailable" >&2; exit 1; }
           dig="${ref##*@}" ;;
      *) [ -e "$SB/fail-manifest/${ref##*:}" ] && { echo "Error: GET https://ghcr.io/v2/.../manifests/${ref##*:}: unexpected status code 503 Service Unavailable" >&2; exit 1; }
         [ -f "$SB/registry/${ref##*:}" ] && dig=$(cat "$SB/registry/${ref##*:}") ;;
    esac
    if [ -z "$dig" ] || [ ! -f "$SB/manifests/$dig" ]; then
      echo "Error: GET https://ghcr.io/v2/.../manifests/${ref##*[:@]}: MANIFEST_UNKNOWN: manifest unknown" >&2; exit 1
    fi
    cat "$SB/manifests/$dig" ;;
  blob)
    ref="${args[1]}"; dig="${ref##*@}"
    if [ -e "$SB/fail-blob" ]; then
      echo "Error: GET https://ghcr.io/v2/.../blobs/$dig: unexpected status code 503 Service Unavailable" >&2; exit 1
    fi
    if [ ! -f "$SB/blobs/$dig" ]; then
      echo "Error: GET https://ghcr.io/v2/.../blobs/$dig: BLOB_UNKNOWN: blob unknown to registry" >&2; exit 1
    fi
    cat "$SB/blobs/$dig" ;;
  *) echo "stub: unexpected $*" >&2; exit 2 ;;
esac
STUB
  cat > "$SB/bin/docker" <<'STUB'
#!/usr/bin/env bash
SB="$(cd "$(dirname "$0")/.." && pwd)"
printf 'docker %s\n' "$*" >> "$SB/docker.log"
exit 1
STUB
  # git: 'git ls-remote <url> refs/heads/main' prints '<tip>\trefs/heads/main'
  # from the file tip (nothing when the file is empty); where the case made
  # a file git-fail it fails the way ls-remote does without a network; the
  # lines of a file ls-before, where the case made one, are printed before
  # main's line and those of ls-after after it (other refs the server lists).
  # Every
  # call is logged in git.log with the number of crane calls made before it.
  cat > "$SB/bin/git" <<'STUB'
#!/usr/bin/env bash
SB="$(cd "$(dirname "$0")/.." && pwd)"
printf 'git %s (crane calls before: %s)\n' "$*" "$(wc -l < "$SB/crane.log")" >> "$SB/git.log"
[ "$1" = ls-remote ] || { echo "stub git: unexpected $*" >&2; exit 2; }
if [ -e "$SB/git-fail" ]; then
  echo "fatal: unable to access '$2/': Could not resolve host: github.com" >&2; exit 128
fi
[ "$3" = refs/heads/main ] || exit 0
[ -f "$SB/ls-before" ] && cat "$SB/ls-before"
tip=$(cat "$SB/tip"); [ -n "$tip" ] && printf '%s\trefs/heads/main\n' "$tip"
[ -f "$SB/ls-after" ] && cat "$SB/ls-after"
exit 0
STUB
  # curl: every call logged in curl.log ('curl <args>' and the number of
  #   crane calls made before it). -o <file> gets the body, -D <file> the
  #   headers, -w '%{http_code}' prints the status. A header or config read
  #   from stdin (-H @-, -K -, --config -) or from a file (-H @<file>,
  #   -K <file>) is copied to curl.secrets, so the token is seen to arrive
  #   there. The url ending compare/<base>...<head> answers 200 with
  #   compares/<head>.json where the case wrote one, else compare.json; any
  #   other url 404. Where the case made a file curl-fail,
  #   every call fails the way curl does without a network (exit 6); with
  #   -f/--fail a status of 400 or more exits 22.
  cat > "$SB/bin/curl" <<'STUB'
#!/usr/bin/env bash
SB="$(cd "$(dirname "$0")/.." && pwd)"
printf 'curl %s (crane calls before: %s)\n' "$*" "$(wc -l < "$SB/crane.log")" >> "$SB/curl.log"
out=""; hdr=""; wfmt=""; failflag=""; url=""
secret() { # <value of -H or -K>
  case "$1" in
    @-|-) cat >> "$SB/curl.secrets" ;;
    @*) [ -f "${1#@}" ] && cat "${1#@}" >> "$SB/curl.secrets" ;;
    *) [ -f "$1" ] && cat "$1" >> "$SB/curl.secrets" ;;
  esac
}
while [ $# -gt 0 ]; do
  case "$1" in
    -o|--output) out="$2"; shift ;;
    -D|--dump-header) hdr="$2"; shift ;;
    -w|--write-out) wfmt="$2"; shift ;;
    -H|--header) case "$2" in @*) secret "$2" ;; esac; shift ;;
    -K|--config) secret "$2"; shift ;;
    -f|--fail|--fail-with-body) failflag=1 ;;
    -sSfL|-fsSL|-sfL|-fsL|-sSf|-fsS) failflag=1 ;;
    --max-time|-m|--retry|--connect-timeout|-X|--request|-A|--user-agent|-u|--user) shift ;;
    http://*|https://*) url="$1" ;;
  esac
  shift
done
if [ -e "$SB/curl-fail" ]; then
  echo "curl: (6) Could not resolve host: api.github.com" >&2; exit 6
fi
case "$url" in
  */compare/*...*) code=200; body="$SB/compare.json"
    [ -f "$SB/compares/${url##*...}.json" ] && body="$SB/compares/${url##*...}.json" ;;
  *) code=404; body=$(mktemp); printf '{"message":"Not Found"}' > "$body" ;;
esac
printf 'HTTP/2 %s\r\ncontent-type: application/json\r\n\r\n' "$code" > "${hdr:-/dev/null}"
if [ -n "$out" ]; then cat "$body" > "$out"; else cat "$body"; fi
[ -n "$wfmt" ] && printf '%s' "${wfmt//%\{http_code\}/$code}"
[ -n "$failflag" ] && [ "$code" -ge 400 ] && exit 22
exit 0
STUB
  chmod +x "$SB/bin/crane" "$SB/bin/docker" "$SB/bin/git" "$SB/bin/curl"
  : > "$SB/git.log"; : > "$SB/curl.log"; : > "$SB/curl.secrets"
  # GitHub's compare answer: by default main moved by one commit that changes
  # valkey's definition, so a case where main has moved on still skips valkey
  compare_files image/valkey/image.yaml
  # main's tip is the commit the leg was built from, unless the case says otherwise
  printf '%s\n' "$TIP" > "$SB/tip"; R="$TIP"
  # the run this leg belongs to (GITHUB_RUN_ID), unless the case says otherwise
  RUNID=39800000000
  # every tag starts on the last good release, built from OLDSHA, which the
  # compare puts behind any RUN_SHA of the cases
  for t in 9.1.3-alpine3.23 9.1-alpine3.23 9-alpine3.23 9.1.3-alpine3.23-compat 9.1-alpine3.23-compat 9-alpine3.23-compat; do
    printf '%s\n' "$OLD" > "$SB/registry/$t"
  done
  record "$OLD" "$OLDSHA" vcs
  compare_to "$OLDSHA" behind
}

record() { # record <digest> <commit> vcs|wfsha|none|nocommit [run id] [decoy commit] [unannotated|spdx|badhex...]: the registry holds <digest>'s index, shaped as
  # ghcr.io/mm-weber/dhc/valkey:9-alpine3.23 read on 2026-12-03 (two platform
  # manifests, each with an attestation-manifest entry); each attestation
  # manifest carries an SPDX layer and BuildKit's SLSA v1 provenance layer
  # whose statement names <commit> in buildkit_metadata.vcs.revision and in
  # internalParameters.github_workflow_sha (vcs), in github_workflow_sha only
  # (wfsha); none: the index lists no attestation (published before
  # provenance mode=max); nocommit: the statement names no commit at all.
  # A run id given goes to internalParameters.github_run_id (a string, as
  # BuildKit writes it). The decoys name the decoy commit where a reader that
  # does not filter would find it: unannotated, an index entry first without
  # the attestation-manifest annotation pointing at a provenance layer of the
  # decoy; spdx, the SPDX layer's statement carries the decoy in the SLSA
  # fields; badhex, vcs.revision holds the decoy's 7-character short form (not
  # 40 hex) and the commit stays in github_workflow_sha only.
  python3 -I - "$SB" "$@" <<'PY'
import hashlib, json, sys
sb, digest, commit, mode = sys.argv[1:5]
runid = sys.argv[5] if len(sys.argv) > 5 else ""
decoy = sys.argv[6] if len(sys.argv) > 6 else ""
flags = sys.argv[7:]
def put(kind, obj):
    raw = json.dumps(obj, indent=2).encode()
    d = "sha256:" + hashlib.sha256(raw).hexdigest()
    open(f"{sb}/{kind}/{d}", "wb").write(raw)
    return d, len(raw)
entries = []
for arch, fill in (("amd64", "5"), ("arm64", "7")):
    entries.append({"mediaType": "application/vnd.oci.image.manifest.v1+json",
                    "digest": "sha256:" + fill * 64, "size": 4910,
                    "platform": {"architecture": arch, "os": "linux"}})
if mode != "none":
    for plat in list(entries):
        internal = {"github_workflow_sha": commit}
        if runid:
            internal["github_run_id"] = runid
        meta = {"buildkit_metadata": {"vcs": {"localdir:context": "image/valkey", "revision": commit,
                                              "source": "https://github.com/mm-weber/dhc-pipeline"}}}
        if mode == "wfsha":
            meta = {"buildkit_metadata": {}}
        if mode == "nocommit":
            meta = {"buildkit_metadata": {}}
            del internal["github_workflow_sha"]
        if "badhex" in flags:
            meta["buildkit_metadata"]["vcs"]["revision"] = decoy[:7]
        stmt = {"_type": "https://in-toto.io/Statement/v1", "predicateType": "https://slsa.dev/provenance/v1",
                "subject": [{"name": "pkg:docker/x", "digest": {"sha256": plat["digest"][7:]}}],
                "predicate": {"buildDefinition": {"buildType": "https://github.com/moby/buildkit/blob/master/docs/attestations/slsa-definitions.md",
                                                  "externalParameters": {}, "internalParameters": internal,
                                                  "resolvedDependencies": []},
                              "runDetails": {"builder": {"id": ""}, "metadata": meta}}}
        spdx = {"_type": "https://in-toto.io/Statement/v1", "predicateType": "https://spdx.dev/Document",
                "predicate": {"spdxVersion": "SPDX-2.3", "creationInfo": {"comment": commit[::-1]}}}
        if "spdx" in flags:
            spdx["predicate"]["buildDefinition"] = {"internalParameters": {"github_workflow_sha": decoy}}
            spdx["predicate"]["runDetails"] = {"metadata": {"buildkit_metadata": {"vcs": {"revision": decoy}}}}
        sd, ss = put("blobs", spdx)
        pd, ps = put("blobs", stmt)
        att = {"schemaVersion": 2, "mediaType": "application/vnd.oci.image.manifest.v1+json",
               "artifactType": "application/vnd.docker.attestation.manifest.v1+json",
               "config": {"mediaType": "application/vnd.oci.empty.v1+json", "size": 2,
                          "digest": "sha256:44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a", "data": "e30="},
               "layers": [{"mediaType": "application/vnd.in-toto+json", "digest": sd, "size": ss,
                           "annotations": {"in-toto.io/predicate-type": "https://spdx.dev/Document"}},
                          {"mediaType": "application/vnd.in-toto+json", "digest": pd, "size": ps,
                           "annotations": {"in-toto.io/predicate-type": "https://slsa.dev/provenance/v1"}}],
               "subject": {"mediaType": plat["mediaType"], "digest": plat["digest"], "size": 4910}}
        ad, asz = put("manifests", att)
        entries.append({"mediaType": "application/vnd.oci.image.manifest.v1+json", "digest": ad, "size": asz,
                        "annotations": {"vnd.docker.reference.digest": plat["digest"],
                                        "vnd.docker.reference.type": "attestation-manifest"},
                        "platform": {"architecture": "unknown", "os": "unknown"}})
if "unannotated" in flags:
    stmt = {"_type": "https://in-toto.io/Statement/v1", "predicateType": "https://slsa.dev/provenance/v1",
            "predicate": {"buildDefinition": {"internalParameters": {"github_workflow_sha": decoy}},
                          "runDetails": {"metadata": {"buildkit_metadata": {"vcs": {"revision": decoy}}}}}}
    pd, ps = put("blobs", stmt)
    att = {"schemaVersion": 2, "mediaType": "application/vnd.oci.image.manifest.v1+json",
           "layers": [{"mediaType": "application/vnd.in-toto+json", "digest": pd, "size": ps,
                       "annotations": {"in-toto.io/predicate-type": "https://slsa.dev/provenance/v1"}}]}
    ad, asz = put("manifests", att)
    entries.insert(0, {"mediaType": "application/vnd.oci.image.manifest.v1+json", "digest": ad, "size": asz,
                       "annotations": {"vnd.docker.reference.digest": "sha256:" + "5" * 64}})
index = {"schemaVersion": 2, "mediaType": "application/vnd.oci.image.index.v1+json", "manifests": entries}
open(f"{sb}/manifests/{digest}", "w").write(json.dumps(index, indent=2))
PY
}

compare_to() { # compare_to <head> ahead|behind|identical|diverged: the compare of any base with <head> answers that status
  local ahead=0 behind=0
  case "$2" in ahead) ahead=1 ;; behind) behind=1 ;; diverged) ahead=1; behind=1 ;; esac
  printf '{"status":"%s","ahead_by":%d,"behind_by":%d,"total_commits":%d,"files":[]}\n' "$2" "$ahead" "$behind" "$ahead" > "$SB/compares/$1.json"
}

compare_files() { # compare_files [path...]: compare.json lists these files, status ahead by one commit
  local f files=""
  for f in "$@"; do files="${files:+$files,}{\"filename\":\"$f\",\"status\":\"modified\"}"; done
  printf '{"status":"ahead","ahead_by":1,"behind_by":0,"total_commits":1,"files":[%s]}\n' "$files" > "$SB/compare.json"
}

run() { # run [name...]: apply-tags.sh with IMAGE, DIGEST, TAGS, NAME, RUN_SHA taken from I, D, T, N, R and GITHUB_SERVER_URL, GITHUB_REPOSITORY, GITHUB_RUN_ID from SERVER, REPO, RUNID, the names given left unset
  # a name given is removed with env -u and its assignment left out: env
  # applies the assignments after the removals, so one given would set it again
  local unset=() assign=() v src
  for v in "$@"; do unset+=(-u "$v"); done
  for v in IMAGE:I DIGEST:D TAGS:T NAME:N RUN_SHA:R GITHUB_SERVER_URL:SERVER GITHUB_REPOSITORY:REPO GITHUB_RUN_ID:RUNID; do
    src="${v#*:}"; v="${v%%:*}"
    case " $* " in *" $v "*) ;; *) assign+=("$v=${!src}") ;; esac
  done
  env "${unset[@]}" PATH="$SB/bin:$PATH" GITHUB_STEP_SUMMARY="$SB/summary" \
    DHC_RETRY_RESTS="0 0 0" GITHUB_API_URL="$API" GITHUB_TOKEN="$TOKEN" \
    "${assign[@]}" \
    bash "$APPLY" > "$SB/stdout" 2> "$SB/stderr"
  echo $? > "$SB/rc"
}
rc() { cat "$SB/rc"; }
both() { cat "$SB/stdout" "$SB/stderr"; }
writes() { sed -n 's/^write \([^ ]*\) from .*/\1/p' "$SB/events"; }
show() { if [ -s "$1" ]; then sed 's/^/  /' "$1"; else echo "  (empty)"; fi; }
# the crane events from the first write on: the reads of the tags' current
# digests before any write (Req 2.34) are not part of the write order
tag_events() { sed -n '/^write /,$p' "$SB/events"; }

# --- 1. a missing variable: exit 2 naming it, nothing written ---------------
for v in IMAGE DIGEST TAGS NAME RUN_SHA GITHUB_SERVER_URL GITHUB_REPOSITORY GITHUB_RUN_ID; do
  fresh; I="$IMAGE" D="$SIGNED" T=$(printf '%s\n' "$FULL" "$MINOR" "$MAJOR") N=valkey
  run "$v"
  if [ "$(rc)" = 2 ] && both | grep -q "$v" && [ ! -s "$SB/crane.log" ]; then
    pass "1 $v unset: exit 2 naming it, no crane call"
  else
    fail "1 $v unset: exit 2 naming it, no crane call" "exit: $(rc), wanted 2" "output names $v: $(both | grep -c "$v") line(s)" "crane calls:" "$(show "$SB/crane.log")" "stdout+stderr:" "$(both | sed 's/^/  /')"
  fi
done

# --- 2. a malformed digest: exit 2, nothing written --------------------------
for bad in "sha256:abc" "sha512:${SIGNED#sha256:}" "sha256:$(printf 'A%.0s' $(seq 64))" "${SIGNED#sha256:}" "${SIGNED}0"; do
  fresh; I="$IMAGE" D="$bad" T=$(printf '%s\n' "$FULL" "$MINOR" "$MAJOR") N=valkey
  run
  if [ "$(rc)" = 2 ] && both | grep -qi "digest" && [ ! -s "$SB/crane.log" ]; then
    pass "2 DIGEST '$bad' refused: exit 2, no crane call"
  else
    fail "2 DIGEST '$bad' refused: exit 2, no crane call" "exit: $(rc), wanted 2" "crane calls:" "$(show "$SB/crane.log")" "stdout+stderr:" "$(both | sed 's/^/  /')"
  fi
done

# --- 3. the order: full version, major.minor, major, each read back before the next write (Req 2.35)
order_case() { # label name tags-in-input-order...; the wanted order is WANT (full, major.minor, major)
  local label="$1"; N="$2"; shift 2
  fresh; I="$IMAGE" D="$SIGNED" T=$(printf '%s\n' "$@")
  run
  local want_events="" t named problems=()
  for t in "${WANT[@]}"; do want_events+="write ${t##*:} from ${IMAGE}@${SIGNED}"$'\n'"read ${t##*:}"$'\n'; done
  [ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
  [ "$(tag_events)"$'\n' = "$want_events" ] || problems+=("crane events (each write from ${IMAGE}@${SIGNED}, then its read, before the next write):" "$(show "$SB/events")" "wanted:" "$(printf '%s' "$want_events" | sed 's/^/  /')")
  for t in "${WANT[@]}"; do
    [ "$(cat "$SB/registry/${t##*:}")" = "$SIGNED" ] || problems+=("tag ${t##*:} resolves to $(cat "$SB/registry/${t##*:}"), wanted $SIGNED")
  done
  # one line per tag on stdout, in the order written
  named=$(grep -oF -e "${WANT[0]}" -e "${WANT[1]}" -e "${WANT[2]}" "$SB/stdout" | tr '\n' ' ')
  [ "$named" = "${WANT[0]} ${WANT[1]} ${WANT[2]} " ] || problems+=("stdout names the tags, one line each, in the order written: got '$named'" "stdout:" "$(show "$SB/stdout")")
  grep -qxF "${N}: published 3 tag(s) on ${SIGNED}" "$SB/summary" || problems+=("summary line '${N}: published 3 tag(s) on ${SIGNED}' missing; summary:" "$(show "$SB/summary")")
  [ ! -e "$SB/docker.log" ] || problems+=("docker called:" "$(show "$SB/docker.log")")
  if [ ${#problems[@]} -eq 0 ]; then pass "3 $label"; else fail "3 $label" "${problems[@]}" "stderr:" "$(show "$SB/stderr")"; fi
}
WANT=("$FULL" "$MINOR" "$MAJOR")
order_case "(a) image.yaml's order (major, major.minor, full): written full, major.minor, major" valkey "$MAJOR" "$MINOR" "$FULL"
order_case "(b) full first already: the same order" valkey "$FULL" "$MINOR" "$MAJOR"
order_case "(c) shuffled (major.minor, major, full): the same order" valkey "$MINOR" "$MAJOR" "$FULL"
WANT=("$IMAGE:9.1.3-alpine3.23-compat" "$IMAGE:9.1-alpine3.23-compat" "$IMAGE:9-alpine3.23-compat")
order_case "(d) a variant suffix (-compat), shuffled: full, major.minor, major within the set" valkey-compat "${WANT[2]}" "${WANT[0]}" "${WANT[1]}"

# --- 4. a read-back on another digest stops the run (Req 2.36) --------------
fresh; I="$IMAGE" D="$SIGNED" T=$(printf '%s\n' "$MAJOR" "$MINOR" "$FULL") N=valkey
printf '%s\n' "$OTHER" > "$SB/divert/9.1-alpine3.23"
run
problems=()
[ "$(rc)" = 1 ] || problems+=("exit: $(rc), wanted 1")
want_events="write 9.1.3-alpine3.23 from ${IMAGE}@${SIGNED}
read 9.1.3-alpine3.23
write 9.1-alpine3.23 from ${IMAGE}@${SIGNED}
read 9.1-alpine3.23"
[ "$(tag_events)" = "$want_events" ] || problems+=("crane events (major never written):" "$(show "$SB/events")" "wanted:" "$(sed 's/^/  /' <<<"$want_events")")
[ "$(cat "$SB/registry/9-alpine3.23")" = "$OLD" ] || problems+=("major tag moved to $(cat "$SB/registry/9-alpine3.23"), wanted it left on $OLD")
prefix="::error::valkey: tag ${MINOR} resolves to ${OTHER}, not the signed digest ${SIGNED}; stopped before "
errline=$(both | grep -F -- "$prefix" | head -1)
if [ -z "$errline" ]; then problems+=("no line beginning '$prefix'")
else
  case "$errline" in *" (Req 2.36)") ;; *) problems+=("error line does not end ' (Req 2.36)': $errline") ;; esac
  grep -qF "$MAJOR" <<<"${errline#"$prefix"}" || problems+=("error line does not name the tag not moved ($MAJOR) after 'stopped before': $errline")
fi
grep -q "published" "$SB/summary" && problems+=("summary says published after a stop:" "$(show "$SB/summary")")
grep -i "not moved" "$SB/summary" | grep -qF "$MAJOR" || problems+=("summary has no 'not moved' line naming $MAJOR:" "$(show "$SB/summary")")
grep -F "$FULL" "$SB/summary" | grep -iv "not moved" | grep -qi "moved" || problems+=("summary has no 'moved' line (not 'not moved') naming $FULL:" "$(show "$SB/summary")")
if [ ${#problems[@]} -eq 0 ]; then pass "4 major.minor reads back on another digest: stop, major untouched, error and summary"
else fail "4 major.minor reads back on another digest: stop, major untouched, error and summary" "${problems[@]}" "stdout+stderr:" "$(both | sed 's/^/  /')"; fi

# --- 5. the full tag reads back elsewhere: nothing further written ----------
fresh; I="$IMAGE" D="$SIGNED" T=$(printf '%s\n' "$MAJOR" "$MINOR" "$FULL") N=valkey
printf '%s\n' "$OTHER" > "$SB/divert/9.1.3-alpine3.23"
run
problems=()
[ "$(rc)" = 1 ] || problems+=("exit: $(rc), wanted 1")
[ "$(writes | tr '\n' ' ')" = "9.1.3-alpine3.23 " ] || problems+=("writes: '$(writes | tr '\n' ' ')', wanted only 9.1.3-alpine3.23")
errline=$(both | grep -F -- "::error::valkey: tag ${FULL} resolves to ${OTHER}, not the signed digest ${SIGNED}; stopped before " | head -1)
{ [ -n "$errline" ] && grep -qF "$MINOR" <<<"$errline" && grep -qF "$MAJOR" <<<"$errline"; } || problems+=("no ::error:: line for ${FULL} naming both tags not moved ($MINOR, $MAJOR)")
for t in "$MINOR" "$MAJOR"; do
  grep -i "not moved" "$SB/summary" | grep -qF "$t" || problems+=("summary has no 'not moved' line naming $t:" "$(show "$SB/summary")")
done
if [ ${#problems[@]} -eq 0 ]; then pass "5 the full tag reads back on another digest: no further write, both aliases named not moved"
else fail "5 the full tag reads back on another digest: no further write, both aliases named not moved" "${problems[@]}" "stdout+stderr:" "$(both | sed 's/^/  /')"; fi

# --- 6. a failing write stops the run, naming the tag ------------------------
fresh; I="$IMAGE" D="$SIGNED" T=$(printf '%s\n' "$MAJOR" "$MINOR" "$FULL") N=valkey
: > "$SB/fail-write/9.1-alpine3.23"
run
problems=()
[ "$(rc)" = 1 ] || problems+=("exit: $(rc), wanted 1")
want_events="write 9.1.3-alpine3.23 from ${IMAGE}@${SIGNED}
read 9.1.3-alpine3.23
write 9.1-alpine3.23 from ${IMAGE}@${SIGNED}"
[ "$(tag_events)" = "$want_events" ] || problems+=("crane events (no read of the failed tag, major never written):" "$(show "$SB/events")" "wanted:" "$(sed 's/^/  /' <<<"$want_events")")
both | grep -F "::error::" | grep -F "valkey" | grep -qF "$MINOR" || problems+=("no ::error:: line naming valkey and $MINOR")
grep -i "not moved" "$SB/summary" | grep -qF "$MAJOR" || problems+=("summary has no 'not moved' line naming $MAJOR:" "$(show "$SB/summary")")
grep -q "published" "$SB/summary" && problems+=("summary says published after a stop:" "$(show "$SB/summary")")
if [ ${#problems[@]} -eq 0 ]; then pass "6 the major.minor write fails: stop naming it, major untouched"
else fail "6 the major.minor write fails: stop naming it, major untouched" "${problems[@]}" "stdout+stderr:" "$(both | sed 's/^/  /')"; fi

# --- 7. a malformed RUN_SHA: exit 2, nothing written (Req 2.34) -------------
for bad in "4a12e72" "${TIP}0" "${TIP%?}" "$(tr 'a-f' 'A-F' <<<"$TIP")" "g${TIP#?}"; do
  fresh; I="$IMAGE" D="$SIGNED" T=$(printf '%s\n' "$FULL" "$MINOR" "$MAJOR") N=valkey R="$bad"
  run
  if [ "$(rc)" = 2 ] && both | grep -q "RUN_SHA" && [ ! -s "$SB/crane.log" ]; then
    pass "7 RUN_SHA '$bad' refused: exit 2 naming it, no crane call"
  else
    fail "7 RUN_SHA '$bad' refused: exit 2 naming it, no crane call" "exit: $(rc), wanted 2" "crane calls:" "$(show "$SB/crane.log")" "stdout+stderr:" "$(both | sed 's/^/  /')"
  fi
done

# --- 8. main has moved on by a change to valkey: no tag moved, the skip named (Req 2.34)
# e.g. a re-run of nightly 39402331027 on its original commit after a valkey
# bump merged: the aliases would have gone back to the older build. The
# compare answer (fresh's default) lists image/valkey/image.yaml.
fresh; I="$IMAGE" D="$SIGNED" T=$(printf '%s\n' "$MAJOR" "$MINOR" "$FULL") N=valkey R="$BEHIND"
run
problems=()
[ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
[ ! -s "$SB/crane.log" ] || problems+=("crane called:" "$(show "$SB/crane.log")")
grep -qE "^git ls-remote ${SERVER}/${REPO}(\.git)? refs/heads/main " "$SB/git.log" \
  || problems+=("no 'git ls-remote ${SERVER}/${REPO} refs/heads/main' read; git calls:" "$(show "$SB/git.log")")
skip="valkey: not tagged: built from ${BEHIND:0:7}, main is now at ${TIP:0:7}, which changes valkey: image/valkey/image.yaml (Req 2.34)"
grep -qxF "::notice::${skip}" "$SB/stdout" || problems+=("stdout has no line '::notice::${skip}':" "$(show "$SB/stdout")")
grep -qF "$skip" "$SB/summary" || problems+=("summary does not name the skip '${skip}':" "$(show "$SB/summary")")
grep -q "published" "$SB/summary" && problems+=("summary says published:" "$(show "$SB/summary")")
for t in 9.1.3-alpine3.23 9.1-alpine3.23 9-alpine3.23; do
  [ "$(cat "$SB/registry/$t")" = "$OLD" ] || problems+=("tag $t moved to $(cat "$SB/registry/$t"), wanted it left on $OLD")
done
if [ ${#problems[@]} -eq 0 ]; then pass "8 built from a commit main has left: no crane call, exit 0, notice and summary name the skip"
else fail "8 built from a commit main has left: no crane call, exit 0, notice and summary name the skip" "${problems[@]}" "stderr:" "$(show "$SB/stderr")"; fi

# --- 9. main's tip cannot be read: no tag moved, exit 1 naming the read -----
tip_unknown_case() { # label; the sandbox is set up by the caller
  local label="$1" problems=()
  [ "$(rc)" = 1 ] || problems+=("exit: $(rc), wanted 1")
  [ ! -s "$SB/crane.log" ] || problems+=("crane called on an unknown tip:" "$(show "$SB/crane.log")")
  both | grep -F "${SERVER}/${REPO}" | grep -qF "refs/heads/main" \
    || problems+=("no line naming the read (${SERVER}/${REPO}, refs/heads/main)")
  grep -q "published" "$SB/summary" && problems+=("summary says published:" "$(show "$SB/summary")")
  [ ${#extra[@]} -eq 0 ] || problems+=("${extra[@]}")
  if [ ${#problems[@]} -eq 0 ]; then pass "9 $label"
  else fail "9 $label" "${problems[@]}" "git calls:" "$(show "$SB/git.log")" "stdout+stderr:" "$(both | sed 's/^/  /')"; fi
}
fresh; I="$IMAGE" D="$SIGNED" T=$(printf '%s\n' "$FULL" "$MINOR" "$MAJOR") N=valkey
: > "$SB/git-fail"
run
extra=()
[ "$(grep -c "ls-remote" "$SB/git.log")" -eq 4 ] || extra+=("ls-remote attempts: $(grep -c "ls-remote" "$SB/git.log"), wanted 4 (three retries, DHC_RETRY_RESTS='0 0 0')")
tip_unknown_case "(a) ls-remote fails every time: retried, then exit 1 naming the read, no crane call"
fresh; I="$IMAGE" D="$SIGNED" T=$(printf '%s\n' "$FULL" "$MINOR" "$MAJOR") N=valkey
: > "$SB/tip"
run
extra=()
tip_unknown_case "(b) ls-remote lists no main: exit 1 naming the read, no crane call"

# --- 10. built from main's tip: the tip is read before any crane call -------
fresh; I="$IMAGE" D="$SIGNED" T=$(printf '%s\n' "$FULL" "$MINOR" "$MAJOR") N=valkey
run
problems=()
[ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
grep -qE "^git ls-remote ${SERVER}/${REPO}(\.git)? refs/heads/main \(crane calls before: 0\)$" "$SB/git.log" \
  || problems+=("main's tip not read with ls-remote before the first crane call; git calls:" "$(show "$SB/git.log")")
[ "$(writes | wc -l)" -eq 3 ] || problems+=("writes: $(writes | tr '\n' ' '), wanted three")
! grep -qE "/compare/[0-9a-f]{40}\.\.\.${TIP}( |$)" "$SB/curl.log" || problems+=("GitHub asked for a compare with main's tip although it is RUN_SHA:" "$(show "$SB/curl.log")")
if [ ${#problems[@]} -eq 0 ]; then pass "10 built from main's tip: tip read before any crane call, the three tags written"
else fail "10 built from main's tip: tip read before any crane call, the three tags written" "${problems[@]}" "stdout+stderr:" "$(both | sed 's/^/  /')"; fi

# --- 11. a TAGS line outside IMAGE's repository: exit 2 naming it, before any crane call
# the meta step always writes <image>:<tag>; a bare '9.1.3' would have gone to
# Docker Hub's library/9.1.3 by 'crane copy'
for bad in "9.1.3" "docker.io/library/valkey:9.1.3" "ghcr.io/mm-weber/valkey-compat:9.1.3" "${IMAGE}" "ghcr.io/other/valkey:9.1.3-alpine3.23"; do
  fresh; I="$IMAGE" D="$SIGNED" T=$(printf '%s\n' "$FULL" "$MINOR" "$bad" "$MAJOR") N=valkey
  run
  problems=()
  [ "$(rc)" = 2 ] || problems+=("exit: $(rc), wanted 2")
  both | grep -qF -- "'$bad'" || problems+=("no line names the line in quotes, '$bad'")
  [ ! -s "$SB/crane.log" ] || problems+=("crane called:" "$(show "$SB/crane.log")")
  for t in 9.1.3-alpine3.23 9.1-alpine3.23 9-alpine3.23; do
    [ "$(cat "$SB/registry/$t")" = "$OLD" ] || problems+=("tag $t moved to $(cat "$SB/registry/$t"), wanted it left on $OLD")
  done
  if [ ${#problems[@]} -eq 0 ]; then pass "11 TAGS line '$bad' (not ${IMAGE}:<tag>) refused: exit 2 naming it, no crane call"
  else fail "11 TAGS line '$bad' (not ${IMAGE}:<tag>) refused: exit 2 naming it, no crane call" "${problems[@]}" "stdout+stderr:" "$(both | sed 's/^/  /')"; fi
done

# --- 12. a failed read-back stops the leg naming the read, never an empty digest
fresh; I="$IMAGE" D="$SIGNED" T=$(printf '%s\n' "$MAJOR" "$MINOR" "$FULL") N=valkey
: > "$SB/fail-read/9.1-alpine3.23"
run
problems=()
[ "$(rc)" = 1 ] || problems+=("exit: $(rc), wanted 1")
[ "$(writes | tr '\n' ' ')" = "9.1.3-alpine3.23 9.1-alpine3.23 " ] || problems+=("writes: '$(writes | tr '\n' ' ')', wanted 9.1.3-alpine3.23 9.1-alpine3.23 (major never written)")
[ "$(cat "$SB/registry/9-alpine3.23")" = "$OLD" ] || problems+=("major tag moved to $(cat "$SB/registry/9-alpine3.23"), wanted it left on $OLD")
prefix="::error::valkey: reading tag ${MINOR} back failed"
errline=$(both | grep -F -- "$prefix" | head -1)
if [ -z "$errline" ]; then problems+=("no line beginning '$prefix'")
else grep -qF "$MAJOR" <<<"${errline#"$prefix"}" || problems+=("error line does not name the tag not moved ($MAJOR): $errline"); fi
both | grep -qF "resolves to , not" && problems+=("a line says the tag resolves to an empty digest:" "$(both | grep -F "resolves to , not" | sed 's/^/  /')")
grep -q "published" "$SB/summary" && problems+=("summary says published after a stop:" "$(show "$SB/summary")")
if [ ${#problems[@]} -eq 0 ]; then pass "12 the major.minor read-back fails: stop naming the read and the tag not moved, no empty digest"
else fail "12 the major.minor read-back fails: stop naming the read and the tag not moved, no empty digest" "${problems[@]}" "stdout+stderr:" "$(both | sed 's/^/  /')"; fi

# --- 13. after a mismatch the summary's moved and not moved lines share no tag
summary_case() { # label divert-tag want-moved want-not-moved
  local label="$1" problems=() t m n
  fresh; I="$IMAGE" D="$SIGNED" T=$(printf '%s\n' "$MAJOR" "$MINOR" "$FULL") N=valkey
  printf '%s\n' "$OTHER" > "$SB/divert/$2"
  run
  [ "$(rc)" = 1 ] || problems+=("exit: $(rc), wanted 1")
  grep -qxF "moved: $3" "$SB/summary" || problems+=("summary has no line 'moved: $3'")
  grep -qxF "not moved: $4" "$SB/summary" || problems+=("summary has no line 'not moved: $4'")
  m=$(sed -n 's/^moved: //p' "$SB/summary"); n=$(sed -n 's/^not moved: //p' "$SB/summary")
  for t in $m; do
    grep -qwF -- "$t" <<<"$n" && problems+=("$t is on both the moved and the not moved line")
  done
  if [ ${#problems[@]} -eq 0 ]; then pass "13 $label"
  else fail "13 $label" "${problems[@]}" "summary:" "$(show "$SB/summary")"; fi
}
summary_case "(a) major.minor reads back elsewhere: moved full and major.minor, not moved major only" 9.1-alpine3.23 "$FULL $MINOR" "$MAJOR"
summary_case "(b) the full tag reads back elsewhere: moved full, not moved major.minor and major" 9.1.3-alpine3.23 "$FULL" "$MINOR $MAJOR"

# --- 14. the tip is compared in full: a tip sharing the first 7 characters skips
fresh; I="$IMAGE" D="$SIGNED" T=$(printf '%s\n' "$FULL" "$MINOR" "$MAJOR") N=valkey
near="${TIP:0:7}$(printf '0%.0s' $(seq 33))"
printf '%s\n' "$near" > "$SB/tip"
run
problems=()
[ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
[ ! -s "$SB/crane.log" ] || problems+=("crane called:" "$(show "$SB/crane.log")")
grep -q "not tagged" "$SB/summary" || problems+=("summary does not name the skip:" "$(show "$SB/summary")")
if [ ${#problems[@]} -eq 0 ]; then pass "14 main at $near (same first 7 characters as RUN_SHA): skipped, no crane call"
else fail "14 main at $near (same first 7 characters as RUN_SHA): skipped, no crane call" "${problems[@]}" "stdout+stderr:" "$(both | sed 's/^/  /')"; fi

# --- 15. only exactly refs/heads/main is read from the listing --------------
# (a) other refs on the leg's commit listed around a main that has moved on: skip
fresh; I="$IMAGE" D="$SIGNED" T=$(printf '%s\n' "$FULL" "$MINOR" "$MAJOR") N=valkey
printf '%s\trefs/heads/main-old\n%s\trefs/heads/mainline\n' "$TIP" "$TIP" > "$SB/ls-before"
printf '%s\trefs/heads/main-old\n' "$TIP" > "$SB/ls-after"
printf '%s\n' "$BEHIND" > "$SB/tip"
run
problems=()
[ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
[ ! -s "$SB/crane.log" ] || problems+=("crane called:" "$(show "$SB/crane.log")")
grep -qF "main is now at ${BEHIND:0:7}" "$SB/summary" || problems+=("summary does not name main at ${BEHIND:0:7}:" "$(show "$SB/summary")")
if [ ${#problems[@]} -eq 0 ]; then pass "15 (a) main-old and mainline on the leg's commit, main elsewhere: skipped"
else fail "15 (a) main-old and mainline on the leg's commit, main elsewhere: skipped" "${problems[@]}" "stdout+stderr:" "$(both | sed 's/^/  /')"; fi
# (b) other refs elsewhere listed before main on the leg's commit: tagged
fresh; I="$IMAGE" D="$SIGNED" T=$(printf '%s\n' "$FULL" "$MINOR" "$MAJOR") N=valkey
printf '%s\trefs/heads/main-old\n%s\trefs/heads/mainline\n' "$BEHIND" "$BEHIND" > "$SB/ls-before"
run
problems=()
[ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
[ "$(writes | wc -l)" -eq 3 ] || problems+=("writes: '$(writes | tr '\n' ' ')', wanted three")
if [ ${#problems[@]} -eq 0 ]; then pass "15 (b) main-old and mainline elsewhere, main on the leg's commit: the three tags written"
else fail "15 (b) main-old and mainline elsewhere, main on the leg's commit: the three tags written" "${problems[@]}" "stdout+stderr:" "$(both | sed 's/^/  /')"; fi
# (c) only main-old and mainline listed, no main: exit 1, no crane call
fresh; I="$IMAGE" D="$SIGNED" T=$(printf '%s\n' "$FULL" "$MINOR" "$MAJOR") N=valkey
printf '%s\trefs/heads/main-old\n%s\trefs/heads/mainline\n' "$TIP" "$TIP" > "$SB/ls-before"
: > "$SB/tip"
run
extra=()
tip_unknown_case "(c) ls-remote lists main-old and mainline but no main: exit 1 naming the read, no crane call"

# --- 16. tags with the same number of parts keep their input order -----------
same_case() { # label tags-in-input-order...
  local label="$1"; shift
  fresh; I="$IMAGE" D="$SIGNED" T=$(printf '%s\n' "$@") N=valkey
  run
  local want="" t problems=()
  for t in "$@"; do want+="${t##*:} "; done
  [ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
  [ "$(writes | tr '\n' ' ')" = "$want" ] || problems+=("writes: '$(writes | tr '\n' ' ')', wanted '$want'")
  if [ ${#problems[@]} -eq 0 ]; then pass "16 $label"; else fail "16 $label" "${problems[@]}" "stdout+stderr:" "$(both | sed 's/^/  /')"; fi
}
same_case "(a) 9.1-alpine3.23 then 9.1-alpine3.23-dev: written in that order" "$MINOR" "$IMAGE:9.1-alpine3.23-dev"
same_case "(b) 9.1-alpine3.23-dev then 9.1-alpine3.23: written in that order" "$IMAGE:9.1-alpine3.23-dev" "$MINOR"

# --- 17. blank lines in TAGS are skipped -------------------------------------
fresh; I="$IMAGE" D="$SIGNED" T=$(printf '\n%s\n\n%s\n\n%s\n\n' "$MAJOR" "$MINOR" "$FULL") N=valkey
run
problems=()
[ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
[ "$(writes | tr '\n' ' ')" = "9.1.3-alpine3.23 9.1-alpine3.23 9-alpine3.23 " ] || problems+=("writes: '$(writes | tr '\n' ' ')', wanted 9.1.3-alpine3.23 9.1-alpine3.23 9-alpine3.23")
grep -qxF "valkey: published 3 tag(s) on ${SIGNED}" "$SB/summary" || problems+=("summary line 'valkey: published 3 tag(s) on ${SIGNED}' missing:" "$(show "$SB/summary")")
if [ ${#problems[@]} -eq 0 ]; then pass "17 blank lines in TAGS skipped: the three tags written, 3 published"
else fail "17 blank lines in TAGS skipped: the three tags written, 3 published" "${problems[@]}" "stdout+stderr:" "$(both | sed 's/^/  /')"; fi

# --- 18. main moved on: skipped only when the move changes this definition's inputs (Req 2.34, decision B)
# The nightly's grafana leg was built from BEHIND; while it ran a merge moved
# main to TIP. The compare answer lists what changed between the two. A skip
# is right only when TIP's own push run releases grafana anyway, i.e. when
# the push-time selection of build.yml's "affected definitions" picks it.
GIMAGE="ghcr.io/mm-weber/grafana"
GFULL="$GIMAGE:12.3.1-alpine3.23"; GMINOR="$GIMAGE:12.3-alpine3.23"; GMAJOR="$GIMAGE:12-alpine3.23"
grafana_case() { # sets up a fresh sandbox for grafana built from BEHIND, main at TIP, compare.json listing the paths given
  fresh; I="$GIMAGE" D="$SIGNED" T=$(printf '%s\n' "$GMAJOR" "$GMINOR" "$GFULL") N=grafana R="$BEHIND"
  compare_files "$@"
}
compare_read() { # the checks every case of 18 shares: the compare url asked, before any crane call, the token never in argv but on stdin or in a file
  grep -qE "^curl .*${API//./\\.}/repos/${REPO}/compare/${BEHIND}\.\.\.${TIP}( |$).*\(crane calls before: 0\)$" "$SB/curl.log" \
    || problems+=("compare ${API}/repos/${REPO}/compare/${BEHIND}...${TIP} not asked before the first crane call; curl calls:" "$(show "$SB/curl.log")")
  ! grep -qF "$TOKEN" "$SB/curl.log" || problems+=("the token is in curl's arguments:" "$(show "$SB/curl.log")")
  grep -qF "$TOKEN" "$SB/curl.secrets" || problems+=("the token reached curl neither on stdin nor in a header or config file")
}
tagged_case() { # label: grafana tagged, the summary naming the move
  local label="$1"
  run
  problems=()
  [ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
  compare_read
  [ "$(writes | tr '\n' ' ')" = "12.3.1-alpine3.23 12.3-alpine3.23 12-alpine3.23 " ] || problems+=("writes: '$(writes | tr '\n' ' ')', wanted 12.3.1-alpine3.23 12.3-alpine3.23 12-alpine3.23")
  grep -qE "main moved to ${TIP:0:7}[0-9a-f]* without changing grafana" "$SB/summary" || problems+=("summary has no 'main moved to ${TIP:0:7} without changing grafana':" "$(show "$SB/summary")")
  grep -qxF "grafana: published 3 tag(s) on ${SIGNED}" "$SB/summary" || problems+=("summary line 'grafana: published 3 tag(s) on ${SIGNED}' missing:" "$(show "$SB/summary")")
  grep -q "not tagged" "$SB/summary" && problems+=("summary says not tagged:" "$(show "$SB/summary")")
  if [ ${#problems[@]} -eq 0 ]; then pass "18 $label"
  else fail "18 $label" "${problems[@]}" "stdout+stderr:" "$(both | sed 's/^/  /')"; fi
}
skipped_case() { # label path: grafana not tagged, the notice naming the path
  local label="$1" path="$2" skip
  run
  problems=()
  [ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
  compare_read
  [ ! -s "$SB/crane.log" ] || problems+=("crane called:" "$(show "$SB/crane.log")")
  skip="grafana: not tagged: built from ${BEHIND:0:7}, main is now at ${TIP:0:7}, which changes grafana: ${path} (Req 2.34)"
  grep -qxF "::notice::${skip}" "$SB/stdout" || problems+=("stdout has no line '::notice::${skip}':" "$(show "$SB/stdout")")
  grep -qF "$skip" "$SB/summary" || problems+=("summary does not name the skip '${skip}':" "$(show "$SB/summary")")
  grep -q "published" "$SB/summary" && problems+=("summary says published:" "$(show "$SB/summary")")
  if [ ${#problems[@]} -eq 0 ]; then pass "18 $label"
  else fail "18 $label" "${problems[@]}" "stdout+stderr:" "$(both | sed 's/^/  /')"; fi
}
unknown_case() { # label; run by the caller: no tag moved, exit 1, the ::error:: line naming the reason matches the pattern in WHY
  local label="$1"
  problems=()
  [ "$(rc)" = 1 ] || problems+=("exit: $(rc), wanted 1")
  [ ! -s "$SB/crane.log" ] || problems+=("crane called on an unknown change set:" "$(show "$SB/crane.log")")
  both | grep -F "::error::" | grep -F "grafana" | grep -qiE -- "$WHY" || problems+=("no ::error:: line naming grafana and the reason (/$WHY/)")
  grep -q "published" "$SB/summary" && problems+=("summary says published:" "$(show "$SB/summary")")
  [ ${#extra[@]} -eq 0 ] || problems+=("${extra[@]}")
  if [ ${#problems[@]} -eq 0 ]; then pass "18 $label"
  else fail "18 $label" "${problems[@]}" "curl calls:" "$(show "$SB/curl.log")" "stdout+stderr:" "$(both | sed 's/^/  /')"; fi
}

# (a) a docs-only merge: grafana's security fix is not held back
grafana_case docs/user-manual.md
tagged_case "(a) main moved by docs/user-manual.md only: grafana tagged, the move named in the summary"
# (b) the move changes grafana's own definition: skipped, naming the first matching path
grafana_case docs/user-manual.md image/grafana/image.yaml image/valkey/image.yaml
skipped_case "(b) main moved by image/grafana/image.yaml: not tagged, the notice naming the path" image/grafana/image.yaml
# (c) the move changes build.yml only: its push run selects no definition
# from it (build.yml picks one only on a pull request), so a skip would hold
# grafana back: tagged
grafana_case docs/user-manual.md .github/workflows/build.yml
tagged_case "(c) main moved by .github/workflows/build.yml only (no definition picked on push): grafana tagged"
# (d) another definition's input only: grafana tagged
grafana_case image/valkey/image.yaml
tagged_case "(d) main moved by image/valkey/image.yaml only (another definition's input): grafana tagged"
# (e) the compare cannot be read: retried, then exit 1
grafana_case docs/user-manual.md
: > "$SB/curl-fail"
WHY="compare"
run
n=$(grep -c "/compare/" "$SB/curl.log")
extra=()
[ "$n" -eq 4 ] || extra+=("compare attempts: $n, wanted 4 (three retries, DHC_RETRY_RESTS='0 0 0')")
unknown_case "(e) the compare fails every try: retried, exit 1 naming the compare, no crane call"
# (f) 300 files: GitHub lists no more, the change set may be cut short
grafana_case $(for i in $(seq 300); do printf 'docs/page-%03d.md\n' "$i"; done)
WHY="300"; extra=()
run
unknown_case "(f) the compare lists 300 files (possibly cut short): exit 1 naming it, no crane call"
# (g) diverged: RUN_SHA is not an ancestor of the tip
grafana_case docs/user-manual.md
sed -i 's/"status":"ahead"/"status":"diverged"/; s/"behind_by":0/"behind_by":2/' "$SB/compare.json"
WHY="diverged"; extra=()
run
unknown_case "(g) the compare says diverged (RUN_SHA not an ancestor of the tip): exit 1 naming it, no crane call"
# (h) no files list in the answer
grafana_case docs/user-manual.md
printf '{"status":"ahead","ahead_by":1,"behind_by":0,"total_commits":1}\n' > "$SB/compare.json"
WHY="files"; extra=()
run
unknown_case "(h) the compare answer carries no files list: exit 1 naming it, no crane call"
# (i) grafana's own definition among 40 docs files: found wherever it is listed
grafana_case $(for i in $(seq 20); do printf 'docs/page-%03d.md\n' "$i"; done) image/grafana/image.yaml $(for i in $(seq 21 40); do printf 'docs/page-%03d.md\n' "$i"; done)
skipped_case "(i) main moved by image/grafana/image.yaml among 40 docs files: not tagged, the notice naming the path" image/grafana/image.yaml

# --- 19. a tag already on a build of a newer commit is never moved back (Req 2.34)
# Monday's nightly (commit MON) rebuilt grafana with a package security fix
# and moved its tags; a re-run of Sunday's failed grafana leg (RUN_SHA
# BEHIND, older) finds main moved by docs only, so decision B alone would
# move the tags back to Sunday's unpatched build. Before any write each tag
# on another digest has its build commit read from the provenance record and
# compared with RUN_SHA: ahead keeps every tag where it is.
MON="e0ad2f0483e3277a7f2352880a1687c30e8df77e"
NEWER="sha256:$(printf 'd%.0s' $(seq 64))"
GTAGS="12.3.1-alpine3.23 12.3-alpine3.23 12-alpine3.23"
served_case() { # served_case <commit the served build was made from> vcs|wfsha|none [compare status]: grafana built from BEHIND, main at TIP moved by docs only, its three tags on NEWER
  fresh; I="$GIMAGE" D="$SIGNED" T=$(printf '%s\n' "$GMAJOR" "$GMINOR" "$GFULL") N=grafana R="$BEHIND"
  compare_files docs/user-manual.md
  local t
  for t in $GTAGS; do printf '%s\n' "$NEWER" > "$SB/registry/$t"; done
  record "$NEWER" "$1" "$2" "${4:-}"
  [ -z "${3:-}" ] || compare_to "$1" "$3"
}
stays() { # the three tags still on NEWER, nothing written
  local t
  [ -z "$(writes)" ] || problems+=("writes: '$(writes | tr '\n' ' ')', wanted none")
  for t in $GTAGS; do
    [ "$(cat "$SB/registry/$t")" = "$NEWER" ] || problems+=("tag $t moved to $(cat "$SB/registry/$t"), wanted it left on $NEWER")
  done
}
moves() { # the three tags written in order and on SIGNED, the run published
  [ "$(writes | tr '\n' ' ')" = "$GTAGS " ] || problems+=("writes: '$(writes | tr '\n' ' ')', wanted $GTAGS")
  grep -qxF "grafana: published 3 tag(s) on ${SIGNED}" "$SB/summary" || problems+=("summary line 'grafana: published 3 tag(s) on ${SIGNED}' missing:" "$(show "$SB/summary")")
  grep -q "not tagged" "$SB/summary" && problems+=("summary says not tagged:" "$(show "$SB/summary")")
}
asked_before_write() { # <head>: the compare BEHIND...<head> was asked before the first crane tag
  local line before first
  line=$(grep -E "/compare/${BEHIND}\.\.\.$1( |$)" "$SB/curl.log" | head -1)
  if [ -z "$line" ]; then problems+=("compare ${BEHIND}...$1 (RUN_SHA against the served build's commit) never asked; curl calls:" "$(show "$SB/curl.log")"); return; fi
  before=$(sed -n 's/.*(crane calls before: \([0-9]*\))$/\1/p' <<<"$line")
  first=$(grep -n '^crane tag ' "$SB/crane.log" | head -1 | cut -d: -f1)
  [ -z "$first" ] || [ "$before" -lt "$first" ] || problems+=("compare ${BEHIND}...$1 asked after $before crane calls, the first crane tag was call $first")
}
report19() { if [ ${#problems[@]} -eq 0 ]; then pass "19 $1"; else fail "19 $1" "${problems[@]}" "crane calls:" "$(show "$SB/crane.log")" "curl calls:" "$(show "$SB/curl.log")" "stdout+stderr:" "$(both | sed 's/^/  /')"; fi; }

# (a) Sunday's re-run against Monday's tags: no tag moves
served_case "$MON" vcs ahead
run; problems=()
[ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
stays
asked_before_write "$MON"
pat="grafana: not tagged: (${GIMAGE//./\\.}:)?(12\.3\.1|12\.3|12)-alpine3\.23 already serves a build of ${MON:0:7}, newer than ${BEHIND:0:7} \(Req 2\.34\)"
grep -qE "^::notice::${pat}$" "$SB/stdout" || problems+=("stdout has no line matching '::notice::${pat}':" "$(show "$SB/stdout")")
grep -qE "${pat}" "$SB/summary" || problems+=("summary does not name the hold ('${pat}'):" "$(show "$SB/summary")")
grep -q "published" "$SB/summary" && problems+=("summary says published:" "$(show "$SB/summary")")
report19 "(a) Sunday's re-run, tags on Monday's newer build (compare ahead): no tag moved, exit 0, notice and summary name it"

# (b) the tags serve an older build: they move
served_case "$OLDSHA" vcs behind
run; problems=()
[ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
moves
asked_before_write "$OLDSHA"
report19 "(b) tags on a build of an older commit (compare behind): the three tags moved"
served_case "$OLDSHA" wfsha behind
run; problems=()
[ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
moves
asked_before_write "$OLDSHA"
report19 "(b) the record names the commit in github_workflow_sha only (older): read there, the three tags moved"
served_case "$MON" wfsha ahead
run; problems=()
[ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
stays
asked_before_write "$MON"
report19 "(b) the record names a newer commit in github_workflow_sha only: read there, no tag moved"

# (c) first publish: no tag there yet
served_case "$MON" vcs ahead
for t in $GTAGS; do rm -f "$SB/registry/$t"; done
run; problems=()
[ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
moves
report19 "(c) first publish, no tag there yet: the three tags written"

# (d) a re-run on the same commit (identical): moves
served_case "$BEHIND" vcs identical
run; problems=()
[ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
moves
report19 "(d) tags on another build of the same commit (identical): the three tags moved"

# (e) the served digest has no record: treated as older, with a warning
served_case "$MON" none
run; problems=()
[ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
moves
pat="^::warning::grafana: (${GIMAGE//./\\.}:)?(12\.3\.1|12\.3|12)-alpine3\.23 has no build record \(published before provenance mode=max\), treated as older$"
grep -qE "${pat}" "$SB/stdout" || problems+=("stdout has no line matching '${pat}':" "$(show "$SB/stdout")")
report19 "(e) the served digest has no provenance record: moved, with a warning"

# (f) diverged: exit 1, nothing written
served_case "$MON" vcs diverged
run; problems=()
[ "$(rc)" = 1 ] || problems+=("exit: $(rc), wanted 1")
stays
asked_before_write "$MON"
both | grep -F "::error::" | grep -F "grafana" | grep -qi "diverged" || problems+=("no ::error:: line naming grafana and diverged")
grep -q "published" "$SB/summary" && problems+=("summary says published:" "$(show "$SB/summary")")
report19 "(f) RUN_SHA and the served build's commit diverged: exit 1 naming it, no write"

# --- 20. the build record read, the same commit by a later run, the compare's status named (Req 2.34)
err20() { # <pattern>: a line on stdout or stderr matches the extended regex
  both | grep -qE -- "$1" || problems+=("no line matching '$1'")
}
report20() { if [ ${#problems[@]} -eq 0 ]; then pass "20 $1"; else fail "20 $1" "${problems[@]}" "crane calls:" "$(show "$SB/crane.log")" "curl calls:" "$(show "$SB/curl.log")" "stdout+stderr:" "$(both | sed 's/^/  /')"; fi; }
GTAG_RE="(${GIMAGE//./\\.}:)?(12\.3\.1|12\.3|12)-alpine3\.23"

# (a) the provenance blob cannot be read (503): the tags serve Monday's newer
# build; a failed read must not look like 'no record' and hand the tags back
# to the older build
served_case "$MON" vcs ahead
: > "$SB/fail-blob"
run; problems=()
[ "$(rc)" = 1 ] || problems+=("exit: $(rc), wanted 1")
stays
err20 "^::error::grafana: the build record of ${GTAG_RE} could not be read; no tag moved \(Req 2\.34\)$"
both | grep -q "has no build record" && problems+=("the failed read is reported as no record:" "$(both | grep "has no build record" | sed 's/^/  /')")
grep -q "published" "$SB/summary" && problems+=("summary says published:" "$(show "$SB/summary")")
report20 "(a) crane blob of the provenance record fails (503): exit 1 naming the record, no write"
# (b) the attestation manifest cannot be read (503)
served_case "$MON" vcs ahead
: > "$SB/fail-manifest-at"
run; problems=()
[ "$(rc)" = 1 ] || problems+=("exit: $(rc), wanted 1")
stays
err20 "^::error::grafana: the build record of ${GTAG_RE} could not be read; no tag moved \(Req 2\.34\)$"
both | grep -q "has no build record" && problems+=("the failed read is reported as no record:" "$(both | grep "has no build record" | sed 's/^/  /')")
report20 "(b) crane manifest of the attestation manifest fails (503): exit 1 naming the record, no write"
# (c) a record read that names no commit: 'no record', treated as older
served_case "$MON" nocommit
run; problems=()
[ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
moves
grep -qE "^::warning::grafana: ${GTAG_RE} has no build record \(published before provenance mode=max\), treated as older$" "$SB/stdout" \
  || problems+=("stdout has no 'has no build record' warning:" "$(show "$SB/stdout")")
report20 "(c) the record is read and names no commit: moved, with the no-record warning"

# (d) the same commit by a later run: Monday's and Tuesday's nightlies both
# built commit BEHIND, Tuesday's (run 100000000000) with a package fix; a
# re-run of Monday's failed leg (run 99999999999) must not move the tags back.
# The run ids differ in length, so a comparison as text would get them wrong.
served_case "$BEHIND" vcs "" 100000000000
RUNID=99999999999
run; problems=()
[ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
stays
pat="grafana: not tagged: ${GTAG_RE} already serves a later build of the same commit \(run 100000000000, this is run 99999999999\) \(Req 2\.34\)"
grep -qE "^::notice::${pat}$" "$SB/stdout" || problems+=("stdout has no line matching '::notice::${pat}':" "$(show "$SB/stdout")")
grep -qE "${pat}" "$SB/summary" || problems+=("summary does not name the hold ('${pat}'):" "$(show "$SB/summary")")
grep -q "published" "$SB/summary" && problems+=("summary says published:" "$(show "$SB/summary")")
report20 "(d) the tags serve a later run (100000000000) of the same commit, this is run 99999999999: no tag moved, exit 0, notice and summary name it"
# (e) the same run: moves
served_case "$BEHIND" vcs "" 39800000000
run; problems=()
[ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
moves
report20 "(e) the tags serve the same run of the same commit: the three tags moved"
# (f) an earlier run of the same commit: moves (as text 99999999999 sorts after 100000000000)
served_case "$BEHIND" vcs "" 99999999999
RUNID=100000000000
run; problems=()
[ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
moves
report20 "(f) the tags serve an earlier run (99999999999) of the same commit, this is run 100000000000: the three tags moved"
# (g) the same commit, the record names no run id: treated as older, with a warning
served_case "$BEHIND" vcs
run; problems=()
[ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
moves
grep -E "^::warning::grafana: " "$SB/stdout" | grep -qF "treated as older" \
  || problems+=("stdout has no ::warning:: line for grafana saying the build without a run id is treated as older:" "$(show "$SB/stdout")")
report20 "(g) the same commit, no run id in the record: moved, with a warning"

# (h) the compare status named: diverged says neither build is newer
served_case "$MON" vcs diverged
run; problems=()
[ "$(rc)" = 1 ] || problems+=("exit: $(rc), wanted 1")
stays
err20 "^::error::grafana: ${GTAG_RE} serves a build of ${MON:0:7}; the compare status against ${BEHIND:0:7} is diverged: neither build is newer \(.*\); no tag moved \(Req 2\.34\)$"
both | grep -qF "(diverged:" && problems+=("the diverged status is named twice ('(diverged:'):" "$(both | grep -F "(diverged:" | sed 's/^/  /')")
report20 "(h) diverged: 'is diverged: neither build is newer', exit 1, no write"
# (i) another status: named as it is, without the diverged bracket
served_case "$MON" vcs sideways
run; problems=()
[ "$(rc)" = 1 ] || problems+=("exit: $(rc), wanted 1")
stays
err20 "^::error::grafana: ${GTAG_RE} serves a build of ${MON:0:7}; the compare status against ${BEHIND:0:7} is sideways \(.*\); no tag moved \(Req 2\.34\)$"
both | grep -qiE "neither build is newer|diverged" && problems+=("a status other than diverged is called diverged:" "$(both | grep -iE "neither build is newer|diverged" | sed 's/^/  /')")
report20 "(i) a status 'sideways': 'is sideways' without the diverged bracket, exit 1, no write"
# (j) a compare answer that is not JSON: 'is unreadable', without the bracket
served_case "$MON" vcs
printf 'not json\n' > "$SB/compares/$MON.json"
run; problems=()
[ "$(rc)" = 1 ] || problems+=("exit: $(rc), wanted 1")
stays
err20 "^::error::grafana: ${GTAG_RE} serves a build of ${MON:0:7}; the compare status against ${BEHIND:0:7} is unreadable \(.*\); no tag moved \(Req 2\.34\)$"
both | grep -qiE "neither build is newer|diverged" && problems+=("an unreadable status is called diverged:" "$(both | grep -iE "neither build is newer|diverged" | sed 's/^/  /')")
report20 "(j) a compare answer that is not JSON: 'is unreadable' without the diverged bracket, exit 1, no write"

# (k) the compare of the newer-build check cannot be read: exit 1, no write
# (main's tip is RUN_SHA here, so this compare is the only one asked)
served_case "$MON" vcs ahead
printf '%s\n' "$BEHIND" > "$SB/tip"
: > "$SB/curl-fail"
run; problems=()
[ "$(rc)" = 1 ] || problems+=("exit: $(rc), wanted 1")
stays
grep -qE "/compare/${BEHIND}\.\.\.${MON}( |$)" "$SB/curl.log" || problems+=("compare ${BEHIND}...${MON} never asked:" "$(show "$SB/curl.log")")
both | grep -F "::error::grafana: " | grep -qF "could not be read" || problems+=("no ::error:: line for grafana saying the order could not be read")
grep -q "published" "$SB/summary" && problems+=("summary says published:" "$(show "$SB/summary")")
report20 "(k) the compare against the served build's commit fails every try: exit 1, no write"
# (l) a tag read that fails other than MANIFEST_UNKNOWN is not a first publish
served_case "$OLDSHA" vcs behind
: > "$SB/fail-manifest/12-alpine3.23"
run; problems=()
[ "$(rc)" = 1 ] || problems+=("exit: $(rc), wanted 1")
stays
both | grep -F "::error::grafana: " | grep -F "12-alpine3.23" | grep -qF "could not be read" || problems+=("no ::error:: line for grafana naming 12-alpine3.23 and the failed read")
report20 "(l) crane manifest of the major tag fails (503), the others on an older build: exit 1, no write"
# (m) every tag is checked: only the major tag serves a newer build, all hold
served_case "$OLDSHA" vcs behind
printf '%s\n' "$OTHER" > "$SB/registry/12-alpine3.23"
record "$OTHER" "$MON" vcs
compare_to "$MON" ahead
run; problems=()
[ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
[ -z "$(writes)" ] || problems+=("writes: '$(writes | tr '\n' ' ')', wanted none")
[ "$(cat "$SB/registry/12-alpine3.23")" = "$OTHER" ] || problems+=("tag 12-alpine3.23 moved off $OTHER")
grep -qE "^::notice::grafana: not tagged: (${GIMAGE//./\\.}:)?12-alpine3\.23 already serves a build of ${MON:0:7}, newer than ${BEHIND:0:7} \(Req 2\.34\)$" "$SB/stdout" \
  || problems+=("stdout has no notice naming 12-alpine3.23 and ${MON:0:7}:" "$(show "$SB/stdout")")
report20 "(m) full and major.minor on an older build, major on a newer one: no tag moved, the notice names the major tag"
# (n) the record readers filter: an index entry without the attestation-manifest
# annotation, an SPDX layer and a vcs.revision that is not 40 hex each name the
# newer commit MON; the record itself names the older OLDSHA, so the tags move
for decoy in unannotated spdx badhex; do
  served_case "$OLDSHA" vcs behind
  record "$NEWER" "$OLDSHA" vcs "" "$MON" "$decoy"
  compare_to "$MON" ahead
  run; problems=()
  [ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
  moves
  asked_before_write "$OLDSHA"
  report20 "(n) $decoy names a newer commit where the record does not: ignored, the three tags moved"
done

# --- 21. a GITHUB_RUN_ID that is not digits: exit 2 naming it, no crane call
for bad in "run-39800000000" "39800000000x" "1.5" "-1"; do
  fresh; I="$IMAGE" D="$SIGNED" T=$(printf '%s\n' "$FULL" "$MINOR" "$MAJOR") N=valkey RUNID="$bad"
  run
  if [ "$(rc)" = 2 ] && both | grep -q "GITHUB_RUN_ID" && [ ! -s "$SB/crane.log" ]; then
    pass "21 GITHUB_RUN_ID '$bad' refused: exit 2 naming it, no crane call"
  else
    fail "21 GITHUB_RUN_ID '$bad' refused: exit 2 naming it, no crane call" "exit: $(rc), wanted 2" "crane calls:" "$(show "$SB/crane.log")" "stdout+stderr:" "$(both | sed 's/^/  /')"
  fi
done

# --- 22. the compare with main's tip accepts only ahead: behind exits 1 (Req 2.34)
grafana_case docs/user-manual.md
sed -i 's/"status":"ahead"/"status":"behind"/' "$SB/compare.json"
WHY="behind"; extra=()
run
unknown_case "(j) the compare with main's tip says behind: exit 1 naming it, no crane call"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all apply-tags tests passed"
