#!/usr/bin/env bash
# Tests for scripts/check-pin.sh: self-contained sandbox, no network.
#
#   scripts/check-pin.sh [--trusted-root <file>] <tool> <version>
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
helm_signs_nothing() { # after setup: groups 1 to 4 are about the checksum alone
  # helm's publisher signs its file (group 8). The row of the scratch copy says
  # it does not, whatever the row holds today.
  sed -i -E 's/^(helm +install-tool\.sh +HELM_SHA256 +[^ ]+) .*$/\1  -  -  -/' "$SB/repo/scripts/check-pin.sh"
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
helm_signs_nothing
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
helm_signs_nothing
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
  helm_signs_nothing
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
helm_signs_nothing
table="$SB/repo/scripts/check-pin.sh"
sed -i -E 's/^(helm +install-tool\.sh +HELM_SHA256 +)<asset>\.sha256sum(( +-)*) *$/\1-\2/' "$table"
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
    --trusted-root | --trusted-root=* | --new-bundle-format*) refuse "--trusted-root only supported with --new-bundle-format" ;;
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
# Where a case wrote an answer, the call was right and this is what comes back.
says="${calls%/*}/cosign-says"
[ ! -f "$says" ] || { cat "$says" >&2; exit 1; }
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

# --- 6: no signature that holds (Req 7.33, 7.34) -----------------------------
# The published checksum agrees in every case here, and there is still no line
# to record: the verifier refuses the signature (a), it could not check it (b),
# one of the signature's two files cannot be read (c), or the tool's row does
# not say what the signature needs (d).

serve_signed_cosign() { # after setup: the file, its two signature files and an agreeing statement -> X
  serve "$COSIGN_URL" "cosign 2.6.6 (test fixture)"
  serve "$COSIGN_URL-keyless.pem" "certificate (test fixture)"
  serve "$COSIGN_URL-keyless.sig" "signature (test fixture)"
  X=$(served_sha256 "$COSIGN_URL")
  serve "$COSIGN_STATEMENT" "$X  cosign-linux-amd64"
}
stand_in_failing_cosign() { # reason: said twice as cosign says it, then exit 1 -> LAST, its last line
  LAST="error during command execution: $1"
  printf '%s\n' "Error: $1" "$LAST" > "$SB/cosign-says"
  cat > "$SB/bin/cosign" <<COSIGN
#!/usr/bin/env bash
cat "$SB/cosign-says" >&2
exit 1
COSIGN
  chmod +x "$SB/bin/cosign"
}
assert_nothing_to_record() { # case
  assert_eq "$1: no line to record on stdout" "$(grep 'COSIGN_SHA256=' <<<"$OUT")" ""
}

# (a) The verifier's answer is about the signature: the file is refused.
setup
serve_signed_cosign
stand_in_failing_cosign "none of the expected identities matched what was in the certificate, got subjects [someone@example.com] with issuer https://accounts.google.com"
run cosign 2.6.6

assert_eq "refused signature: exit code" "$RC" 1
assert_eq "refused signature: one error on stderr" "$(grep -c '^::error' <<<"$ERR")" 1
name="refused signature: the error names the file's sha256 and the verifier's last line"
error=$(grep '^::error::check-pin: ' <<<"$ERR")
if [[ "$error" == *"$X"* && "$error" == *"$LAST"* ]]; then pass "$name"
else fail "$name" "got '$error', expected '::error::check-pin: ' with $X and '$LAST'" "stderr: $ERR"; fi
assert_nothing_to_record "refused signature"

# (b) The verifier never got to the signature: Sigstore's servers are out of
# reach. The first text is what cosign v3.1.2 printed in the devcontainer on
# 2026-12-29, the second is about the transparency log. Both exit 1, as a
# refusal does, so only the text tells them apart.
for server in "key server" "transparency log"; do
  case "$server" in
    "key server") reason='setting up clients and keys: getting rekor public keys: updating local metadata and targets: error updating to TUF remote mirror: tuf: failed to download 13.root.json: Get "https://tuf-repo-cdn.sigstore.dev/13.root.json": dial tcp 34.117.62.14:443: connect: no route to host' ;;
    *) reason='searching log query: Post "https://rekor.sigstore.dev/api/v1/log/entries/retrieve": giving up after 4 attempt(s): Post "https://rekor.sigstore.dev/api/v1/log/entries/retrieve": dial tcp 34.36.47.134:443: connect: no route to host' ;;
  esac
  setup
  serve_signed_cosign
  stand_in_failing_cosign "$reason"
  run cosign 2.6.6

  assert_eq "unchecked signature, $server: exit code" "$RC" 2
  name="unchecked signature, $server: a line says it was not checked, with the verifier's last line"
  said=$(grep '^signature: not checked' <<<"$OUT")
  if [[ "$said" == *"$LAST"* ]]; then pass "$name"
  else fail "$name" "got '$said', expected 'signature: not checked' first, then '$LAST'" "$(printf '%s\n' "stdout: $OUT" "stderr: $ERR")"; fi
  assert_eq "unchecked signature, $server: nothing is said to hold or be verified" \
    "$(grep -iE 'signature holds|verified' <<<"$OUT")" ""
  assert_nothing_to_record "unchecked signature, $server"
