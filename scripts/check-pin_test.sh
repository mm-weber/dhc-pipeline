#!/usr/bin/env bash
# Tests for scripts/check-pin.sh: self-contained sandbox, no network.
#
#   scripts/check-pin.sh <tool> <version>
#
#   The command prints a file's sha256 beside the one its publisher states, so
#   that a person can record it (Req 7.32; task 34.5). It changes no file.
#
#   A stand-in for curl comes first on PATH. It serves the file that lies under
#   $SB/origin at the address without its scheme, answers 404 for any other
#   address, and writes each address it was asked for to $SB/calls. The script
#   runs from a scratch repository holding a copy of scripts/, with TMPDIR
#   inside the sandbox, so whatever it leaves behind is seen.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
FAILURES=0
SB=""
trap 'rm -rf "$SB"' EXIT

pass() { echo "ok   $1"; }
fail() { # name, why, [context]
  local name="$1" why="$2" ctx="${3:-}"
  echo "FAIL $name: $why"
  if [ -n "$ctx" ]; then printf '%s\n' "$ctx" | sed 's/^/    /'; fi
  FAILURES=$((FAILURES+1))
}
assert_eq() { # name, actual, expected
  if [ "$2" = "$3" ]; then pass "$1"
  else fail "$1" "got '$2', expected '$3'" "stderr: $ERR"; fi
}

setup() { # a fresh sandbox: the curl stand-in, an empty origin, a scratch repository
  rm -rf "$SB"
  SB=$(mktemp -d)
  mkdir -p "$SB/bin" "$SB/origin" "$SB/tmp" "$SB/repo"
  : > "$SB/calls"
  cat > "$SB/bin/curl" <<'CURL'
#!/usr/bin/env bash
# Honours -o, -D, -w and -f as curl does; other options change nothing here.
set -u
out="" headers="" format="" url="" fail_on_error=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o | --output) out="$2"; shift ;;
    -D | --dump-header) headers="$2"; shift ;;
    -w | --write-out) format="$2"; shift ;;
    -H | --header | -m | --max-time | --connect-timeout | --retry | --retry-delay | --retry-max-time) shift ;;
    --fail) fail_on_error=yes ;;
    --*) ;;
    -*) case "$1" in *f*) fail_on_error=yes ;; esac ;;
    *) url="$1" ;;
  esac
  shift
done
printf '%s\n' "$url" >> "$CURL_SANDBOX/calls"
served="$CURL_SANDBOX/origin/${url#*://}"
code=200
if [ ! -f "$served" ]; then code=404; served=/dev/null; fi
if [ -n "$headers" ]; then printf 'HTTP/1.1 %s\r\n\r\n' "$code" > "$headers"; fi
rc=0
if [ "$code" != 200 ] && [ -n "$fail_on_error" ]; then
  echo "curl: (22) The requested URL returned error: $code" >&2
  rc=22
elif [ -n "$out" ]; then cat "$served" > "$out"
else cat "$served"; fi
if [ -n "$format" ]; then printf '%b' "${format//'%{http_code}'/$code}"; fi
exit "$rc"
CURL
  chmod +x "$SB/bin/curl"
  cp -R "$HERE" "$SB/repo/scripts"
  git -C "$SB/repo" init -q
  git -C "$SB/repo" add -A
  git -C "$SB/repo" -c user.name=test -c user.email=test@example.invalid \
    -c commit.gpgsign=false commit -q -m "scratch copy"
}
serve() { # address, content
  local path="$SB/origin/${1#*://}"
  mkdir -p "${path%/*}"
  printf '%s\n' "$2" > "$path"
}
served_sha256() { sha256sum "$SB/origin/${1#*://}" | cut -d' ' -f1; } # address
run() { # args... -> RC, OUT (stdout alone), ERR
  OUT=$(cd "$SB/repo" && env -u INSTALL_TOOL_BASE_URL INSTALL_TOOL_ARCH=x86_64 \
    CURL_SANDBOX="$SB" TMPDIR="$SB/tmp" PATH="$SB/bin:$PATH" \
    scripts/check-pin.sh "$@" 2> "$SB/stderr")
  RC=$?
  ERR=$(cat "$SB/stderr")
}
line() { sed -n "${1}p" <<<"$OUT"; } # number

