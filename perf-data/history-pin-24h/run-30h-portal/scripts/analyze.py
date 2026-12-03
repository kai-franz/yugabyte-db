# analyze.py <out_dir> [bin_sec]: prints a binned pinned-vs-control table and writes summary.json.
import csv, glob, sys, collections, json
O = sys.argv[1]; BIN = int(sys.argv[2]) if len(sys.argv) > 2 else 1800
ev = {}
for l in open(f"{O}/events.txt"):
    p = l.split(); ev.setdefault("_".join(p[:-1]), int(p[-1]))
t0 = ev["start"]
def pct(x, p):
    x = sorted(x); return x[min(len(x)-1, int(p/100*len(x)))] if x else float('nan')
lat = collections.defaultdict(lambda: collections.defaultdict(list))
for db in ("pinned", "control"):
    for w in ("point", "range", "scan", "qhead", "tpoint", "trange", "tqhead"):
        for f in glob.glob(f"{O}/{db}.{w}.[0-9]*") + glob.glob(f"{O}/{db}.{w}.?.[0-9]*"):
            if f.endswith((".txt", ".restarts")): continue
            for l in open(f, errors="ignore"):
                p = l.split()
                if len(p) < 7 or p[2] == "failed": continue
                lat[(db, w)][(int(p[4]) - t0)//BIN].append((int(p[2]) - int(p[6]))/1000)
def prog(db, w):
    d = collections.defaultdict(list)
    for f in glob.glob(f"{O}/{db}.{w}*.txt"):
        for l in open(f, errors="ignore"):
            if not l.startswith("progress"): continue
            try:
                t = float(l.split()[1]); lt = float(l.split("lat ")[1].split()[0])
                lg = float(l.split("lag ")[1].split()[0]) if "lag " in l else 0
                tps = float(l.split(", ")[1].split()[0])
            except Exception: continue
            d[int(t - t0)//BIN].append((lt - lg, tps))
    return d
P = {(db, w): prog(db, w) for db in ("pinned", "control") for w in ("upd", "qdel", "qins")}
m = collections.defaultdict(lambda: collections.defaultdict(dict))  # (cluster,ns,table,metric) -> ts -> node -> v
for r in csv.DictReader(open(f"{O}/metrics.csv")):
    try: m[(r["cluster"], r["namespace"], r["table"], r["metric"])][int(r["ts"]) - t0][r["node"]] = float(r["value"])
    except ValueError: pass
def at(k, t, agg=sum):
    s = m.get(k, {}); ts = [x for x in s if x <= t]
    return agg(s[max(ts)].values()) if ts else float('nan')
def rate(k, t):  # per-second rate summed over nodes, over the bin
    a, b = at(k, t - BIN), at(k, t); return (b - a) / BIN
def mx(k, t1, t2):
    s = m.get(k, {}); v = [max(s[x].values()) for x in s if t1 < x <= t2]; return max(v) if v else float('nan')
nb = max([b for d in lat.values() for b in d] + [0]) + 1
rows = []
for b in range(nb):
    t = (b+1)*BIN; r = {"t_h": t/3600}
    for db in ("pinned", "control"):
        for w in ("point", "range", "scan", "qhead", "tpoint", "trange", "tqhead"):
            xs = lat[(db, w)].get(b, []); r[f"{db}.{w}.p50"] = pct(xs, 50); r[f"{db}.{w}.p99"] = pct(xs, 99); r[f"{db}.{w}.n"] = len(xs)
        for w in ("upd", "qdel", "qins"):
            xs = P[(db, w)].get(b, [])
            r[f"{db}.{w}.lat"] = sum(x[0] for x in xs)/len(xs) if xs else float('nan')
            # sum tps across parallel streams: average per stream-sample * streams
            per_ts = collections.defaultdict(float)
            r[f"{db}.{w}.tps"] = sum(x[1] for x in xs) / max(1, len(xs)) * (3 if w == "upd" else 1)
        for c in ("src", "tgt"):
            for tb in ("hot", "queue"):
                for met, nm in (("rocksdb_current_version_sst_files_size", "sst"), ("rocksdb_current_version_num_sst_files", "files"),
                                ("rocksdb_compact_write_bytes", "cw"), ("rocksdb_compaction_times_micros_sum", "ctime"),
                                ("rocksdb_number_db_next", "nexts")):
                    r[f"{c}.{db}.{tb}.{nm}"] = at((c, db, tb, met), t)
        r[f"{db}.safe_lag_max"] = mx(("tgt", db, "-", "safe_time_lag_sec"), t - BIN, t)
        r[f"{db}.queue_depth"] = at(("src", db, "queue", "queue_depth"), t)
    for c in ("src", "tgt"):
        r[f"{c}.cpu_cores"] = rate((c, "-", "-", "cpu_busy_sec"), t)
        r[f"{c}.disk_used_gb_max"] = max([(m[(c, "-", "-", "disk_size")][x][n] - m[(c, "-", "-", "disk_avail")][x][n]) / 1e9
                                          for x in m[(c, "-", "-", "disk_avail")] if t - BIN < x <= t for n in m[(c, "-", "-", "disk_avail")][x]] or [float('nan')])
        r[f"{c}.disk_write_mbps"] = rate((c, "-", "-", "disk_write_bytes"), t) / 1e6
    rows.append(r)
json.dump({"events": {k: v - t0 for k, v in ev.items()}, "bin": BIN, "rows": rows}, open(f"{O}/summary.json", "w"), indent=1)
print("events (h):", {k: round((v - t0)/3600, 2) for k, v in ev.items()})
def line(label, f):
    print(f"{label:30}" + "".join(f"{f(r):>8.4g}" for r in rows))
print(f"{'t_end (h)':30}" + "".join(f"{r['t_h']:>8.3g}" for r in rows))
for db in ("pinned", "control"):
    print(f"--- {db}")
    for w, lab in (("point", "point"), ("range", "1% range"), ("scan", "full scan"), ("qhead", "queue head"), ("tpoint", "TGT point"), ("trange", "TGT 1% range"), ("tqhead", "TGT queue head")):
        line(f"{lab} p50 ms", lambda r: r[f"{db}.{w}.p50"]); line(f"{lab} p99 ms", lambda r: r[f"{db}.{w}.p99"])
    line("update lat ms", lambda r: r[f"{db}.upd.lat"]); line("update tps", lambda r: r[f"{db}.upd.tps"])
    line("dequeue lat ms", lambda r: r[f"{db}.qdel.lat"]); line("dequeue tps", lambda r: r[f"{db}.qdel.tps"])
    line("queue depth rows", lambda r: r[f"{db}.queue_depth"])
    for c in ("src", "tgt"):
        line(f"{c} SST GB (all replicas)", lambda r: (r[f"{c}.{db}.hot.sst"] + r[f"{c}.{db}.queue.sst"])/1e9)
        line(f"{c} compact write GB cum", lambda r: (r[f"{c}.{db}.hot.cw"] + r[f"{c}.{db}.queue.cw"])/1e9)
        line(f"{c} compact time h cum", lambda r: (r[f"{c}.{db}.hot.ctime"] + r[f"{c}.{db}.queue.ctime"])/3.6e9)
    line("xCluster safe lag max s", lambda r: r[f"{db}.safe_lag_max"])
for c in ("src", "tgt"):
    line(f"{c} CPU cores (3 nodes)", lambda r: r[f"{c}.cpu_cores"]); line(f"{c} max node disk used GB", lambda r: r[f"{c}.disk_used_gb_max"])
    line(f"{c} disk write MB/s (3 nodes)", lambda r: r[f"{c}.disk_write_mbps"])