done

# (c) The certificate or the signature answers 404 after the retries. The
# verifier would accept, so nothing but the missing file stops the run.
for part in pem sig; do
  setup
  stand_in_cosign
  serve_signed_cosign
  rm "$SB/origin/${COSIGN_URL#*://}-keyless.$part"
  run cosign 2.6.6

  assert_eq "unread signature, .$part answers 404: exit code" "$RC" 2
  name="unread signature, .$part answers 404: a line says it was not read, and its address"
  said=$(grep '^signature: not read' <<<"$OUT")
  if [[ "$said" == *"$COSIGN_URL-keyless.$part"* ]]; then pass "$name"
  else fail "$name" "got '$said', expected 'signature: not read' first, then $COSIGN_URL-keyless.$part" "$(printf '%s\n' "stdout: $OUT" "stderr: $ERR")"; fi
  assert_nothing_to_record "unread signature, .$part answers 404"
done

# (d) "-" in a signature column says "not signed"; an empty column says
# nothing, so the row is refused. cosign's row is cut short in the scratch copy
# alone, once before each of its three signature columns.
for missing in "the signature's files" "the signer" "the issuer"; do
  case "$missing" in
    "the signature's files") kept=4 ;;
    "the signer") kept=5 ;;
    *) kept=6 ;;
  esac
  setup
  stand_in_cosign
  serve_signed_cosign
  table="$SB/repo/scripts/check-pin.sh"
  sed -i -E "s/^(cosign( +[^ ]+){$((kept - 1))}) .*$/\1/" "$table"
  name="incomplete row, without $missing: the scratch copy's cosign row has $kept columns"
  columns=$(awk '$1 == "cosign" && $2 == "install-tool.sh" { print NF }' "$table")
  assert_eq "$name" "$columns" "$kept"
  run cosign 2.6.6

  assert_eq "incomplete row, without $missing: exit code" "$RC" 2
  name="incomplete row, without $missing: the error names the tool"
  error=$(grep '^::error::check-pin: ' <<<"$ERR")
  if [[ "$error" == *cosign* ]]; then pass "$name"
  else fail "$name" "got '$error', expected '::error::check-pin: ' with 'cosign'" "$(printf '%s\n' "stdout: $OUT" "stderr: $ERR")"; fi
  assert_nothing_to_record "incomplete row, without $missing"
done

# --- 7: the signature is over the checksums file (Req 7.32) ------------------
# syft's publisher signs its checksums file, with a Sigstore bundle: one file
# that holds the certificate, the signature and the log entry. The person gets
# which file was signed, by whom, and who vouches for that identity. The run is
# done twice: without --trusted-root, and with it, for a machine that does not
# reach Sigstore's update service.

SYFT_URL="https://github.com/anchore/syft/releases/download/v1.58.0/syft_1.58.0_linux_amd64.tar.gz"
SYFT_CHECKSUMS="syft_1.58.0_checksums.txt"
SYFT_STATEMENT="${SYFT_URL%/*}/$SYFT_CHECKSUMS"
SYFT_SIGNER="https://github.com/anchore/syft/.github/workflows/release.yaml@refs/heads/main"
SYFT_ISSUER="https://token.actions.githubusercontent.com"
# The bundle form needs other options than group 5's two files, so it has its
# own stand-in. It refuses every option it does not know, and a trusted root
# other than the expected one; with none expected it refuses any.
# With "old" as the second word it stands for the older bundle format: it
# refuses --new-bundle-format and --trusted-root, as cosign does there.
stand_in_bundle_cosign() { # after setup: the trusted root to expect, or "", [old]
  : > "$SB/cosign-calls"
  cat > "$SB/bin/cosign" <<COSIGN
#!/usr/bin/env bash
signer="$SYFT_SIGNER" issuer="$SYFT_ISSUER" root="$1" format="${2:-new}"
served="$SB/origin/${SYFT_STATEMENT#*://}" calls="$SB/cosign-calls"
COSIGN
  cat >> "$SB/bin/cosign" <<'COSIGN'
set -u
printf '%s\n' "$*" >> "$calls"
refuse() { echo "refused: $1" >> "$calls"; echo "Error: $1" >&2; exit 1; }
[ "${1:-}" = verify-blob ] || refuse "not verify-blob"
file="${!#}" identity="" vouched="" bundle="" trusted="" new_format=""
shift
while [ $# -gt 1 ]; do
  option="$1" value=""
  case "$option" in # --option=value and --option value are the same to cosign
    --new-bundle-format | --new-bundle-format=true) option=--new-bundle-format ;;
    --*=*) value="${option#*=}"; option="${option%%=*}" ;;
    *) value="$2"; shift ;;
  esac
  case "$option" in
    --new-bundle-format) new_format=yes ;;
    --certificate-identity) identity="$value" ;;
    --certificate-oidc-issuer) vouched="$value" ;;
    --bundle) bundle="$value" ;;
    --trusted-root) trusted="$value" ;;
    *) refuse "unexpected option $option" ;;
  esac
  shift