# --- 1: the publisher's statement agrees (Req 7.32) -------------------------
# The person gets the address, the sha256 of the bytes, where the publisher
# states the same one, what that proves, and the line to record. Nothing is
# left behind in the repository or in the download directory.

setup
HELM_URL="https://get.helm.sh/helm-v4.3.3-linux-amd64.tar.gz"
serve "$HELM_URL" "helm 4.3.3 (test fixture)"
X=$(served_sha256 "$HELM_URL")
serve "$HELM_URL.sha256sum" "$X  helm-v4.3.3-linux-amd64.tar.gz"
before=$(git -C "$SB/repo" status --porcelain)
run helm 4.3.3
after=$(git -C "$SB/repo" status --porcelain)

assert_eq "agreed: exit code" "$RC" 0
assert_eq "agreed: line 1 is the file's address" "$(line 1)" "$HELM_URL"
assert_eq "agreed: line 2 is the sha256 of the served bytes" "$(line 2)" "sha256 $X"
assert_eq "agreed: line 3 is the published sha256 and its address" "$(line 3)" "published $X at $HELM_URL.sha256sum"
name="agreed: line 4 says what a statement from the same origin shows"
case "$(line 4)" in
  *"same origin"*"whole download"*"not who published it"*) pass "$name" ;;
  *) fail "$name" "got '$(line 4)', expected 'same origin', 'whole download' and 'not who published it' in that order" "stderr: $ERR" ;;
esac
assert_eq "agreed: the last line is the one to record" "$(tail -n 1 <<<"$OUT")" "HELM_SHA256=\"$X\""
assert_eq "agreed: five lines on stdout" "$(grep -c . <<<"$OUT")" 5
assert_eq "agreed: the file and its statement were both fetched" \
  "$(sort -u "$SB/calls")" "$(printf '%s\n' "$HELM_URL" "$HELM_URL.sha256sum")"
assert_eq "agreed: the repository is unchanged" "$after" "$before"
assert_eq "agreed: the download directory is gone" "$(find "$SB/tmp" -mindepth 1)" ""

# --- 2: the publisher's statement holds another sha256 (Req 7.33) -----------
# The person gets both values and where the other one is stated, and no line
# to record.

setup
serve "$HELM_URL" "helm 4.3.3 (test fixture)"
X=$(served_sha256 "$HELM_URL")
Y=$(sha256sum <<<"another file" | cut -d' ' -f1)
serve "$HELM_URL.sha256sum" "$Y  helm-v4.3.3-linux-amd64.tar.gz"
run helm 4.3.3

assert_eq "disagreed: exit code" "$RC" 1
assert_eq "disagreed: one error on stderr" "$(grep -c '^::error' <<<"$ERR")" 1
name="disagreed: the error names the computed sha256, the published one and its address"
error=$(grep '^::error::check-pin: ' <<<"$ERR")
if [[ "$error" == *"$X"* && "$error" == *"$Y"* && "$error" == *"$HELM_URL.sha256sum"* ]]; then pass "$name"
else fail "$name" "got '$error', expected '::error::check-pin: ' with $X, $Y and $HELM_URL.sha256sum" "stderr: $ERR"; fi
assert_eq "disagreed: no line to record on stdout" "$(grep 'HELM_SHA256=' <<<"$OUT")" ""

# --- 3: the publisher's statement cannot be read (Req 7.34) -----------------
# Its address answers 404 after the retries, or it answers and holds no entry
# for this file. The person still gets the address and the sha256, and why
# there is nothing to compare it with. Nothing is called verified.

