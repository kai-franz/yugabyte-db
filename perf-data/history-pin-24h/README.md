# History retention pin under write load: raw data

This directory holds the data behind the report *History Pin Under Write Load*
(https://claude.ai/artifact/3Piy3kXLgMWKpQo2xXuaCh). The experiment asks what a
database-wide DocDB history retention pin (#32314, `yb_db_history_retention_pin_mode`)
does to disk, compaction, CPU, read latency and xCluster DR safe time on a
write-heavy database.

Every run uses the same design: two identical databases, `pinned` and `control`,
share one source cluster and receive the same rate-limited load. Only `pinned`
holds a pin: an idle `REPEATABLE READ` transaction opened with
`SET yb_db_history_retention_pin_mode = 'all'`. Both databases share the same
nodes, compaction threads and noise, so the difference between them is the pin.

This branch exists only to host data. It is not meant to be merged.

## Runs

| Directory | Where | Build | Pin held | Cap | Retention flag |
|---|---|---|---|---|---|
| `run-30h-portal/` | portal.dev YBA: source 3 × m6i.8xlarge RF3, DR target 3 × m6i.4xlarge RF3, loader 1 × m6i.4xlarge; us-west-2 single AZ; 500 GB gp3 6000 IOPS / 250 MB/s | 2026.2.0.0-b54 (git 15a8d4f1eee) | 25 h | 86400 s (default) | 900 s (default) |
| `run-3h-local/` | dev server, two RF1 clusters (source + xCluster target), 1 tablet per table, `memstore_size_mb=8` | master d91c6796049 release | 2.5 h | 7200 s | 900 s |
| `pilot-55min-local/` | dev server, one RF1 cluster, no xCluster, compressed time | master d91c6796049 release | 30 min | default | 60 s, `db_history_retention_pin_min_txn_age_sec=10` |

All three runs use TLS off and tablet splitting off. xCluster DR (where present)
uses db-scoped automatic DDL mode with one replication group covering both databases.

## Timeline of `run-30h-portal` (epoch seconds, UTC)

| Event | Epoch | UTC | Hour |
|---|---|---|---|
| load start | 1796165394 | 2026-12-01 22:49:54 | 0 |
| pin opens (`events.txt: pin_open`) | 1796168994 | 2026-12-01 23:49:54 | 1 |
| pin older than 900 s retention | ~1796169894 | 00:04:54 | 1.25 |
| 24 h cap reached (first WARNING 23:49:56) | 1796255394 | 2026-12-02 23:49:54 | 25 |
| pin txn re-read + COMMIT (`pin_close`) | 1796258994 | 2026-12-03 00:49:54 | 26 |
| load end | 1796273424 | 04:50:24 | 30 |
| manual `compact_table` (see `manual_compaction.txt`) | ~1796274400 | 05:06–05:08 | 30.3 |

## Workload (`run-30h-portal`, per database)

These run concurrently on both `pinned` and `control`. Each line is a separate
ysql_bench stream, rate-limited with `-R` and restarted by `scripts/keep.sh` if the
client aborts. The SQL is in `scripts/sql/`, and `scripts/run.sh` launches everything.

- `upd`: `UPDATE hot SET v = v + 1, pad = md5(random()::text) WHERE k = random(1..1M)`.
  Three streams, one per source node, 12 clients and 1667/s each, so 5000/s per database.
  `hot` has 1M rows: `k int` hash primary key, `v bigint`, `pad text`, 12 tablets.
- `qins`: `INSERT INTO queue VALUES (nextval('qs'), repeat('y',100))` at 100/s.
  `queue` has an ascending key and 1 tablet.
- `qdel`: `DELETE FROM queue WHERE id IN (SELECT id FROM queue ORDER BY id LIMIT 100)`
  at up to 2/s, which is capacity for 200 rows/s.
- Probes on the source:
  - `point`: about 100/s across 3 streams, logged at 50%.
  - `range`: `count/sum WHERE yb_hash_code(k) in [h, h+655)`, about 1% of rows, every 5 s.
  - `scan`: full `count/sum` of `hot`, about every 20 min (Poisson), `statement_timeout` 20 min.
  - `qhead`: `SELECT id FROM queue ORDER BY id LIMIT 10` at 2/s.
- Probes on the DR target: `tpoint` 20/s, `trange` every 5 s, `tqhead` 2/s.

The 3 h local run and the pilot use a smaller version: 2000 updates/s on 20k rows,
200 inserts/s and 20 deletes/s of 10 rows each on the queue, and the same probe types.

## Files

### `metrics.csv.gz`, sampled every 60 s (30 s in the local runs)

Columns: `ts,cluster,node,namespace,table,metric,value`

| Field | Meaning |
|---|---|
| `cluster` | `src` or `tgt` (DR target). The pilot has no `tgt`. |
| `node` | `src-n1..3`, `tgt-n1..3` (scrubbed from private IPs). Local runs have no `node` column. |
| `namespace,table` | `pinned`/`control` and `hot`/`queue`. `-` for node-level and cluster-level rows. |
| `metric`, per table | tserver Prometheus counters and gauges, summed over the tablet replicas on that node: `rocksdb_current_version_sst_files_size` (bytes on disk), `rocksdb_current_version_sst_files_uncompressed_size`, `rocksdb_current_version_num_sst_files`, `rocksdb_compact_read_bytes`, `rocksdb_compact_write_bytes`, `rocksdb_flush_write_bytes`, `rocksdb_compaction_times_micros_sum/_count`, `rocksdb_number_db_seek/next`, `docdb_keys_found`, `docdb_obsolete_keys_found`, `docdb_obsolete_keys_found_past_cutoff`, `log_wal_size`. Counters are cumulative since process start. |
| `metric`, per node | from node_exporter `:9300`: `cpu_busy_sec` (all modes except idle and iowait, summed over CPUs, cumulative), `cpu_iowait_sec`, `disk_avail` / `disk_size` (bytes, `/mnt/d0`), `disk_write_bytes` / `disk_read_bytes` (cumulative, all nvme devices), `mem_avail`. Local runs have `cpu_ticks` (tserver utime+stime, 100 Hz). |
| `safe_time_lag_sec` | from `yb-admin get_xcluster_safe_time include_lag_and_skew` on the target, one row per namespace |
| `queue_depth` | rows waiting to be consumed: `last_value(qs) - min(queue.id)` |

To get a rate, diff a cumulative counter between samples. To get per-database disk use,
sum `rocksdb_current_version_sst_files_size` over nodes and tables. That total counts
RF3 replicas, so divide by 3 for per node.

### `latency_per_minute.csv.gz`

Columns: `minute_epoch,db,probe,cluster,n,failed,p50_ms,p90_ms,p99_ms,max_ms`

These are per-minute percentiles of service time for each read probe. They were
computed from ysql_bench `-l` per-transaction logs (about 600 MB raw, not included)
as `latency_us - schedule_lag_us`. The `scan` probe has about 3 samples per hour,
so most minutes have no row for it.

### `bench_progress.csv.gz`

Columns: `ts_epoch,stream,tps,lat_ms_incl_lag,stddev_ms,failed,sched_lag_ms,retried`

These are ysql_bench `-P 60` progress lines for every stream, including the write
streams (`upd.*`, `qins`, `qdel`). The service latency is
`lat_ms_incl_lag - sched_lag_ms`. A stream name is `<db>.<workload>[.<node index>]`.

### Other files

- `summary_1800.json`, `summary_3600.json`, `table_1800.txt`, `table_3600.txt`:
  pinned-vs-control rows binned at 30 min and 1 h, produced by `scripts/analyze.py`.
  Each row is labelled by the end of its bin.
- `pin_session.txt`: output of the pinning session. The re-read at 25 h failed with
  `Snapshot too old`, and its earliest allowed read time is exactly 24.0 h before the read.
- `manual_compaction.txt`: on-disk size and idle query times before and after
  `yb-admin compact_table` on both databases at the end of the run.
- `logs/src-*-pinlog.txt`: first `Compacting past the history retention pin` WARNING
  lines and the last `retaining for` INFO lines from each source tserver.
- `logs/restarts.txt`: client restarts from `keep.sh`. All 12 were the `control.scan`
  client exiting cleanly and being restarted.
- `scripts/`: the complete harness: `setup.sh`, `run.sh`, `keep.sh`, `collect.sh`,
  `guard.sh`, `compact.sh`, `analyze.py`, and `sql/`.

## Headline results (`run-30h-portal`)

| | pinned | control |
|---|---|---|
| Data on disk per source node at commit (h26) | 31.0 GB | 0.43 GB |
| Same, 4 h after commit | 30.7 GB (not reclaimed) | 0.42 GB |
| After manual `compact_table` | 0.06 GB | 0.06 GB |
| Growth while pinned | 1.24 GB/h per node, about 69 B per update | flat |
| Compaction output, whole run, all replicas | 544 GB | 164 GB |
| Full scan p50, h24 / h30 | 11.6 s / 13.8 s | 3.8 s / 3.6 s |
| 1% range p50, h24 | 83 ms | 31 ms |
| Queue head p50 / p99, h26 | 2091 / 3389 ms | 90 / 174 ms |
| Consumer throughput, h26 | 0.36 batches/s; backlog 3.54M rows | 2.0 batches/s |
| Point read p99 / update latency | 1.03 / 1.96 ms | 1.01 / 1.92 ms |
| xCluster safe-time lag | 1.08–1.25 s | 1.08–1.17 s |
| Source CPU, both DBs together | 35–42 of 96 cores, flat over 30 h | (shared) |
| Source disk used, max node | 219 GB, about 170 GB of it xCluster WAL (`cdc_wal_retention_time_secs=28800`) | (shared) |

## Caveats

- CPU is measured per node, so it cannot be split between the two databases.
- Single AZ, one write pattern. Disk growth scales with the update rate and the size of the changed columns.
- The 3 h local run's `metrics.csv` comes from RF1 clusters with one tablet per table.
- The pilot's `analyze.py` reported latency including schedule lag. Use `svc.py` or subtract the lag.
