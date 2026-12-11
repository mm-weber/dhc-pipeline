#!/usr/bin/env bash
# The five released digests of 2026-12-11 and the superseded grafana 13.1.7
# build the six statements measured (its linux/amd64 platform manifest).
set -uo pipefail
. spike/f67/lib.sh
mkdir -p "$RUNNER_TEMP/f67"
while read -r label ref; do
  dir="$RUNNER_TEMP/f67/rootfs/$label"; mkdir -p "$dir"
  t0=$(now)
  docker pull --platform linux/amd64 "$ref" > /dev/null
  c=$(docker create --platform linux/amd64 "$ref" /x)
  docker export "$c" | tar -x -C "$dir"
  docker rm "$c" > /dev/null
  t1=$(now)
  echo "::notice title=f67 export $label::$ref exported in $(ms "$t0" "$t1") ms, $(du -sb "$dir" | cut -f1) bytes"
  scripts/go-candidates.sh "$dir" > "$RUNNER_TEMP/f67/$label.cand"
  while read -r p; do
    go version "$dir/$p" > /dev/null 2>&1 || continue
    measure_bin "$dir/$p" "$label/$(basename "$p")" "$RUNNER_TEMP/f67/all.jsonl"
  done < "$RUNNER_TEMP/f67/$label.cand"
done <<'EOF'
hardened-app ghcr.io/mm-weber/dhc/hardened-app@sha256:dbdd4659da29dfc1c65950042ebdd068855c54a94f2582b402b4d278425fb359
cert-manager-controller ghcr.io/mm-weber/dhc/cert-manager-controller@sha256:ab837f5f17c2425d7f72d007320e6136d8d281b4df8bd8b75c67c64bd6829c8e
cert-manager-webhook ghcr.io/mm-weber/dhc/cert-manager-webhook@sha256:9a625e9e2313607eef00f7d7f0e8922a12ef86f4ee6485e09f348ed98792f1b5
cert-manager-cainjector ghcr.io/mm-weber/dhc/cert-manager-cainjector@sha256:7b40556a60db63e4af2c42370bf46f09726baf126c07f8ef247d92302d4d9c64
grafana ghcr.io/mm-weber/dhc/grafana@sha256:b6974949418cbd4c8dc2a8178fd9449a8072ce3ba050ad7c1b5d384eef9b3991
grafana-1317 ghcr.io/mm-weber/dhc/grafana@sha256:e4f626e9943574b97a6bd05852aaf9a2c82115d0817a63f95b55cdf504bf655d
EOF
