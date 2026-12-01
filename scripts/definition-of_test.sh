#!/usr/bin/env bash
# Tests for scripts/definition-of.sh: which definition (the directory under
# image/) built the index a repository holds under a digest (finding F25). Two
# definitions can publish to one repository (image/valkey-compat publishes to
# .../valkey), so the repository name does not say it; the BuildKit SLSA
# provenance statement each platform of the index carries does.
#
# crane is stubbed on PATH. The stub answers 'crane manifest <repo>@sha256:<hex>'
# with the file $STUB_DIR/manifest/<hex> and 'crane blob <repo>@sha256:<hex>'
# with the file $STUB_DIR/blob/<hex>; a reference it holds no file for fails
# the way crane does on an unknown manifest. Every call is logged to
# $STUB_ARGV, one line per call.
#
# The canned answers are scripts/testdata/definition-of/: real registry
# answers of 2026-12-01, cut down (its README.txt says how).
# shellcheck disable=SC2015  # `test && pass || fail`: pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
DEFINITION_OF="$HERE/definition-of.sh"
DATA="$HERE/testdata/definition-of"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

# The repository both valkey definitions publish to, and the real digests of
# the 9-alpine3.23-compat samples: the linux/amd64 attestation manifest and
# its provenance layer. INDEX stands for the index digest the rescan
# addresses; the stub serves the cut-down index under it.
REPO=ghcr.io/mm-weber/dhc/valkey
INDEX=sha256:536a2567091dfd251e9c476994d6223e514cd807a9d798da4880989b076e5d18
ATT_AMD64=sha256:fd2a5032f81dfb5838cde5fb5f1f3afec24686975b27210206c508dfbdb9baa1
STMT_AMD64=sha256:cd43127161cd8b2a5232f6536670fa6ac1fc1b5c4bdaff2c4adc05760fd1fddf
# The same of the linux/arm64 platform of that tag.
ATT_ARM64=sha256:83f98072c53fe3da6b77f23690ca279540ac675e47eea38011e488586786eadd
STMT_ARM64=sha256:a68827e9b1a05a7c11fc003c5b82dacdebab04d385d9c1f9361cb2b56c23e5cb

fresh() {
  SB=$(mktemp -d); mkdir -p "$SB/bin" "$SB/manifest" "$SB/blob" "$SB/root"
  cat > "$SB/bin/crane" <<'STUB'
#!/usr/bin/env bash
printf 'crane %s\n' "$*" >> "${STUB_ARGV}"
n=$(wc -l < "${STUB_ARGV}")
# Failure knobs, each inert unless set. The first STUB_CRANE_FAIL_FIRST calls
# fail the way a registry blip does, then crane answers; line <n> of
# STUB_CRANE_ERRORS, when that file is set, is call <n>'s error line. Every
# call whose reference holds STUB_CRANE_FAIL_REF fails, whenever it comes, with
# STUB_CRANE_FAIL_ERROR as its error line when that is set. The
# first STUB_CRANE_GARBAGE_FIRST calls exit 0 with an answer that is not JSON.
if [ -n "${STUB_CRANE_FAIL_FIRST:-}" ] && [ "$n" -le "$STUB_CRANE_FAIL_FIRST" ]; then
  msg=""
  [ -n "${STUB_CRANE_ERRORS:-}" ] && msg=$(sed -n "${n}p" "$STUB_CRANE_ERRORS")
  echo "${msg:-Error: fetching ${1:-} ${2:-}: unexpected status code 502 Bad Gateway}" >&2
  exit 1
fi
if [ -n "${STUB_CRANE_FAIL_REF:-}" ] && [[ "${2:-}" == *"$STUB_CRANE_FAIL_REF"* ]]; then
  printf '%s\n' "${STUB_CRANE_FAIL_ERROR:-Error: fetching ${1:-} ${2:-}: unexpected status code 503 Service Unavailable}" >&2
  exit 1
fi
if [ -n "${STUB_CRANE_GARBAGE_FIRST:-}" ] && [ "$n" -le "$STUB_CRANE_GARBAGE_FIRST" ]; then
  echo '<html><body>502 Bad Gateway</body></html>'
  exit 0
fi
case "${1:-}" in
  manifest|blob) f="${STUB_DIR}/$1/${2##*@sha256:}" ;;
  *) echo "Error: unknown command \"${1:-}\" for \"crane\"" >&2; exit 1 ;;
esac
if [ ! -f "$f" ]; then echo "Error: fetching $1 $2: MANIFEST_UNKNOWN: manifest unknown" >&2; exit 1; fi
cat "$f"
STUB
  chmod +x "$SB/bin/crane"
  : > "$SB/argv"
  ROOT="$SB/root"
}
serve() { # <manifest|blob> <sha256:hex> <file>: the stub answers that digest with the file
  cp "$3" "$SB/$1/${2#sha256:}"
}
definition() { # <dir> <repository>: <root>/image/<dir>/image.yaml publishing to the repository
  mkdir -p "$ROOT/image/$1"
  printf 'name: %s\nimage: %s\n' "$1" "$2" > "$ROOT/image/$1/image.yaml"
}
run() { # <repository> <index-digest> [root]
  OUT=$(PATH="$SB/bin:$PATH" STUB_DIR="$SB" STUB_ARGV="$SB/argv" DHC_RETRY_RESTS="0 0" \
    "$DEFINITION_OF" "$@" 2>"$SB/stderr"); RC=$?
  ERR=$(cat "$SB/stderr")
}
calls() { wc -l < "$SB/argv" | tr -d ' '; }

# 1: an index of one platform whose provenance statement names
#    image/valkey-compat, and a root whose image/valkey-compat/image.yaml
#    publishes to the repository asked (image/valkey, beside it, publishes
#    there too): the definition's name on stdout, exit 0. crane is asked
#    three times: the index, the platform's attestation manifest, and the
#    provenance layer as a blob.
fresh
serve manifest "$INDEX" "$DATA/index-compat-amd64.json"
serve manifest "$ATT_AMD64" "$DATA/attman-compat-amd64.json"
serve blob "$STMT_AMD64" "$DATA/statement-compat-amd64.json"
definition valkey-compat "$REPO"
definition valkey "$REPO"
run "$REPO" "$INDEX" "$ROOT"
WANT_CALLS="crane manifest ${REPO}@${INDEX}
crane manifest ${REPO}@${ATT_AMD64}
crane blob ${REPO}@${STMT_AMD64}"
[ "$RC" -eq 0 ] && pass "one platform naming valkey-compat: exit 0" || fail "one platform naming valkey-compat: rc=$RC, want 0" "$ERR"
[ "$OUT" = "valkey-compat" ] && pass "one platform naming valkey-compat: stdout is the definition's name" \
  || fail "one platform naming valkey-compat: stdout is not the definition's name" "want: valkey-compat" "got: $OUT" "stderr: $ERR"
