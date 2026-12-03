import csv, glob, os, sys, collections, statistics, json
OUT = sys.argv[1]; BIN = int(sys.argv[2]) if len(sys.argv) > 2 else 120
ev = dict(l.split() for l in open(f"{OUT}/events.txt"))
ev = {k: int(v) for k, v in ev.items()}
t0 = ev["start"]
def rel(t): return (t - t0)

def pct(xs, p):
    xs = sorted(xs); return xs[min(len(xs)-1, int(p/100*len(xs)))] if xs else float('nan')

# Reader latencies from -l logs: client txn latency_us script epoch us [lag]
lat = collections.defaultdict(lambda: collections.defaultdict(list))
for db in ("pinned", "control"):
    for w in ("point", "scan", "qhead"):
        for f in glob.glob(f"{OUT}/{db}.{w}.*"):
            if f.endswith(".txt"): continue
            for line in open(f):
                p = line.split()
                if len(p) < 6: continue
                b = rel(int(p[4])) // BIN
                lat[(db, w)][b].append(int(p[2]) / 1000.0)

# Metrics: ts,namespace,table,metric,value
m = collections.defaultdict(dict)
for r in csv.DictReader(open(f"{OUT}/metrics.csv")):
    m[(r["namespace"], r["table"], r["metric"])][rel(int(r["ts"]))] = float(r["value"])

def at(key, t):
    s = m.get(key, {}); ts = [x for x in s if x <= t]
    return s[max(ts)] if ts else float('nan')

res = {"events": {k: rel(v) for k, v in ev.items()}, "bin": BIN, "rows": []}
nb = max(max(d) for d in lat.values() for _ in [0] if d) + 1
for b in range(nb):
    t = (b + 1) * BIN
    row = {"t_end_s": t}
    for db in ("pinned", "control"):
        for w in ("point", "scan", "qhead"):
            xs = lat[(db, w)].get(b, [])
            row[f"{db}.{w}.p50"] = round(pct(xs, 50), 2); row[f"{db}.{w}.p99"] = round(pct(xs, 99), 2)
        for tb in ("hot", "queue"):
            for met, nm in (("rocksdb_current_version_sst_files_size", "sst_mb"),
                            ("rocksdb_current_version_sst_files_uncompressed_size", "sst_unc_mb"),
                            ("rocksdb_current_version_num_sst_files", "files"),
                            ("rocksdb_compact_write_bytes", "cw_mb"),
                            ("rocksdb_compact_read_bytes", "cr_mb"),
                            ("rocksdb_flush_write_bytes", "fl_mb"),
                            ("rocksdb_compaction_times_micros_count", "ncompact"),
                            ("docdb_keys_found", "keys"), ("docdb_obsolete_keys_found", "okeys"),
                            ("rocksdb_number_db_next", "nexts"), ("rocksdb_number_db_seek", "seeks")):
                v = at((db, tb, met), t)
                row[f"{db}.{tb}.{nm}"] = round(v / 1e6, 2) if nm.endswith("_mb") else v
    res["rows"].append(row)
json.dump(res, open(f"{OUT}/summary.json", "w"), indent=1)

print("events:", res["events"])
hdr = ["t_min"]
for db in ("pinned", "control"):
    hdr += [f"{db[0]}.pt50", f"{db[0]}.pt99", f"{db[0]}.scan50", f"{db[0]}.qh50", f"{db[0]}.qh99",
            f"{db[0]}.hotMB", f"{db[0]}.hotF", f"{db[0]}.qMB", f"{db[0]}.cwMB"]
print(" ".join(f"{h:>9}" for h in hdr))
for r in res["rows"]:
    vals = [r["t_end_s"] / 60]
    for db in ("pinned", "control"):
        vals += [r[f"{db}.point.p50"], r[f"{db}.point.p99"], r[f"{db}.scan.p50"], r[f"{db}.qhead.p50"],
                 r[f"{db}.qhead.p99"], r[f"{db}.hot.sst_mb"], r[f"{db}.hot.files"], r[f"{db}.queue.sst_mb"],
                 round(r[f"{db}.hot.cw_mb"] + r[f"{db}.queue.cw_mb"], 1)]
    print(" ".join(f"{v:>9.4g}" if isinstance(v, float) else f"{v:>9}" for v in vals))
