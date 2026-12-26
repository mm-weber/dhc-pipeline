#!/bin/bash
# one.sh <kind> <name> <target>
S=/tmp/claude-1000/s/522508479229/scratchpad/scan; C=/home/node/.cache/dhc-image-scan
export TMPDIR=$C/tmp/$2; mkdir -p "$TMPDIR"
a=(--cache-dir $C/cache --cache-backend memory --skip-db-update --skip-java-db-update --offline-scan --scanners vuln --format json -q -o $S/out2/$2.json)
case $1 in
 img) timeout 80 trivy image "${a[@]}" --image-src remote --platform linux/amd64 "$3" ;;
 bin) d=$C/bin/$2; mkdir -p $d; curl -sfL -m 60 -o $d/dl "$3" || { echo "DLFAIL $2"; exit; }; case $3 in *gz) tar -xzf $d/dl -C $d && rm $d/dl;; *) chmod +x $d/dl;; esac; timeout 60 trivy rootfs "${a[@]}" $d ;;
 mod) d=$C/bin/$2; mkdir -p $d; for x in go.mod go.sum; do curl -sfL -m 20 -o $d/$x "$3/$x" || echo "DLFAIL $2 $x"; done; timeout 60 trivy fs "${a[@]}" $d ;;
esac >/dev/null 2>$S/out2/$2.err || echo "FAIL $2 $(tail -c 160 $S/out2/$2.err|tr '\n' ' ')"