[ "$(cat "$SB/argv")" = "$WANT_CALLS" ] \
  && pass "one platform naming valkey-compat: crane asked for the index, the attestation manifest and the provenance blob, once each" \
  || fail "one platform naming valkey-compat: crane not asked for the index, the attestation manifest and the provenance blob, once each" \
       "want (3 calls):" "$WANT_CALLS" "got ($(calls) calls):" "$(cat "$SB/argv")"

# 2: every platform's statement must name the same directory. The index as
#    the registry holds it: two platforms (linux/amd64, linux/arm64), two
#    attestation manifests. Both statements naming image/valkey-compat give
#    valkey-compat, once. Then the amd64 statement is replaced by the real
#    amd64 statement of the repository's other tag, which names image/valkey,
#    while arm64 still names image/valkey-compat: the script refuses by name,
#    one ::error line on stderr naming repository@digest, saying the
#    platforms disagree and naming both values, nothing on stdout. Both
#    definitions exist and publish to the repository, so the disagreement is
#    the only thing wrong.
fresh
serve manifest "$INDEX" "$DATA/index-compat.json"
serve manifest "$ATT_AMD64" "$DATA/attman-compat-amd64.json"
serve manifest "$ATT_ARM64" "$DATA/attman-compat-arm64.json"
serve blob "$STMT_AMD64" "$DATA/statement-compat-amd64.json"
serve blob "$STMT_ARM64" "$DATA/statement-compat-arm64.json"
definition valkey-compat "$REPO"
definition valkey "$REPO"
run "$REPO" "$INDEX" "$ROOT"
[ "$RC" -eq 0 ] && [ "$OUT" = "valkey-compat" ] \
  && pass "two platforms both naming valkey-compat: the definition's name once, exit 0" \
  || fail "two platforms both naming valkey-compat: not the definition's name once with exit 0" "rc=$RC" "want: valkey-compat" "got: $OUT" "stderr: $ERR"
serve blob "$STMT_AMD64" "$DATA/statement-valkey-amd64.json"
: > "$SB/argv"
run "$REPO" "$INDEX" "$ROOT"
[ "$RC" -eq 1 ] && pass "platforms naming valkey and valkey-compat: exit 1" \
  || fail "platforms naming valkey and valkey-compat: rc=$RC, want 1" "stdout: $OUT" "stderr: $ERR"
[ -z "$OUT" ] && pass "platforms naming valkey and valkey-compat: nothing on stdout" \
  || fail "platforms naming valkey and valkey-compat: stdout is not empty" "got: $OUT"
# image/valkey is a prefix of image/valkey-compat, so the shorter value is
# looked for with nothing of a directory name after it.
[ "$(printf '%s\n' "$ERR" | grep -c .)" -eq 1 ] \
  && printf '%s\n' "$ERR" | grep -q '^::error::definition-of: ' \
  && printf '%s\n' "$ERR" | grep -qF -- "${REPO}@${INDEX}" \
  && printf '%s\n' "$ERR" | grep -q 'disagree' \
  && printf '%s\n' "$ERR" | grep -qE 'image/valkey([^A-Za-z0-9._-]|$)' \
  && printf '%s\n' "$ERR" | grep -qF 'image/valkey-compat' \
  && pass "platforms naming valkey and valkey-compat: one ::error line naming repository@digest, that the platforms disagree, and both values" \
  || fail "platforms naming valkey and valkey-compat: stderr is not one ::error line naming repository@digest, that the platforms disagree, and both values" \
       "want: one line '::error::definition-of: ...' with ${REPO}@${INDEX}, 'disagree', image/valkey and image/valkey-compat" "got: $ERR"

# 3: a digest without a readable build record has no definition. Four ways
#    the record can be unreadable, each refused by name: exit 1, nothing on
#    stdout, one ::error line on stderr naming repository@digest and its own
#    reason. Each answer is one of the real fixtures with one thing cut out of
#    it (jq, at test time), so the shapes stay the real ones. Both definitions
#    exist and publish to the repository, so the record is the only thing
#    wrong.
PROVENANCE_FIELD='.predicate.buildDefinition.externalParameters.request.root.request.args["vcs:localdir:dockerfile"]'
unreadable() { # <label> <reason, an ERE the ::error line must match>...: asserts on the last run
  local label="$1" re ok=true; shift
  [ "$RC" -eq 1 ] && pass "$label: exit 1" || fail "$label: rc=$RC, want 1" "stdout: $OUT" "stderr: $ERR"
  [ -z "$OUT" ] && pass "$label: nothing on stdout" || fail "$label: stdout is not empty" "got: $OUT"
  [ "$(printf '%s\n' "$ERR" | grep -c .)" -eq 1 ] || ok=false
  printf '%s\n' "$ERR" | grep -q '^::error::definition-of: ' || ok=false
  printf '%s\n' "$ERR" | grep -qF -- "${REPO}@${INDEX}" || ok=false
  for re in "$@"; do printf '%s\n' "$ERR" | grep -qE -- "$re" || ok=false; done
  [ "$ok" = true ] && pass "$label: one ::error line naming repository@digest and the reason" \
    || fail "$label: stderr is not one ::error line naming repository@digest and the reason" \
         "want: one line '::error::definition-of: ...' with ${REPO}@${INDEX} and matching: $*" "got: $ERR"
}
# 3a: the index lists no attestation manifest (the image manifest alone is left).
fresh
jq 'del(.manifests[] | select(.annotations["vnd.docker.reference.type"] == "attestation-manifest"))' \
  "$DATA/index-compat-amd64.json" > "$SB/cut.json"
serve manifest "$INDEX" "$SB/cut.json"
definition valkey-compat "$REPO"
definition valkey "$REPO"
run "$REPO" "$INDEX" "$ROOT"
unreadable "an index without an attestation manifest" 'no attestation manifest'
# 3b: the attestation manifest has no layer whose predicate type is the SLSA
#     provenance: its one layer is relabelled to the predicate type BuildKit
#     gives an SBOM layer, so a layer is there and it is not the provenance.
fresh
serve manifest "$INDEX" "$DATA/index-compat-amd64.json"
jq '.layers[].annotations["in-toto.io/predicate-type"] = "https://spdx.dev/Document"' \
  "$DATA/attman-compat-amd64.json" > "$SB/cut.json"