done
if [ "$format" = old ]; then
  [ -z "$trusted" ] || refuse "--trusted-root only supported with --new-bundle-format"
  [ -z "$new_format" ] || refuse "--new-bundle-format for a bundle of the older format"
else
  [ -n "$new_format" ] || refuse "no --new-bundle-format"
fi
[ "$identity" = "$signer" ] || refuse "expected identity $signer, got '$identity'"
[ "$vouched" = "$issuer" ] || refuse "expected issuer $issuer, got '$vouched'"
[ "$trusted" = "$root" ] || refuse "expected trusted root '$root', got '$trusted'"
cmp -s "$bundle" "$served.sigstore.json" || refuse "not the served bundle: '$bundle'"
cmp -s "$file" "$served" || refuse "not the served checksums file: '$file'"
says="${calls%/*}/cosign-says"
[ ! -f "$says" ] || { cat "$says" >&2; exit 1; }
echo accepted >> "$calls"
echo "Verified OK" >&2
COSIGN
  chmod +x "$SB/bin/cosign"
}

for form in "without a trusted root" "with a trusted root"; do
  setup
  root="" options=()
  if [ "$form" = "with a trusted root" ]; then
    root="$SB/trusted_root.json"
    echo "trusted root (test fixture)" > "$root"
    options=(--trusted-root "$root")
  fi
  stand_in_bundle_cosign "$root"
  serve "$SYFT_URL" "syft 1.58.0 (test fixture)"
  X=$(served_sha256 "$SYFT_URL")
  Y=$(sha256sum <<<"another file" | cut -d' ' -f1)
  serve "$SYFT_STATEMENT" "$(printf '%s\n' "$Y  syft_1.58.0_darwin_amd64.tar.gz" \
    "$X  syft_1.58.0_linux_amd64.tar.gz" "$Y  syft_1.58.0_linux_arm64.tar.gz")"
  serve "$SYFT_STATEMENT.sigstore.json" "bundle (test fixture)"
  run ${options[@]+"${options[@]}"} syft 1.58.0

  context=$(printf '%s\n' "stdout: $OUT" "stderr: $ERR" "cosign calls: $(cat "$SB/cosign-calls")")
  assert_eq "signed checksums, $form: exit code" "$RC" 0
  name="signed checksums, $form: a line says the signature holds, over which file, who signed and who vouches for it"
  signed=$(grep 'signature holds' <<<"$OUT")
  if [[ "$signed" == *"$SYFT_CHECKSUMS"* && "$signed" == *"$SYFT_SIGNER"* && "$signed" == *"$SYFT_ISSUER"* ]]; then pass "$name"
  else fail "$name" "got '$signed', expected 'signature holds' with $SYFT_CHECKSUMS, $SYFT_SIGNER and $SYFT_ISSUER" "$context"; fi
  assert_eq "signed checksums, $form: the verifier accepted the checksums file" "$(tail -n 1 "$SB/cosign-calls")" "accepted"
  # Fetched once, so the bytes that were compared are the bytes that are signed.
  assert_eq "signed checksums, $form: the checksums file was fetched once" "$(grep -cxF "$SYFT_STATEMENT" "$SB/calls")" 1
  assert_eq "signed checksums, $form: the last line is the one to record" "$(tail -n 1 <<<"$OUT")" "SYFT_SHA256=\"$X\""
done

# --- 8: two more kinds of signature, and a trusted root that is not there -----
# (a) helm's publisher signs the file with PGP (Req 7.32, 7.33). The file, the
# signature and the signers' keys come from three addresses. gpg is the real
# one, with throw-away keys. The key that KEYS does not hold is in the person's
# own keyring, so a run that reads that keyring accepts it and fails here.

