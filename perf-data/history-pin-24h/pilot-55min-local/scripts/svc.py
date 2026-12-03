import glob,sys,collections
O=sys.argv[1]; B=300
t0=int(open(f"{O}/events.txt").read().split()[1])
def pct(x,p): x=sorted(x); return x[min(len(x)-1,int(p/100*len(x)))] if x else float('nan')
for w in ("point","scan","qhead"):
  print(w)
  for db in ("pinned","control"):
    d=collections.defaultdict(list)
    for f in glob.glob(f"{O}/{db}.{w}.[0-9]*"):
      for l in open(f):
        p=l.split()
        if len(p)<6: continue
        svc=(int(p[2])-int(p[6] if len(p)>6 else 0))/1000
        d[(int(p[4])-t0)//B].append(svc)
    print(f"  {db:8}", " ".join(f"{pct(d[b],50):7.1f}/{pct(d[b],99):<7.0f}" for b in sorted(d)), " n=", [len(d[b]) for b in sorted(d)])
