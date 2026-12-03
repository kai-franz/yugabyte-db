#!/bin/bash
# Every 60 s: per-table DocDB/RocksDB metrics (src+tgt), node CPU/disk (node_exporter :9300),
# xCluster safe-time lag, queue depth. Rows: ts,cluster,node,namespace,table,metric,value
. $(dirname $(readlink -f $0))/env.sh
F=$OUT/metrics.csv; [ -f $F ] || echo "ts,cluster,node,namespace,table,metric,value" > $F
while [ $(date +%s) -lt $((END + 7200)) ]; do
  ts=$(date +%s)
  for c in src tgt; do
    nodes=$([ $c = src ] && echo $SRC_NODES || echo $TGT_NODES)
    for ip in $nodes; do
      curl -s --max-time 20 http://$ip:9000/prometheus-metrics | awk -v ts=$ts -v c=$c -v ip=$ip '
        /table_name="(hot|queue)"/ && /namespace_name="(pinned|control)"/ {
          split($0, a, "{"); m = a[1];
          if (m !~ /^(rocksdb_current_version_sst_files_size|rocksdb_current_version_sst_files_uncompressed_size|rocksdb_current_version_num_sst_files|rocksdb_compact_read_bytes|rocksdb_compact_write_bytes|rocksdb_flush_write_bytes|rocksdb_compaction_times_micros_sum|rocksdb_compaction_times_micros_count|rocksdb_number_db_seek|rocksdb_number_db_next|docdb_keys_found|docdb_obsolete_keys_found|docdb_obsolete_keys_found_past_cutoff|log_wal_size)$/) next;
          match($0, /table_name="[a-z]+"/); t = substr($0, RSTART+12, RLENGTH-13);
          match($0, /namespace_name="[a-z]+"/); n = substr($0, RSTART+16, RLENGTH-17);
          s[n "," t "," m] += $(NF-1);
        }
        END { for (k in s) printf "%s,%s,%s,%s,%.0f\n", ts, c, ip, k, s[k] }' >> $F
      curl -s --max-time 20 http://$ip:9300/metrics | awk -v ts=$ts -v c=$c -v ip=$ip '
        /^node_cpu_seconds_total/ && !/mode="idle"/ && !/mode="iowait"/ { busy += $NF }
        /^node_cpu_seconds_total/ && /mode="iowait"/ { iow += $NF }
        /^node_filesystem_avail_bytes/ && /mountpoint="\/mnt\/d0"/ { avail = $NF }
        /^node_filesystem_size_bytes/ && /mountpoint="\/mnt\/d0"/ { size = $NF }
        /^node_disk_written_bytes_total/ && /device="nvme/ { wr += $NF }
        /^node_disk_read_bytes_total/ && /device="nvme/ { rd += $NF }
        /^node_memory_MemAvailable_bytes/ { mem = $NF }
        END { printf "%s,%s,%s,-,-,cpu_busy_sec,%.0f\n%s,%s,%s,-,-,cpu_iowait_sec,%.0f\n%s,%s,%s,-,-,disk_avail,%.0f\n%s,%s,%s,-,-,disk_size,%.0f\n%s,%s,%s,-,-,disk_write_bytes,%.0f\n%s,%s,%s,-,-,disk_read_bytes,%.0f\n%s,%s,%s,-,-,mem_avail,%.0f\n", ts,c,ip,busy, ts,c,ip,iow, ts,c,ip,avail, ts,c,ip,size, ts,c,ip,wr, ts,c,ip,rd, ts,c,ip,mem }' >> $F
    done
  done
  $ADMIN -master_addresses $TGT_MASTERS get_xcluster_safe_time include_lag_and_skew 2>/dev/null | python3 -c '
import json,sys
for r in json.load(sys.stdin): print("%s,tgt,-,%s,-,safe_time_lag_sec,%s" % (sys.argv[1], r["namespace_name"], r["safe_time_lag_sec"]))' $ts >> $F 2>/dev/null
  for db in pinned control; do
    v=$(PGOPTIONS="-c statement_timeout=30000" $PSQL -h $SRC1 -d $db -Atc "SELECT (SELECT last_value FROM qs) - coalesce((SELECT min(id) FROM queue), (SELECT last_value FROM qs))" 2>/dev/null)
    [ -n "$v" ] && echo "$ts,src,-,$db,queue,queue_depth,$v" >> $F
  done
  sleep 60
done