HELM_ASC="https://github.com/helm/helm/releases/download/v4.3.3/helm-v4.3.3-linux-amd64.tar.gz.asc"
HELM_KEYS="https://raw.githubusercontent.com/helm/helm/main/KEYS"
HELM_SIGNER="Helm Signer (test fixture)"
new_key() { # keyring directory, name
  mkdir -p "$1"
  chmod 700 "$1"
  gpg --homedir "$1" --batch --quiet --passphrase '' \
    --quick-generate-key "$2 <signer@example.invalid>" ed25519 sign never 2>> "$SB/gpg-log"
}
fingerprint_of() { # keyring directory
  gpg --homedir "$1" --batch --with-colons --list-keys 2>> "$SB/gpg-log" | awk -F: '$1 == "fpr" { print $10; exit }'
}
signature_by() { # keyring directory, file -> its detached signature, as text
  gpg --homedir "$1" --batch --quiet --passphrase '' --armor --output - --detach-sign "$2" 2>> "$SB/gpg-log"
}
public_key() { gpg --homedir "$1" --batch --armor --export 2>> "$SB/gpg-log"; } # keyring directory
keyring_state() { # every file of the person's keyring with its sha256; sockets are no files
  (cd "$SB/home/.gnupg" && find . -type f -exec sha256sum {} + | sort -k 2)
}

for how in "by a key of KEYS" "by a key that is not in KEYS" "over other bytes"; do
  setup
  mkdir "$SB/home"
  new_key "$SB/signer" "$HELM_SIGNER"
  new_key "$SB/colleague" "Another Signer (test fixture)"
  new_key "$SB/home/.gnupg" "Person (test fixture)"
  fingerprint=$(fingerprint_of "$SB/signer")
  serve "$HELM_URL" "helm 4.3.3 (test fixture)"
  X=$(served_sha256 "$HELM_URL")
  serve "$HELM_URL.sha256sum" "$X  helm-v4.3.3-linux-amd64.tar.gz"
  # As the real file: words first, then one block for each signer.
  serve "$HELM_KEYS" "$(printf '%s\n' "This file contains the PGP keys of developers who have signed releases of Helm." "" \
    "$(public_key "$SB/colleague")" "" "$(public_key "$SB/signer")")"
  signing="$SB/signer" bytes="$SB/origin/${HELM_URL#*://}"
  case "$how" in
    "by a key that is not in KEYS") signing="$SB/home/.gnupg" ;;
    "over other bytes") bytes="$SB/other"; echo "another file" > "$bytes" ;;
  esac
  serve "$HELM_ASC" "$(signature_by "$signing" "$bytes")"
  for ring in "$SB/signer" "$SB/colleague" "$SB/home/.gnupg"; do gpgconf --homedir "$ring" --kill all; done
  name="PGP, $how: the fixture has a fingerprint and a signature"
  if [[ "$fingerprint" =~ ^[0-9A-F]{40}$ ]] && grep -q 'BEGIN PGP SIGNATURE' "$SB/origin/${HELM_ASC#*://}"; then pass "$name"
  else fail "$name" "got fingerprint '$fingerprint', expected 40 hex digits and an armored signature" "$(cat "$SB/gpg-log")"; fi

  before=$(keyring_state)
  HOME="$SB/home" GNUPGHOME="$SB/home/.gnupg" run helm 4.3.3
  after=$(keyring_state)

  if [ "$how" = "by a key of KEYS" ]; then
    assert_eq "PGP, $how: exit code" "$RC" 0
    name="PGP, $how: a line says the signature holds, who signed with which key, and where the keys come from"
    signed=$(grep 'signature holds' <<<"$OUT")
    if [[ "$signed" == *"signed by $HELM_SIGNER"* && "$signed" == *"$fingerprint"* && "$signed" == *"$HELM_KEYS"* ]]; then pass "$name"
    else fail "$name" "got '$signed', expected 'signature holds' with 'signed by $HELM_SIGNER', $fingerprint and $HELM_KEYS" "$(printf '%s\n' "stdout: $OUT" "stderr: $ERR")"; fi
    assert_eq "PGP, $how: the last line is the one to record" "$(tail -n 1 <<<"$OUT")" "HELM_SHA256=\"$X\""
  else
    assert_eq "PGP, $how: exit code" "$RC" 1
    name="PGP, $how: the error names the file's sha256"
    error=$(grep '^::error::check-pin: ' <<<"$ERR")
    if [[ "$error" == *"$X"* ]]; then pass "$name"
    else fail "$name" "got '$error', expected '::error::check-pin: ' with $X" "$(printf '%s\n' "stdout: $OUT" "stderr: $ERR")"; fi
    assert_eq "PGP, $how: no line to record on stdout" "$(grep 'HELM_SHA256=' <<<"$OUT")" ""
  fi
  assert_eq "PGP, $how: the person's keyring is unchanged" "$after" "$before"
  assert_eq "PGP, $how: the download directory is gone" "$(find "$SB/tmp" -mindepth 1)" ""
