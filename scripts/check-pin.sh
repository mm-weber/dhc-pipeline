#!/usr/bin/env bash
# check-pin.sh <tool> <version>
#
# Prints the sha256 of a pinned tool's file at that version, beside the
# checksum its publisher states, and ends with the line to record
# (Req 7.32; task 34.5). Where the publisher signs the file, cosign checks the
# signature and the output names who signed. It changes no file: the downloads
# go to a temporary directory that is removed at the end.
#
# The file's address comes from the tool's install script (--url), so an
# address has one home.
#
# Exit 0: the file agrees with the statement. Exit 1: it does not (Req 7.33).
# Exit 2: the file, the statement or the signature could not be read after the
# retries of read_origin, or the statement holds no entry for the file
# (Req 7.34).
set -euo pipefail

# The publishers, one row per tool: the tool, the script that installs it, the
# variable that holds its pin there, the name of the checksum statement that
# stands beside the file, and what the publisher's signature needs: the name of
# its two files beside the file (.pem the certificate, .sig the signature), the
# signer's identity, and the issuer that vouches for that identity. <asset> is
# the file's own name. "-" as the statement means the publisher states no
# checksum; a row that ends after the statement means it signs nothing.
# Measured 2026-12-29.
PUBLISHERS='
helm    install-tool.sh  HELM_SHA256    <asset>.sha256sum
cosign  install-tool.sh  COSIGN_SHA256  cosign_checksums.txt  <asset>-keyless  keyless@projectsigstore.iam.gserviceaccount.com  https://accounts.google.com
'

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=definition-lib.sh
source "$here/definition-lib.sh"

err() { printf '::error::check-pin: %s\n' "$1" >&2; }

tool="$1"
version="$2"
read -r _ installer pin statement signature signer issuer < <(awk -v t="$tool" '$1 == t' <<<"$PUBLISHERS")

url=$("$here/$installer" --url "$tool" "$version")
asset="${url##*/}"
statement_url="${url%/*}/${statement//<asset>/"$asset"}"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# To a file, never a variable: the shell drops the zero bytes of a binary.
# read_origin puts its reason where the body would have been.
if ! read_origin "$url" --max-time 300 > "$work/file"; then
  err "$(cat "$work/file")"
  exit 2
fi

# The lines about the file come first: they hold whatever the statement says.
got=$(sha256sum "$work/file" | cut -d' ' -f1)
printf '%s\n' "$url"
printf 'sha256 %s\n' "$got"

# Nothing to compare with: no line to record (Req 7.34).
if [ "$statement" = "-" ]; then
  echo "publisher states no checksum and no signature; not verified"
  exit 0
fi

unread() {
  printf 'published checksum: not read: %s\n' "$1"
  exit 2
}
if ! stated=$(read_origin "$statement_url"); then
  unread "$stated"
fi
# sha256sum(1) format, matched on the whole file name.
published=$(awk -v a="$asset" '$2 == a || $2 == "*" a { print $1; exit }' <<<"$stated")
[ -n "$published" ] || unread "$statement_url holds no entry for $asset"

printf 'published %s at %s\n' "$published" "$statement_url"
echo "the statement comes from the same origin as the file: it shows a whole download, not who published it"

# The line to record stands behind the comparison and the signature, so that no
# path reaches it without both (Req 7.33).
if [ "$got" != "$published" ]; then
  err "$asset has sha256 $got, but its publisher states $published at $statement_url; do not record it (Req 7.33)"
  exit 1
fi
if [ -n "$signature" ]; then
  signature_url="${url%/*}/${signature//<asset>/"$asset"}"
  for part in pem sig; do
    if ! read_origin "$signature_url.$part" > "$work/$part"; then
      err "$(cat "$work/$part")"
      exit 2
    fi
  done
  # set -e ends the run here when cosign refuses.
  cosign verify-blob --certificate "$work/pem" --signature "$work/sig" \
    --certificate-identity "$signer" --certificate-oidc-issuer "$issuer" "$work/file"
  printf 'signature holds: signed by %s, an identity vouched for by %s\n' "$signer" "$issuer"
fi
printf '%s="%s"\n' "$pin" "$got"