serve manifest "$ATT_AMD64" "$SB/cut.json"
serve blob "$STMT_AMD64" "$DATA/statement-compat-amd64.json"
definition valkey-compat "$REPO"
definition valkey "$REPO"
run "$REPO" "$INDEX" "$ROOT"
unreadable "an attestation manifest without a provenance layer" 'no provenance' "${ATT_AMD64}"
# 3c: the statement has no vcs:localdir:dockerfile at the decided path (its
#     neighbours, vcs:localdir:context among them, stay).
fresh
serve manifest "$INDEX" "$DATA/index-compat-amd64.json"
serve manifest "$ATT_AMD64" "$DATA/attman-compat-amd64.json"
jq "del($PROVENANCE_FIELD)" "$DATA/statement-compat-amd64.json" > "$SB/cut.json"
serve blob "$STMT_AMD64" "$SB/cut.json"
definition valkey-compat "$REPO"
definition valkey "$REPO"
run "$REPO" "$INDEX" "$ROOT"
unreadable "a statement without the vcs:localdir:dockerfile field" 'vcs:localdir:dockerfile' 'no |missing'
# 3d: the field is there and is an empty string.
fresh
serve manifest "$INDEX" "$DATA/index-compat-amd64.json"
serve manifest "$ATT_AMD64" "$DATA/attman-compat-amd64.json"
jq "$PROVENANCE_FIELD = \"\"" "$DATA/statement-compat-amd64.json" > "$SB/cut.json"
serve blob "$STMT_AMD64" "$SB/cut.json"
definition valkey-compat "$REPO"
definition valkey "$REPO"
run "$REPO" "$INDEX" "$ROOT"
unreadable "a statement whose vcs:localdir:dockerfile is empty" 'vcs:localdir:dockerfile' 'empty'

# 4: the directory the statement names must be a definition of this
#    repository, and the value is a name, never a path to follow. Each refusal
#    is by name: exit 1, nothing on stdout, one ::error line on stderr naming
#    repository@digest and its own reason.
# 4a: the statement names image/valkey-compat and the root has no
#     image/valkey-compat/image.yaml (image/valkey, beside it, is there and
#     publishes to the repository, and is not what was built).
fresh
serve manifest "$INDEX" "$DATA/index-compat-amd64.json"
serve manifest "$ATT_AMD64" "$DATA/attman-compat-amd64.json"
serve blob "$STMT_AMD64" "$DATA/statement-compat-amd64.json"
definition valkey "$REPO"
run "$REPO" "$INDEX" "$ROOT"
unreadable "a statement naming a definition the root does not hold" 'image/valkey-compat/image\.yaml' 'not exist|no such|missing'
# 4b: image/valkey-compat/image.yaml is there and publishes to another
#     repository: the line names both, the repository asked (after the
#     repository@digest it opens with, so a second time) and the one the
#     definition publishes to.
OTHER=ghcr.io/mm-weber/dhc/redis
fresh
serve manifest "$INDEX" "$DATA/index-compat-amd64.json"
serve manifest "$ATT_AMD64" "$DATA/attman-compat-amd64.json"
serve blob "$STMT_AMD64" "$DATA/statement-compat-amd64.json"
definition valkey-compat "$OTHER"
definition valkey "$REPO"
run "$REPO" "$INDEX" "$ROOT"
unreadable "a definition that publishes to another repository" 'image/valkey-compat' "$OTHER" "@sha256:[0-9a-f]{64}.*${REPO}([^@]|$)"
# 4c: a value that is not exactly image/<one path segment of letters, digits,
#     dot, underscore, hyphen> is refused naming the value, whatever lies
#     where it points. A decoy image.yaml publishing to the repository is
#     placed at every place the value could be followed to under the root
#     (above image/ for the traversal, below it for the nested ones), so the
#     file's absence cannot be what refuses: only the value's shape can. Both
#     real definitions are there and publish to the repository.
malformed() { # <label> <jq value for the field> <the value, an ERE the line must match> <decoy dir under image/>...
  local label="$1" value="$2" re="$3" d; shift 3
  fresh
  serve manifest "$INDEX" "$DATA/index-compat-amd64.json"
  serve manifest "$ATT_AMD64" "$DATA/attman-compat-amd64.json"
  jq "$PROVENANCE_FIELD = $value" "$DATA/statement-compat-amd64.json" > "$SB/cut.json"
  serve blob "$STMT_AMD64" "$SB/cut.json"
  definition valkey-compat "$REPO"
  definition valkey "$REPO"
  for d in "$@"; do definition "$d" "$REPO"; done
  run "$REPO" "$INDEX" "$ROOT"
  unreadable "$label" 'vcs:localdir:dockerfile' "$re"
}
malformed "a value that climbs out of image/ (image/../secret)" '"image/../secret"' 'image/\.\./secret' ../secret
malformed "an absolute path (/etc)" '"/etc"' '[^A-Za-z0-9._-]/etc([^A-Za-z0-9._/-]|$)' etc ../etc
malformed "two path segments (image/a/b)" '"image/a/b"' 'image/a/b' a/b
malformed "a directory outside image/ (chart/valkey)" '"chart/valkey"' 'chart/valkey' chart/valkey ../chart/valkey
# image/ is named with nothing of a directory name (nor the <dir> of a
# pattern shown in the message) after it.
malformed "no path segment (image/)" '"image/"' 'image/([^A-Za-z0-9._<-]|$)' .
malformed "a value with a space (image/valkey compat)" '"image/valkey compat"' 'image/valkey compat' 'valkey compat'
malformed "a JSON number instead of a string (4242)" '4242' '4242' 4242

