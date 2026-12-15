#!/usr/bin/env bash
# Tests for scripts/smoke.sh, the start every image of an active definition is
# put through once before it is published (Req 5.11, 5.12; task 17.5).
# Contract: smoke.sh <root> <definition> <image reference> <platform>
#   Reads the definition's check through smoke_check of definition-lib.sh, the
#   smoke map's one reader, and the definition's version from
#   <root>/image/<definition>/image.yaml (vars.VERSION), and replaces
#   ${VERSION} in the check's text with that version. Starts the image
#   detached:
#     docker run -d --network none --read-only --cap-drop ALL
#       --security-opt no-new-privileges --platform <platform>
#       [--entrypoint <first part>] <image reference>
#       [<further entrypoint parts>] <args...>
#   Reads docker logs <container>, standard output and standard error
#   together, until the text appears, the container has stopped, or the time
#   limit passes: 60 seconds; the environment variable SMOKE_LIMIT, in
#   seconds, overrides it, for this suite. Whether the container has stopped
#   is read with docker inspect --format '{{.State.Running}}' <container>,
#   true or false. Then removes the container with docker rm -f <container>,
#   whatever happened.
#   Exit 0: the text appeared. One line on standard output:
#     ::notice title=smoke::<definition> <platform>: started, printed '<the output line holding the text>' (Req 5.11)
#   Exit 1: otherwise. On standard output, one line
#     ::error title=smoke::<definition> <platform>: ... (Req 5.12)
#     naming what was expected, followed by the container's output, split
#     at carriage returns as well as line breaks, each piece behind the mark
#     '| ': whole when it holds 20 pieces or fewer, otherwise its first 10
#     pieces and its last 10, with one line
#       | ... <n> lines left out ...
#     between them, n the count of pieces not shown (a loader's error comes
#     first, a crash's last). When docker run itself fails there is no
#     container: docker's own output follows the line instead, shown the
#     same way, and no further docker call is made.
# Case 1 holds a start that prints its text: valkey's check as the spec's
# table writes it, against the output valkey 9.2.2 printed when started on
# 2026-12-15. Case 2 holds a start that does not: the same check against the
# made-up fault of the spec's table, measured the same day. Case 3 guards that
# the lines a failed start shows open no workflow command of their own, and
# case 4 that a carriage return inside one opens none after it. Case 5 holds a
# start whose check names an entrypoint: grafana's check as the spec's table
# writes it, on linux/arm64, the declared entrypoint replacing the image's own.
# Case 6 holds a start docker refuses, so no container exists: the failure is
# still the script's own error naming the definition and the platform, with
# docker's refusal under it. Case 7 guards that a carriage return inside the
# line a passing start matched opens no workflow command after its notice.
# Cases 8 to 13 are guards, each proved by a mutation of smoke.sh when it was
# written: a container still running at the limit without its text fails
# (8); the text counts on the container's standard error (9); the version is
# read as written, 1.10 staying 1.10 (10); further entrypoint parts follow
# the image reference (11); a wrong argument count (12) and an image.yaml
# without vars.VERSION (13) are refused with exit 2 before anything starts.
# Case 14 holds a failed start that printed more lines than are shown: case
# 2's fault with its whole measured output, word for word, 37 lines with the
# cause on the first, so the first 10 and the last 10 are shown with one line
# counting those left out between them. Case 15 is a guard, proved by a
# mutation of smoke.sh when it was written: a refusal of docker run longer
# than 20 lines is shown the same way.
#
# No case runs the real docker. Every case puts a fake docker first on PATH,
# a script written into its sandbox. It appends each call's arguments to the
# sandbox's call log, one call per line, the arguments separated by tabs, and
# answers as the docker CLI does, for the one container it knows:
#   run          prints the container's id (made up, 64 hex digits); where
#                the case says the run is refused, prints the case's
#                refusal on standard error instead, docker's line 'docker:
#                Error response from daemon: manifest unknown' unless the
#                case writes others, and exits 125, as docker run does when
#                the daemon refuses it, and no container exists
#   logs <id>    prints the case's fixture output on standard output, or on
#                standard error where the case says the image wrote it
#                there, as docker logs replays a container's standard error
#                on its own standard error
#   inspect --format '{{.State.Running}}' <id>
#                prints true or false, as the case says the container still
#                runs or has stopped
#   rm -f <id>   prints the id, as docker rm does
# Any other container is refused as docker refuses it (No such container,
# exit 1), and any other call is refused by name (exit 1), so a call the
# contract does not make shows in the failure instead of passing for an
# answer. A case compares the run call whole, argument by argument, with the
# command the contract writes, so a flag the contract does not write (for
# example --rm, which would delete a stopped container before its logs are
# read) fails.
#
# Every case builds its sandbox from nothing: a root that holds the policy
# file, its smoke map holding the check as the spec's table writes it (spec
# FR-3), and the definition's image.yaml cut down to the image: line, by which
# the library knows a definition, and vars.VERSION. The sandbox is read back
# as parsed YAML before the script is judged, so a failure says whether the
# sandbox or the script is at fault. The script runs with the sandbox's root
# as its root.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
SMOKE="$HERE/smoke.sh"
# the container id the fake's run prints, made up: 64 hex digits, as docker
# run -d prints one
CID=c1d2e3f40a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5
unset SMOKE_LIMIT
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
expect() { # name, expected rc, actual rc, output, needles...
  local name="$1" want="$2" rc="$3" out="$4"; shift 4
  if [ "$rc" -ne "$want" ]; then fail "$name" "exit=$rc, wanted $want" "$out"; return; fi
  local n; for n in "$@"; do
    if ! grep -qF -- "$n" <<<"$out"; then fail "$name" "missing '$n'" "$out"; return; fi
  done
  pass "$name"
}
# one_line: true when ONE line of the output starts with the given start and
# holds every needle. A definition on one line and its criterion on another is
# no annotation that names the definition, so needles spread over the output
# do not count.
one_line() { # output, line start, needles...
  local out="$1" start="$2" line n; shift 2
  while IFS= read -r line; do
    [[ "$line" == "$start"* ]] || continue
    for n in "$@"; do [[ "$line" == *"$n"* ]] || continue 2; done
    return 0
  done <<<"$out"
  return 1
}
# reads_as: true when the file parses as YAML and the expression holds over
# it, y being the file as parsed. Each sandbox is read back with it before the
# script is judged
reads_as() { # file, python expression over y
  python3 -c '
import sys, yaml
try:
    y = yaml.safe_load(open(sys.argv[1]))
    ok = bool(eval(sys.argv[2]))
except Exception:
    ok = False
sys.exit(0 if ok else 1)
' "$1" "$2"
}
# follows: true when a line of the output starts with the given start and
# lines after it hold the needles, each on a later line than the one before
# it, in the order given. The output's last lines shown under an error are no
# lines shown under it when they come before it or in another order
follows() { # output, line start, needles...
  local out="$1" start="$2" line found=0; shift 2
  while IFS= read -r line; do
    if [ "$found" -eq 0 ]; then [[ "$line" == "$start"* ]] && found=1; continue; fi
    [ $# -gt 0 ] && [[ "$line" == *"$1"* ]] && shift
  done <<<"$out"
  [ "$found" -eq 1 ] && [ $# -eq 0 ]
}
# follows_lines: as follows, each needle a whole line of the output, equal to
# it, not held in it
follows_lines() { # output, line start, lines...
  local out="$1" start="$2" line found=0; shift 2
  while IFS= read -r line; do
    if [ "$found" -eq 0 ]; then [[ "$line" == "$start"* ]] && found=1; continue; fi
    [ $# -gt 0 ] && [ "$line" = "$1" ] && shift
  done <<<"$out"
  [ "$found" -eq 1 ] && [ $# -eq 0 ]
}
# shown: the fake's log as a failure shows it, one call per line, each
# argument in brackets, so an argument split in two or two joined in one is
# seen
shown() { awk -F'\t' '{ s = ""; for (i = 1; i <= NF; i++) s = s (i > 1 ? " " : "") "[" $i "]"; print "call: " s }' <<<"$1"; }

# fresh: an empty sandbox, its root to be filled by def and policy, the fake
# docker in its bin/, its call log empty, its run answering with the id
# (run_fails false; a case that wants the run refused sets it true after),
# its refusal, printed when it refuses, docker's one line of case 6 (a case
# that wants other lines writes them with refusal after), its logs printing
# on standard output (logs_stream stdout; a case whose image writes to
# standard error sets it stderr after)
fresh() {
  SB=$(mktemp -d); mkdir -p "$SB/root" "$SB/bin"; : > "$SB/calls"; run_fails=false; logs_stream=stdout
  printf '%s\n' 'docker: Error response from daemon: manifest unknown' > "$SB/refusal"
  cat > "$SB/bin/docker" <<'FAKE'
#!/usr/bin/env bash
# the fake docker of scripts/smoke_test.sh: records the call, answers it
set -u
(IFS=$'\t'; printf '%s\n' "$*") >> "$FAKE_DOCKER_CALLS"
known() { # the call's arguments: its last is the container, the fake's one
  [ "${!#}" = "$FAKE_DOCKER_ID" ] || { echo "Error response from daemon: No such container: ${!#}" >&2; exit 1; }
}
case "${1:-}" in
  run) case "$FAKE_DOCKER_RUN_FAILS" in
      false) printf '%s\n' "$FAKE_DOCKER_ID" ;;
      true) [ -s "${FAKE_DOCKER_REFUSAL:-}" ] || { echo "fake docker: FAKE_DOCKER_REFUSAL names no file holding the refusal, not '${FAKE_DOCKER_REFUSAL:-}'" >&2; exit 1; }
        cat "$FAKE_DOCKER_REFUSAL" >&2; exit 125 ;;
      *) echo "fake docker: FAKE_DOCKER_RUN_FAILS is true or false, not '$FAKE_DOCKER_RUN_FAILS'" >&2; exit 1 ;;
    esac ;;
  logs) known "$@"
    case "$FAKE_DOCKER_LOGS_STREAM" in
      stdout) cat "$FAKE_DOCKER_LOGS" ;;
      stderr) cat "$FAKE_DOCKER_LOGS" >&2 ;;
      *) echo "fake docker: FAKE_DOCKER_LOGS_STREAM is stdout or stderr, not '$FAKE_DOCKER_LOGS_STREAM'" >&2; exit 1 ;;
    esac ;;
  inspect) known "$@"; format=""; shift
    while [ $# -gt 1 ]; do
      case "$1" in --format|-f) format="$2"; shift 2 ;; --format=*) format="${1#--format=}"; shift ;; *) shift ;; esac
    done
    [ "$format" = '{{.State.Running}}' ] || { echo "fake docker: inspect is answered for --format '{{.State.Running}}' alone, not '$format'" >&2; exit 1; }
    printf '%s\n' "$FAKE_DOCKER_RUNNING" ;;
  rm) known "$@"
    [ "$#" -eq 3 ] && [ "$2" = -f ] || { echo "fake docker: rm is answered as rm -f <container> alone" >&2; exit 1; }
    printf '%s\n' "$FAKE_DOCKER_ID" ;;
  *) echo "fake docker: '${1:-}' is no call of the contract (run, logs, inspect, rm)" >&2; exit 1 ;;
