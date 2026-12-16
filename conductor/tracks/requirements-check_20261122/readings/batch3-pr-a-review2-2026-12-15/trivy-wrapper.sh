#!/usr/bin/env bash
# Real Trivy 0.77.0 offline (--network none). Ref probe/x -> --input of the first reviewer's docker-save tarball.
# PROBE_MODE=std: --cache-dir /cache (copy of m55's DB) --skip-db-update; PROBE_MODE=xdg: no cache flags, the cache comes from XDG_CACHE_HOME.
W=/workspace/tmp/dhc-lows-batch3-a-20261215/review2
args=(); for a in "$@"; do case "$a" in probe/*) args+=(--input /img/img.tar);; *) args+=("$a");; esac; done
envs=(); while IFS= read -r -d '' kv; do case "$kv" in TRIVY_*|trivy_*|Trivy_*|XDG_CACHE_HOME=*) envs+=(-e "$kv");; esac; done < <(/usr/bin/env -0)
printf '%q ' trivy "$@" >> "$W/trivy-calls.log"; echo >> "$W/trivy-calls.log"
extra=()
if [ "${args[0]}" = image ]; then
  extra=(--skip-java-db-update --offline-scan)
  [ "${PROBE_MODE:-std}" = std ] && extra+=(--cache-dir /cache --skip-db-update)
fi
exec /usr/bin/docker run --rm --network none -u "$(id -u):$(id -g)" -v "$W/cache-std:/cache" -v "$W/xdg:/xdg" \
  -v /workspace/tmp/dhc-lows-batch3-a-20261215/review/img:/img:ro -v "$PWD:$PWD" -w "$PWD" "${envs[@]}" \
  ghcr.io/aquasecurity/trivy:0.77.0 "${args[0]}" "${extra[@]}" "${args[@]:1}"