# 5: a registry read that fails is tried again, resting between attempts as
#    definition-lib.sh sets it (retry_total, retry_rest; DHC_RETRY_RESTS, which
#    run sets to two rests of 0s), each retry one line on stderr with the
#    attempt count, and fails by name when no attempt is left: a registry blip
#    never reads as "this digest has no definition". Both definitions exist
#    and publish to the repository, so the read is the only thing wrong.
TOTAL=$(DHC_RETRY_RESTS="0 0" bash -c 'source "$1"; retry_total' _ "$HERE/definition-lib.sh")
whole() { # a fresh sandbox serving the one-platform index, its attestation manifest and its statement
  fresh
  serve manifest "$INDEX" "$DATA/index-compat-amd64.json"
  serve manifest "$ATT_AMD64" "$DATA/attman-compat-amd64.json"
  serve blob "$STMT_AMD64" "$DATA/statement-compat-amd64.json"
  definition valkey-compat "$REPO"
  definition valkey "$REPO"
}
retried() { # <label> <the retry line's reason, fixed text, may be empty>: asserts on the last run: answered on the second attempt
  local label="$1" reason="$2"
  [ "$RC" -eq 0 ] && [ "$OUT" = "valkey-compat" ] && pass "$label: the definition's name, exit 0" \
    || fail "$label: not the definition's name with exit 0" "rc=$RC" "want: valkey-compat" "got: $OUT" "stderr: $ERR"
  [ "$(calls)" -eq 4 ] && pass "$label: crane called four times (the failed read, then the three reads)" \
    || fail "$label: crane called $(calls) time(s), want 4" "$(cat "$SB/argv")"
  [ "$(printf '%s\n' "$ERR" | grep -c .)" -eq 1 ] && printf '%s\n' "$ERR" | grep -qF -- "(attempt 2 of $TOTAL): $reason" \
    && pass "$label: the retry is one line on stderr, with the attempt count" \
    || fail "$label: stderr is not one retry line" "want: one line holding '(attempt 2 of $TOTAL): $reason'" "stderr: $ERR"
}
unread() { # <label> <what could not be read, an ERE> <last error line, fixed text, may be empty> <crane calls wanted>: asserts on the last run
  local label="$1" what="$2" last="$3" want="$4" named retries
  [ "$RC" -eq 1 ] && pass "$label: exit 1" || fail "$label: rc=$RC, want 1" "stdout: $OUT" "stderr: $ERR"
  [ -z "$OUT" ] && pass "$label: nothing on stdout" || fail "$label: stdout is not empty" "got: $OUT"
  named=$(printf '%s\n' "$ERR" | grep '^::error::')
  [ "$(printf '%s\n' "$named" | grep -c .)" -eq 1 ] \
    && [[ "$named" == "::error::definition-of: ${REPO}@${INDEX}: "*" could not be read after ${TOTAL} attempts: ${last}"* ]] \
    && { [ -n "$last" ] || [[ "$named" != *"attempts: " ]]; } \
    && { [ -z "$last" ] || [[ "$named" == *": ${last}" ]]; } \
    && printf '%s\n' "$named" | grep -qE -- "$what" \
    && pass "$label: one ::error line naming repository@digest, what could not be read, the attempts and the last error" \
    || fail "$label: stderr holds no one ::error line naming repository@digest, what could not be read, the attempts and the last error" \
         "want: '::error::definition-of: ${REPO}@${INDEX}: ... could not be read after ${TOTAL} attempts: ${last:-<a reason>}', matching: $what" "got: $ERR"
  retries=$(printf '%s\n' "$ERR" | grep -c "(attempt [0-9]* of $TOTAL): ")
  [ "$retries" -eq $((TOTAL - 1)) ] && [ "$(printf '%s\n' "$ERR" | grep -c .)" -eq "$TOTAL" ] \
    && pass "$label: each retry is one line on stderr, and nothing else beside the ::error line" \
    || fail "$label: $retries retry line(s) among $(printf '%s\n' "$ERR" | grep -c .) line(s) on stderr, want $((TOTAL - 1)) among $TOTAL" "stderr: $ERR"
  [ "$(calls)" -eq "$want" ] && pass "$label: crane called $want times" \
    || fail "$label: crane called $(calls) time(s), want $want" "$(cat "$SB/argv")"
}
# (i) the first crane call fails once, then crane answers.
whole
STUB_CRANE_FAIL_FIRST=1 run "$REPO" "$INDEX" "$ROOT"
retried "index read failing once" "Error: fetching manifest ${REPO}@${INDEX}: unexpected status code 502 Bad Gateway"
# (ii) every attempt of the index read fails: named with the last attempt's error line.
whole
printf 'Error: unexpected status code 502 Bad Gateway\nError: unexpected status code 502 Bad Gateway\nError: unexpected status code 504 Gateway Timeout\n' > "$SB/errors"
STUB_CRANE_FAIL_FIRST=99 STUB_CRANE_ERRORS="$SB/errors" run "$REPO" "$INDEX" "$ROOT"
unread "index read failing every time" 'index' "Error: unexpected status code 504 Gateway Timeout" "$TOTAL"
# (iii) the same for the attestation manifest and for the provenance statement,
#       each named by its own digest.
whole
STUB_CRANE_FAIL_REF="$ATT_AMD64" run "$REPO" "$INDEX" "$ROOT"
unread "attestation manifest read failing every time" "attestation manifest ${ATT_AMD64}" \
  "Error: fetching manifest ${REPO}@${ATT_AMD64}: unexpected status code 503 Service Unavailable" $((1 + TOTAL))
whole
STUB_CRANE_FAIL_REF="$STMT_AMD64" run "$REPO" "$INDEX" "$ROOT"
unread "provenance statement read failing every time" "provenance statement ${STMT_AMD64}" \
  "Error: fetching blob ${REPO}@${STMT_AMD64}: unexpected status code 503 Service Unavailable" $((2 + TOTAL))
# (iv) an answer that is not JSON (crane exits 0) counts as a failed attempt:
#      once, it is tried again; every time, the read fails by name. The index
#      and the statement, the first and the last read.
whole
STUB_CRANE_GARBAGE_FIRST=1 run "$REPO" "$INDEX" "$ROOT"
retried "index answer not JSON once" ""
whole
STUB_CRANE_GARBAGE_FIRST=99 run "$REPO" "$INDEX" "$ROOT"
unread "index answer never JSON" 'index' "" "$TOTAL"
whole
echo '<html><body>502 Bad Gateway</body></html>' > "$SB/garbage"
serve blob "$STMT_AMD64" "$SB/garbage"
run "$REPO" "$INDEX" "$ROOT"
unread "provenance statement never JSON" "provenance statement ${STMT_AMD64}" "" $((2 + TOTAL))
# (v) called with one argument or four: a usage error, exit 2 with a usage
#     line on stderr, nothing on stdout, crane not called.
usage() { # <label>: asserts on the last run
  [ "$RC" -eq 2 ] && pass "$1: exit 2" || fail "$1: rc=$RC, want 2" "stdout: $OUT" "stderr: $ERR"
  [ -z "$OUT" ] && [ "$(printf '%s\n' "$ERR" | grep -c .)" -eq 1 ] \
    && printf '%s\n' "$ERR" | grep -qi 'usage: .*definition-of\.sh <repository> <index-digest> \[root\]' \
    && pass "$1: one usage line on stderr, nothing on stdout" \
    || fail "$1: not one usage line on stderr with nothing on stdout" "want: one line holding 'usage: definition-of.sh <repository> <index-digest> [root]'" "stdout: $OUT" "stderr: $ERR"
  [ "$(calls)" -eq 0 ] && pass "$1: crane not called" || fail "$1: crane called $(calls) time(s), want 0" "$(cat "$SB/argv")"
}
whole
run "$REPO"
usage "one argument"
whole
run "$REPO" "$INDEX" "$ROOT" extra
usage "four arguments"

