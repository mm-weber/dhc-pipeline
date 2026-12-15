#!/usr/bin/env bash
# install-tool.sh <kind|kyverno|kyverno-next|helm|ct|syft|crane|vexctl|cosign|lychee> [<destdir>]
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
#
# Seams, all defaulted for CI (same shape as install-scanners.sh; the test
# suite cannot mint a fixture that hashes to a real release digest):
#   INSTALL_TOOL_BASE_URL   release host (default https://github.com)
#   INSTALL_TOOL_PINS       sha256sum(1)-format file replacing the digests below
#   INSTALL_TOOL_ARCH       architecture the pins are for (default uname -m)
set -euo pipefail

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
KYVERNO_VERSION="1.19.2"
KYVERNO_SHA256="357eaf1df8bc24ddd5a73979fadeaae6a032e8710f11af264229756e4956bf4a"

# kyverno-next: Kyverno 1.20 beside the pin, for the moved policies'
# self-test (1.20 refuses the old policy kind at load), until phase 6 of
# track kyverno-policy-kinds_20261209 moves the pin and folds it back.
# renovate: datasource=github-releases depName=kyverno/kyverno
KYVERNO_NEXT_VERSION="1.20.0"
KYVERNO_NEXT_SHA256="06b8f3ca7b5626473be8fb4d343ad54ab84e317142766f72420e7d44b80942e2"

# renovate: datasource=github-releases depName=helm/helm
HELM_VERSION="4.3.2"
HELM_SHA256="d1c0278d46beab79582d7e50f5b3dc206944ba8e577cde618513fd07daa53983"

# renovate: datasource=github-releases depName=helm/chart-testing
CT_VERSION="3.15.0"
CT_SHA256="467561730f25fe09d5e6cd09a3e1f6aa759871c657a57602947c716d9be2c583"

# renovate: datasource=github-releases depName=anchore/syft
SYFT_VERSION="1.57.2"
SYFT_SHA256="ad92bd3ec1b94a3df01d4d0aec199afa9c42b72e86da436ff5f837914d32706b"

# renovate: datasource=github-releases depName=google/go-containerregistry
CRANE_VERSION="0.22.1"
CRANE_SHA256="0ab7a1d6932a213aed964ce97666c3077fe691c8606413674a8b3e0b9ec4cda0"

# renovate: datasource=github-releases depName=openvex/vexctl
VEXCTL_VERSION="0.4.4"
VEXCTL_SHA256="d315e2778af88b999ad4bba30a08aa2677ed701638e16c341b6d57b43c1e064d"

# cosign v2: the line with `attest --replace` and the bundle layout Kyverno
# 1.18.2 and Trivy 0.72.0 read (ADR 0003, task 9.1); v3 changes the bundle
# and stays behind the major gate. Pin verified 2026-09-18 for 2.6.5, the
# way 2.6.0 was on 2026-09-09 (review D4): cosign_checksums.txt agrees, and
# the release's keyless signature over the binary verifies with its
# certificate's key (openssl), the certificate chaining to the Fulcio root in
# sigstore/root-signing with the identity
# keyless@projectsigstore.iam.gserviceaccount.com, issued 2026-08-06.
# renovate: datasource=github-releases depName=sigstore/cosign
COSIGN_VERSION="2.6.5"
COSIGN_SHA256="c3b4f5410e608af03a5eb0aaac84a4313d8da131248e08ff1759ac70c79d1644"

