#!/usr/bin/env bash
# install-tool.sh <kind|kyverno|helm|ct|syft|crane|vexctl|cosign|lychee> [<destdir>]
# install-tool.sh --url <tool> <version>
#
# The second form prints the address of that version's asset and stops: nothing
# is downloaded or installed (Req 7.32).
#
# Install one workflow tool pinned to an exact version and verified against a
# sha256 recorded in this file (Req 7.5, docs/CONVENTIONS.md "Pinning").
# destdir defaults to /usr/local/bin; CI passes "${RUNNER_TEMP}/bin" and runs
# as the runner user — none of these tools ever needed root.
#
# Sibling of scripts/install-scanners.sh, not a generalisation of it — that
# script's contract is "both scanners verified before either installs", and
# grafting single-tool selection onto it would rewrite a tested contract to
# save thirty lines of duplication. This one installs exactly one tool per
# invocation: kind provisions the e2e cluster (e2e.yml), kyverno is the
# policy engine behind the Req 4.6 gate (chart.yml, validate.yml), helm
# renders and installs the charts (chart.yml, e2e.yml), ct lints the owned
# charts (chart.yml), lychee checks the docs' links (validate.yml). All run
# with the same runner privileges as the scanners, and a version pin alone
# does not survive re-publication of a tag
# we already adopted — CVE-2026-33634's shape (see install-scanners.sh).
#
# What it replaces: kyverno arrived by `curl … | tar -xz -C /usr/local/bin`
# — a pipe, so tar unpacks whatever a truncated or substituted body holds —
# and kind by curl + `sudo mv`, unverified. helm and ct arrived through
# azure/setup-helm (no version input — whatever upstream's latest was that
# day) and chart-testing-action (version-pinned, checksum-unverified), issue
# #74. Fetch-to-file then sha256sum is the same discipline as
# install-scanners.sh, for the same reasons.
#
# helm's binaries are served from get.helm.sh, not the GitHub release (which
# carries source archives only); its pinned sha256 is the one the helm
# project publishes in the release notes and the .sha256sum sidecar beside
# the tarball. ct's archive also carries etc/lintconf.yaml and
# etc/chart_schema.yaml, which `ct lint` needs at runtime: they are installed
# from the same verified bytes into <destdir>/ct-etc/, and chart.yml points
# ct at them explicitly.
#
# The pin block is shaped for the Renovate custom manager in renovate.json5
# (Req 7.6): each `# renovate:` comment sits DIRECTLY above its `*_VERSION=`
# line, versions are bare (the URLs add the v), and Renovate bumps only the
# version — the sha256 stays behind, so a bump PR fails until a human records
# the new digest. That friction is the design, not a defect.
# To get the digest: scripts/check-pin.sh <tool> <version>.
#
# Seams, all defaulted for CI (same shape as install-scanners.sh; the test
# suite cannot mint a fixture that hashes to a real release digest):
#   INSTALL_TOOL_BASE_URL   release host (default https://github.com)
#   INSTALL_TOOL_PINS       sha256sum(1)-format file replacing the digests below
#   INSTALL_TOOL_ARCH       architecture the pins are for (default uname -m)
set -euo pipefail

URL_VERSION=""
if [ "${1:-}" = "--url" ]; then
  URL_VERSION="${3:?usage: install-tool.sh --url <tool> <version>}"
  set -- "${2:-}"
fi
TOOL="${1:-}"
DEST_DIR="${2:-/usr/local/bin}"
BASE_URL="${INSTALL_TOOL_BASE_URL:-https://github.com}"
BASE_URL="${BASE_URL%/}"
PINS_FILE="${INSTALL_TOOL_PINS:-}"
ARCH="${INSTALL_TOOL_ARCH:-$(uname -m)}"

# renovate: datasource=github-releases depName=kubernetes-sigs/kind
KIND_VERSION="0.33.0"
KIND_SHA256="aee6151561422756b764a4ae28e7f44cda5af5a9eead3cc9985112b1de8d8e0d"

# renovate: datasource=github-releases depName=kyverno/kyverno
KYVERNO_VERSION="1.20.0"
KYVERNO_SHA256="06b8f3ca7b5626473be8fb4d343ad54ab84e317142766f72420e7d44b80942e2"

# renovate: datasource=github-releases depName=helm/helm
HELM_VERSION="4.3.3"
HELM_SHA256="6cdf79e68da335e67f615c89c9ff090ff4733dbfef5ee8fd5f93ffbdd7460656"

# renovate: datasource=github-releases depName=helm/chart-testing
CT_VERSION="3.15.0"
CT_SHA256="467561730f25fe09d5e6cd09a3e1f6aa759871c657a57602947c716d9be2c583"

# renovate: datasource=github-releases depName=anchore/syft
SYFT_VERSION="1.58.0"
SYFT_SHA256="8bf6b1b9f1cd0b9eaca595f8f4b45f5d2815850a5b0f78d31fac0023772d24e8"