# 6: every platform manifest the index lists must have its build record: the
#    platforms are walked, not the attestation manifests found, so a platform
#    without one is refused by name and never passes on the strength of its
#    neighbour's record (review M1). Each refusal: exit 1, nothing on stdout,
#    one ::error line on stderr naming repository@digest and the digest left
#    without a build record. Each index is the real two-platform one with one
#    thing changed (jq, at test time); every attestation manifest and
#    statement is served and names image/valkey-compat, and both definitions
#    exist and publish to the repository, so the missing record is the only
#    thing wrong.
PLAT_AMD64=sha256:30d571625400f66200e7842dcfd12f2a8c51f4b3035aaf361dd90774e4b8d3cc
PLAT_ARM64=sha256:e28945e1cedfeb300a250e6495d89a751197293020f61d8725803623f5720293
# The linux/arm64 platform manifest of the repository's other tag
# (9-alpine3.23): a real digest this index does not list.
PLAT_UNLISTED=sha256:1db32c3177ebaa4f357b3d38d9cdd4afa08d035cb9a465fb2f9869c6984e6876
ATT_REFERS='.annotations["vnd.docker.reference.digest"]'
both() { # <jq filter cutting the real index, may be empty>: a fresh sandbox serving the two-platform index and both platforms' records
  fresh
  jq --arg att "$ATT_ARM64" --arg amd64 "$PLAT_AMD64" --arg unlisted "$PLAT_UNLISTED" "${1:-.}" "$DATA/index-compat.json" > "$SB/cut.json"
  serve manifest "$INDEX" "$SB/cut.json"
  serve manifest "$ATT_AMD64" "$DATA/attman-compat-amd64.json"
  serve manifest "$ATT_ARM64" "$DATA/attman-compat-arm64.json"
  serve blob "$STMT_AMD64" "$DATA/statement-compat-amd64.json"
  serve blob "$STMT_ARM64" "$DATA/statement-compat-arm64.json"
  definition valkey-compat "$REPO"
  definition valkey "$REPO"
}
# 6a: the arm64 attestation entry is removed: arm64 has no build record.
both 'del(.manifests[] | select(.digest == $att))'
run "$REPO" "$INDEX" "$ROOT"
unreadable "an index whose arm64 platform has no attestation manifest" "${PLAT_ARM64}" 'no build record'
# 6b: both attestation entries refer to the amd64 manifest: two records, and
#     arm64 still has none.
both "(.manifests[] | select(.digest == \$att) | $ATT_REFERS) = \$amd64"
run "$REPO" "$INDEX" "$ROOT"
unreadable "an index whose attestation manifests both refer to amd64" "${PLAT_ARM64}" 'no build record'
# 6c: the arm64 attestation entry refers to a digest the index does not list:
#     the line names that digest.
both "(.manifests[] | select(.digest == \$att) | $ATT_REFERS) = \$unlisted"
run "$REPO" "$INDEX" "$ROOT"
unreadable "an attestation manifest referring to a digest the index does not list" "${PLAT_UNLISTED}"
# 6d: the real index, uncut, still gives the definition.
both
run "$REPO" "$INDEX" "$ROOT"
[ "$RC" -eq 0 ] && [ "$OUT" = "valkey-compat" ] && [ -z "$ERR" ] \
  && pass "the real two-platform index, every platform with its build record: the definition's name, exit 0" \
  || fail "the real two-platform index, every platform with its build record: not the definition's name with exit 0" "rc=$RC" "want: valkey-compat" "got: $OUT" "stderr: $ERR"

# 7: a malformed registry answer is refused by name, in one line, and at once
#    (review L1 to L5). Each refusal: exit 1, nothing on stdout, one ::error
#    line on stderr naming repository@digest and its own reason; never a bare
#    jq error, never raw text of the answer on a line of its own, never a
#    retry of something a retry cannot mend. Each answer is one of the real
#    fixtures with one thing changed (jq, at test time). Both definitions
#    exist and publish to the repository, so the answer is the only thing
#    wrong.
quiet() { # <label> <crane calls wanted>: asserts on the last run: no retry, crane called that often
  printf '%s\n' "$ERR" | grep -q 'retrying\|(attempt [0-9]* of ' \
    && fail "$1: retried, want the refusal at once" "stderr: $ERR" || pass "$1: not retried"
  [ "$(calls)" -eq "$2" ] && pass "$1: crane called $2 time(s)" \
    || fail "$1: crane called $(calls) time(s), want $2" "$(cat "$SB/argv")"
}
# 7a: a statement that is not an in-toto statement of the shape BuildKit
#     writes: a JSON array, and the real statement with request.root a string.
whole
echo '[]' > "$SB/cut.json"
serve blob "$STMT_AMD64" "$SB/cut.json"
run "$REPO" "$INDEX" "$ROOT"
unreadable "a statement that is a JSON array" "${STMT_AMD64}" 'not a provenance statement of the expected shape'
whole
jq '.predicate.buildDefinition.externalParameters.request.root = "image/valkey-compat"' \
  "$DATA/statement-compat-amd64.json" > "$SB/cut.json"