# renovate: datasource=github-releases depName=lycheeverse/lychee
LYCHEE_VERSION="0.24.2"
LYCHEE_SHA256="73657a111819a30c47c08352896796f23d64e4eb2b3ed39b6d32149241566fc5"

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
# The binary is installed as `name`, the tool's own unless its case says
# otherwise.
name="$TOOL"
case "$TOOL" in
  kind)
    version="$KIND_VERSION"
    shipped="$KIND_SHA256"
    asset="kind-linux-amd64"
    url="${BASE_URL}/kubernetes-sigs/kind/releases/download/v${KIND_VERSION}/${asset}"
    tarball=""
    member=""
    extras=""
    ;;
  kyverno)
    version="$KYVERNO_VERSION"
    shipped="$KYVERNO_SHA256"
    asset="kyverno-cli_v${KYVERNO_VERSION}_linux_x86_64.tar.gz"
    url="${BASE_URL}/kyverno/kyverno/releases/download/v${KYVERNO_VERSION}/${asset}"
    tarball=yes
    member=""
    extras=""
    ;;
  kyverno-next)
    # Installed as kyverno, so a step picks the version by its destdir.
    version="$KYVERNO_NEXT_VERSION"
    shipped="$KYVERNO_NEXT_SHA256"
    asset="kyverno-cli_v${KYVERNO_NEXT_VERSION}_linux_x86_64.tar.gz"
    url="${BASE_URL}/kyverno/kyverno/releases/download/v${KYVERNO_NEXT_VERSION}/${asset}"
    tarball=yes
    member="kyverno"
    extras=""
    name="kyverno"
    ;;
  helm)
    version="$HELM_VERSION"
    shipped="$HELM_SHA256"
    asset="helm-v${HELM_VERSION}-linux-amd64.tar.gz"
    # get.helm.sh serves from its root — the seam replaces the whole host.
    helm_base="${INSTALL_TOOL_BASE_URL:-https://get.helm.sh}"
    url="${helm_base%/}/${asset}"
    tarball=yes
    member="linux-amd64/helm"
    extras=""
    ;;
  ct)
    version="$CT_VERSION"
    shipped="$CT_SHA256"
    asset="chart-testing_${CT_VERSION}_linux_amd64.tar.gz"
    url="${BASE_URL}/helm/chart-testing/releases/download/v${CT_VERSION}/${asset}"
    tarball=yes
    member=""
    extras="etc/lintconf.yaml etc/chart_schema.yaml"
    ;;
  syft)
    version="$SYFT_VERSION"
    shipped="$SYFT_SHA256"
    asset="syft_${SYFT_VERSION}_linux_amd64.tar.gz"
    url="${BASE_URL}/anchore/syft/releases/download/v${SYFT_VERSION}/${asset}"
    tarball=yes
    member=""
    extras=""
    ;;
  crane)
    # Lists registry tags for the rescan enumeration (Req 2.22, task 9.3).
    # The one asset here whose filename carries no version — only the URL
    # path does, so a Renovate bump still changes the fetched bytes.
    version="$CRANE_VERSION"
    shipped="$CRANE_SHA256"
    asset="go-containerregistry_Linux_x86_64.tar.gz"
    url="${BASE_URL}/google/go-containerregistry/releases/download/v${CRANE_VERSION}/${asset}"
    tarball=yes
    member=""
    extras=""
    ;;
  vexctl)
    # Merges several OpenVEX documents into one, field-preserving (ADR 0003's
    # measurement): the rescan's carry-forward input when a digest still
    # carries more than one OpenVEX attestation (task 10.3, Req 6.43).
    version="$VEXCTL_VERSION"
    shipped="$VEXCTL_SHA256"
    asset="vexctl-linux-amd64"
    url="${BASE_URL}/openvex/vexctl/releases/download/v${VEXCTL_VERSION}/${asset}"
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
    version="$COSIGN_VERSION"
    shipped="$COSIGN_SHA256"
    asset="cosign-linux-amd64"
    url="${BASE_URL}/sigstore/cosign/releases/download/v${COSIGN_VERSION}/${asset}"
    tarball=""
    member=""
    extras=""
    ;;
  lychee)
    # Checks relative links and heading anchors in every tracked Markdown
    # file, offline (validate.yml, Req 9.20). lychee's releases are tagged
    # lychee-v<ver> (the library's lychee-lib-v<ver>), not v<ver>; the asset
    # name carries no version and nests the binary in a subdirectory.
    version="$LYCHEE_VERSION"
    shipped="$LYCHEE_SHA256"
    asset="lychee-x86_64-unknown-linux-musl.tar.gz"
    url="${BASE_URL}/lycheeverse/lychee/releases/download/lychee-v${LYCHEE_VERSION}/${asset}"
    tarball=yes
    member="lychee-x86_64-unknown-linux-musl/lychee"
    extras=""
    ;;
  *)
    err "usage: install-tool.sh <kind|kyverno|kyverno-next|helm|ct|syft|crane|vexctl|cosign|lychee> [<destdir>], got '${TOOL}'"
    exit 1
    ;;
esac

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
install -m 0755 "$WORK/$member" "$DEST_DIR/$name"
if [ -n "$extras" ]; then
  mkdir -p "$DEST_DIR/${TOOL}-etc"
  for x in $extras; do
    install -m 0644 "$WORK/$x" "$DEST_DIR/${TOOL}-etc/${x##*/}"
  done
fi

echo "install-tool: ${TOOL} ${version} -> ${DEST_DIR}/${name} (sha256 verified)"