# renovate: datasource=github-releases depName=google/go-containerregistry
CRANE_VERSION="0.22.1"
CRANE_SHA256="0ab7a1d6932a213aed964ce97666c3077fe691c8606413674a8b3e0b9ec4cda0"

# renovate: datasource=github-releases depName=openvex/vexctl
VEXCTL_VERSION="0.4.4"
VEXCTL_SHA256="d315e2778af88b999ad4bba30a08aa2677ed701638e16c341b6d57b43c1e064d"

# cosign v2: the line with `attest --replace` and the bundle layout Kyverno
# 1.18.2 and Trivy 0.72.0 read (ADR 0003, task 9.1); v3 changes the bundle
# and stays behind the major gate. Pin verified 2027-01-01 for 2.6.6, the
# way 2.6.0 was on 2026-09-09 (review D4): cosign_checksums.txt agrees, and
# the release's keyless signature over the binary verifies with its
# certificate's key (openssl), the certificate chaining to the Fulcio root in
# sigstore/root-signing with the identity
# keyless@projectsigstore.iam.gserviceaccount.com, issued 2026-12-03.
# renovate: datasource=github-releases depName=sigstore/cosign
COSIGN_VERSION="2.6.6"
COSIGN_SHA256="5fa3aa8eb78b8bdb29f129ee080a7581b411fa2240e270174f8b0ce18ef78905"

# renovate: datasource=github-releases depName=lycheeverse/lychee
LYCHEE_VERSION="0.25.0"
LYCHEE_SHA256="740b9737c542a8fb3f78e1c56542b72963b510c7183c2af15730d6f050d6481f"

err() { printf '::error::install-tool: %s\n' "$1" >&2; }

# All pinned assets are linux/amd64; on any other architecture the checksum
# verifies and the binary still cannot run (same refusal, same reason as
# install-scanners.sh).
case "$ARCH" in
  x86_64 | amd64) ;;
  *)
    err "architecture ${ARCH} is not supported — the pinned assets are linux/amd64 only"
    exit 1
    ;;
esac

# tarball=empty means the asset IS the binary, installed as fetched once
# verified; otherwise the member named by `member` (default: the tool's own
# name at the archive root) is extracted, plus any `extras` — non-binary
# files the tool needs at runtime, installed 0644 under <destdir>/<tool>-etc/
# — and everything else in the archive stays out of the PATH directory.
case "$TOOL" in
  kind)
    version="${URL_VERSION:-$KIND_VERSION}"
    shipped="$KIND_SHA256"
    asset="kind-linux-amd64"
    url="${BASE_URL}/kubernetes-sigs/kind/releases/download/v${version}/${asset}"
    tarball=""
    member=""
    extras=""
    ;;
  kyverno)
    version="${URL_VERSION:-$KYVERNO_VERSION}"
    shipped="$KYVERNO_SHA256"
    asset="kyverno-cli_v${version}_linux_x86_64.tar.gz"
    url="${BASE_URL}/kyverno/kyverno/releases/download/v${version}/${asset}"
    tarball=yes
    member=""
    extras=""
    ;;
  helm)
    version="${URL_VERSION:-$HELM_VERSION}"
    shipped="$HELM_SHA256"
    asset="helm-v${version}-linux-amd64.tar.gz"
    # get.helm.sh serves from its root — the seam replaces the whole host.
    helm_base="${INSTALL_TOOL_BASE_URL:-https://get.helm.sh}"
    url="${helm_base%/}/${asset}"
    tarball=yes
    member="linux-amd64/helm"
    extras=""
    ;;
  ct)
    version="${URL_VERSION:-$CT_VERSION}"
    shipped="$CT_SHA256"
    asset="chart-testing_${version}_linux_amd64.tar.gz"
    url="${BASE_URL}/helm/chart-testing/releases/download/v${version}/${asset}"
    tarball=yes
    member=""
    extras="etc/lintconf.yaml etc/chart_schema.yaml"
    ;;
  syft)
    version="${URL_VERSION:-$SYFT_VERSION}"
    shipped="$SYFT_SHA256"
    asset="syft_${version}_linux_amd64.tar.gz"
    url="${BASE_URL}/anchore/syft/releases/download/v${version}/${asset}"
    tarball=yes
    member=""
    extras=""
    ;;
  crane)
    # Lists registry tags for the rescan enumeration (Req 2.22, task 9.3).
    # The one asset here whose filename carries no version — only the URL
    # path does, so a Renovate bump still changes the fetched bytes.
    version="${URL_VERSION:-$CRANE_VERSION}"
    shipped="$CRANE_SHA256"
    asset="go-containerregistry_Linux_x86_64.tar.gz"
    url="${BASE_URL}/google/go-containerregistry/releases/download/v${version}/${asset}"
    tarball=yes
    member=""
    extras=""
    ;;
  vexctl)
    # Merges several OpenVEX documents into one, field-preserving (ADR 0003's
    # measurement): the rescan's carry-forward input when a digest still
    # carries more than one OpenVEX attestation (task 10.3, Req 6.43).
    version="${URL_VERSION:-$VEXCTL_VERSION}"
    shipped="$VEXCTL_SHA256"
    asset="vexctl-linux-amd64"
    url="${BASE_URL}/openvex/vexctl/releases/download/v${version}/${asset}"
    tarball=""
    member=""
    extras=""
    ;;
  cosign)
    # Signs, attests and verifies every release and re-attestation (Req 2.9,
    # 6.42, 6.43) and reads attestations for the comparator and the
    # lifecycle (Req 2.15, 6.58). Installed here rather than through the
    # sigstore/cosign-installer action since review D4, so the binary's
    # checksum is recorded in this repository and the pin is tracked
    # (Req 7.5, 7.6; register row P1 closed).
    version="${URL_VERSION:-$COSIGN_VERSION}"
    shipped="$COSIGN_SHA256"
    asset="cosign-linux-amd64"
    url="${BASE_URL}/sigstore/cosign/releases/download/v${version}/${asset}"
    tarball=""
    member=""
    extras=""
    ;;
  lychee)
    # Checks relative links and heading anchors in every tracked Markdown
    # file, offline (validate.yml, Req 9.20). lychee's releases are tagged
    # lychee-v<ver> (the library's lychee-lib-v<ver>), not v<ver>; the asset
    # name carries no version and nests the binary in a subdirectory. Since
    # 0.25.0 upstream ships no static (musl) build: this one needs glibc 2.38
    # or newer (Ubuntu 24.04 has 2.39).
    version="${URL_VERSION:-$LYCHEE_VERSION}"
    shipped="$LYCHEE_SHA256"
    asset="lychee-x86_64-unknown-linux-gnu.tar.gz"
    url="${BASE_URL}/lycheeverse/lychee/releases/download/lychee-v${version}/${asset}"
    tarball=yes
    member="lychee-x86_64-unknown-linux-gnu/lychee"
    extras=""
    ;;
  *)
    err "usage: install-tool.sh <kind|kyverno|helm|ct|syft|crane|vexctl|cosign|lychee> [<destdir>], got '${TOOL}'"
    exit 1
    ;;