done

# (b) crane's publisher signs a build record that names the file and its sha256
# (Req 7.32). The stand-in accepts the one call that cosign 2.6.6 and 3.1.2 both
# accepted for crane 0.22.1 on 2026-12-29, and refuses every option it does not
# know. The signer is a generator that many repositories share, so the call also
# has to name the repository the file was built in.

CRANE_URL="https://github.com/google/go-containerregistry/releases/download/v0.22.1/go-containerregistry_Linux_x86_64.tar.gz"
CRANE_ASSET="${CRANE_URL##*/}"
CRANE_BUNDLE="${CRANE_URL%/*}/multiple.intoto.jsonl"
CRANE_SIGNER="https://github.com/slsa-framework/slsa-github-generator/.github/workflows/generator_generic_slsa3.yml@refs/tags/v2.1.0"
CRANE_ISSUER="https://token.actions.githubusercontent.com"
CRANE_REPOSITORY="google/go-containerregistry"
stand_in_record_cosign() { # the repository the certificate names; after setup: the verifier of a build record comes first on PATH
  : > "$SB/cosign-calls"
  cat > "$SB/bin/cosign" <<COSIGN
#!/usr/bin/env bash
signer="$CRANE_SIGNER" issuer="$CRANE_ISSUER" built_in="$1"
served="$SB/origin/${CRANE_URL#*://}" record="$SB/origin/${CRANE_BUNDLE#*://}" calls="$SB/cosign-calls"
COSIGN
  cat >> "$SB/bin/cosign" <<'COSIGN'
set -u
printf '%s\n' "$*" >> "$calls"
refuse() { echo "refused: $1" >> "$calls"; echo "Error: $1" >&2; exit 1; }
[ "${1:-}" = verify-blob-attestation ] || refuse "not verify-blob-attestation"
file="${!#}" identity="" vouched="" repository="" bundle="" type="" new_format=""
shift
while [ $# -gt 1 ]; do
  option="$1" value=""
  case "$option" in # --option=value and --option value are the same to cosign
    --new-bundle-format | --new-bundle-format=true) option=--new-bundle-format ;;
    --*=*) value="${option#*=}"; option="${option%%=*}" ;;
    *) value="$2"; shift ;;
  esac
  case "$option" in
    --new-bundle-format) new_format=yes ;;
    --certificate-identity) identity="$value" ;;
    --certificate-oidc-issuer) vouched="$value" ;;
    --certificate-github-workflow-repository) repository="$value" ;;
    --bundle) bundle="$value" ;;
    --type) type="$value" ;;
    *) refuse "unexpected option $option" ;;
  esac
  shift
done
[ -n "$new_format" ] || refuse "no --new-bundle-format"
[ "$type" = slsaprovenance ] || refuse "expected type slsaprovenance, got '$type'"
[ "$identity" = "$signer" ] || refuse "expected identity $signer, got '$identity'"
[ "$vouched" = "$issuer" ] || refuse "expected issuer $issuer, got '$vouched'"
[ -n "$repository" ] || refuse "no --certificate-github-workflow-repository"
[ "$repository" = "$built_in" ] || refuse "expected GithubWorkflowRepository to be \"$repository\", got \"$built_in\""
cmp -s "$bundle" "$record" || refuse "not the served bundle: '$bundle'"
cmp -s "$file" "$served" || refuse "not the served file: '$file'"
echo accepted >> "$calls"
echo "Verified OK" >&2
COSIGN
  chmod +x "$SB/bin/cosign"
}

serve_signed_crane() { # after setup: the file, its build record and an agreeing statement -> X
  serve "$CRANE_URL" "crane 0.22.1 (test fixture)"
  X=$(served_sha256 "$CRANE_URL")
  serve "${CRANE_URL%/*}/checksums.txt" "$X  $CRANE_ASSET"
  serve "$CRANE_BUNDLE" "bundle (test fixture)"
}

setup
stand_in_record_cosign "$CRANE_REPOSITORY"
serve_signed_crane
run crane 0.22.1

