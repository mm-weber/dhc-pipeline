#!/bin/bash
# one.sh <img|bin> <name> <target>; output folder in $W, scan database in $C
export TMPDIR=$C/tmp/r2-$2; mkdir -p "$TMPDIR"
a=(--cache-dir $C/cache --cache-backend memory --skip-db-update --skip-java-db-update --offline-scan --scanners vuln --format json -q -o $W/out/$2.json)
case $1 in
 img) timeout 100 trivy image "${a[@]}" --image-src remote --platform linux/amd64 "$3" ;;
 bin) d=$C/bin2/$2; mkdir -p $d; curl -sfL -m 90 -o $d/dl "$3" || { echo "DLFAIL $2"; exit; }
  case $3 in *.tar.gz|*.tgz) tar -xzf $d/dl -C $d && : > $d/dl;; *.zip) python3 -Im zipfile -e $d/dl $d && : > $d/dl;; esac
  find $d -type f -size +1M -exec chmod +x {} +; timeout 90 trivy rootfs "${a[@]}" $d ;;
esac >/dev/null 2>$W/out/$2.err || echo "FAIL $2 $(tail -c 200 $W/out/$2.err|tr '\n' ' ')"
