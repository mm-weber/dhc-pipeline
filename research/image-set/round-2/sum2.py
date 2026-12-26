import json,glob,os,collections
# advisories are counted once each (distinct ids), only when a fix exists
print("name|release/created|C|H|M|L|U|distinct fixable|no fix|go|by package(distinct ids)")
for f in sorted(glob.glob('out/*.json')):
    d=json.load(open(f)); c=(((d.get('Metadata') or {}).get('ImageConfig') or {}).get('created') or '-')[:10]
    s={};pk=collections.defaultdict(set);nf=set();go=set()
    for r in d.get('Results') or []:
        for p in r.get('Packages') or []:
            if p['Name']=='stdlib': go.add(p['Version'])
        for v in r.get('Vulnerabilities') or []:
            if v.get('FixedVersion'):
                s[v['VulnerabilityID']]=v['Severity']; pk[v['PkgName']+' '+v['InstalledVersion'][:22]].add(v['VulnerabilityID'])
            else: nf.add(v['VulnerabilityID'])
    n=collections.Counter(s.values())
    top=sorted(pk.items(),key=lambda x:-len(x[1]))[:7]
    print(os.path.basename(f)[:-5],c,*[n[x] for x in('CRITICAL','HIGH','MEDIUM','LOW','UNKNOWN')],len(s),len(nf),','.join(go),'; '.join(f'{k}={len(v)}' for k,v in top),sep='|')
