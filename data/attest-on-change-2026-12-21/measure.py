"""Day-over-day change of each repository's findings, from the status issue's edit history (#479).
Scheduled runs only. A finding present that day = one whose clock does not say fixed. Two states are
compared: presence (id, package, severity) and presence plus decision (the attested status)."""
import json,re,sys
runs={l.split()[0]:l.split() for l in open('runs.tsv')}
E=json.load(open('edits.json'))['data']['repository']['issue']['userContentEdits']['nodes']
E.sort(key=lambda n:n['editedAt'])
days=[]
for n in E:
    j=json.loads(re.search(r'```json\n(.*?)```',n['diff'],re.S).group(1)); rid=j['run'].split('/')[-1]
    if runs.get(rid,[0,0,''])[2]!='schedule': continue
    st={}
    for r in j['repositories']:
        F=[f for f in j['findings'] if f['repository']==r['repository'] and f['status']!='fixed']
        st[r['repository'].split('/')[-1]]=(frozenset(g['digest'] for g in r['digests']),
          frozenset((f['id'],f['package'],f['severity']) for f in F),
          frozenset((f['id'],f['package'],f['severity'],(f.get('attested') or {}).get('status')) for f in F))
    days.append((n['editedAt'],rid,st))
tot=dict(pairs=0,same=0,pres=0,dec=0,newdig=0)
for (t0,_,a),(t,rid,b) in zip(days,days[1:]):
    out=[]
    for r in sorted(b):
        if r not in a: continue
        if a[r][0]!=b[r][0]:
            tot['newdig']+=1; out.append(f'{r}:new digest'); continue
        tot['pairs']+=1
        if a[r][1]!=b[r][1]: tot['pres']+=1; out.append(f'{r}:+{len(b[r][1]-a[r][1])}-{len(a[r][1]-b[r][1])}')
        elif a[r][2]!=b[r][2]: tot['dec']+=1; out.append(f'{r}:decision')
        else: tot['same']+=1
    print(t[:16],rid,'; '.join(out) or 'nothing changed')
print(len(days),'scheduled statuses;',tot)
