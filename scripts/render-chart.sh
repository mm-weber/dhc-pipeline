#!/usr/bin/env bash
# render-chart.sh <chart-dir> — render a chart's manifests to stdout so the
# policy gate (Req 4.6) can evaluate them. Two shapes:
#   - owned chart   (has Chart.yaml):  helm template <dir>
#   - adapted chart (has chart.yaml pin manifest + config/values-hardened.yaml):
#       helm pull <upstream> --repo <repo> --version <ver> into a temporary
#       directory, the archive's sha256 checked against upstream.sha256, then
#       helm template dhc-<name> <that .tgz> -f overlay (F15). The archive is
#       the one .tgz the pull wrote, whatever its name. A pin without sha256
#       (checked before any download), a failed pull, zero or several
#       archives, or a digest mismatch fails with exit 1 and renders nothing.
# tr strips quotes so this works under either yq (mikefarah on CI, python-yq
# locally).
set -euo pipefail

dir="${1:?usage: render-chart.sh <chart-dir>}"
dir="${dir%/}"
name="$(basename "$dir")"

if [ -f "$dir/Chart.yaml" ]; then
  helm template "$name" "$dir"
elif [ -f "$dir/chart.yaml" ]; then
  repo=$(yq '.upstream.repository' "$dir/chart.yaml" | tr -d '"')
  ver=$(yq '.upstream.version' "$dir/chart.yaml" | tr -d '"')
  uname=$(yq '.upstream.name' "$dir/chart.yaml" | tr -d '"')
  sha=$(yq '.upstream.sha256' "$dir/chart.yaml" | tr -d '"')
  if [ -z "$sha" ] || [ "$sha" = null ]; then
    echo "::error::render-chart: $uname $ver: chart.yaml has no upstream.sha256" >&2
    exit 1
  fi
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  if ! helm pull "$uname" --repo "$repo" --version "$ver" --destination "$tmp" >&2; then
    echo "::error::render-chart: $uname $ver: helm pull failed" >&2
    exit 1
  fi
  tgzs=("$tmp"/*.tgz)
  if [ "${#tgzs[@]}" -ne 1 ] || [ ! -f "${tgzs[0]}" ]; then
    echo "::error::render-chart: $uname $ver: helm pull did not leave exactly one .tgz archive" >&2
    exit 1
  fi
  tgz="${tgzs[0]}"
  got=$(sha256sum "$tgz" | cut -d' ' -f1)
  if [ "$got" != "$sha" ]; then
    echo "::error::render-chart: $uname $ver: sha256 mismatch, expected $sha, got $got" >&2
    exit 1
  fi
  helm template "dhc-${name}" "$tgz" \
    -f "$dir/config/values-hardened.yaml"
else
  echo "render-chart: $dir has neither Chart.yaml (owned) nor chart.yaml (adapted pin)" >&2
  exit 1
fi
