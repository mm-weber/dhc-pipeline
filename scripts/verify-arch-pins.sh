#!/usr/bin/env bash
# verify-arch-pins.sh <definition-dir>
#
# Verify that EVERY per-arch pinned checksum in a definition matches the bytes
# upstream actually serves at the pinned url.
#
# Why this exists, and why it is not the build's job. The build verifies the
# checksum only for the arch it is building, and the PR gate builds amd64
# only (build.yml: `load:` needs a single platform). So an arm64 pin can enter
# the repository and pass every pre-merge check without a single machine
# fetching the bytes it names, and first be tested by the release build after
# merge, which builds every declared platform (Req 2.1; arm64 restored by task
# 9.3 on 2026-09-02 after a month withdrawn). That happened once: grafana
# 13.1.1 had both arch pins supplied by hand via REFRESH_GRAFANA_SHA256_* and
# no machine had fetched the arm64 tarball they claimed to describe.
#
# This is therefore what keeps the arm64 pins honest before merge: every
# per-arch pin is fetched and checked against the bytes upstream serves, at PR
# time, and the daily authenticity re-check does the same for the tarball's
# two origins (check-authenticity.sh, Req 3.10).
#
# A pin nobody exercised is not a pin. This closes that gap without qemu and
# without building an image, so it costs one download per arch.
#
# Definitions that pin nothing per arch (built from source, single artifact)
# are skipped, not failed, unless their authenticity class is
# cross-origin-checksum: a repackaged tarball needs per-arch pins, so finding
# nothing to verify there fails, naming the definition (review F6).
#
# Req 3.9 (task 11.3), the third value: the publisher's version statement.
# Pinned value, bytes served and the statement's sha256 must agree per
# architecture, and the failure names each. That closes the seam where both
# pins were once hand-fed through REFRESH_GRAFANA_SHA256_* and no origin was
# ever asked. The statement's origin is known per download host
# (definition-lib.sh, version_statement_url); a host with no known origin
# fails closed, because a pin nobody can cross-check is not verified.
set -euo pipefail

# shellcheck source=scripts/definition-lib.sh
. "$(cd "$(dirname "$0")" && pwd)/definition-lib.sh"

dir="${1:?usage: verify-arch-pins.sh <definition-dir>}"
dir="${dir%/}"
f="$dir/image.yaml"
name=$(basename "$dir")
[ -f "$f" ] || { echo "verify-arch-pins: no image.yaml in $dir" >&2; exit 1; }

# The catalog's per-arch idiom, both halves of it:
#
#   url:  https://…/pkg_${target.arch}.tar.gz
#   VAR:  '#{ target.arch == "amd64" ? "<64hex>" : "<64hex>" }'
#
# Both must be present for there to be anything to verify. Anchored on the
# `url:` key so a comment mentioning the same host cannot match.
# shellcheck disable=SC2016  # ${target.arch} is a literal the frontend expands, not ours
url_tmpl=$(sed -nE 's#^[[:space:]]*-?[[:space:]]*url:[[:space:]]*([a-zA-Z][a-zA-Z0-9+.-]*://[^[:space:]"'"'"']+).*#\1#p' "$f" \
           | grep -F '${target.arch}' | head -1 || true)
pins=$(sed -nE 's/.*target\.arch[[:space:]]*==[[:space:]]*"amd64"[[:space:]]*\?[[:space:]]*"([0-9a-f]{64})"[[:space:]]*:[[:space:]]*"([0-9a-f]{64})".*/\1 \2/p' "$f" \
       | head -1 || true)

if [ -z "$url_tmpl" ] || [ -z "$pins" ]; then
  if [ "$(authenticity_class "$f")" = "cross-origin-checksum" ]; then
    echo "::error file=${f}::${name}: authenticity class cross-origin-checksum (a repackaged tarball) needs per-arch pins, but no per-arch pinned url and checksum were found (review F6)"
    exit 1
  fi
  echo "verify-arch-pins: ${name}: no per-arch pinned artifact — nothing to verify"
  exit 0
fi

# Read back indirectly as sha_<arch> in the loop below.
# shellcheck disable=SC2034
sha_amd64=${pins%% *}
# shellcheck disable=SC2034
sha_arm64=${pins##* }

# The version statement (Req 3.9): one read per definition, before any fetch.
version=$(awk -F': *' '/^[[:space:]]*SEMVER_VERSION:/{print $2; exit}' "$f" | tr -d '"[:space:]')
[ -n "$version" ] || version=$(awk -F': *' '/^[[:space:]]*VERSION:/{print $2; exit}' "$f" | tr -d '"[:space:]')
host=$(printf '%s' "$url_tmpl" | sed -E 's#^[a-zA-Z][a-zA-Z0-9+.-]*://([^/]*)/.*#\1#')
stmt_url=$(version_statement_url "$host" "$version")
if [ -z "$stmt_url" ]; then
  echo "::error file=${f}::${name}: no version statement origin is known for ${host:-a file url}, so the pins cannot be cross-checked against the publisher (Req 3.9); declare one in definition-lib.sh"
  exit 1
fi
if ! statement=$(curl -fsSL --max-time 60 "$stmt_url"); then
  echo "::error file=${f}::${name}: could not read the version statement for ${version} at ${stmt_url} (Req 3.9)"
  exit 1
fi

# Fetch to a file, never a pipe. `curl … | sha256sum` on a large artifact will
# happily hash a truncated body and print a confident, wrong digest — the
# measurement error that cost this repo three wrong diagnoses. -f makes an HTTP
# error an error instead of a hashed error page.
fetch_sha() { # url -> 64-hex on stdout, non-zero on any fetch problem
  local url="$1" tmp rc
  tmp=$(mktemp)
  if curl -fsSL --max-time 900 -o "$tmp" "$url"; then
    sha256sum "$tmp" | cut -d' ' -f1
    rc=0
  else
    rc=1
  fi
  rm -f "$tmp"
  return "$rc"
}

echo "verify-arch-pins: ${name}"
rc=0
for arch in amd64 arm64; do
  url="${url_tmpl//\$\{target.arch\}/$arch}"
  want_var="sha_${arch}"
  want="${!want_var}"

  if ! got=$(fetch_sha "$url"); then
    echo "::error file=${f}::${name}: could not fetch ${arch} artifact — ${url}"
    rc=1
    continue
  fi

  stated=$(versions_api_sha "$statement" "$arch")
  if shas_agree "${name} ${arch}" "pinned=${want}" "served=${got}" "version statement=${stated}" >/dev/null; then
    echo "  ${arch} OK  ${want}  ${url}  (the version statement agrees)"
  else
    # Every number, always. "Checksum mismatch" without them is the message
    # that sent us looking in the wrong place for a week.
    echo "::error file=${f}::${name}: ${arch} MISMATCH: pinned ${want}, upstream served ${got}, version statement ${stated:-none} at ${url}"
    rc=1
  fi
done

exit "$rc"
