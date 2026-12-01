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

echo
if [ "$FAILURES" -eq 0 ]; then echo "all definition-of tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
