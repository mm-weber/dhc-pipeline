#!/bin/bash
# cdns-scan.sh <go|all>: scan one rebuilt coredns, refuse if there is no binary
C=/home/node/.cache/dhc-image-scan; R=/tmp/claude-1000/s/522508479229/scratchpad/r2; export TMPDIR=$C/tmp
[ -x $C/build/bin/cdns-$1/coredns ] || { echo "NO BINARY $1"; exit 1; }
trivy rootfs --cache-dir $C/cache --cache-backend memory --skip-db-update --offline-scan --scanners vuln --list-all-pkgs --format json -q -o $R/out/REBUILT-coredns-$1.json $C/build/bin/cdns-$1
python3 -I - $R/out/REBUILT-coredns-$1.json <<'P'
import json,sys
d=json.load(open(sys.argv[1]));P=[p for r in d['Results'] for p in r.get('Packages') or []]
print('packages',len(P),[p['Version'] for p in P if p['Name']=='stdlib'])
s={}
for r in d['Results']:
    for v in r.get('Vulnerabilities') or []: s.setdefault((v['PkgName'],v['InstalledVersion']),set()).add(v['VulnerabilityID']+' '+v['Severity'])
for k,v in s.items(): print(k,len(v),sorted(v)[:6])
P
