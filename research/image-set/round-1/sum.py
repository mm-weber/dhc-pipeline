import json,glob,os,collections
print("name|created|CRIT|HIGH|MED|LOW|UNK|fixable all|fixable C/H|nofix|stdlib-ids|top pkgs of fixable")
for f in sorted(glob.glob('/tmp/claude-1000/s/522508479229/scratchpad/scan/out*/*.json')):
    d=json.load(open(f)); m=d.get('Metadata') or {}; c=((m.get('ImageConfig') or {}).get('created') or '-')[:10]
    ver=(((m.get('ImageConfig') or {}).get('config') or {}).get('Labels') or {}).get('org.opencontainers.image.version','')
    s={}
    for r in d.get('Results') or []:
        for v in r.get('Vulnerabilities') or []:
            k=(v['VulnerabilityID'],v['PkgName']); 
            s[k]=(v['Severity'],bool(v.get('FixedVersion')))
    n=collections.Counter(x[0] for x in s.values()); fx=[k for k,x in s.items() if x[1]]
    p=collections.Counter(k[1] for k in fx)
    print(os.path.basename(f)[:-5].replace('ghcr.io_mm-weber_dhc_','OURS '),ver[:14],c,*[n[x] for x in('CRITICAL','HIGH','MEDIUM','LOW','UNKNOWN')],len(fx),sum(s[k][0] in('CRITICAL','HIGH') for k in fx),len(s)-len(fx),len({k[0] for k in fx if k[1]=='stdlib'}),dict(p.most_common(5)),sep='|')