serve blob "$STMT_AMD64" "$SB/cut.json"
run "$REPO" "$INDEX" "$ROOT"
unreadable "a statement whose request.root is a string" "${STMT_AMD64}" 'not a provenance statement of the expected shape'
# 7b: the index's manifests list holds an entry that is not an object, after
#     the platform manifest and its attestation entry: the index is refused,
#     never answered from the part read so far.
whole
jq '.manifests += ["sha256:not-an-entry"]' "$DATA/index-compat-amd64.json" > "$SB/cut.json"
serve manifest "$INDEX" "$SB/cut.json"
run "$REPO" "$INDEX" "$ROOT"
unreadable "an index whose manifests list holds a non-object entry" 'index'
quiet "an index whose manifests list holds a non-object entry" 1
# 7c: the attestation manifest has two provenance layers (the real one, and a
#     second naming the arm64 statement, both served): which one speaks for
#     the platform is not ours to pick. Refused at once: the index and the
#     attestation manifest are read, no blob is asked for.
whole
jq --arg d "$STMT_ARM64" '.layers += [.layers[0] | .digest = $d]' "$DATA/attman-compat-amd64.json" > "$SB/cut.json"
serve manifest "$ATT_AMD64" "$SB/cut.json"
serve blob "$STMT_ARM64" "$DATA/statement-compat-arm64.json"
run "$REPO" "$INDEX" "$ROOT"
unreadable "an attestation manifest with two provenance layers" "${ATT_AMD64}" 'provenance layer'
quiet "an attestation manifest with two provenance layers" 2
# 7d: the field's value is text from the registry and goes into a workflow
#     log: it is shown JSON-quoted, so its newlines stay inside the one line
#     and no line of stderr opens a workflow command of its own; a value
#     longer than 200 characters is cut, with a mark saying so.
whole
jq --arg v "$(printf 'image/x\n::stop-commands::tok')" "$PROVENANCE_FIELD = \$v" "$DATA/statement-compat-amd64.json" > "$SB/cut.json"
serve blob "$STMT_AMD64" "$SB/cut.json"
run "$REPO" "$INDEX" "$ROOT"
unreadable "a value holding a newline and a workflow command" 'vcs:localdir:dockerfile'
printf '%s\n' "$ERR" | grep '^::' | grep -qv '^::error::definition-of: ' \
  && fail "a value holding a newline and a workflow command: a line of stderr opens a workflow command of its own" "stderr: $ERR" \
  || pass "a value holding a newline and a workflow command: no line of stderr opens a workflow command of its own"
printf '%s\n' "$ERR" | grep -qF -- '"image/x\n::stop-commands::tok"' \
  && pass "a value holding a newline and a workflow command: the value is shown JSON-quoted" \
  || fail "a value holding a newline and a workflow command: the value is not shown JSON-quoted" \
       'want: a line holding "image/x\n::stop-commands::tok" (quotes and backslash-n as written here)' "got: $ERR"
whole
LONG="image/$(printf 'a%.0s' $(seq 300)) TAIL-NEVER-SHOWN"
jq --arg v "$LONG" "$PROVENANCE_FIELD = \$v" "$DATA/statement-compat-amd64.json" > "$SB/cut.json"
serve blob "$STMT_AMD64" "$SB/cut.json"
run "$REPO" "$INDEX" "$ROOT"
unreadable "a value of 323 characters" 'vcs:localdir:dockerfile' '"image/a{100}'
! printf '%s\n' "$ERR" | grep -qE 'a{201}|TAIL-NEVER-SHOWN' \
  && printf '%s\n' "$ERR" | grep -qE 'a{100}[^a]*(\.\.\.|cut|truncated|longer|more)' \
  && pass "a value of 323 characters: cut at 200 characters or fewer, with a mark" \
  || fail "a value of 323 characters: not cut at 200 characters or fewer with a mark" \
       "want: at most 200 characters of the value, then a mark (..., cut, truncated, longer or more), and no TAIL-NEVER-SHOWN" "got: $ERR"
# 7e: a reference the registry says it does not hold (crane's error line
#     holds MANIFEST_UNKNOWN, which the stub writes for a digest it has no
#     file for) will not be there on the next attempt either: one crane call,
#     the named failure at once, saying it does not exist. The index, then
#     the attestation manifest. (Every other failure is retried: case 5.)
fresh
definition valkey-compat "$REPO"
definition valkey "$REPO"
run "$REPO" "$INDEX" "$ROOT"
unreadable "an index the registry does not hold" 'index' 'does not exist'
quiet "an index the registry does not hold" 1
fresh
serve manifest "$INDEX" "$DATA/index-compat-amd64.json"
definition valkey-compat "$REPO"
definition valkey "$REPO"
run "$REPO" "$INDEX" "$ROOT"
unreadable "an attestation manifest the registry does not hold" "attestation manifest ${ATT_AMD64}" 'does not exist'
quiet "an attestation manifest the registry does not hold" 2

# 8: what production uses, and what the surviving mutants of the review left
#    untested (review M3, L4; mutants D8, D11, D16).
# 8a: the rescan calls the helper with TWO arguments, so the definitions are
#     those of the repository the script lives in. A copy of the script and of
#     definition-lib.sh is placed at <root>/scripts/ of the sandbox, beside
#     <root>/image/valkey-compat/image.yaml: called without a root it answers
#     valkey-compat. With that definition taken away the same call is refused
#     for the file it no longer finds, so the root it read was the sandbox's.
whole
mkdir -p "$ROOT/scripts"
cp "$HERE/definition-of.sh" "$HERE/definition-lib.sh" "$ROOT/scripts/"
DEFINITION_OF="$ROOT/scripts/definition-of.sh" run "$REPO" "$INDEX"
[ "$RC" -eq 0 ] && [ "$OUT" = "valkey-compat" ] \
  && pass "two arguments, the script beside image/: the definition's name from the script's own repository, exit 0" \
  || fail "two arguments, the script beside image/: not the definition's name with exit 0" "rc=$RC" "want: valkey-compat" "got: $OUT" "stderr: $ERR"
