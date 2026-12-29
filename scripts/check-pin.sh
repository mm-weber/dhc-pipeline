#!/usr/bin/env bash
# check-pin.sh [--trusted-root <file>] <tool> <version>
#
# Prints the sha256 of a pinned tool's file at that version, beside the
# checksum its publisher states, and ends with the line to record
# (Req 7.32; task 34.5). Where the publisher signs the file or its checksums
# file, cosign or gpg checks the signature and the output names who signed. It
# changes no file: the downloads go to a temporary directory that is removed at
# the end.
#
# --trusted-root hands cosign Sigstore's keys as a file, for a machine that does
# not reach the service cosign otherwise gets them from. cosign takes that file
# for the newer bundle format alone, the kinds bundle: and record: below; for
# the others it is left out, and a check that could not be made says so.
#
# The file's address comes from the tool's install script (--url), so an
# address has one home.
#
# Exit 0: the file agrees with the statement. Exit 1: it does not, or cosign or
# gpg refuses the signature (Req 7.33). Exit 2: the file, the statement, the
# signature or the signers' keys could not be read after the retries of
# read_origin, the statement holds no entry for the file, or the signature could
# not be checked (Req 7.34); or the tool's row below is incomplete, or the
# arguments are not a known tool and a version, or --trusted-root names no file.
set -euo pipefail

# The publishers, one row per tool: the tool, the script that installs it, the
# variable that holds its pin there, the name of the checksum statement that
# stands beside the file, and what the publisher's signature needs: its kind and
# its name, the signer's identity, and the issuer that vouches for that identity.
# The kinds of signature:
#   cert:<name>    over the file; <name>.pem is the certificate, <name>.sig the
#                  signature
#   bundle:<name>  over the checksum statement; <name> is a Sigstore bundle, one
#                  file with the certificate, the signature and the log entry
#   old-bundle:<name>  the same in cosign's own older format
#   record:<name>@<owner/repo>  over a build record, a signed note of which build
#                  made which files, each with its sha256; <name> is a Sigstore
#                  bundle. The signer is a generator that many repositories
#                  share, so the certificate also has to name <owner/repo> as
#                  the repository of the build
#   pgp:<address>  over the file; <address> is the PGP signature. The issuer
#                  column is the address of the signers' public keys, and
#                  "any-key" as the signer means that each key there is accepted
# <version> is the version asked for, <asset> the file's own name, <statement>
# the statement's. "-" as the statement means the publisher states no checksum;
# "-" in the three signature columns means it signs nothing. An empty column
# says neither, so the row is refused. Measured 2026-12-29.
PUBLISHERS='
kind     install-tool.sh      KIND_SHA256     <asset>.sha256sum              -                                                                          -                                                                                                                       -
kyverno  install-tool.sh      KYVERNO_SHA256  checksums.txt                  old-bundle:<statement>.sigstore.json                                       https://github.com/kyverno/kyverno/.github/workflows/release-publish.yaml@refs/tags/v<version>                          https://token.actions.githubusercontent.com
helm     install-tool.sh      HELM_SHA256     <asset>.sha256sum              pgp:https://github.com/helm/helm/releases/download/v<version>/<asset>.asc  any-key                                                                                                                 https://raw.githubusercontent.com/helm/helm/main/KEYS
ct       install-tool.sh      CT_SHA256       checksums.txt                  bundle:<statement>.sigstore.json                                           https://github.com/helm/chart-testing/.github/workflows/release.yaml@refs/heads/main                                    https://token.actions.githubusercontent.com
syft     install-tool.sh      SYFT_SHA256     syft_<version>_checksums.txt   bundle:<statement>.sigstore.json                                           https://github.com/anchore/syft/.github/workflows/release.yaml@refs/heads/main                                          https://token.actions.githubusercontent.com
crane    install-tool.sh      CRANE_SHA256    checksums.txt                  record:multiple.intoto.jsonl@google/go-containerregistry                   https://github.com/slsa-framework/slsa-github-generator/.github/workflows/generator_generic_slsa3.yml@refs/tags/v2.1.0  https://token.actions.githubusercontent.com
vexctl   install-tool.sh      VEXCTL_SHA256   vexctl_checksums.txt           bundle:<statement>.sigstore.json                                           https://github.com/openvex/vexctl/.github/workflows/release.yaml@refs/tags/v<version>                                   https://token.actions.githubusercontent.com
cosign   install-tool.sh      COSIGN_SHA256   cosign_checksums.txt           cert:<asset>-keyless                                                       keyless@projectsigstore.iam.gserviceaccount.com                                                                         https://accounts.google.com
lychee   install-tool.sh      LYCHEE_SHA256   <asset>.sha256                 -                                                                          -                                                                                                                       -
trivy    install-scanners.sh  TRIVY_SHA256    trivy_<version>_checksums.txt  bundle:<statement>.sigstore.json                                           https://github.com/aquasecurity/trivy/.github/workflows/reusable-release.yaml@refs/tags/v<version>                      https://token.actions.githubusercontent.com
grype    install-scanners.sh  GRYPE_SHA256    grype_<version>_checksums.txt  bundle:<statement>.sigstore.json                                           https://github.com/anchore/grype/.github/workflows/release.yaml@refs/heads/main                                         https://token.actions.githubusercontent.com
'

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/definition-lib.sh
source "$here/definition-lib.sh"

