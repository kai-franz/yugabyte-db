#!/bin/bash
# Every 30s: per (cluster, namespace, table) DocDB metric sums, tserver CPU, xCluster safe-time lag.
. $(dirname $(readlink -f $0))/env.sh
OUT=$1
echo "ts,cluster,namespace,table,metric,value" > $OUT
while true; do
  ts=$(date +%s)
  for ip in $SRC $TGT; do
    c=$([ $ip = $SRC ] && echo src || echo tgt)
    curl -s --max-time 10 http://$ip:9000/prometheus-metrics | awk -v ts=$ts -v c=$c '
      /table_name="(hot|queue)"/ && /namespace_name="(pinned|control)"/ {
        split($0, a, "{"); m = a[1];
        if (m !~ /^(rocksdb_current_version_sst_files_size|rocksdb_current_version_sst_files_uncompressed_size|rocksdb_current_version_num_sst_files|rocksdb_compact_read_bytes|rocksdb_compact_write_bytes|rocksdb_flush_write_bytes|rocksdb_compaction_key_drop_obsolete|rocksdb_compaction_key_drop_new_entry|rocksdb_compaction_times_micros_count|rocksdb_compaction_times_micros_sum|rocksdb_number_db_seek|rocksdb_number_db_next|docdb_keys_found|docdb_obsolete_keys_found|docdb_obsolete_keys_found_past_cutoff)$/) next;
        match($0, /table_name="[a-z]+"/); t = substr($0, RSTART+12, RLENGTH-13);
        match($0, /namespace_name="[a-z]+"/); n = substr($0, RSTART+16, RLENGTH-17);
        s[n "," t "," m] += $(NF-1);
      }
      END { for (k in s) printf "%s,%s,%s,%.0f\n", ts, c, k, s[k] }' >> $OUT
    pid=$(pgrep -f "yb-tserver.*rpc_bind_addresses $ip" | head -1)
    [ -n "$pid" ] && awk -v ts=$ts -v c=$c '{printf "%s,%s,-,-,cpu_ticks,%d\n", ts, c, $14+$15}' /proc/$pid/stat >> $OUT
  done
  $ADMIN -master_addresses $TGT:7100 get_xcluster_safe_time include_lag_and_skew 2>/dev/null | python3 -c '
import json,sys
for r in json.load(sys.stdin): print("%s,tgt,%s,-,safe_time_lag_sec,%s" % (sys.argv[1], r["namespace_name"], r["safe_time_lag_sec"]))' $ts >> $OUT
  sleep 30
done
