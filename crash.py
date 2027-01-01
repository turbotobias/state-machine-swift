"""Programs that buy and work on one file, killed at random. Then: is everything that was said true?

    swift build -c release --product shop && python3 crash.py "$(swift build -c release --show-bin-path)/shop" /tmp/rows.db 20

Several programs, such as one in each language, are named with a comma between them. After the seconds come the number to
draw from, and how many times longer each lives, for one that is slow to start.
"""
import subprocess,random,time,os,signal,sys,json,collections
B,D=sys.argv[1].split(','),sys.argv[2]; SEC=float(sys.argv[3]); random.seed(int(sys.argv[4]) if len(sys.argv)>4 else 1)
SLOW=float(sys.argv[5]) if len(sys.argv)>5 else 1
for f in (D,D+'-wal',D+'-shm'):
    if os.path.exists(f): os.remove(f)
out=[];err=[];kills=0;n=0
def start(args):
    f=open(f'{D}.{len(out)}.out','w+'); e=open(f'{D}.{len(out)}.err','w+'); out.append(f);err.append(e)
    return subprocess.Popen([random.choice(B),*args],stdout=f,stderr=e)
for b in B: subprocess.run([b,'work',D],check=True)
live={}
end=time.time()+SEC
while time.time()<end:
    while len(live)<5:
        n+=1; kind='work' if len([1 for k in live.values() if k=='work'])<2 else 'buy'
        p=start(['work',D] if kind=='work' else ['buy',D,f'w{n}-','400']); live[p]=kind
    time.sleep(random.uniform(.005,.08)*SLOW)
    p=random.choice(list(live))
    if p.poll() is None and random.random()<.7: p.send_signal(signal.SIGKILL); p.wait(); kills+=1; del live[p]
    for q in list(live):
        if q.poll() is not None: del live[q]
for p in live: p.kill(); p.wait()
last=[subprocess.run([B[0],'work',D,str(a)],capture_output=True,text=True) for a in (120_000,240_000)]
said=collections.Counter(); held=set(); paying=set(); asked=collections.Counter(); keys=collections.defaultdict(set)
for f in out:
    f.seek(0)
    for l in f.read().split('\n'):
        w=l.split()
        if len(w)==2 and w[0]=='held': held.add(w[1])
        if len(w)==2 and w[0]=='paying': paying.add(w[1])
        if len(w)==4 and w[0]=='asked': asked[w[2]]+=1; keys[w[2]].add(w[3])
for r in last:
    for l in r.stdout.split('\n'):
        w=l.split()
        if len(w)==4: asked[w[2]]+=1; keys[w[2]].add(w[3])
q=lambda s: subprocess.run(['/usr/bin/sqlite3',D,s],capture_output=True,text=True)
rows={a:json.loads(b) for a,b in (l.split('|',1) for l in q('select id,row from orders_rows').stdout.strip().split('\n') if l)}
bad=[f'{a} was asked with {len(k)} keys' for a,k in keys.items() if len(k)>1]
if len(set().union(*keys.values()))<len(keys): bad.append('two have the same key')
for i in held:
    if i not in rows: bad.append(f'{i} was held, and is not there')
for i in paying:
    r=rows.get(i)
    if not r or r['seat']['_tag'].lower()!='sold' or r['charge'].get('receipt')!=f'ask-{i}': bad.append(f'{i} was to be paid: {r}')
for i,r in rows.items():
    c=r['charge']['_tag']; s=r['seat']['_tag']
    if (c=='taken')!=(s=='sold'): bad.append(f'{i} {r}')
    if c=='asked': bad.append(f'{i} is still being asked')
    if c=='taken' and not asked[f'ask-{i}']: bad.append(f'{i} is paid, and nobody was asked')
print('kills',kills,'programs',len(out),'rows',len(rows),'paid',sum(r['seat']['_tag'].lower()=='sold' for r in rows.values()),'asked twice',sum(v>1 for v in asked.values()))
print('jobs left',q('select count(*) from orders_jobs').stdout.strip(),'| integrity',(q('pragma integrity_check').stdout+q('pragma integrity_check').stderr).strip()[:200])
errs=collections.Counter()
for e in err:
    e.seek(0)
    for l in e.read().strip().split('\n'):
        if l: errs[l[:160]]+=1
print('errors',errs.most_common(6)); print('last',[(r.returncode,r.stderr[:200]) for r in last]); print('WRONG' if bad else 'ALL TRUE',len(bad),bad[:5])
for f in out+err: f.close(); os.remove(f.name)
sys.exit(bool(bad))