rm -r "$ROOT/image/valkey-compat"
: > "$SB/argv"
DEFINITION_OF="$ROOT/scripts/definition-of.sh" run "$REPO" "$INDEX"
unreadable "two arguments, the script's own repository without the definition" 'image/valkey-compat/image\.yaml' 'not exist'
# 8b: image/. and image/.. are refused by name on the value's shape. The decoy
#     image.yaml sits where each would be followed to (image/image.yaml and
#     <root>/image.yaml) and publishes to the repository.
malformed "the segment . (image/.)" '"image/."' 'image/\.[^.A-Za-z0-9_/-]' .
malformed "the segment .. (image/..)" '"image/.."' 'image/\.\.[^.A-Za-z0-9_/-]' ..
# 8c: a definition whose published repository has the same short name in
#     another namespace does not publish to the repository asked.
whole
definition valkey-compat ghcr.io/other/dhc/valkey
run "$REPO" "$INDEX" "$ROOT"
unreadable "a definition publishing to the same short name in another namespace" 'image/valkey-compat' 'publishes to ghcr\.io/other/dhc/valkey'
# 8d: a digest is text from the registry too. One that is not exactly
#     sha256:<64 hex> (an attestation entry's digest in the index, a layer's
#     digest in the attestation manifest; holding a newline, or other text)
#     is refused in one line, shown as JSON, before it reaches crane: the
#     index alone is read for the first two, the index and the attestation
#     manifest for the last two, and no line of stderr opens a workflow
#     command of its own.
ATT_ENTRY='(.manifests[] | select(.annotations["vnd.docker.reference.type"] == "attestation-manifest") | .digest)'
undigest() { # <label> <manifest|attman> <the digest's value> <crane calls wanted> [<fixed text the line must hold>]
  local label="$1" where="$2" value="$3" want="$4" shown="${5:-}"
  whole
  if [ "$where" = manifest ]; then
    jq --arg v "$value" "$ATT_ENTRY = \$v" "$DATA/index-compat-amd64.json" > "$SB/cut.json"
    serve manifest "$INDEX" "$SB/cut.json"
  else
    jq --arg v "$value" '.layers[0].digest = $v' "$DATA/attman-compat-amd64.json" > "$SB/cut.json"
    serve manifest "$ATT_AMD64" "$SB/cut.json"
  fi
  run "$REPO" "$INDEX" "$ROOT"
  unreadable "$label" 'digest' 'sha256:<64 hex>'
  quiet "$label" "$want"
  printf '%s\n' "$ERR" | grep '^::' | grep -qv '^::error::definition-of: ' \
    && fail "$label: a line of stderr opens a workflow command of its own" "stderr: $ERR" \
    || pass "$label: no line of stderr opens a workflow command of its own"
  [ -z "$shown" ] && return 0
  printf '%s\n' "$ERR" | grep -qF -- "$shown" && pass "$label: the value is shown JSON-quoted" \
    || fail "$label: the value is not shown JSON-quoted" "want: a line holding $shown" "got: $ERR"
}
undigest "an attestation entry's digest holding a newline" manifest "$(printf '%s\n::stop-commands::tok' "$ATT_AMD64")" 1 "${ATT_AMD64}"'\n::stop-commands::tok"'
undigest "an attestation entry's digest of 63 hex digits" manifest "${ATT_AMD64%?}" 1
undigest "a layer digest holding a newline" attman "$(printf '%s\n::stop-commands::tok' "$STMT_AMD64")" 2 "${STMT_AMD64}"'\n::stop-commands::tok"'
undigest "a layer digest that is other text (latest --insecure)" attman "latest --insecure" 2

# 9: the two other digests of the index are text from the registry as well:
#    the digest an attestation entry refers to (its annotation
#    vnd.docker.reference.digest) and the digest of a platform entry. One that
#    is not exactly sha256:<64 hex> (holding a newline and workflow-command
#    text, or far too long) is refused in one line, shown as JSON and cut at
#    200 characters, at once: the index alone is read, the value never
#    reaches crane, and no line of stderr opens a workflow command of its
#    own. Each index is the real two-platform one with one thing changed (jq,
#    at test time); every record is served and both definitions exist and
#    publish to the repository, so the value is the only thing wrong.
INJECTED='\n::stop-commands::tok' # as jq and the JSON form write it: backslash, n
unreferred() { # <label> <jq filter changing the real index> <fixed text the line must hold>
  local label="$1" shown="$3"
  both "$2"
  run "$REPO" "$INDEX" "$ROOT"
  unreadable "$label"
  quiet "$label" 1
  grep -q 'stop-commands\|TAIL-NEVER-SHOWN' "$SB/argv" \
    && fail "$label: the value reached crane" "$(cat "$SB/argv")" || pass "$label: the value never reached crane"
  printf '%s\n' "$ERR" | grep '^::' | grep -qv '^::error::definition-of: ' \
    && fail "$label: a line of stderr opens a workflow command of its own" "stderr: $ERR" \
    || pass "$label: no line of stderr opens a workflow command of its own"
  printf '%s\n' "$ERR" | grep -qF -- "$shown" && pass "$label: the value is shown JSON-quoted" \
    || fail "$label: the value is not shown JSON-quoted" "want: a line holding $shown" "got: $ERR"
}
unreferred "an attestation entry referring to a digest holding a newline" \
  "(.manifests[] | select(.digest == \$att) | $ATT_REFERS) = \"${PLAT_ARM64}${INJECTED}\"" \
  "\"${PLAT_ARM64}${INJECTED}\""
unreferred "a platform entry's digest holding a newline" \
  "(.manifests[] | select(.digest == \"${PLAT_ARM64}\") | .digest) = \"${PLAT_ARM64}${INJECTED}\"" \
  "\"${PLAT_ARM64}${INJECTED}\""
unreferred "an attestation entry referring to a digest of 324 characters" \
  "(.manifests[] | select(.digest == \$att) | $ATT_REFERS) = \"sha256:\" + (\"a\" * 300) + \" TAIL-NEVER-SHOWN\"" \
  '"sha256:aaaa'
! printf '%s\n' "$ERR" | grep -qE 'a{201}|TAIL-NEVER-SHOWN' \
  && printf '%s\n' "$ERR" | grep -qE 'a{100}[^a]*(\.\.\.|cut|truncated|longer|more)' \
  && pass "an attestation entry referring to a digest of 324 characters: cut at 200 characters or fewer, with a mark" \
  || fail "an attestation entry referring to a digest of 324 characters: not cut at 200 characters or fewer with a mark" \
       "want: at most 200 characters of the value, then a mark (..., cut, truncated, longer or more), and no TAIL-NEVER-SHOWN" "got: $ERR"

# 10: what the registry answers is read as what it is (second review M2, L2,
#     L3, N21). Both definitions exist and publish to the repository, so the
#     answer is the only thing wrong.
# 10a: a blob the registry says it does not hold (an error line holding
#      BLOB_UNKNOWN; ghcr's code and message, measured 2026-12-01) is not
#      retried: the index, the attestation manifest and one blob call, then
#      the refusal naming the statement. A 404 without that code is no such
#      answer and is retried like any other failure.
whole
STUB_CRANE_FAIL_REF="$STMT_AMD64" STUB_CRANE_FAIL_ERROR="Error: fetching blob ${REPO}@${STMT_AMD64}: BLOB_UNKNOWN: blob unknown to registry" \
  run "$REPO" "$INDEX" "$ROOT"