export DHC_RETRY_RESTS="0 0 0" # the retries of read_origin take no time
for how in "answers 404" "holds no entry"; do
  setup
  serve "$HELM_URL" "helm 4.3.3 (test fixture)"
  X=$(served_sha256 "$HELM_URL")
  why="HTTP 404"
  if [ "$how" = "holds no entry" ]; then
    serve "$HELM_URL.sha256sum" "$X  helm-v4.3.3-linux-arm64.tar.gz"
    why="no entry for"
  fi
  run helm 4.3.3

  assert_eq "unread, $how: exit code" "$RC" 2
  assert_eq "unread, $how: line 1 is the file's address" "$(line 1)" "$HELM_URL"
  assert_eq "unread, $how: line 2 is the sha256 of the served bytes" "$(line 2)" "sha256 $X"
  name="unread, $how: line 3 says the published checksum was not read, where and why"
  case "$(line 3)" in
    "published checksum: not read"*) said=yes ;;
    *) said="" ;;
  esac
  if [ -n "$said" ] && [[ "$(line 3)" == *"$HELM_URL.sha256sum"* && "$(line 3)" == *"$why"* ]]; then pass "$name"
  else fail "$name" "got '$(line 3)', expected 'published checksum: not read' first, then $HELM_URL.sha256sum and '$why'" "stderr: $ERR"; fi
  assert_eq "unread, $how: nothing is called verified" "$(grep -i 'verified' <<<"$OUT"$'\n'"$ERR")" ""
  assert_eq "unread, $how: no line to record on stdout" "$(grep 'HELM_SHA256=' <<<"$OUT")" ""
done

# --- 4: the publisher states nothing to compare with (Req 7.34) -------------
# Its row names no checksum statement and no signature ("-"). The person gets
# the address, the sha256 and that neither exists, and no line to record. All
# publishers of today state a checksum, so the row is made up: helm's, changed
# in the scratch copy alone.

setup
table="$SB/repo/scripts/check-pin.sh"
sed -i -E 's/^(helm +install-tool\.sh +HELM_SHA256 +)<asset>\.sha256sum *$/\1-/' "$table"
name="stated nothing: the scratch copy's helm row names no statement"
if cmp -s "$table" "$HERE/check-pin.sh"; then
  fail "$name" "the substitution changed nothing in the scratch copy of check-pin.sh"
else pass "$name"; fi
serve "$HELM_URL" "helm 4.3.3 (test fixture)"
X=$(served_sha256 "$HELM_URL")
run helm 4.3.3

assert_eq "stated nothing: exit code" "$RC" 0
assert_eq "stated nothing: the address, the sha256 and that it is not verified" "$OUT" \
  "$(printf '%s\n' "$HELM_URL" "sha256 $X" "publisher states no checksum and no signature; not verified")"
assert_eq "stated nothing: no line to record on stdout" "$(grep 'HELM_SHA256=' <<<"$OUT")" ""
assert_eq "stated nothing: only the file was fetched" "$(sort -u "$SB/calls")" "$HELM_URL"

# --- 5: the publisher's signature holds (Req 7.32) ---------------------------
# The person also gets who signed the file and who vouches for that identity.
# The stand-in for cosign accepts one call alone: verify-blob with that signer,
# that issuer, and the served certificate, signature and file, byte for byte.
# It writes each call and its answer to $SB/cosign-calls.