context=$(printf '%s\n' "stdout: $OUT" "stderr: $ERR" "cosign calls: $(cat "$SB/cosign-calls")")
assert_eq "build record: exit code" "$RC" 0
name="build record: a line says the signature holds, over a build record naming the file, the repository it was built in, who signed and who vouches for it"
signed=$(grep 'signature holds' <<<"$OUT")
if [[ "$signed" == *"build record"* && "$signed" == *"$CRANE_ASSET"* && "$signed" == *"$CRANE_REPOSITORY"* && "$signed" == *"$CRANE_SIGNER"* && "$signed" == *"$CRANE_ISSUER"* ]]; then pass "$name"
else fail "$name" "got '$signed', expected 'signature holds' with 'build record', $CRANE_ASSET, $CRANE_REPOSITORY, $CRANE_SIGNER and $CRANE_ISSUER" "$context"; fi
assert_eq "build record: the verifier accepted the file" "$(tail -n 1 "$SB/cosign-calls")" "accepted"
assert_eq "build record: the last line is the one to record" "$(tail -n 1 <<<"$OUT")" "CRANE_SHA256=\"$X\""

# (c) --trusted-root names a file that does not exist. Everything else is
# served and the verifier would accept, so nothing but that file stops the run.

setup
missing="$SB/no-such-root.json"
stand_in_bundle_cosign "$missing"
serve "$SYFT_URL" "syft 1.58.0 (test fixture)"
serve "$SYFT_STATEMENT" "$(served_sha256 "$SYFT_URL")  ${SYFT_URL##*/}"
serve "$SYFT_STATEMENT.sigstore.json" "bundle (test fixture)"
run --trusted-root "$missing" syft 1.58.0

assert_eq "missing trusted root: exit code" "$RC" 2
assert_eq "missing trusted root: nothing was downloaded" "$(cat "$SB/calls")" ""
assert_eq "missing trusted root: one error on stderr" "$(grep -c '^::error' <<<"$ERR")" 1
name="missing trusted root: the error names the file"
error=$(grep '^::error::check-pin: ' <<<"$ERR")
if [[ "$error" == *"$missing"* ]]; then pass "$name"
else fail "$name" "got '$error', expected '::error::check-pin: ' with $missing" "stdout: $OUT"; fi

# --- 9: another repository's record, the pinned tools, and what is refused ---
# (a) The shared generator signed a build record for another repository (Req
# 7.33). Everything else about the record holds, so the repository alone stops
# the run.

setup
stand_in_record_cosign "evil/repo"
serve_signed_crane
run crane 0.22.1

context=$(printf '%s\n' "stdout: $OUT" "stderr: $ERR" "cosign calls: $(cat "$SB/cosign-calls")")
assert_eq "another repository's record: exit code" "$RC" 1
name="another repository's record: the error names the file's sha256, the repository expected and the one found"
error=$(grep '^::error::check-pin: ' <<<"$ERR")
if [[ "$error" == *"$X"* && "$error" == *"$CRANE_REPOSITORY"* && "$error" == *"evil/repo"* ]]; then pass "$name"
else fail "$name" "got '$error', expected '::error::check-pin: ' with $X, $CRANE_REPOSITORY and evil/repo" "$context"; fi
assert_eq "another repository's record: no line to record on stdout" "$(grep 'CRANE_SHA256=' <<<"$OUT")" ""

# (b) Every tool the two install scripts pin has a complete row (Req 7.32). A
# pin is a *_SHA256= variable with a value. With nothing served, a complete row
# is one that leads the command to ask for the address the install script
# prints; an incomplete one stops it before that.

pins() { # after setup: "<installer> <variable> <tool>" for each pin of the scratch copy
  local installer variable
  for installer in install-tool.sh install-scanners.sh; do
    sed -nE 's/^([A-Z0-9_]+_SHA256)="[^"]+".*$/\1/p' "$SB/repo/scripts/$installer" | while read -r variable; do
      printf '%s %s %s\n' "$installer" "$variable" "$(tr '[:upper:]' '[:lower:]' <<<"${variable%_SHA256}")"
    done
  done
}
pins_without_a_row() { # after setup -> a line for each pinned tool whose row does not serve, and why
  local installer variable tool version row address
  while read -r installer variable tool; do
    row=$(sed -n "/^PUBLISHERS='/,/^'/p" "$SB/repo/scripts/check-pin.sh" | awk -v t="$tool" '$1 == t { print $2, $3 }')
    if [ -z "$row" ]; then echo "$tool: no row"; continue; fi
    if [ "$row" != "$installer $variable" ]; then echo "$tool: its row names '$row', not '$installer $variable'"; continue; fi
    version=$(sed -nE "s/^${variable%_SHA256}_VERSION=\"([^\"]+)\".*$/\1/p" "$SB/repo/scripts/$installer")
    address=$(env -u INSTALL_TOOL_BASE_URL -u INSTALL_SCANNERS_BASE_URL INSTALL_TOOL_ARCH=x86_64 INSTALL_SCANNERS_ARCH=x86_64 \
      "$SB/repo/scripts/$installer" --url "$tool" "$version" 2>&1) \
      || { echo "$tool: $installer --url prints no address: $address"; continue; }
    : > "$SB/calls"
    run "$tool" "$version"
    if [ "$(head -n 1 "$SB/calls")" != "$address" ]; then echo "$tool: $address was not asked for: $ERR"; fi
  done < <(pins)
}