unreadable "a provenance statement the registry does not hold" "the provenance statement ${STMT_AMD64} does not exist" 'BLOB_UNKNOWN: blob unknown to registry'
quiet "a provenance statement the registry does not hold" 3
whole
NOT_FOUND="Error: fetching blob ${REPO}@${STMT_AMD64}: unexpected status code 404 Not Found"
STUB_CRANE_FAIL_REF="$STMT_AMD64" STUB_CRANE_FAIL_ERROR="$NOT_FOUND" run "$REPO" "$INDEX" "$ROOT"
unread "a blob 404 without a code" "provenance statement ${STMT_AMD64}" "$NOT_FOUND" $((2 + TOTAL))
# 10b: crane's error line goes into a workflow log: in a retry line, and in
#      either refusal, it carries no carriage return (one in the middle, one
#      at the end) and is cut at 500 characters (a mark may follow the cut).
no_cr() { # <label>: asserts on the last run
  [[ "$ERR" != *$'\r'* ]] && pass "$1: no carriage return on stderr" \
    || fail "$1: a carriage return on stderr" "stderr (CR shown as ^M): $(printf '%s' "$ERR" | sed 's/\r/^M/g')"
}
cut500() { # <label> <lines wanted>: asserts on the last run: "Error: " and 493 letters a of the error line on that many lines, never more
  [ "$(printf '%s\n' "$ERR" | grep -cE 'a{493}')" -eq "$2" ] && ! printf '%s\n' "$ERR" | grep -qE 'a{494}|TAIL-NEVER-SHOWN' \
    && pass "$1: the error line is cut at 500 characters" \
    || fail "$1: the error line is not cut at 500 characters" "want: $2 line(s) holding its first 500 characters and no more of it" \
         "got: lines of $(printf '%s\n' "$ERR" | awk '{ printf "%s%d", sep, length($0); sep = ", " }') characters"
}
CR_LINE=$'unexpected status code 502\r::stop-commands::tok\r'
LONG_LINE="Error: $(printf 'a%.0s' $(seq 800)) TAIL-NEVER-SHOWN"
whole
STUB_CRANE_FAIL_REF="$INDEX" STUB_CRANE_FAIL_ERROR="Error: $CR_LINE" run "$REPO" "$INDEX" "$ROOT"
unread "an error line holding carriage returns" 'the index' "" "$TOTAL"
no_cr "an error line holding carriage returns"
whole
STUB_CRANE_FAIL_REF="$INDEX" STUB_CRANE_FAIL_ERROR="Error: MANIFEST_UNKNOWN: $CR_LINE" run "$REPO" "$INDEX" "$ROOT"
unreadable "a MANIFEST_UNKNOWN line holding carriage returns" 'the index does not exist'
quiet "a MANIFEST_UNKNOWN line holding carriage returns" 1
no_cr "a MANIFEST_UNKNOWN line holding carriage returns"
whole
STUB_CRANE_FAIL_REF="$INDEX" STUB_CRANE_FAIL_ERROR="$LONG_LINE" run "$REPO" "$INDEX" "$ROOT"
unread "an error line of 824 characters" 'the index' "" "$TOTAL"
cut500 "an error line of 824 characters" "$TOTAL"
whole
STUB_CRANE_FAIL_REF="$INDEX" STUB_CRANE_FAIL_ERROR="$LONG_LINE MANIFEST_UNKNOWN" run "$REPO" "$INDEX" "$ROOT"
unreadable "a MANIFEST_UNKNOWN line of 841 characters" 'the index does not exist'
quiet "a MANIFEST_UNKNOWN line of 841 characters" 1
cut500 "a MANIFEST_UNKNOWN line of 841 characters" 1
# 10c: an answer of two JSON documents is not one answer: like one that is not
#      JSON it is a failed attempt, retried, then refused in one line, and no
#      value of either document reaches crane. Two real documents each time.
two() { # <label> <manifest|blob> <digest> <what could not be read> <crane calls wanted> <fixture> <fixture>
  whole
  cat "$DATA/$6" "$DATA/$7" > "$SB/two.json"
  serve "$2" "$3" "$SB/two.json"
  run "$REPO" "$INDEX" "$ROOT"
  unread "$1" "$4" "" "$5"
  [ "$(tail -n "$TOTAL" "$SB/argv" | sort -u)" = "crane $2 ${REPO}@$3" ] && pass "$1: no value of it reached crane" \
    || fail "$1: the last $TOTAL calls are not the read of that answer" "want: crane $2 ${REPO}@$3" "got:" "$(cat "$SB/argv")"
}
two "an index of two JSON documents" manifest "$INDEX" 'the index' "$TOTAL" index-compat-amd64.json index-compat.json
two "an attestation manifest of two JSON documents" manifest "$ATT_AMD64" "attestation manifest ${ATT_AMD64}" $((1 + TOTAL)) attman-compat-amd64.json attman-compat-arm64.json
two "a statement of two JSON documents" blob "$STMT_AMD64" "provenance statement ${STMT_AMD64}" $((2 + TOTAL)) statement-compat-amd64.json statement-valkey-amd64.json
# 10d: an index whose manifests is an object holding the real entries.
whole
jq '.manifests |= (to_entries | map({key: "m\(.key)", value}) | from_entries)' "$DATA/index-compat-amd64.json" > "$SB/cut.json"
serve manifest "$INDEX" "$SB/cut.json"
run "$REPO" "$INDEX" "$ROOT"
unreadable "an index whose manifests is an object" 'the index is not an image index of the expected shape'
quiet "an index whose manifests is an object" 1
# 10e: an attestation manifest that is a JSON array holding the real one.
whole
jq '[.]' "$DATA/attman-compat-amd64.json" > "$SB/cut.json"
serve manifest "$ATT_AMD64" "$SB/cut.json"
run "$REPO" "$INDEX" "$ROOT"
unreadable "an attestation manifest that is a JSON array" "attestation manifest ${ATT_AMD64} is not a manifest of the expected shape"
quiet "an attestation manifest that is a JSON array" 2
# 10f: an attestation manifest whose layers is an object holding the real
#      provenance layer as its one value: refused before a blob is asked for.
whole
jq '.layers |= {provenance: (map(select(.annotations["in-toto.io/predicate-type"] == "https://slsa.dev/provenance/v1")) | .[0])}' \
  "$DATA/attman-compat-amd64.json" > "$SB/cut.json"
serve manifest "$ATT_AMD64" "$SB/cut.json"
run "$REPO" "$INDEX" "$ROOT"
unreadable "an attestation manifest whose layers is an object" "attestation manifest ${ATT_AMD64} is not a manifest of the expected shape"
quiet "an attestation manifest whose layers is an object" 2

echo
if [ "$FAILURES" -eq 0 ]; then echo "all definition-of tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