COSIGN_URL="https://github.com/sigstore/cosign/releases/download/v2.6.6/cosign-linux-amd64"
COSIGN_STATEMENT="${COSIGN_URL%/*}/cosign_checksums.txt"
COSIGN_SIGNER="keyless@projectsigstore.iam.gserviceaccount.com"
COSIGN_ISSUER="https://accounts.google.com"
stand_in_cosign() { # after setup: the verifier comes first on PATH
  : > "$SB/cosign-calls"
  cat > "$SB/bin/cosign" <<COSIGN
#!/usr/bin/env bash
signer="$COSIGN_SIGNER" issuer="$COSIGN_ISSUER"
served="$SB/origin/${COSIGN_URL#*://}" calls="$SB/cosign-calls"
COSIGN
  cat >> "$SB/bin/cosign" <<'COSIGN'
set -u
printf '%s\n' "$*" >> "$calls"
refuse() { echo "refused: $1" >> "$calls"; echo "Error: $1" >&2; exit 1; }
[ "${1:-}" = verify-blob ] || refuse "not verify-blob"
file="${!#}" identity="" vouched="" certificate="" signature=""
shift
while [ $# -gt 1 ]; do
  option="$1"
  case "$option" in # --option=value and --option value are the same to cosign
    --certificate-identity=* | --certificate-oidc-issuer=* | --certificate=* | --signature=*)
      value="${option#*=}"; option="${option%%=*}" ;;
    --certificate-identity | --certificate-oidc-issuer | --certificate | --signature)
      value="$2"; shift ;;
    --insecure-*) refuse "$option skips a part of the check" ;;
  esac
  case "$option" in
    --certificate-identity) identity="$value" ;;
    --certificate-oidc-issuer) vouched="$value" ;;
    --certificate) certificate="$value" ;;
    --signature) signature="$value" ;;
  esac
  shift
done
[ "$identity" = "$signer" ] || refuse "expected identity $signer, got '$identity'"
[ "$vouched" = "$issuer" ] || refuse "expected issuer $issuer, got '$vouched'"
cmp -s "$certificate" "$served-keyless.pem" || refuse "not the served certificate: '$certificate'"
cmp -s "$signature" "$served-keyless.sig" || refuse "not the served signature: '$signature'"
cmp -s "$file" "$served" || refuse "not the served file: '$file'"
echo accepted >> "$calls"
echo "Verified OK" >&2
COSIGN
  chmod +x "$SB/bin/cosign"
}

setup
stand_in_cosign
serve "$COSIGN_URL" "cosign 2.6.6 (test fixture)"
serve "$COSIGN_URL-keyless.pem" "certificate (test fixture)"
serve "$COSIGN_URL-keyless.sig" "signature (test fixture)"
X=$(served_sha256 "$COSIGN_URL")
Y=$(sha256sum <<<"another file" | cut -d' ' -f1)
serve "$COSIGN_STATEMENT" "$(printf '%s\n' "$Y  cosign-linux-amd64-keyless.pem" \
  "$Y  cosign-linux-amd64-keyless.sig" "$X  cosign-linux-amd64" "$Y  cosign-linux-arm64")"
run cosign 2.6.6

assert_eq "signed: exit code" "$RC" 0
name="signed: after the published line, one says the signature holds, who signed and who vouches for it"
after_published=$(awk -v p="published $X at $COSIGN_STATEMENT" 'seen; $0 == p { seen = 1 }' <<<"$OUT")
signed=$(grep 'signature holds' <<<"$after_published")
if [[ "$signed" == *"$COSIGN_SIGNER"* && "$signed" == *"$COSIGN_ISSUER"* ]]; then pass "$name"
else fail "$name" "got '$signed', expected 'signature holds' with $COSIGN_SIGNER and $COSIGN_ISSUER, after 'published $X at $COSIGN_STATEMENT'" "$(printf '%s\n' "stdout: $OUT" "stderr: $ERR" "cosign calls: $(cat "$SB/cosign-calls")")"; fi
assert_eq "signed: the verifier accepted the file" "$(tail -n 1 "$SB/cosign-calls")" "accepted"
assert_eq "signed: the last line is the one to record" "$(tail -n 1 <<<"$OUT")" "COSIGN_SHA256=\"$X\""

echo
if [ "$FAILURES" -eq 0 ]; then echo "all check-pin tests passed"; else echo "$FAILURES failing assertion(s)"; fi
exit $((FAILURES > 0))
