#!/bin/bash
# usage: scan.sh <dir>; reads list on stdin
S=$1; export TMPDIR=$S/tmp
trivy image --cache-dir $S/cache --db-repository ghcr.io/aquasecurity/trivy-db:2 --download-db-only -q 2>&1 | tail -2
while read -r img; do
  [ -z "$img" ] && continue
  f=$S/out/$(echo "$img" | tr '/:' '__').json
  timeout 170 trivy image --cache-dir $S/cache --skip-db-update --skip-java-db-update --offline-scan --image-src remote --platform linux/amd64 --scanners vuln --format json -q -o "$f" "$img" 2>$f.err || echo "FAIL $img: $(tail -c 250 $f.err | tr '\n' ' ')"
  rm -rf $S/tmp/*
done
echo DONE