setup
KNOWN=$(pins | cut -d' ' -f3)
assert_eq "pinned tools: the install scripts pin eleven" "$(grep -c . <<<"$KNOWN")" 11
assert_eq "pinned tools: each has a complete row" "$(pins_without_a_row)" ""

setup
printf '%s\n' 'TWELFTH_VERSION="1.0.0"' "TWELFTH_SHA256=\"$X\"" >> "$SB/repo/scripts/install-tool.sh"
assert_eq "pinned tools: a twelfth pin without a row is named" "$(pins_without_a_row | grep '^twelfth: ')" "twelfth: no row"

# (c) Words the command cannot work with (Req 7.34). It says so itself, once,
# before it asks for anything.

refuses() { # case, args...
  local name="$1"
  shift
  setup
  run "$@"
  assert_eq "refused, $name: exit code" "$RC" 2
  assert_eq "refused, $name: one error on stderr, by check-pin" \
    "$(grep -c '^::error' <<<"$ERR") $(grep -c '^::error::check-pin: ' <<<"$ERR")" "1 1"
  assert_eq "refused, $name: nothing was downloaded" "$(cat "$SB/calls")" ""
  assert_eq "refused, $name: no message of bash itself" "$(grep 'unbound variable' <<<"$ERR")" ""
}

refuses "an unknown tool" no-such-tool 1.2.3
unlisted=""
for tool in $KNOWN; do
  grep '^::error::check-pin: ' <<<"$ERR" | grep -qw -- "$tool" || unlisted="$unlisted $tool"
done
assert_eq "refused, an unknown tool: the known tools the error leaves out" "$unlisted" ""
for version in "" "latest" "../1" "1.2 3"; do
  refuses "the version '$version'" helm "$version"
done
refuses "no argument"
refuses "one argument" helm
refuses "a third argument" helm 4.3.3 4.3.4
refuses "--trusted-root without a file" --trusted-root

# --- 10: what the real runs showed (Req 7.32, 7.33, 7.34) --------------------
# cosign takes --trusted-root with the newer bundle format alone. The stand-ins
# refuse it elsewhere, as cosign does.

cosign_answers() { # reason: the stand-in of group 5 or 7 fails with it -> LAST
  LAST="error during command execution: $1"
  printf '%s\n' "Error: $1" "$LAST" > "$SB/cosign-says"
}
UNREACHABLE='setting up clients and keys: error updating to TUF remote mirror: tuf: failed to download 13.root.json: dial tcp 34.117.62.14:443: connect: no route to host'
context_of_run() { printf '%s\n' "stdout: $OUT" "stderr: $ERR" "cosign calls: $(cat "$SB/cosign-calls")"; }

# (a) cosign's own signature, a certificate and a signature file, with
# --trusted-root given: the option is not for this kind of signature.
for answer in "accepted" "out of reach"; do
  setup
  stand_in_cosign
  serve_signed_cosign
  echo "trusted root (test fixture)" > "$SB/trusted_root.json"
  [ "$answer" = accepted ] || cosign_answers "$UNREACHABLE"
  run --trusted-root "$SB/trusted_root.json" cosign 2.6.6

  name="trusted root with a certificate, $answer"
  assert_eq "$name: nothing is called refused" "$(grep '^::error' <<<"$ERR")" ""
  if [ "$answer" = accepted ]; then
    assert_eq "$name: exit code" "$RC" 0
    assert_eq "$name: the last line is the one to record" "$(tail -n 1 <<<"$OUT")" "COSIGN_SHA256=\"$X\""
  else
    assert_eq "$name: exit code" "$RC" 2
    said=$(grep '^signature: not checked' <<<"$OUT")
    if [[ "$said" == *"$LAST"*"--trusted-root does not help"* ]]; then pass "$name: not checked, and the file does not help"
    else fail "$name: not checked, and the file does not help" "got '$said', expected 'signature: not checked' with '$LAST', then '--trusted-root does not help'" "$(context_of_run)"; fi
    assert_nothing_to_record "$name"
  fi
done