err() { printf '::error::check-pin: %s\n' "$1" >&2; }

trusted=()
if [ "${1:-}" = "--trusted-root" ]; then
  if [ ! -f "${2:-}" ]; then
    err "--trusted-root names '${2:-}', which is not a file; nothing was downloaded (Req 7.34)"
    exit 2
  fi
  trusted=(--trusted-root "$2")
  shift 2
fi
if [ $# -ne 2 ]; then
  err "usage: check-pin.sh [--trusted-root <file>] <tool> <version>, got $# argument(s) for the tool and the version (Req 7.34)"
  exit 2
fi
tool="$1"
version="$2"
# Without a row read finds nothing and fails; the tests below say so.
read -r known installer pin statement signature signer issuer < <(awk -v t="$tool" '$1 == t' <<<"$PUBLISHERS") || true
if [ -z "$known" ]; then
  err "'$tool' is not a known tool; the known ones: $(awk 'NF { print $1 }' <<<"$PUBLISHERS" | paste -sd ' ') (Req 7.34)"
  exit 2
fi
# As the install scripts' pins are: digits and dots, with an optional suffix.
if ! [[ "$version" =~ ^[0-9]+(\.[0-9]+)*(-[0-9A-Za-z.]+)?$ ]]; then
  err "'$version' is not a version; give it as the install scripts do, for example 1.2.3 (Req 7.34)"
  exit 2
fi
# The issuer is the last column: with it empty, one of the row is missing.
if [ -z "$issuer" ]; then
  err "the publishers' table has no complete row for $tool; fill every column, with - for what the publisher does not state (Req 7.34)"
  exit 2
fi

url=$("$here/$installer" --url "$tool" "$version")
asset="${url##*/}"
expand() { # a column's text -> the same with its placeholders filled in
  local text="${1//<version>/"$version"}"
  text="${text//<asset>/"$asset"}"
  printf '%s\n' "${text//<statement>/"$statement"}"
}
statement=$(expand "$statement")
signature=$(expand "$signature")
signer=$(expand "$signer")
statement_url="${url%/*}/$statement"

work=$(mktemp -d)
gpg_home="$work/gnupg"
# gpg may leave an agent running on its directory: stopped before that is gone.
trap '[ ! -d "$gpg_home" ] || gpgconf --homedir "$gpg_home" --kill all || true; rm -rf "$work"' EXIT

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

undecided() { # what was not read or not checked, and why
  printf '%s\n' "$1"
  exit 2
}
# cosign exits 1 for a refusal and for a check it could not make; only its text
# tells them apart. Two texts mean it could not check: "error updating to TUF
# remote mirror: ... dial tcp ...: no route to host" (cosign v3.1.2, recorded
# 2026-12-29) and "searching log query: ... giving up after 4 attempt(s): ...
# dial tcp ..." (the transparency log). Beside them stand the other ways a
# connection fails. Any text not listed here is a refusal.
out_of_reach() { # cosign's last line
  grep -qE 'dial tcp|no such host|connection refused|i/o timeout|TLS handshake|giving up after [0-9]+ attempt|updating to TUF remote mirror' <<<"$1"
}
# To a file as well: a signature over the statement is over its exact bytes.
if ! read_origin "$statement_url" > "$work/statement"; then
  undecided "published checksum: not read: $(cat "$work/statement")"
fi
# sha256sum(1) format, matched on the whole file name.
published=$(awk -v a="$asset" '$2 == a || $2 == "*" a { print $1; exit }' "$work/statement")
[ -n "$published" ] || undecided "published checksum: not read: $statement_url holds no entry for $asset"

printf 'published %s at %s\n' "$published" "$statement_url"
# The same line says where no signature follows.
unsigned=""
[ "$signature" != "-" ] || unsigned=", and the publisher signs nothing"
echo "the statement comes from the same origin as the file$unsigned: it shows a whole download, not who published it"

fetch_signature() { # address, where to put it
  if ! read_origin "$1" > "$2"; then
    undecided "signature: not read: $(cat "$2")"
  fi
}
needs() { # the program that checks the signature
  command -v "$1" > /dev/null || undecided "signature: not checked: $1 is not on PATH"
}
refused() { # who refuses what, and why
  err "$asset has sha256 $got, but $1; do not record it (Req 7.33)"
  exit 1
}
# One function per kind of signature that cosign checks. Each fetches the
# signature and sets what is signed (its name and its bytes), cosign's command
# for it and the options that hand it over.
# cosign refuses --trusted-root outside the newer bundle format, whoever signed.
without_trusted_root() { # what the signature comes as
  if [ ${#trusted[@]} -gt 0 ]; then
    trusted=()
    unhelped="; --trusted-root does not help here: cosign cannot use that file with $1"
  fi
}
cert_signature() { # name
  fetch_signature "${url%/*}/$1.pem" "$work/pem"
  fetch_signature "${url%/*}/$1.sig" "$work/sig"
  signed="$asset" signed_file="$work/file"
  evidence=(verify-blob --certificate "$work/pem" --signature "$work/sig")
  without_trusted_root "a certificate and a signature file"
}
bundle_signature() { # name
  fetch_signature "${url%/*}/$1" "$work/bundle"
  signed="$statement" signed_file="$work/statement"
  evidence=(verify-blob --new-bundle-format --bundle "$work/bundle")
}
old_bundle_signature() { # name
  fetch_signature "${url%/*}/$1" "$work/bundle"
  signed="$statement" signed_file="$work/statement"
  evidence=(verify-blob --bundle "$work/bundle")
  without_trusted_root "the older bundle format of $1"
}
record_signature() { # name@owner/repo
  local repository="${1##*@}"
  fetch_signature "${url%/*}/${1%@*}" "$work/bundle"
  signed="a build record of $repository naming $asset" signed_file="$work/file"
  evidence=(verify-blob-attestation --new-bundle-format --type slsaprovenance --bundle "$work/bundle"
    --certificate-github-workflow-repository "$repository")
}
unhelped="" # why --trusted-root was not used, where it was given
check_with_cosign() { # after one of the four above
  if ! cosign "${evidence[@]}" ${trusted[@]+"${trusted[@]}"} \
    --certificate-identity "$signer" --certificate-oidc-issuer "$issuer" "$signed_file" \
    > "$work/answer" 2>&1; then
    answer=$(tail -n 1 "$work/answer")
    if out_of_reach "$answer"; then undecided "signature: not checked: $answer$unhelped"; fi
    refused "cosign refuses the signature over $signed: $answer"
  fi
  printf 'signature holds: over %s, signed by %s, an identity vouched for by %s\n' "$signed" "$signer" "$issuer"
}
# gpg works in a directory of its own, so the person's keyring is neither read
# nor changed. Its status lines are read, never its text for people: GOODSIG
# carries the signer's name and is absent for an expired or revoked key,
# VALIDSIG follows it and ends with the fingerprint of the signer's main key.
check_pgp() { # the signature's address
  fetch_signature "$1" "$work/asc"
  fetch_signature "$issuer" "$work/keys"
  mkdir -m 700 "$gpg_home"
  # gpg's exit code also speaks of single keys it skips; one key read is enough.
  gpg --homedir "$gpg_home" --batch --status-fd 1 --import "$work/keys" > "$work/imported" 2> "$work/answer" || true
  grep -q '^\[GNUPG:\] IMPORT_OK ' "$work/imported" \
    || undecided "signature: not read: $issuer holds no key that gpg can read: $(tail -n 1 "$work/answer")"
  local by=""
  if gpg --homedir "$gpg_home" --batch --status-fd 1 --verify "$work/asc" "$work/file" > "$work/status" 2> "$work/answer"; then
    by=$(awk '$2 == "GOODSIG" { name = substr($0, index($0, $3) + length($3) + 1) }
      $2 == "VALIDSIG" && name != "" { print name ", key " $NF; exit }' "$work/status")
  fi
  [ -n "$by" ] || refused "gpg finds no good signature over it by a key of $issuer: $(tail -n 1 "$work/answer")"
  printf 'signature holds: over %s, signed by %s, one of the keys at %s\n' "$asset" "$by" "$issuer"
}

# The line to record stands behind the comparison and the signature, so that no
# path reaches it without both (Req 7.33).
if [ "$got" != "$published" ]; then
  refused "its publisher states $published at $statement_url"
fi
case "$signature" in
  -) ;;
  pgp:*)
    needs gpg
    check_pgp "${signature#*:}"
    ;;
  *)
    needs cosign
    case "$signature" in
      cert:*) cert_signature "${signature#*:}" ;;
      bundle:*) bundle_signature "${signature#*:}" ;;
      old-bundle:*) old_bundle_signature "${signature#*:}" ;;
      record:*) record_signature "${signature#*:}" ;;
    esac
    check_with_cosign
    ;;
esac
printf '%s="%s"\n' "$pin" "$got"
