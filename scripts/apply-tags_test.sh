#!/usr/bin/env bash
# Tests for scripts/apply-tags.sh (cluster 3.17b of the requirements check,
# Req 2.34, 2.35 and 2.36): no tag is moved when the commit the leg was built
# from (RUN_SHA) is no longer the tip of main, read with git ls-remote before
# any crane call; otherwise the release leg's tags are moved one at a time, the full
# version tag first, then major.minor, then major, each copied from the signed
# digest with crane and read back with crane before the next is written; a
# read-back that names another digest, or a write that fails, stops the run
# with the tags not yet written left where they were.
# crane is stubbed, a directory stands in for the registry: registry/<tag>
# holds the digest the tag resolves to. docker is stubbed too, only to see
# that it is never called (no docker buildx imagetools). git is stubbed: its
# ls-remote answers main's tip from the sandbox's file tip.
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
FULL="$IMAGE:9.1.3-alpine3.23"
MINOR="$IMAGE:9.1-alpine3.23"
MAJOR="$IMAGE:9-alpine3.23"

fresh() {
  # the one place where a sandbox is made, under $TOP; without one the suite
  # ends here, the stub would be laid down in /bin
  SB=$(mktemp -d "$TOP/sandbox.XXXXXX") \
    || { echo "FAIL a sandbox for the case could not be made under '$TOP': the suite ends here"; exit 1; }
  mkdir -p "$SB/bin" "$SB/registry" "$SB/divert" "$SB/fail-write"
  : > "$SB/crane.log"; : > "$SB/summary"; : > "$SB/events"
  # crane, every call logged as written ('crane <args>') and as an event:
  #   'write <tag> from <source>' for 'crane tag <source> <tag>' (crane's
  #   syntax: the second argument is a tag, not a reference) and for
  #   'crane copy <source> <repo>:<tag>'; the tag then resolves to the
  #   source's digest (the part after '@'), or, where the case put a file
  #   divert/<tag>, to the digest in that file (another writer moved the tag
  #   right after the write); where the case made a file fail-write/<tag> the
  #   write fails the way crane does (a line on stderr, exit 1) and the tag
  #   stays where it was.
  #   'read <tag>' for 'crane digest <ref>': prints the digest the tag
  #   resolves to, or fails with MANIFEST_UNKNOWN where nothing is there.
  # Flags (words beginning '-') are left out of the reading.
  cat > "$SB/bin/crane" <<'STUB'
#!/usr/bin/env bash
SB="$(cd "$(dirname "$0")/.." && pwd)"
printf 'crane %s\n' "$*" >> "$SB/crane.log"
args=(); for a in "$@"; do case "$a" in -*) ;; *) args+=("$a") ;; esac; done
case "${args[0]}" in
  tag|copy)
    src="${args[1]}"; dst="${args[2]}"; tag="${dst##*:}"
    printf 'write %s from %s\n' "$tag" "$src" >> "$SB/events"
    if [ -e "$SB/fail-write/$tag" ]; then
      echo "Error: PUT https://ghcr.io/v2/.../manifests/$tag: unexpected status code 503 Service Unavailable" >&2; exit 1
    fi
    if [ -f "$SB/divert/$tag" ]; then cp "$SB/divert/$tag" "$SB/registry/$tag"
    else printf '%s\n' "${src##*@}" > "$SB/registry/$tag"; fi ;;
  digest)
    ref="${args[1]}"; tag="${ref##*:}"
    printf 'read %s\n' "$tag" >> "$SB/events"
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
  # a file git-fail it fails the way ls-remote does without a network. Every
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
tip=$(cat "$SB/tip"); [ -n "$tip" ] && printf '%s\trefs/heads/main\n' "$tip"
exit 0
STUB
  chmod +x "$SB/bin/crane" "$SB/bin/docker" "$SB/bin/git"
  : > "$SB/git.log"
  # main's tip is the commit the leg was built from, unless the case says otherwise
  printf '%s\n' "$TIP" > "$SB/tip"; R="$TIP"
  # every tag starts on the last good release
  for t in 9.1.3-alpine3.23 9.1-alpine3.23 9-alpine3.23 9.1.3-alpine3.23-compat 9.1-alpine3.23-compat 9-alpine3.23-compat; do
    printf '%s\n' "$OLD" > "$SB/registry/$t"
  done
}

run() { # run [name...]: apply-tags.sh with IMAGE, DIGEST, TAGS, NAME, RUN_SHA taken from I, D, T, N, R, the names given left unset
  # a name given is removed with env -u and its assignment left out: env
  # applies the assignments after the removals, so one given would set it again
  local unset=() assign=() v src
  for v in "$@"; do unset+=(-u "$v"); done
  for v in IMAGE:I DIGEST:D TAGS:T NAME:N RUN_SHA:R; do
    src="${v#*:}"; v="${v%%:*}"
    case " $* " in *" $v "*) ;; *) assign+=("$v=${!src}") ;; esac
  done
  env "${unset[@]}" PATH="$SB/bin:$PATH" GITHUB_STEP_SUMMARY="$SB/summary" \
    GITHUB_SERVER_URL="$SERVER" GITHUB_REPOSITORY="$REPO" DHC_RETRY_RESTS="0 0 0" \
    "${assign[@]}" \
    bash "$APPLY" > "$SB/stdout" 2> "$SB/stderr"
  echo $? > "$SB/rc"
}
rc() { cat "$SB/rc"; }
both() { cat "$SB/stdout" "$SB/stderr"; }
writes() { sed -n 's/^write \([^ ]*\) from .*/\1/p' "$SB/events"; }
show() { if [ -s "$1" ]; then sed 's/^/  /' "$1"; else echo "  (empty)"; fi; }

# --- 1. a missing variable: exit 2 naming it, nothing written ---------------
for v in IMAGE DIGEST TAGS NAME RUN_SHA; do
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

# --- 8. main has moved on: no tag moved, the skip named (Req 2.34) ----------
# e.g. a re-run of nightly 39402331027 on its original commit after a valkey
# bump merged: the aliases would have gone back to the older build
fresh; I="$IMAGE" D="$SIGNED" T=$(printf '%s\n' "$MAJOR" "$MINOR" "$FULL") N=valkey R="$BEHIND"
run
problems=()
[ "$(rc)" = 0 ] || problems+=("exit: $(rc), wanted 0")
[ ! -s "$SB/crane.log" ] || problems+=("crane called:" "$(show "$SB/crane.log")")
grep -qE "^git ls-remote ${SERVER}/${REPO}(\.git)? refs/heads/main " "$SB/git.log" \
  || problems+=("no 'git ls-remote ${SERVER}/${REPO} refs/heads/main' read; git calls:" "$(show "$SB/git.log")")
skip="valkey: not tagged: built from ${BEHIND:0:7}, main is now at ${TIP:0:7} (Req 2.34)"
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
if [ ${#problems[@]} -eq 0 ]; then pass "10 built from main's tip: tip read before any crane call, the three tags written"
else fail "10 built from main's tip: tip read before any crane call, the three tags written" "${problems[@]}" "stdout+stderr:" "$(both | sed 's/^/  /')"; fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all apply-tags tests passed"