esac

if [ -n "$URL_VERSION" ]; then
  printf '%s\n' "$url"
  exit 0
fi

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

want="$shipped"
if [ -n "$PINS_FILE" ]; then
  # sha256sum(1) format, matched on the whole filename field (see
  # install-scanners.sh pinned_sha256 for why prefix matches are refused).
  want=$(awk -v a="$asset" '$2 == a || $2 == "*" a { print $1; exit }' "$PINS_FILE" 2>/dev/null || true)
fi
# No recorded digest is a refusal, never a skip.
if [ -z "$want" ]; then
  err "${TOOL}: no sha256 pinned for ${asset} — an artifact with nothing to compare against is unverified, not verified"
  exit 1
fi

# Fetch to a file, never a pipe: tar reading from curl unpacks whatever a
# truncated or substituted body holds, and a piped sha256sum hashes it and
# prints a confident, wrong digest.
# --retry on transient failures (a release-asset CDN hiccup failed the e2e
# install once, 2026-09-09); the checksum below is what decides, so a retry
# can only ever fetch the same bytes or fail again.
if ! curl -fsSL --max-time 300 --retry 3 --retry-delay 5 --retry-all-errors -o "$WORK/$asset" "$url"; then
  err "${TOOL}: could not fetch ${asset} from ${url}"
  exit 1
fi

got=$(sha256sum "$WORK/$asset" | cut -d' ' -f1)
if [ "$got" != "$want" ]; then
  err "${TOOL}: checksum MISMATCH for ${asset} — pinned ${want}, ${url} served ${got}"
  exit 1
fi

if [ -n "$tarball" ]; then
  member="${member:-$TOOL}"
  # $extras unquoted on purpose: a space-separated list of member paths.
  # shellcheck disable=SC2086
  if ! tar -xzf "$WORK/$asset" -C "$WORK" "$member" $extras; then
    err "${TOOL}: verified ${asset} does not hold '${member}'${extras:+ (+ ${extras})}"
    exit 1
  fi
else
  mv "$WORK/$asset" "$WORK/$TOOL"
  member="$TOOL"
fi

# The verified bytes overwrite whatever is already there — an earlier step's
# leftover binary is not a tool this script vouched for.
mkdir -p "$DEST_DIR"
install -m 0755 "$WORK/$member" "$DEST_DIR/$TOOL"
if [ -n "$extras" ]; then
  mkdir -p "$DEST_DIR/${TOOL}-etc"
  for x in $extras; do
    install -m 0644 "$WORK/$x" "$DEST_DIR/${TOOL}-etc/${x##*/}"
  done
fi

echo "install-tool: ${TOOL} ${version} -> ${DEST_DIR}/${TOOL} (sha256 verified)"