esac
FAKE
  chmod +x "$SB/bin/docker"
}
# def: one definition of the sandbox, its image.yaml the image: line and
# vars.VERSION alone
def() { # the directory under image/, its version
  mkdir -p "$SB/root/image/$1"
  printf 'image: ghcr.io/acme/imgs/%s\nvars:\n  VERSION: %s\n' "$1" "$2" > "$SB/root/image/$1/image.yaml"
}
# policy: the sandbox's policy file, written new, one argument per line
policy() { printf '%s\n' "$@" > "$SB/root/catalogue-policy.yaml"; }
# logs: what the fake's docker logs prints, written new, one argument per line
logs() { printf '%s\n' "$@" > "$SB/logs"; }
# refusal: what the fake's docker run prints on standard error when it
# refuses, written new, one argument per line
refusal() { printf '%s\n' "$@" > "$SB/refusal"; }
# run: the script on the sandbox's root and the given definition, image
# reference and platform, the fake first on PATH, answering inspect as the
# case's running says (true or false), refusing run with the case's refusal
# when its run_fails is true, and printing logs on the stream its
# logs_stream names. It runs under
# a guard of 90 seconds,
# past the 60 the contract allows a start, so a script that never ends fails
# its case instead of holding the suite. A case that wants a shorter limit
# calls it as SMOKE_LIMIT=<seconds> run ...: bash hands the variable to the
# script for that call alone (case 8). out is its standard output alone,
# where the contract puts the verdict. all is that with standard error behind
# it, unmarked, where an ::error line or a trace on either stream is counted.
# seen is the same with each line behind the name of its stream, then the
# fake's calls, and is what a failure shows: a script that is not there says
# so on standard error alone. The names keep every line a failure shows from
# opening with '::', so a failing case, run in a workflow, does not replay
# the script's ::error or ::notice, or a line the image printed, as a
# workflow command of its own. A carriage return is shown as \r, the two
# characters, so no piece of a line after one opens a command either, for a
# reader that ends a line there (case 4). calls is the fake's log
run() { # definition, image reference, platform
  : > "$SB/calls"
  out=$(PATH="$SB/bin:$PATH" FAKE_DOCKER_CALLS="$SB/calls" FAKE_DOCKER_ID="$CID" FAKE_DOCKER_LOGS="$SB/logs" \
    FAKE_DOCKER_RUNNING="$running" FAKE_DOCKER_RUN_FAILS="$run_fails" FAKE_DOCKER_LOGS_STREAM="$logs_stream" \
    FAKE_DOCKER_REFUSAL="$SB/refusal" timeout 90 "$SMOKE" "$SB/root" "$@" 2>"$SB/stderr"); rc=$?
  calls=$(cat "$SB/calls")
  all=$(printf '%s' "${out:+$out$'\n'}"; cat "$SB/stderr")
  seen=$({ printf '%s' "${out:+$out$'\n'}" | sed 's/^/stdout: /'; sed 's/^/stderr: /' "$SB/stderr"; [ -z "$calls" ] || shown "$calls"; } \
    | sed 's/\r/\\r/g')
}

# 1: a start that prints its text passes, names the line, and removes the container (Req 5.11).
# valkey's check, as the spec's table writes it: started with --version, the
# image must print 'v=${VERSION} ', ${VERSION} standing for vars.VERSION of
# image/valkey/image.yaml, here 9.2.2. The fake's logs print the line valkey
# 9.2.2 printed when started so on 2026-12-15, and the container has stopped,
# as valkey-server --version exits at once. The image reference is a made-up
# digest of the sandbox's repository. Exit 0. Standard output is one line, the
# notice of valkey on linux/amd64, holding the line the text was found in,
# whole (FR-1: the notice names the line it matched), with v=9.2.2 in it, and
# Req 5.11; no ::error line on either stream, no Python trace. The fake
# recorded one start, and that run call is, argument by argument, the one the
# contract writes: run -d --network none --read-only --cap-drop ALL
# --security-opt no-new-privileges --platform linux/amd64, the image
# reference, --version. So no --entrypoint (the check names none, so the
# image's own runs), and no flag the contract does not write. And it recorded
# the container's removal, rm -f of the id the start printed
fresh
def valkey 9.2.2
policy 'active_set: [valkey]' 'smoke:' '  valkey:' '    args: [--version]' "    text: 'v=\${VERSION} '"
logs 'Valkey server v=9.2.2 sha=00000000:0 malloc=jemalloc-5.3.0 bits=64 build=e3bc11a183bc7d11'
running=false
ref=ghcr.io/acme/imgs/valkey@sha256:5f0c1e2d3b4a59687766554433221100ffeeddccbbaa99887766554433221100
run valkey "$ref" linux/amd64
name="a start that prints its text passes: exit 0, one notice of valkey on linux/amd64 holding the line and Req 5.11, the image started detached and confined, then removed"
start="::notice title=smoke::valkey linux/amd64: "
line='Valkey server v=9.2.2 sha=00000000:0 malloc=jemalloc-5.3.0 bits=64 build=e3bc11a183bc7d11'
errors=$(grep -c '^::error' <<<"$all")
runs=$(grep -c "^run"$'\t' <<<"$calls")
start_call=$(grep -m1 "^run"$'\t' <<<"$calls")
want=(run -d --network none --read-only --cap-drop ALL --security-opt no-new-privileges --platform linux/amd64 "$ref" --version)
want_call=$(IFS=$'\t'; printf '%s' "${want[*]}")
# shellcheck disable=SC2016  # ${VERSION} is the check's own placeholder, read back as written
if ! reads_as "$SB/root/catalogue-policy.yaml" 'y["smoke"] == {"valkey": {"args": ["--version"], "text": "v=${VERSION} "}}' \
  || ! reads_as "$SB/root/image/valkey/image.yaml" 'y["image"] == "ghcr.io/acme/imgs/valkey" and y["vars"]["VERSION"] == "9.2.2"' \
  || ! [ "$(cat "$SB/logs")" = "$line" ]; then
  fail "$name" "the sandbox is not as written: the smoke map is not valkey's check alone, valkey's image.yaml does not read as its image: line and VERSION 9.2.2, or the fake's logs are not the measured line"
