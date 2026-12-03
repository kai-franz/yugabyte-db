import csv, glob, sys, collections, json
E = sys.argv[1]; O = f"{E}/out"; BIN = int(sys.argv[2]) if len(sys.argv) > 2 else 600
ev = {k: int(v) for k, v in (l.split() for l in open(f"{O}/events.txt"))}
t0 = ev["start"]
def pct(x, p):
    x = sorted(x); return x[min(len(x)-1, int(p/100*len(x)))] if x else float('nan')
lat = collections.defaultdict(lambda: collections.defaultdict(list))
for db in ("pinned", "control"):
    for w in ("point", "scan", "qhead", "tqhead"):
        for f in glob.glob(f"{O}/{db}.{w}.[0-9]*"):
            for l in open(f):
                p = l.split()
                if len(p) < 7: continue
                lat[(db, w)][(int(p[4]) - t0)//BIN].append((int(p[2]) - int(p[6]))/1000)  # service time, ms
def prog(db, w):  # write-path service latency from -P progress lines
    d = collections.defaultdict(list)
    for l in open(f"{O}/{db}.{w}.txt"):
        if not l.startswith("progress"): continue
        t = float(l.split()[1]); lt = float(l.split("lat ")[1].split()[0]); lg = float(l.split("lag ")[1].split()[0]) if "lag " in l else 0
        tps = float(l.split(", ")[1].split()[0])
        d[int(t - t0)//BIN].append((lt - lg, tps))
    return d
m = collections.defaultdict(dict)
for r in csv.DictReader(open(f"{O}/metrics.csv")):
    try: m[(r["cluster"], r["namespace"], r["table"], r["metric"])][int(r["ts"]) - t0] = float(r["value"])
    except ValueError: pass
def at(k, t):
    s = m.get(k, {}); ts = [x for x in s if x <= t]; return s[max(ts)] if ts else float('nan')
def mx(k, t1, t2):
    s = m.get(k, {}); v = [s[x] for x in s if t1 < x <= t2]; return max(v) if v else float('nan')
print("events (min):", {k: round((v - t0)/60, 1) for k, v in ev.items()})
nb = max(b for d in lat.values() for b in d) + 1
rows = []
for b in range(nb):
    t = (b+1)*BIN; r = {"t_min": t//60}
    for db in ("pinned", "control"):
        for w in ("point", "scan", "qhead", "tqhead"):
            xs = lat[(db, w)].get(b, []); r[f"{db}.{w}.p50"] = pct(xs, 50); r[f"{db}.{w}.p99"] = pct(xs, 99)
        for w in ("upd", "qdel"):
            xs = prog(db, w).get(b, []); r[f"{db}.{w}.lat"] = sum(x[0] for x in xs)/len(xs) if xs else float('nan'); r[f"{db}.{w}.tps"] = sum(x[1] for x in xs)/len(xs) if xs else float('nan')
        for c in ("src", "tgt"):
            for tb in ("hot", "queue"):
                for met, nm in (("rocksdb_current_version_sst_files_size", "sst"), ("rocksdb_current_version_num_sst_files", "files"),
                                ("rocksdb_compact_write_bytes", "cw"), ("rocksdb_compact_read_bytes", "cr"),
                                ("rocksdb_compaction_times_micros_sum", "ctime"), ("docdb_obsolete_keys_found", "okeys"), ("docdb_keys_found", "keys")):
                    r[f"{c}.{db}.{tb}.{nm}"] = at((c, db, tb, met), t)
        r[f"{db}.safe_lag_max"] = mx(("tgt", db, "-", "safe_time_lag_sec"), t - BIN, t)
    for c in ("src", "tgt"):
        r[f"{c}.cpu"] = (at((c, "-", "-", "cpu_ticks"), t) - at((c, "-", "-", "cpu_ticks"), t - BIN)) / 100 / BIN
    rows.append(r)
json.dump({"events": {k: v - t0 for k, v in ev.items()}, "bin": BIN, "rows": rows}, open(f"{O}/summary.json", "w"), indent=1)
MB = 1e6
def line(label, f):
    print(f"{label:28}" + "".join(f"{f(r):>9.4g}" for r in rows))
print(f"{'t_end (min)':28}" + "".join(f"{r['t_min']:>9}" for r in rows))
for db in ("pinned", "control"):
    print(f"--- {db}")
    line("point p50 ms", lambda r: r[f"{db}.point.p50"]); line("point p99 ms", lambda r: r[f"{db}.point.p99"])
    line("full scan p50 ms", lambda r: r[f"{db}.scan.p50"])
    line("queue head p50 ms", lambda r: r[f"{db}.qhead.p50"]); line("queue head p99 ms", lambda r: r[f"{db}.qhead.p99"])
    line("TGT queue head p50 ms", lambda r: r[f"{db}.tqhead.p50"])
    line("update svc lat ms", lambda r: r[f"{db}.upd.lat"]); line("update tps", lambda r: r[f"{db}.upd.tps"])
    line("dequeue svc lat ms", lambda r: r[f"{db}.qdel.lat"]); line("dequeue tps", lambda r: r[f"{db}.qdel.tps"])
    for c in ("src", "tgt"):
        line(f"{c} SST MB (hot+queue)", lambda r: (r[f"{c}.{db}.hot.sst"] + r[f"{c}.{db}.queue.sst"])/MB)
        line(f"{c} compact write MB (cum)", lambda r: (r[f"{c}.{db}.hot.cw"] + r[f"{c}.{db}.queue.cw"])/MB)
        line(f"{c} compact time s (cum)", lambda r: (r[f"{c}.{db}.hot.ctime"] + r[f"{c}.{db}.queue.ctime"])/1e6)
    line("obsolete keys read (cum M)", lambda r: (r[f"src.{db}.hot.okeys"] + r[f"src.{db}.queue.okeys"])/1e6)
    line("xCluster safe lag max s", lambda r: r[f"{db}.safe_lag_max"])
line("src tserver CPU cores", lambda r: r["src.cpu"]); line("tgt tserver CPU cores", lambda r: r["tgt.cpu"])
