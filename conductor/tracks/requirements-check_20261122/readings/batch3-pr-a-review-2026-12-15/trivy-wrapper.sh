#!/usr/bin/env bash
# Real Trivy 0.77.0, offline (--network none). The scanned reference is replaced
# by --input of a docker-save tarball; TRIVY_* variables of the caller are passed in.
RV=/workspace/tmp/dhc-lows-batch3-a-20261215/review
args=(); for a in "$@"; do case "$a" in ghcr.io/*|registry.example/*|probe/*) args+=(--input /img/img.tar);; *) args+=("$a");; esac; done
envs=(); while IFS= read -r k; do envs+=(-e "$k"); done < <(compgen -e | grep '^TRIVY_' || true)
printf '%q ' trivy "$@" >> "$RV/trivy-calls.log"; echo >> "$RV/trivy-calls.log"
extra=(); [ "${args[0]}" = image ] && extra=(--cache-dir /cache --skip-db-update --skip-java-db-update --offline-scan)
exec docker run --rm --network none -u "$(id -u):$(id -g)" -v "$RV/cache:/cache" -v "$RV/img:/img:ro" -v "$PWD:$PWD" -w "$PWD" "${envs[@]}" \
  ghcr.io/aquasecurity/trivy:0.77.0 "${args[0]}" "${extra[@]}" "${args[@]:1}"