elif [ "$rc" -eq 124 ]; then fail "$name" "smoke.sh did not end within the suite's guard of 90 seconds" "$seen"
elif ! one_line "$out" "$start" "$line" "v=9.2.2" "Req 5.11"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds the line '$line' and 'Req 5.11'" "$seen"
elif [ "$(wc -l <<<"$out")" -ne 1 ]; then fail "$name" "exit=$rc; standard output holds $(wc -l <<<"$out") lines, wanted the notice alone" "$seen"
elif [ "$errors" -ne 0 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted none: the text appeared" "$seen"
elif grep -qF 'Traceback' <<<"$all"; then fail "$name" "exit=$rc; a Python trace on standard output or standard error" "$seen"
elif [ "$runs" -ne 1 ]; then fail "$name" "exit=$rc; the fake recorded $runs run calls, wanted 1: the image is started once" "$seen"
elif [ "$start_call" != "$want_call" ]; then
  fail "$name" "exit=$rc; the run call is not, argument by argument, the one the contract writes" "$(shown "$want_call" | sed 's/^call: /want: /')" "$seen"
elif ! grep -qxF "rm"$'\t'"-f"$'\t'"$CID" <<<"$calls"; then fail "$name" "exit=$rc; the fake recorded no call rm -f $CID: the container is removed whatever happened" "$seen"
else expect "$name" 0 "$rc" "$seen"; fi

# 2: a start that does not print its text fails naming the definition and the platform, and shows its last lines (Req 5.12).
# The fault is made up, the one of the spec's table: for the measurement of
# 2026-12-15, a valkey 9.2.2 image with libssl.so.3 removed was started once
# with --version under the same restrictions (no network, a read-only root
# filesystem, every capability dropped); it exited 127 after printing 37
# lines, and this case holds the first two of them, word for word (case 14
# holds all 37). valkey's check and version as in case 1, so 'v=9.2.2 ' is due
# and never comes, and the container has stopped. Exit 1. Exactly one
# ::error line over both streams, on standard output, the error of valkey on
# linux/amd64, holding the text that was due, the version put in and its
# trailing blank kept, and Req 5.12. The start's last lines follow it on
# standard output, both fixture lines, each on a later line than the error
# and in their order: standard output because the contract says the error is
# followed by them, and an order holds only within one stream (lines written
# to two streams can reach the log in either order), so a reader of the
# failed step sees the reason under its error, here the missing library. No
# ::notice line on either stream, no Python trace. The fake recorded one
# start, and the container's removal, rm -f of its id, the failure
# notwithstanding
fresh
def valkey 9.2.2
policy 'active_set: [valkey]' 'smoke:' '  valkey:' '    args: [--version]' "    text: 'v=\${VERSION} '"
fault1='Error loading shared library libssl.so.3: No such file or directory (needed by /usr/local/bin/valkey-server)'
fault2='Error relocating /usr/local/bin/valkey-server: SSL_CTX_use_PrivateKey_file: symbol not found'
logs "$fault1" "$fault2"
running=false
ref=ghcr.io/acme/imgs/valkey@sha256:5f0c1e2d3b4a59687766554433221100ffeeddccbbaa99887766554433221100
run valkey "$ref" linux/amd64
name="a start that does not print its text fails: exit 1, one error of valkey on linux/amd64 holding 'v=9.2.2 ' and Req 5.12, the start's last lines after it, the container removed"
start="::error title=smoke::valkey linux/amd64: "
errors=$(grep -c '^::error' <<<"$all")
notices=$(grep -c '^::notice' <<<"$all")
runs=$(grep -c "^run"$'\t' <<<"$calls")
# shellcheck disable=SC2016  # ${VERSION} is the check's own placeholder, read back as written
if ! reads_as "$SB/root/catalogue-policy.yaml" 'y["smoke"] == {"valkey": {"args": ["--version"], "text": "v=${VERSION} "}}' \
  || ! reads_as "$SB/root/image/valkey/image.yaml" 'y["image"] == "ghcr.io/acme/imgs/valkey" and y["vars"]["VERSION"] == "9.2.2"' \
  || ! [ "$(cat "$SB/logs")" = "$fault1"$'\n'"$fault2" ]; then
  fail "$name" "the sandbox is not as written: the smoke map is not valkey's check alone, valkey's image.yaml does not read as its image: line and VERSION 9.2.2, or the fake's logs are not the two measured lines of the fault"
elif [ "$rc" -eq 124 ]; then fail "$name" "smoke.sh did not end within the suite's guard of 90 seconds" "$seen"
elif ! one_line "$out" "$start" "v=9.2.2 " "Req 5.12"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds 'v=9.2.2 ' (its trailing blank kept) and 'Req 5.12'" "$seen"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted 1: valkey's start is the one failure" "$seen"
elif [ "$notices" -ne 0 ]; then fail "$name" "exit=$rc; $notices lines over both streams start with '::notice', wanted none: the text never appeared" "$seen"
elif grep -qF 'Traceback' <<<"$all"; then fail "$name" "exit=$rc; a Python trace on standard output or standard error" "$seen"
elif ! follows "$out" "$start" "$fault1" "$fault2"; then
  fail "$name" "exit=$rc; the start's last lines are not shown on standard output after the ::error line; want, each on a later line, in this order:" "  $fault1" "  $fault2" "$seen"
elif [ "$runs" -ne 1 ]; then fail "$name" "exit=$rc; the fake recorded $runs run calls, wanted 1: the image is started once" "$seen"
elif ! grep -qxF "rm"$'\t'"-f"$'\t'"$CID" <<<"$calls"; then fail "$name" "exit=$rc; the fake recorded no call rm -f $CID: the container is removed whatever happened" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi

# 3: the lines a failed start shows open no workflow command of their own (Req 5.12; a guard).
# The lines shown under the error are text the image prints: nobody in this
# repository wrote them, and the runner reads a line of a step's output that
# opens with '::' as a workflow command, so a line the image prints could add
# an annotation of its own or mask text in the log. scripts/definition-of.sh
# guards registry text in the same place (its suite's case 7d). The three
# lines are made up: a forged error, a mask of the text that was due, and the
# first line of case 2's measured fault. valkey's check and version as in
# case 2, the container stopped, so the start fails. Exit 1. Over both
# streams exactly one line opens with '::', leading blanks being no escape:
# the script's own ::error line of valkey on linux/amd64, on standard output,
# holding Req 5.12. The three lines are shown after it, in their order, each
# a line of its own equal to the mark '| ' and the line, so none of them
# opens a command. No Python trace
fresh
def valkey 9.2.2
policy 'active_set: [valkey]' 'smoke:' '  valkey:' '    args: [--version]' "    text: 'v=\${VERSION} '"
forged1='::error::forged by the image'
forged2='::add-mask::v=9.2.2'
fault1='Error loading shared library libssl.so.3: No such file or directory (needed by /usr/local/bin/valkey-server)'
logs "$forged1" "$forged2" "$fault1"
running=false
ref=ghcr.io/acme/imgs/valkey@sha256:5f0c1e2d3b4a59687766554433221100ffeeddccbbaa99887766554433221100
run valkey "$ref" linux/amd64
name="the lines a failed start shows open no workflow command: exit 1, the script's own ::error the one line opening with '::', each line of the image shown behind '| '"
start="::error title=smoke::valkey linux/amd64: "
commands=$(grep -cE '^[[:space:]]*::' <<<"$all")
# shellcheck disable=SC2016  # ${VERSION} is the check's own placeholder, read back as written
if ! reads_as "$SB/root/catalogue-policy.yaml" 'y["smoke"] == {"valkey": {"args": ["--version"], "text": "v=${VERSION} "}}' \
  || ! reads_as "$SB/root/image/valkey/image.yaml" 'y["image"] == "ghcr.io/acme/imgs/valkey" and y["vars"]["VERSION"] == "9.2.2"' \
  || ! [ "$(cat "$SB/logs")" = "$forged1"$'\n'"$forged2"$'\n'"$fault1" ]; then
  fail "$name" "the sandbox is not as written: the smoke map is not valkey's check alone, valkey's image.yaml does not read as its image: line and VERSION 9.2.2, or the fake's logs are not the two forged lines and the fault's first line"
elif [ "$rc" -eq 124 ]; then fail "$name" "smoke.sh did not end within the suite's guard of 90 seconds" "$seen"
elif ! one_line "$out" "$start" "Req 5.12"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds 'Req 5.12'" "$seen"
elif [ "$commands" -ne 1 ]; then
  fail "$name" "exit=$rc; $commands lines over both streams open with '::' (leading blanks counted), wanted 1, the script's own error; the lines that open a workflow command:" \
    "$(grep -E '^[[:space:]]*::' <<<"$all" | sed 's/^/command: /')" "$seen"
elif grep -qF 'Traceback' <<<"$all"; then fail "$name" "exit=$rc; a Python trace on standard output or standard error" "$seen"
elif ! follows_lines "$out" "$start" "| $forged1" "| $forged2" "| $fault1"; then
  fail "$name" "exit=$rc; the image's lines are not shown on standard output after the ::error line, each a line of its own behind the mark '| ', in this order:" \
    "want: | $forged1" "want: | $forged2" "want: | $fault1" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi

# 4: a carriage return inside a shown line opens no workflow command after it (Req 5.12; a guard).
# Case 3's mark stands at the start of each line, a line ending at a newline.
# The runner may also end a line at a lone carriage return, and a reader that
# does takes what follows one for a line of its own: a line the image prints
# as 'abc', a carriage return, '::error::forged by the image' then opens a
# command behind the mark. So the mark must hold for every piece a reader
# might take for a line. The line is made up, written with a real carriage
# return; the line after it is the first line of case 2's measured fault.
# valkey's check and version as in case 2, the container stopped, so the
# start fails. Exit 1. Over both streams, each line split at carriage returns
# as well, exactly one piece opens with '::', leading blanks being no escape:
# the script's own ::error line of valkey on linux/amd64, on standard output,
# holding Req 5.12. The forged line's text is still shown after the error and
# before the fault line, in a piece of its own or not, so the line is
# defused, not hidden; and the fault line is shown as in case 3, a line of its
# own equal to '| ' and the line. No Python trace
fresh
def valkey 9.2.2
policy 'active_set: [valkey]' 'smoke:' '  valkey:' '    args: [--version]' "    text: 'v=\${VERSION} '"
forged='abc'$'\r''::error::forged by the image'
fault1='Error loading shared library libssl.so.3: No such file or directory (needed by /usr/local/bin/valkey-server)'
logs "$forged" "$fault1"
running=false
ref=ghcr.io/acme/imgs/valkey@sha256:5f0c1e2d3b4a59687766554433221100ffeeddccbbaa99887766554433221100
run valkey "$ref" linux/amd64
name="a carriage return inside a shown line opens no workflow command after it: exit 1, the script's own ::error the one piece opening with '::', lines split at carriage returns too, the fault line shown behind '| '"
start="::error title=smoke::valkey linux/amd64: "
pieces=$(tr '\r' '\n' <<<"$all")
out_pieces=$(tr '\r' '\n' <<<"$out")
commands=$(grep -cE '^[[:space:]]*::' <<<"$pieces")
# shellcheck disable=SC2016  # ${VERSION} is the check's own placeholder, read back as written
if ! reads_as "$SB/root/catalogue-policy.yaml" 'y["smoke"] == {"valkey": {"args": ["--version"], "text": "v=${VERSION} "}}' \
  || ! reads_as "$SB/root/image/valkey/image.yaml" 'y["image"] == "ghcr.io/acme/imgs/valkey" and y["vars"]["VERSION"] == "9.2.2"' \
  || ! [ "$(cat "$SB/logs")" = "$forged"$'\n'"$fault1" ] || ! grep -q $'\r' "$SB/logs"; then
  fail "$name" "the sandbox is not as written: the smoke map is not valkey's check alone, valkey's image.yaml does not read as its image: line and VERSION 9.2.2, or the fake's logs are not the line holding a carriage return and the fault's first line"
elif [ "$rc" -eq 124 ]; then fail "$name" "smoke.sh did not end within the suite's guard of 90 seconds" "$seen"
elif ! one_line "$out" "$start" "Req 5.12"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds 'Req 5.12'" "$seen"
elif [ "$commands" -ne 1 ]; then
  fail "$name" "exit=$rc; $commands pieces over both streams, each line split at carriage returns too, open with '::' (leading blanks counted), wanted 1, the script's own error; the pieces that open a workflow command:" \
    "$(grep -E '^[[:space:]]*::' <<<"$pieces" | sed 's/^/command: /')" "$seen"
elif grep -qF 'Traceback' <<<"$all"; then fail "$name" "exit=$rc; a Python trace on standard output or standard error" "$seen"
elif ! follows "$out_pieces" "$start" "forged by the image" "$fault1"; then
  fail "$name" "exit=$rc; the forged line's text is not shown on standard output after the ::error line and before the fault line: the line is to be defused, not hidden" "$seen"
elif ! follows_lines "$out" "$start" "| $fault1"; then
  fail "$name" "exit=$rc; the fault line is not shown on standard output after the ::error line, a line of its own behind the mark '| '" "want: | $fault1" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi

# 5: a check that names an entrypoint replaces the image's own with it (Req 5.11).
# grafana's check, as the spec's table writes it: entrypoint [grafana], args
# [--version], the image must print 'grafana version ${VERSION}', ${VERSION}
# standing for vars.VERSION of image/grafana/image.yaml, here 13.1.11. The
# check names the entrypoint because the image's own is grafana server
# --homepath=... --config=..., so --version given to it starts the whole
# server (measured 2026-12-15), while grafana --version printed 'grafana
# version 13.1.11' and exited 0. The fake's logs print that line, and the
# container has stopped. The image reference is a made-up digest of the
# sandbox's repository; the platform is linux/arm64, passed as given. Exit 0.
# Standard output is one line, the notice of grafana on linux/arm64, holding
# the line the text was found in, whole, and Req 5.11; no ::error line on
# either stream, no Python trace. The fake recorded one start, and that run
# call is, argument by argument, the one the contract writes: run -d
# --network none --read-only --cap-drop ALL --security-opt no-new-privileges
# --platform linux/arm64 --entrypoint grafana, the image reference,
# --version. So the entrypoint's one part stands in --entrypoint before the
# reference and no further part after it, and the arguments follow as
# declared. And it recorded the container's removal, rm -f of the id the
# start printed
fresh
def grafana 13.1.11
policy 'active_set: [grafana]' 'smoke:' '  grafana:' '    entrypoint: [grafana]' '    args: [--version]' "    text: 'grafana version \${VERSION}'"
logs 'grafana version 13.1.11'
running=false
ref=ghcr.io/acme/imgs/grafana@sha256:0d9e8f7a6b5c4d3e2f1a0b9c8d7e6f5a4b3c2d1e0f9a8b7c6d5e4f3a2b1c0d9e
run grafana "$ref" linux/arm64
name="a check that names an entrypoint replaces the image's own: exit 0, one notice of grafana on linux/arm64 holding the line and Req 5.11, the image started with --entrypoint grafana before its reference, then removed"
start="::notice title=smoke::grafana linux/arm64: "
line='grafana version 13.1.11'
errors=$(grep -c '^::error' <<<"$all")
runs=$(grep -c "^run"$'\t' <<<"$calls")
start_call=$(grep -m1 "^run"$'\t' <<<"$calls")
want=(run -d --network none --read-only --cap-drop ALL --security-opt no-new-privileges --platform linux/arm64 --entrypoint grafana "$ref" --version)
want_call=$(IFS=$'\t'; printf '%s' "${want[*]}")
# shellcheck disable=SC2016  # ${VERSION} is the check's own placeholder, read back as written
if ! reads_as "$SB/root/catalogue-policy.yaml" 'y["smoke"] == {"grafana": {"entrypoint": ["grafana"], "args": ["--version"], "text": "grafana version ${VERSION}"}}' \
  || ! reads_as "$SB/root/image/grafana/image.yaml" 'y["image"] == "ghcr.io/acme/imgs/grafana" and y["vars"]["VERSION"] == "13.1.11"' \
  || ! [ "$(cat "$SB/logs")" = "$line" ]; then
  fail "$name" "the sandbox is not as written: the smoke map is not grafana's check alone, grafana's image.yaml does not read as its image: line and VERSION 13.1.11, or the fake's logs are not the measured line"
elif [ "$rc" -eq 124 ]; then fail "$name" "smoke.sh did not end within the suite's guard of 90 seconds" "$seen"
elif ! one_line "$out" "$start" "$line" "Req 5.11"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds the line '$line' and 'Req 5.11'" "$seen"
elif [ "$(wc -l <<<"$out")" -ne 1 ]; then fail "$name" "exit=$rc; standard output holds $(wc -l <<<"$out") lines, wanted the notice alone" "$seen"
elif [ "$errors" -ne 0 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted none: the text appeared" "$seen"
elif grep -qF 'Traceback' <<<"$all"; then fail "$name" "exit=$rc; a Python trace on standard output or standard error" "$seen"
elif [ "$runs" -ne 1 ]; then fail "$name" "exit=$rc; the fake recorded $runs run calls, wanted 1: the image is started once" "$seen"
elif [ "$start_call" != "$want_call" ]; then
  fail "$name" "exit=$rc; the run call is not, argument by argument, the one the contract writes: the check names the entrypoint grafana, so --entrypoint grafana stands before the image reference" "$(shown "$want_call" | sed 's/^call: /want: /')" "$seen"
elif ! grep -qxF "rm"$'\t'"-f"$'\t'"$CID" <<<"$calls"; then fail "$name" "exit=$rc; the fake recorded no call rm -f $CID: the container is removed whatever happened" "$seen"
else expect "$name" 0 "$rc" "$seen"; fi

# 6: a start docker refuses fails naming the definition and the platform, with docker's refusal under it (Req 5.12).
# docker run itself can fail before any container exists: the registry holds
# no manifest for the reference, or the platform cannot run. docker then
# prints its refusal on standard error and exits 125, the code docker run
# gives an error of the daemon itself. The fake's run refuses so here, with
# the line docker prints when the registry holds no manifest for the
# reference, 'docker: Error response from daemon: manifest unknown'; the
# reference is case 1's made-up digest, which no registry holds. valkey's
# check and version as in case 1; no logs fixture, as no container exists to
# print one. The fake is read back with the sandbox: its run, called
# directly, prints nothing on standard output, that refusal on standard
# error, and exits 125. Exit 1. Exactly one ::error line over both streams,
# on standard output, the error of valkey on linux/amd64, holding Req 5.12,
# so the failed step names both as Req 5.12 asks. docker's refusal follows it
# on standard output, a line of its own behind the mark '| ', so the reason
# stands under the error as in case 2. No ::notice line on either stream, no
# Python trace. The fake recorded one start, the run call the contract
# writes, and no logs, inspect or rm call: no container exists to read or
# remove
fresh
def valkey 9.2.2
policy 'active_set: [valkey]' 'smoke:' '  valkey:' '    args: [--version]' "    text: 'v=\${VERSION} '"
run_fails=true
running=false
ref=ghcr.io/acme/imgs/valkey@sha256:5f0c1e2d3b4a59687766554433221100ffeeddccbbaa99887766554433221100
run valkey "$ref" linux/amd64
name="a start docker refuses fails: exit 1, one error of valkey on linux/amd64 holding Req 5.12, docker's refusal after it behind '| ', no logs, inspect or rm call"
start="::error title=smoke::valkey linux/amd64: "
refusal='docker: Error response from daemon: manifest unknown'
errors=$(grep -c '^::error' <<<"$all")
notices=$(grep -c '^::notice' <<<"$all")
runs=$(grep -c "^run"$'\t' <<<"$calls")
container_calls=$(grep -cE "^(logs|inspect|rm)"$'\t' <<<"$calls")
start_call=$(grep -m1 "^run"$'\t' <<<"$calls")
want=(run -d --network none --read-only --cap-drop ALL --security-opt no-new-privileges --platform linux/amd64 "$ref" --version)
want_call=$(IFS=$'\t'; printf '%s' "${want[*]}")
probe_rc=0
probe_out=$(FAKE_DOCKER_CALLS="$SB/probe" FAKE_DOCKER_ID="$CID" FAKE_DOCKER_LOGS="$SB/logs" FAKE_DOCKER_RUNNING=false \
  FAKE_DOCKER_RUN_FAILS=true FAKE_DOCKER_REFUSAL="$SB/refusal" "$SB/bin/docker" run -d "$ref" 2>"$SB/probe_err") || probe_rc=$?
# shellcheck disable=SC2016  # ${VERSION} is the check's own placeholder, read back as written
if ! reads_as "$SB/root/catalogue-policy.yaml" 'y["smoke"] == {"valkey": {"args": ["--version"], "text": "v=${VERSION} "}}' \
  || ! reads_as "$SB/root/image/valkey/image.yaml" 'y["image"] == "ghcr.io/acme/imgs/valkey" and y["vars"]["VERSION"] == "9.2.2"' \
  || [ "$probe_rc" -ne 125 ] || [ -n "$probe_out" ] || ! [ "$(cat "$SB/probe_err")" = "$refusal" ]; then
  fail "$name" "the sandbox is not as written: the smoke map is not valkey's check alone, valkey's image.yaml does not read as its image: line and VERSION 9.2.2, or the fake's run, told to refuse, does not print nothing on standard output, '$refusal' on standard error, and exit 125"
elif [ "$rc" -eq 124 ]; then fail "$name" "smoke.sh did not end within the suite's guard of 90 seconds" "$seen"
elif ! one_line "$out" "$start" "Req 5.12"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds 'Req 5.12': a refused start names the definition and the platform too" "$seen"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted 1: valkey's start is the one failure" "$seen"
elif [ "$notices" -ne 0 ]; then fail "$name" "exit=$rc; $notices lines over both streams start with '::notice', wanted none: the image never started" "$seen"
elif grep -qF 'Traceback' <<<"$all"; then fail "$name" "exit=$rc; a Python trace on standard output or standard error" "$seen"
elif ! follows_lines "$out" "$start" "| $refusal"; then
  fail "$name" "exit=$rc; docker's refusal is not shown on standard output after the ::error line, a line of its own behind the mark '| '" "want: | $refusal" "$seen"
elif [ "$runs" -ne 1 ]; then fail "$name" "exit=$rc; the fake recorded $runs run calls, wanted 1: the image is started once" "$seen"
elif [ "$start_call" != "$want_call" ]; then
  fail "$name" "exit=$rc; the run call is not, argument by argument, the one the contract writes" "$(shown "$want_call" | sed 's/^call: /want: /')" "$seen"
elif [ "$container_calls" -ne 0 ]; then
  fail "$name" "exit=$rc; the fake recorded $container_calls logs, inspect or rm calls, wanted none: docker refused the run, so no container exists" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi

# 7: a carriage return inside the matched line opens no workflow command after the notice (Req 5.11; a guard).
# A made-up line, written with a real carriage return: 'abc', the carriage
# return, '::error::forged by the image v=9.2.2 build=x'. It holds valkey's
# text, 'v=9.2.2 ', so the start passes, and the notice names the line it
# matched (FR-1). Case 4 closed this hole on the failure path; the notice is
# the same hole on the success path: a reader that ends a line at a lone
# carriage return takes what follows one in the notice for a line of its
# own, here one opening with '::error::'. valkey's check and version as in
# case 1, the container stopped. Exit 0: the text is there. Over both
# streams, each line split at carriage returns as well, exactly one piece
# opens with '::', leading blanks being no escape: the script's own notice
# of valkey on linux/amd64, on standard output, holding Req 5.11 and
# v=9.2.2, so the match is still named. The notice line holds no carriage
# return. No Python trace
fresh
def valkey 9.2.2
policy 'active_set: [valkey]' 'smoke:' '  valkey:' '    args: [--version]' "    text: 'v=\${VERSION} '"
forged='abc'$'\r''::error::forged by the image v=9.2.2 build=x'
logs "$forged"
running=false
ref=ghcr.io/acme/imgs/valkey@sha256:5f0c1e2d3b4a59687766554433221100ffeeddccbbaa99887766554433221100
run valkey "$ref" linux/amd64
name="a carriage return inside the matched line opens no workflow command after the notice: exit 0, the script's own ::notice the one piece opening with '::', lines split at carriage returns too, no carriage return in the notice"
start="::notice title=smoke::valkey linux/amd64: "
pieces=$(tr '\r' '\n' <<<"$all")
commands=$(grep -cE '^[[:space:]]*::' <<<"$pieces")
command_piece=$(grep -m1 -E '^[[:space:]]*::' <<<"$pieces")
notice_line=""
while IFS= read -r each; do [[ "$each" == "$start"* ]] && { notice_line="$each"; break; }; done <<<"$out"
# shellcheck disable=SC2016  # ${VERSION} is the check's own placeholder, read back as written
if ! reads_as "$SB/root/catalogue-policy.yaml" 'y["smoke"] == {"valkey": {"args": ["--version"], "text": "v=${VERSION} "}}' \
  || ! reads_as "$SB/root/image/valkey/image.yaml" 'y["image"] == "ghcr.io/acme/imgs/valkey" and y["vars"]["VERSION"] == "9.2.2"' \
  || ! [ "$(cat "$SB/logs")" = "$forged" ] || ! grep -q $'\r' "$SB/logs"; then
  fail "$name" "the sandbox is not as written: the smoke map is not valkey's check alone, valkey's image.yaml does not read as its image: line and VERSION 9.2.2, or the fake's logs are not the one line holding a carriage return"
elif [ "$rc" -eq 124 ]; then fail "$name" "smoke.sh did not end within the suite's guard of 90 seconds" "$seen"
elif ! one_line "$out" "$start" "Req 5.11" "v=9.2.2"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds 'Req 5.11' and 'v=9.2.2'" "$seen"
elif [ "$commands" -ne 1 ] || [[ "$command_piece" != "$start"* ]]; then
  fail "$name" "exit=$rc; $commands pieces over both streams, each line split at carriage returns too, open with '::' (leading blanks counted), wanted 1, the script's own notice; the pieces that open a workflow command:" \
    "$(grep -E '^[[:space:]]*::' <<<"$pieces" | sed 's/^/command: /')" "$seen"
elif [[ "$notice_line" == *$'\r'* ]]; then
  fail "$name" "exit=$rc; the notice line holds a carriage return, at which a reader may end the line and take the rest for a line of its own" "$seen"
elif grep -qF 'Traceback' <<<"$all"; then fail "$name" "exit=$rc; a Python trace on standard output or standard error" "$seen"
else expect "$name" 0 "$rc" "$seen"; fi

# 8: a container still running at the limit without its text fails, and is removed (Req 5.12; a guard).
# A server that never prints its text keeps running, so the read must stop
# at the limit instead of waiting for an exit that never comes. The line is
# made up, 'still starting', and holds no part of valkey's text; the
# container still runs at every read. valkey's check and version as in case
# 1. The limit is 2 seconds (SMOKE_LIMIT=2), so the script must end a few
# seconds after it: this case allows 15, under the 60 of an unset limit and
# well within the suite's guard of 90, which stops a script that waits for
# the container to stop. Exit 1. Exactly one ::error line over both streams,
# on standard output, the error of valkey on linux/amd64, holding Req 5.12.
# The container's line follows it on standard output, a line of its own
# behind the mark '| '. No ::notice line on either stream, no Python trace.
# The fake recorded the container's removal, rm -f of its id: a container
# still running is removed too
fresh
def valkey 9.2.2
policy 'active_set: [valkey]' 'smoke:' '  valkey:' '    args: [--version]' "    text: 'v=\${VERSION} '"
logs 'still starting'
running=true
ref=ghcr.io/acme/imgs/valkey@sha256:5f0c1e2d3b4a59687766554433221100ffeeddccbbaa99887766554433221100
began=$SECONDS
SMOKE_LIMIT=2 run valkey "$ref" linux/amd64
took=$((SECONDS - began))
name="a container still running at the limit without its text fails: exit 1, one error of valkey on linux/amd64 holding Req 5.12, '| still starting' after it, the container removed, within 15 seconds of a 2-second limit"
start="::error title=smoke::valkey linux/amd64: "
errors=$(grep -c '^::error' <<<"$all")
notices=$(grep -c '^::notice' <<<"$all")
# shellcheck disable=SC2016  # ${VERSION} is the check's own placeholder, read back as written
if ! reads_as "$SB/root/catalogue-policy.yaml" 'y["smoke"] == {"valkey": {"args": ["--version"], "text": "v=${VERSION} "}}' \
  || ! reads_as "$SB/root/image/valkey/image.yaml" 'y["image"] == "ghcr.io/acme/imgs/valkey" and y["vars"]["VERSION"] == "9.2.2"' \
  || ! [ "$(cat "$SB/logs")" = 'still starting' ]; then
  fail "$name" "the sandbox is not as written: the smoke map is not valkey's check alone, valkey's image.yaml does not read as its image: line and VERSION 9.2.2, or the fake's logs are not the one line 'still starting'"
elif [ "$rc" -eq 124 ]; then fail "$name" "smoke.sh did not end within the suite's guard of 90 seconds: a container still running at the limit is not let go" "$seen"
elif [ "$took" -gt 15 ]; then fail "$name" "exit=$rc; smoke.sh took $took seconds under SMOKE_LIMIT=2, wanted at most 15" "$seen"
elif ! one_line "$out" "$start" "Req 5.12"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds 'Req 5.12'" "$seen"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted 1: valkey's start is the one failure" "$seen"
elif [ "$notices" -ne 0 ]; then fail "$name" "exit=$rc; $notices lines over both streams start with '::notice', wanted none: the text never appeared" "$seen"
elif grep -qF 'Traceback' <<<"$all"; then fail "$name" "exit=$rc; a Python trace on standard output or standard error" "$seen"
elif ! follows_lines "$out" "$start" "| still starting"; then
  fail "$name" "exit=$rc; the container's line is not shown on standard output after the ::error line, a line of its own behind the mark '| '" "want: | still starting" "$seen"
elif ! grep -qxF "rm"$'\t'"-f"$'\t'"$CID" <<<"$calls"; then fail "$name" "exit=$rc; the fake recorded no call rm -f $CID: the container is removed whatever happened" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi

# 9: the text counts when the image prints it on standard error (Req 5.11; a guard).
# cert-manager-controller's check, as the spec's table writes it: no
# arguments, the image must print 'version="v${VERSION}"', ${VERSION}
# standing for vars.VERSION of image/cert-manager-controller/image.yaml,
# here 1.21.3. cert-manager logs to standard error (spec FR-2), and docker
# logs replays a container's standard error on its own standard error, so
# the fake's logs print the line the controller 1.21.3 printed when started
# on 2026-12-15 on standard error alone. The container has stopped, as the
# controller exits 1 without a cluster after printing it. The image
# reference is a made-up digest of the sandbox's repository. The fake is
# read back with the sandbox: its logs, called directly, print nothing on
# standard output and the line on standard error. Exit 0. Standard output is
# one line, the notice of cert-manager-controller on linux/amd64, holding
# the line, whole, version="v1.21.3" and Req 5.11; no ::error line on either
# stream, no Python trace. The fake recorded one start, and that run call
# is, argument by argument, run -d --network none --read-only --cap-drop ALL
# --security-opt no-new-privileges --platform linux/amd64 and the image
# reference, nothing after it: the check names no arguments and no
# entrypoint. And it recorded the container's removal
fresh
def cert-manager-controller 1.21.3
policy 'active_set: [cert-manager-controller]' 'smoke:' '  cert-manager-controller:' '    args: []' "    text: 'version=\"v\${VERSION}\"'"
line='I1215 08:54:43.029705       1 controller.go:76] "starting cert-manager controller" logger="cert-manager.controller" version="v1.21.3" git_commit="925c22283de556172d48d96a165dc2fa27f7a6ff" go_version="go1.27.4" platform="linux/amd64"'
logs "$line"
logs_stream=stderr
running=false
ref=ghcr.io/acme/imgs/cert-manager-controller@sha256:7b6a5948372615a4b3c2d1e0f9a8b7c6d5e4f3a2b1c0d9e8f7a6b5c4d3e2f1a0
run cert-manager-controller "$ref" linux/amd64
name="the text counts when the image prints it on standard error: exit 0, one notice of cert-manager-controller on linux/amd64 holding the line and Req 5.11, the image started with no arguments, then removed"
start="::notice title=smoke::cert-manager-controller linux/amd64: "
errors=$(grep -c '^::error' <<<"$all")
runs=$(grep -c "^run"$'\t' <<<"$calls")
start_call=$(grep -m1 "^run"$'\t' <<<"$calls")
want=(run -d --network none --read-only --cap-drop ALL --security-opt no-new-privileges --platform linux/amd64 "$ref")
want_call=$(IFS=$'\t'; printf '%s' "${want[*]}")
probe_rc=0
probe_out=$(FAKE_DOCKER_CALLS="$SB/probe" FAKE_DOCKER_ID="$CID" FAKE_DOCKER_LOGS="$SB/logs" FAKE_DOCKER_RUNNING=false \
  FAKE_DOCKER_RUN_FAILS=false FAKE_DOCKER_LOGS_STREAM=stderr "$SB/bin/docker" logs "$CID" 2>"$SB/probe_err") || probe_rc=$?
# shellcheck disable=SC2016  # ${VERSION} is the check's own placeholder, read back as written
if ! reads_as "$SB/root/catalogue-policy.yaml" 'y["smoke"] == {"cert-manager-controller": {"args": [], "text": "version=\"v${VERSION}\""}}' \
  || ! reads_as "$SB/root/image/cert-manager-controller/image.yaml" 'y["image"] == "ghcr.io/acme/imgs/cert-manager-controller" and y["vars"]["VERSION"] == "1.21.3"' \
  || ! [ "$(cat "$SB/logs")" = "$line" ] \
  || [ "$probe_rc" -ne 0 ] || [ -n "$probe_out" ] || ! [ "$(cat "$SB/probe_err")" = "$line" ]; then
  fail "$name" "the sandbox is not as written: the smoke map is not cert-manager-controller's check alone, its image.yaml does not read as its image: line and VERSION 1.21.3, the fake's logs are not the measured line, or the fake's logs, told to print on standard error, do not print nothing on standard output and the line on standard error"
elif [ "$rc" -eq 124 ]; then fail "$name" "smoke.sh did not end within the suite's guard of 90 seconds" "$seen"
elif ! one_line "$out" "$start" "$line" 'version="v1.21.3"' "Req 5.11"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds the line, 'version=\"v1.21.3\"' and 'Req 5.11': the text on the container's standard error counts" "$seen"
elif [ "$(wc -l <<<"$out")" -ne 1 ]; then fail "$name" "exit=$rc; standard output holds $(wc -l <<<"$out") lines, wanted the notice alone" "$seen"
elif [ "$errors" -ne 0 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted none: the text appeared" "$seen"
elif grep -qF 'Traceback' <<<"$all"; then fail "$name" "exit=$rc; a Python trace on standard output or standard error" "$seen"
elif [ "$runs" -ne 1 ]; then fail "$name" "exit=$rc; the fake recorded $runs run calls, wanted 1: the image is started once" "$seen"
elif [ "$start_call" != "$want_call" ]; then
  fail "$name" "exit=$rc; the run call is not, argument by argument, the one the contract writes: no arguments and no --entrypoint, as the check names neither" "$(shown "$want_call" | sed 's/^call: /want: /')" "$seen"
elif ! grep -qxF "rm"$'\t'"-f"$'\t'"$CID" <<<"$calls"; then fail "$name" "exit=$rc; the fake recorded no call rm -f $CID: the container is removed whatever happened" "$seen"
else expect "$name" 0 "$rc" "$seen"; fi

# 10: the version is read as written, 1.10 staying 1.10 (Req 5.12; a guard).
# Made up: a definition app whose vars.VERSION is 1.10, written unquoted as
# image.yaml files write their versions, which a YAML reader that types its
# values reads as the number 1.1. Its check: args [--version], text
# 'v${VERSION} '. The fake's logs print 'app v1.1 ' alone, the output of an
# image that runs 1.1, not 1.10, which a version read as a number would
# pass. The container has stopped. The sandbox is read back both ways: the
# file holds the line '  VERSION: 1.10', and a typing reader parses it as
# the number 1.1, so the trap is set. Exit 1. Exactly one ::error line over
# both streams, on standard output, the error of app on linux/amd64,
# holding 'v1.10 ', the version as written, and Req 5.12. No ::notice line
# on either stream, no Python trace
fresh
def app 1.10
policy 'active_set: [app]' 'smoke:' '  app:' '    args: [--version]' "    text: 'v\${VERSION} '"
logs 'app v1.1 '
running=false
ref=ghcr.io/acme/imgs/app@sha256:3c2b1a0f9e8d7c6b5a4f3e2d1c0b9a8f7e6d5c4b3a2f1e0d9c8b7a6f5e4d3c2b
run app "$ref" linux/amd64
name="the version is read as written: exit 1, one error of app on linux/amd64 holding 'v1.10 ' and Req 5.12, no notice for an image printing v1.1"
start="::error title=smoke::app linux/amd64: "
errors=$(grep -c '^::error' <<<"$all")
notices=$(grep -c '^::notice' <<<"$all")
# shellcheck disable=SC2016  # ${VERSION} is the check's own placeholder, read back as written
if ! reads_as "$SB/root/catalogue-policy.yaml" 'y["smoke"] == {"app": {"args": ["--version"], "text": "v${VERSION} "}}' \
  || ! reads_as "$SB/root/image/app/image.yaml" 'y["image"] == "ghcr.io/acme/imgs/app" and isinstance(y["vars"]["VERSION"], float) and y["vars"]["VERSION"] == 1.1' \
  || ! grep -qxF '  VERSION: 1.10' "$SB/root/image/app/image.yaml" \
  || ! [ "$(cat "$SB/logs")" = 'app v1.1 ' ]; then
  fail "$name" "the sandbox is not as written: the smoke map is not app's check alone, app's image.yaml does not hold the line '  VERSION: 1.10' that a typing reader parses as the number 1.1, or the fake's logs are not the one line 'app v1.1 '"
elif [ "$rc" -eq 124 ]; then fail "$name" "smoke.sh did not end within the suite's guard of 90 seconds" "$seen"
elif ! one_line "$out" "$start" "v1.10 " "Req 5.12"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds 'v1.10 ' and 'Req 5.12': the version is 1.10 as written, not the number 1.1" "$seen"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted 1: app's start is the one failure" "$seen"
elif [ "$notices" -ne 0 ]; then fail "$name" "exit=$rc; $notices lines over both streams start with '::notice', wanted none: v1.1 is not v1.10" "$seen"
elif grep -qF 'Traceback' <<<"$all"; then fail "$name" "exit=$rc; a Python trace on standard output or standard error" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi

# 11: further entrypoint parts follow the image reference (Req 5.11; a guard).
# Made up: a definition app whose check names an entrypoint of two parts,
# [/bin/app, serve], with args [--version] and text 'app ${VERSION}', its
# version 2.4.0. docker run's --entrypoint takes one program, so the parts
# after it go after the image reference, ahead of the arguments. The fake's
# logs print 'app 2.4.0', and the container has stopped. Exit 0. Standard
# output is one line, the notice of app on linux/amd64, holding the line and
# Req 5.11; no ::error line on either stream, no Python trace. The fake
# recorded one start, and that run call is, argument by argument, run -d
# --network none --read-only --cap-drop ALL --security-opt no-new-privileges
# --platform linux/amd64 --entrypoint /bin/app, the image reference, serve,
# --version. And it recorded the container's removal
fresh
def app 2.4.0
policy 'active_set: [app]' 'smoke:' '  app:' '    entrypoint: [/bin/app, serve]' '    args: [--version]' "    text: 'app \${VERSION}'"
logs 'app 2.4.0'
running=false
ref=ghcr.io/acme/imgs/app@sha256:3c2b1a0f9e8d7c6b5a4f3e2d1c0b9a8f7e6d5c4b3a2f1e0d9c8b7a6f5e4d3c2b
run app "$ref" linux/amd64
name="further entrypoint parts follow the image reference: exit 0, one notice of app on linux/amd64, the image started as --entrypoint /bin/app <reference> serve --version, then removed"
start="::notice title=smoke::app linux/amd64: "
errors=$(grep -c '^::error' <<<"$all")
runs=$(grep -c "^run"$'\t' <<<"$calls")
start_call=$(grep -m1 "^run"$'\t' <<<"$calls")
want=(run -d --network none --read-only --cap-drop ALL --security-opt no-new-privileges --platform linux/amd64 --entrypoint /bin/app "$ref" serve --version)
want_call=$(IFS=$'\t'; printf '%s' "${want[*]}")
# shellcheck disable=SC2016  # ${VERSION} is the check's own placeholder, read back as written
if ! reads_as "$SB/root/catalogue-policy.yaml" 'y["smoke"] == {"app": {"entrypoint": ["/bin/app", "serve"], "args": ["--version"], "text": "app ${VERSION}"}}' \
  || ! reads_as "$SB/root/image/app/image.yaml" 'y["image"] == "ghcr.io/acme/imgs/app" and y["vars"]["VERSION"] == "2.4.0"' \
  || ! [ "$(cat "$SB/logs")" = 'app 2.4.0' ]; then
  fail "$name" "the sandbox is not as written: the smoke map is not app's check alone, app's image.yaml does not read as its image: line and VERSION 2.4.0, or the fake's logs are not the one line 'app 2.4.0'"
elif [ "$rc" -eq 124 ]; then fail "$name" "smoke.sh did not end within the suite's guard of 90 seconds" "$seen"
elif ! one_line "$out" "$start" "app 2.4.0" "Req 5.11"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds 'app 2.4.0' and 'Req 5.11'" "$seen"
elif [ "$(wc -l <<<"$out")" -ne 1 ]; then fail "$name" "exit=$rc; standard output holds $(wc -l <<<"$out") lines, wanted the notice alone" "$seen"
elif [ "$errors" -ne 0 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted none: the text appeared" "$seen"
elif grep -qF 'Traceback' <<<"$all"; then fail "$name" "exit=$rc; a Python trace on standard output or standard error" "$seen"
elif [ "$runs" -ne 1 ]; then fail "$name" "exit=$rc; the fake recorded $runs run calls, wanted 1: the image is started once" "$seen"
elif [ "$start_call" != "$want_call" ]; then
  fail "$name" "exit=$rc; the run call is not, argument by argument, the one the contract writes: --entrypoint takes the first part, the further part serve follows the image reference, ahead of --version" "$(shown "$want_call" | sed 's/^call: /want: /')" "$seen"
elif ! grep -qxF "rm"$'\t'"-f"$'\t'"$CID" <<<"$calls"; then fail "$name" "exit=$rc; the fake recorded no call rm -f $CID: the container is removed whatever happened" "$seen"
else expect "$name" 0 "$rc" "$seen"; fi

# 12: a wrong argument count is a usage refusal (shell style guide; a guard).
# smoke.sh takes four arguments. Called with three, the root, the definition
# and the image reference, the platform left out, it refuses before reading
# anything: exit 2, exactly one ::error line over both streams, on standard
# error, ::error::usage: smoke.sh <root> <definition> <image reference>
# <platform>; nothing on standard output, no Python trace, and the fake
# recorded no call. The sandbox is valkey's of case 1, so the count is the
# one fault
fresh
def valkey 9.2.2
policy 'active_set: [valkey]' 'smoke:' '  valkey:' '    args: [--version]' "    text: 'v=\${VERSION} '"
logs 'Valkey server v=9.2.2 sha=00000000:0 malloc=jemalloc-5.3.0 bits=64 build=e3bc11a183bc7d11'
running=false
ref=ghcr.io/acme/imgs/valkey@sha256:5f0c1e2d3b4a59687766554433221100ffeeddccbbaa99887766554433221100
run valkey "$ref"
name="a wrong argument count is a usage refusal: exit 2, one ::error usage line on standard error, nothing on standard output, no docker call"
usage='usage: smoke.sh <root> <definition> <image reference> <platform>'
err=$(cat "$SB/stderr")
errors=$(grep -c '^::error' <<<"$all")
# shellcheck disable=SC2016  # ${VERSION} is the check's own placeholder, read back as written
if ! reads_as "$SB/root/catalogue-policy.yaml" 'y["smoke"] == {"valkey": {"args": ["--version"], "text": "v=${VERSION} "}}' \
  || ! reads_as "$SB/root/image/valkey/image.yaml" 'y["image"] == "ghcr.io/acme/imgs/valkey" and y["vars"]["VERSION"] == "9.2.2"'; then
  fail "$name" "the sandbox is not as written: the smoke map is not valkey's check alone, or valkey's image.yaml does not read as its image: line and VERSION 9.2.2"
elif [ "$rc" -eq 124 ]; then fail "$name" "smoke.sh did not end within the suite's guard of 90 seconds" "$seen"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted 1: the usage refusal" "$seen"
elif ! one_line "$err" "::error::" "$usage"; then
  fail "$name" "exit=$rc; no line of standard error starts with '::error::' and holds '$usage'" "$seen"
elif [ -n "$out" ]; then fail "$name" "exit=$rc; standard output is not empty: a usage refusal says so on standard error alone" "$seen"
elif grep -qF 'Traceback' <<<"$all"; then fail "$name" "exit=$rc; a Python trace on standard output or standard error" "$seen"
elif [ -n "$calls" ]; then fail "$name" "exit=$rc; the fake recorded calls, wanted none: a usage refusal starts nothing" "$seen"
else expect "$name" 2 "$rc" "$seen"; fi

# 13: an image.yaml without vars.VERSION is refused (Req 5.12; a guard).
# The text's ${VERSION} needs a version: without one the start would judge a
# text that names none, here 'v= ', and the check would no longer say the
# image runs the version its tags claim. Made up: valkey's image.yaml cut to
# its image: line alone, no vars. valkey's check as in case 1; the fake's
# logs print case 1's measured line and the container has stopped, so a
# script that went on would start the image and judge that text. Exit 2.
# Exactly one ::error line over both streams, naming the file,
# image/valkey/image.yaml, and Req 5.12. No Python trace. The fake recorded
# no call: nothing starts
fresh
mkdir -p "$SB/root/image/valkey"
printf 'image: ghcr.io/acme/imgs/valkey\n' > "$SB/root/image/valkey/image.yaml"
policy 'active_set: [valkey]' 'smoke:' '  valkey:' '    args: [--version]' "    text: 'v=\${VERSION} '"
logs 'Valkey server v=9.2.2 sha=00000000:0 malloc=jemalloc-5.3.0 bits=64 build=e3bc11a183bc7d11'
running=false
ref=ghcr.io/acme/imgs/valkey@sha256:5f0c1e2d3b4a59687766554433221100ffeeddccbbaa99887766554433221100
run valkey "$ref" linux/amd64
name="an image.yaml without vars.VERSION is refused: exit 2, one ::error naming image/valkey/image.yaml and Req 5.12, no docker call"
errors=$(grep -c '^::error' <<<"$all")
# shellcheck disable=SC2016  # ${VERSION} is the check's own placeholder, read back as written
if ! reads_as "$SB/root/catalogue-policy.yaml" 'y["smoke"] == {"valkey": {"args": ["--version"], "text": "v=${VERSION} "}}' \
  || ! reads_as "$SB/root/image/valkey/image.yaml" 'y == {"image": "ghcr.io/acme/imgs/valkey"}'; then
  fail "$name" "the sandbox is not as written: the smoke map is not valkey's check alone, or valkey's image.yaml does not read as its image: line alone"
elif [ "$rc" -eq 124 ]; then fail "$name" "smoke.sh did not end within the suite's guard of 90 seconds" "$seen"
elif ! one_line "$all" "::error file=" "image/valkey/image.yaml" "Req 5.12"; then
  fail "$name" "exit=$rc; no line over both streams starts with '::error file=' and holds 'image/valkey/image.yaml' and 'Req 5.12'" "$seen"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted 1: the missing version" "$seen"
elif grep -qF 'Traceback' <<<"$all"; then fail "$name" "exit=$rc; a Python trace on standard output or standard error" "$seen"
elif [ -n "$calls" ]; then fail "$name" "exit=$rc; the fake recorded calls, wanted none: without a version nothing starts" "$seen"
else expect "$name" 2 "$rc" "$seen"; fi

# 14: a failed start that printed more than 20 lines shows its first 10 and its last 10 (Req 5.12).
# Case 2's fault, measured in full on 2026-12-15 with the real docker: the
# valkey 9.2.2 image with libssl.so.3 removed, started with --version under
# the same restrictions (no network, a read-only root filesystem, every
# capability dropped), exited 127 after printing 37 lines, with no carriage
# return and no empty line among them: the loader's line naming the missing
# library first, then 36 lines 'Error relocating
# /usr/local/bin/valkey-server: <symbol>: symbol not found', each naming its
# own symbol. The fixture is that output, the 37 lines word for word and in
# their order, copied in below; nothing in it is made up. smoke.sh showed the
# last 20, so the one line that names the cause was not shown. valkey's
# check and version as in case 2, the container stopped, so the start fails.
# A loader's error comes first and a crash's last, so an output of more than
# 20 pieces is shown as its first 10 and its last 10, each behind the mark
# '| ', with one line '| ... <n> lines left out ...' between them, n the
# count not shown: here 37 - 20 = 17. Exit 1. Exactly one ::error line over
# both streams, the script's own, on standard output, of valkey on
# linux/amd64, holding Req 5.12. On standard output after it: the libssl
# line behind '| ' first, the line '| ... 17 lines left out ...', the last
# relocation line behind '| ' last, 21 lines in all; and those 21 are, line
# for line, the first 10 of the 37, the count line and the last 10, so the
# split is 10 and 10. No Python trace
fresh
def valkey 9.2.2
policy 'active_set: [valkey]' 'smoke:' '  valkey:' '    args: [--version]' "    text: 'v=\${VERSION} '"
fault1='Error loading shared library libssl.so.3: No such file or directory (needed by /usr/local/bin/valkey-server)'
mapfile -t fixture <<'MEASURED'
Error loading shared library libssl.so.3: No such file or directory (needed by /usr/local/bin/valkey-server)
Error relocating /usr/local/bin/valkey-server: SSL_CTX_use_PrivateKey_file: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_CTX_set_default_passwd_cb: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_get_error: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_read: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_CTX_free: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_CTX_set_verify: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_set_connect_state: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_get_verify_result: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_ctrl: symbol not found
Error relocating /usr/local/bin/valkey-server: TLS_client_method: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_CTX_set0_tmp_dh_pkey: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_set_accept_state: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_free: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_CTX_set_timeout: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_set_fd: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_set_verify: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_CTX_use_certificate_chain_file: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_CTX_ctrl: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_CTX_set_cipher_list: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_new: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_CTX_set_default_verify_paths: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_shutdown: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_CTX_set_ciphersuites: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_is_init_finished: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_CTX_load_verify_locations: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_CTX_get0_certificate: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_connect: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_CTX_new: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_CTX_set_session_id_context: symbol not found
Error relocating /usr/local/bin/valkey-server: TLS_method: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_accept: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_CTX_set_options: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_CTX_set_default_passwd_cb_userdata: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_write: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_pending: symbol not found
Error relocating /usr/local/bin/valkey-server: SSL_get0_peer_certificate: symbol not found
MEASURED
logs "${fixture[@]}"
running=false
ref=ghcr.io/acme/imgs/valkey@sha256:5f0c1e2d3b4a59687766554433221100ffeeddccbbaa99887766554433221100
run valkey "$ref" linux/amd64
name="a failed start that printed more than 20 lines shows its first 10 and its last 10: exit 1, one error of valkey on linux/amd64, the libssl line first after it, '| ... 17 lines left out ...', the last relocation line last, 21 lines in all"
start="::error title=smoke::valkey linux/amd64: "
marker='| ... 17 lines left out ...'
last_line="${fixture[36]}"
errors=$(grep -c '^::error' <<<"$all")
under=(); found=0
while IFS= read -r each; do
  if [ "$found" -eq 0 ]; then [[ "$each" == "$start"* ]] && found=1; continue; fi
  under+=("$each")
done <<<"$out"
first_under="${under[0]:-}"; last_under=""
[ "${#under[@]}" -gt 0 ] && last_under="${under[${#under[@]}-1]}"
want_under=()
for each in "${fixture[@]:0:10}"; do want_under+=("| $each"); done
want_under+=("$marker")
for each in "${fixture[@]:27:10}"; do want_under+=("| $each"); done
# shellcheck disable=SC2016  # ${VERSION} is the check's own placeholder, read back as written
if ! reads_as "$SB/root/catalogue-policy.yaml" 'y["smoke"] == {"valkey": {"args": ["--version"], "text": "v=${VERSION} "}}' \
  || ! reads_as "$SB/root/image/valkey/image.yaml" 'y["image"] == "ghcr.io/acme/imgs/valkey" and y["vars"]["VERSION"] == "9.2.2"' \
  || [ "${#fixture[@]}" -ne 37 ] || [ "$(printf '%s\n' "${fixture[@]}" | sort -u | wc -l)" -ne 37 ] \
  || [ "$(wc -l <"$SB/logs")" -ne 37 ] || ! [ "$(cat "$SB/logs")" = "$(printf '%s\n' "${fixture[@]}")" ] \
  || ! [ "$(head -n 1 "$SB/logs")" = "$fault1" ] \
  || [ "$(grep -c '^Error relocating /usr/local/bin/valkey-server: [A-Za-z0-9_]*: symbol not found$' "$SB/logs")" -ne 36 ]; then
  fail "$name" "the sandbox is not as written: the smoke map is not valkey's check alone, valkey's image.yaml does not read as its image: line and VERSION 9.2.2, or the fake's logs are not the 37 measured lines, the libssl line first and then 36 relocation lines, each naming its own symbol"
elif [ "$rc" -eq 124 ]; then fail "$name" "smoke.sh did not end within the suite's guard of 90 seconds" "$seen"
elif ! one_line "$out" "$start" "Req 5.12"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds 'Req 5.12'" "$seen"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted 1: valkey's start is the one failure" "$seen"
elif grep -qF 'Traceback' <<<"$all"; then fail "$name" "exit=$rc; a Python trace on standard output or standard error" "$seen"
elif [ "$first_under" != "| $fault1" ]; then
  fail "$name" "exit=$rc; the first line on standard output after the ::error line is not the libssl line behind the mark '| ': the line that names the cause comes first in the output and must be shown" "want: | $fault1" "$seen"
elif ! printf '%s\n' "${under[@]}" | grep -qxF -- "$marker"; then
  fail "$name" "exit=$rc; no line on standard output after the ::error line is the count of the lines left out, 37 - 20 = 17" "want: $marker" "$seen"
elif [ "$last_under" != "| $last_line" ]; then
  fail "$name" "exit=$rc; the last line on standard output after the ::error line is not the last relocation line behind the mark '| '" "want: | $last_line" "$seen"
elif [ "${#under[@]}" -ne 21 ]; then
  fail "$name" "exit=$rc; ${#under[@]} lines on standard output after the ::error line, wanted 21: the first 10, the count line, the last 10" "$seen"
elif [ "$(printf '%s\n' "${under[@]}")" != "$(printf '%s\n' "${want_under[@]}")" ]; then
  fail "$name" "exit=$rc; the 21 lines after the ::error line are not, line for line, the first 10 of the 37 behind '| ', the count line and the last 10 behind '| '" \
    "$(printf '%s\n' "${want_under[@]}" | sed 's/^/want: /')" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi

# 15: a refusal of docker run longer than 20 lines is shown as its first 10 and its last 10 (Req 5.12; a guard).
# Case 6's path, docker run itself refusing so that no container exists,
# with a refusal longer than 20 lines: docker's standard error is shown the
# same way as a container's output, so a cause on its first line stands
# under the error there too. The refusal is made up, 25 lines: docker's line
# of case 6, 'docker: Error response from daemon: manifest unknown', first,
# then 'docker: line <n>' for n from 2 to 25. valkey's check and version as
# in case 1; no logs fixture, as no container exists to print one. The fake
# is read back with the sandbox: its run, called directly, prints nothing on
# standard output, the 25 lines on standard error, and exits 125. Exit 1.
# Exactly one ::error line over both streams, the script's own, on standard
# output, of valkey on linux/amd64, holding Req 5.12. On standard output
# after it: docker's first line behind '| ' first, the line
# '| ... 5 lines left out ...' (25 - 20 = 5), the last line, 'docker: line
# 25', behind '| ' last, 21 lines in all; and those 21 are, line for line,
# lines 1 to 10, the count line and lines 16 to 25. No Python trace
fresh
def valkey 9.2.2
policy 'active_set: [valkey]' 'smoke:' '  valkey:' '    args: [--version]' "    text: 'v=\${VERSION} '"
refused=('docker: Error response from daemon: manifest unknown')
for ((n = 2; n <= 25; n++)); do refused+=("docker: line $n"); done
refusal "${refused[@]}"
run_fails=true
running=false
ref=ghcr.io/acme/imgs/valkey@sha256:5f0c1e2d3b4a59687766554433221100ffeeddccbbaa99887766554433221100
run valkey "$ref" linux/amd64
name="a refusal of docker run longer than 20 lines is shown as its first 10 and its last 10: exit 1, one error of valkey on linux/amd64, docker's first line first after it, '| ... 5 lines left out ...', its last line last, 21 lines in all"
start="::error title=smoke::valkey linux/amd64: "
marker='| ... 5 lines left out ...'
errors=$(grep -c '^::error' <<<"$all")
under=(); found=0
while IFS= read -r each; do
  if [ "$found" -eq 0 ]; then [[ "$each" == "$start"* ]] && found=1; continue; fi
  under+=("$each")
done <<<"$out"
first_under="${under[0]:-}"; last_under=""
[ "${#under[@]}" -gt 0 ] && last_under="${under[${#under[@]}-1]}"
want_under=()
for each in "${refused[@]:0:10}"; do want_under+=("| $each"); done
want_under+=("$marker")
for each in "${refused[@]:15:10}"; do want_under+=("| $each"); done
probe_rc=0
probe_out=$(FAKE_DOCKER_CALLS="$SB/probe" FAKE_DOCKER_ID="$CID" FAKE_DOCKER_LOGS="$SB/logs" FAKE_DOCKER_RUNNING=false \
  FAKE_DOCKER_RUN_FAILS=true FAKE_DOCKER_REFUSAL="$SB/refusal" "$SB/bin/docker" run -d "$ref" 2>"$SB/probe_err") || probe_rc=$?
# shellcheck disable=SC2016  # ${VERSION} is the check's own placeholder, read back as written
if ! reads_as "$SB/root/catalogue-policy.yaml" 'y["smoke"] == {"valkey": {"args": ["--version"], "text": "v=${VERSION} "}}' \
  || ! reads_as "$SB/root/image/valkey/image.yaml" 'y["image"] == "ghcr.io/acme/imgs/valkey" and y["vars"]["VERSION"] == "9.2.2"' \
  || [ "${#refused[@]}" -ne 25 ] || [ "$(printf '%s\n' "${refused[@]}" | sort -u | wc -l)" -ne 25 ] \
  || [ "$probe_rc" -ne 125 ] || [ -n "$probe_out" ] || ! [ "$(cat "$SB/probe_err")" = "$(printf '%s\n' "${refused[@]}")" ]; then
  fail "$name" "the sandbox is not as written: the smoke map is not valkey's check alone, valkey's image.yaml does not read as its image: line and VERSION 9.2.2, the refusal is not 25 distinct lines, or the fake's run, told to refuse, does not print nothing on standard output, the 25 lines on standard error, and exit 125"
elif [ "$rc" -eq 124 ]; then fail "$name" "smoke.sh did not end within the suite's guard of 90 seconds" "$seen"
elif ! one_line "$out" "$start" "Req 5.12"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds 'Req 5.12'" "$seen"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted 1: valkey's start is the one failure" "$seen"
elif grep -qF 'Traceback' <<<"$all"; then fail "$name" "exit=$rc; a Python trace on standard output or standard error" "$seen"
elif [ "$first_under" != "| ${refused[0]}" ]; then
  fail "$name" "exit=$rc; the first line on standard output after the ::error line is not docker's first line behind the mark '| ': a refusal's first line is shown as a container's is" "want: | ${refused[0]}" "$seen"
elif ! printf '%s\n' "${under[@]}" | grep -qxF -- "$marker"; then
  fail "$name" "exit=$rc; no line on standard output after the ::error line is the count of the lines left out, 25 - 20 = 5" "want: $marker" "$seen"
elif [ "$last_under" != "| ${refused[24]}" ]; then
  fail "$name" "exit=$rc; the last line on standard output after the ::error line is not docker's last line behind the mark '| '" "want: | ${refused[24]}" "$seen"
elif [ "${#under[@]}" -ne 21 ]; then
  fail "$name" "exit=$rc; ${#under[@]} lines on standard output after the ::error line, wanted 21: the first 10, the count line, the last 10" "$seen"
elif [ "$(printf '%s\n' "${under[@]}")" != "$(printf '%s\n' "${want_under[@]}")" ]; then
  fail "$name" "exit=$rc; the 21 lines after the ::error line are not, line for line, lines 1 to 10 of the refusal behind '| ', the count line and lines 16 to 25 behind '| '" \
    "$(printf '%s\n' "${want_under[@]}" | sed 's/^/want: /')" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all smoke tests passed"