# (b) kyverno's signature over its checksums file, in the older bundle format.
KYVERNO_VERSION=1.15.2
KYVERNO_URL=$(INSTALL_TOOL_ARCH=x86_64 "$HERE/install-tool.sh" --url kyverno "$KYVERNO_VERSION")
KYVERNO_STATEMENT="${KYVERNO_URL%/*}/checksums.txt"
KYVERNO_SIGNER="https://github.com/kyverno/kyverno/.github/workflows/release-publish.yaml@refs/tags/v$KYVERNO_VERSION"
for form in "without a trusted root" "with a trusted root"; do
  for answer in "accepted" "refused" "out of reach"; do
    setup
    options=()
    if [ "$form" = "with a trusted root" ]; then
      echo "trusted root (test fixture)" > "$SB/trusted_root.json"
      options=(--trusted-root "$SB/trusted_root.json")
    fi
    SYFT_SIGNER="$KYVERNO_SIGNER" SYFT_STATEMENT="$KYVERNO_STATEMENT" stand_in_bundle_cosign "" old
    serve "$KYVERNO_URL" "kyverno (test fixture)"
    X=$(served_sha256 "$KYVERNO_URL")
    serve "$KYVERNO_STATEMENT" "$X  ${KYVERNO_URL##*/}"
    serve "$KYVERNO_STATEMENT.sigstore.json" "bundle (test fixture)"
    case "$answer" in
      refused) cosign_answers "none of the expected identities matched what was in the certificate" ;;
      "out of reach") cosign_answers "$UNREACHABLE" ;;
    esac
    run ${options[@]+"${options[@]}"} kyverno "$KYVERNO_VERSION"

    name="older bundle, $form, $answer"
    case "$answer" in
      accepted)
        assert_eq "$name: exit code" "$RC" 0
        signed=$(grep 'signature holds' <<<"$OUT")
        if [[ "$signed" == *"checksums.txt"*"$KYVERNO_SIGNER"*"$SYFT_ISSUER"* ]]; then pass "$name: what is signed and by whom"
        else fail "$name: what is signed and by whom" "got '$signed', expected 'signature holds' with checksums.txt, $KYVERNO_SIGNER and $SYFT_ISSUER" "$(context_of_run)"; fi
        assert_eq "$name: the last line is the one to record" "$(tail -n 1 <<<"$OUT")" "KYVERNO_SHA256=\"$X\""
        ;;
      refused)
        assert_eq "$name: exit code" "$RC" 1
        error=$(grep '^::error::check-pin: ' <<<"$ERR")
        if [[ "$error" == *"$X"*"$LAST"* ]]; then pass "$name: the error names the sha256"
        else fail "$name: the error names the sha256" "got '$error', expected '::error::check-pin: ' with $X and '$LAST'" "$(context_of_run)"; fi
        ;;
      *)
        assert_eq "$name: exit code" "$RC" 2
        said=$(grep '^signature: not checked' <<<"$OUT")
        if [[ "$said" == *"$LAST"* ]]; then pass "$name: a line says it was not checked"
        else fail "$name: a line says it was not checked" "got '$said', expected 'signature: not checked' with '$LAST'" "$(context_of_run)"; fi
        ;;
    esac
    [ "$answer" = accepted ] || assert_eq "$name: no line to record on stdout" "$(grep 'KYVERNO_SHA256=' <<<"$OUT")" ""
  done
done

# (c) kind's publisher states a checksum and signs nothing: the person is told
# what the agreement does not show.
setup
KIND_VERSION=0.30.0
KIND_URL=$(INSTALL_TOOL_ARCH=x86_64 "$HERE/install-tool.sh" --url kind "$KIND_VERSION")
serve "$KIND_URL" "kind (test fixture)"
X=$(served_sha256 "$KIND_URL")
serve "$KIND_URL.sha256sum" "$X  ${KIND_URL##*/}"
run kind "$KIND_VERSION"

assert_eq "signs nothing: exit code" "$RC" 0
assert_eq "signs nothing: the last line is the one to record" "$(tail -n 1 <<<"$OUT")" "KIND_SHA256=\"$X\""
name="signs nothing: one line says so, and what the agreement shows"
said=$(grep 'signs nothing' <<<"$OUT")
if [[ $(grep -c 'signs nothing' <<<"$OUT") == 1 && "$said" == *"whole download"*"not who published it"* ]]; then pass "$name"
else fail "$name" "got '$said', expected one line with 'signs nothing', 'whole download' and 'not who published it'" "stdout: $OUT"; fi
assert_eq "signs nothing: nothing is called verified" "$(grep -i 'verified' <<<"$OUT"$'\n'"$ERR")" ""

echo
if [ "$FAILURES" -eq 0 ]; then echo "all check-pin tests passed"; else echo "$FAILURES failing assertion(s)"; fi
exit $((FAILURES > 0))
