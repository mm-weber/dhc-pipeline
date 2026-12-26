#!/bin/bash
# o2p.sh <src dir> <out name>
C=/home/node/.cache/dhc-image-scan; B=$C/build; R=/tmp/claude-1000/s/522508479229/scratchpad/r2
export GOTOOLCHAIN=go1.27.5 GOPROXY='https://proxy.golang.org|direct' GOTMPDIR=$B/tmp CGO_ENABLED=0 GOFLAGS=-mod=mod TMPDIR=$C/tmp
f=$R/out/REBUILT-oauth2-proxy-${2#o2p-}.json; : > $f; mv $f $f.empty
cd $B/$1 && go build -p 4 -trimpath -ldflags "-s -w -X github.com/oauth2-proxy/oauth2-proxy/v7/pkg/version.VERSION=v7.15.6" -o $B/bin/$2/oauth2-proxy . 2>&1 | grep -v downloading | cut -c1-200 | tail -4
[ -x $B/bin/$2/oauth2-proxy ] || { echo "NO BINARY $2"; exit 1; }
trivy rootfs --cache-dir $C/cache --cache-backend memory --skip-db-update --offline-scan --scanners vuln --list-all-pkgs --format json -q -o $f $B/bin/$2
echo "OK $2 $(go version $B/bin/$2/oauth2-proxy)"
