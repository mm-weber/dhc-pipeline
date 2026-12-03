#!/usr/bin/env bash
# Tests for scripts/apply-tags.sh (cluster 3.17b of the requirements check,
# Req 2.34, 2.35 and 2.36): no tag is moved when the commit the leg was built
# from (RUN_SHA) is no longer the tip of main, read with git ls-remote before
# any crane call; otherwise the release leg's tags are moved one at a time, the full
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
  mkdir -p "$SB/bin" "$SB/registry" "$SB/divert" "$SB/fail-write" "$SB/fail-read"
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
  #   compare.json; any other url 404. Where the case made a file curl-fail,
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
  */compare/*...*) code=200; body="$SB/compare.json" ;;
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
  # every tag starts on the last good release
  for t in 9.1.3-alpine3.23 9.1-alpine3.23 9-alpine3.23 9.1.3-alpine3.23-compat 9.1-alpine3.23-compat 9-alpine3.23-compat; do
    printf '%s\n' "$OLD" > "$SB/registry/$t"
  done
}

compare_files() { # compare_files [path...]: compare.json lists these files, status ahead by one commit
  local f files=""
  for f in "$@"; do files="${files:+$files,}{\"filename\":\"$f\",\"status\":\"modified\"}"; done
  printf '{"status":"ahead","ahead_by":1,"behind_by":0,"total_commits":1,"files":[%s]}\n' "$files" > "$SB/compare.json"
}

run() { # run [name...]: apply-tags.sh with IMAGE, DIGEST, TAGS, NAME, RUN_SHA taken from I, D, T, N, R and GITHUB_SERVER_URL, GITHUB_REPOSITORY from SERVER, REPO, the names given left unset
  # a name given is removed with env -u and its assignment left out: env
  # applies the assignments after the removals, so one given would set it again
  local unset=() assign=() v src
  for v in "$@"; do unset+=(-u "$v"); done
  for v in IMAGE:I DIGEST:D TAGS:T NAME:N RUN_SHA:R GITHUB_SERVER_URL:SERVER GITHUB_REPOSITORY:REPO; do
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

# --- 1. a missing variable: exit 2 naming it, nothing written ---------------
for v in IMAGE DIGEST TAGS NAME RUN_SHA GITHUB_SERVER_URL GITHUB_REPOSITORY; do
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
  [ "$(cat "$SB/events")"$'\n' = "$want_events" ] || problems+=("crane events (each write from ${IMAGE}@${SIGNED}, then its read, before the next write):" "$(show "$SB/events")" "wanted:" "$(printf '%s' "$want_events" | sed 's/^/  /')")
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
[ "$(cat "$SB/events")" = "$want_events" ] || problems+=("crane events (major never written):" "$(show "$SB/events")" "wanted:" "$(sed 's/^/  /' <<<"$want_events")")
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
[ "$(cat "$SB/events")" = "$want_events" ] || problems+=("crane events (no read of the failed tag, major never written):" "$(show "$SB/events")" "wanted:" "$(sed 's/^/  /' <<<"$want_events")")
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
[ ! -s "$SB/curl.log" ] || problems+=("GitHub asked for a compare although main's tip is RUN_SHA:" "$(show "$SB/curl.log")")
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

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all apply-tags tests passed"
