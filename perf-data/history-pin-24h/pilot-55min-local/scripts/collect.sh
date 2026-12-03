#!/bin/bash
# Every 30s: per (namespace, table) sums of DocDB metrics from the tserver.
OUT=$1
echo "ts,namespace,table,metric,value" > $OUT
while true; do
  ts=$(date +%s)
  curl -s http://127.0.0.61:9000/prometheus-metrics | awk -v ts=$ts '
    /table_name="(hot|queue)"/ && /namespace_name="(pinned|control)"/ {
      split($0, a, "{"); m = a[1];
      if (m !~ /^(rocksdb_current_version_sst_files_size|rocksdb_current_version_sst_files_uncompressed_size|rocksdb_current_version_num_sst_files|rocksdb_compact_read_bytes|rocksdb_compact_write_bytes|rocksdb_flush_write_bytes|rocksdb_compaction_key_drop_obsolete|rocksdb_compaction_times_micros_count|rocksdb_number_db_seek|rocksdb_number_db_next|docdb_keys_found|docdb_obsolete_keys_found|docdb_obsolete_keys_found_past_cutoff)$/) next;
      match($0, /table_name="[a-z]+"/); t = substr($0, RSTART+12, RLENGTH-13);
      match($0, /namespace_name="[a-z]+"/); n = substr($0, RSTART+16, RLENGTH-17);
      s[n "," t "," m] += $(NF-1);
    }
    END { for (k in s) printf "%s,%s,%.0f\n", ts, k, s[k] }' >> $OUT
  sleep 30
done
