#!/bin/bash
. $(dirname $(readlink -f $0))/env.sh
cd $OUT
sst() { for ip in $SRC_NODES; do curl -s http://$ip:9000/prometheus-metrics; done | awk '/^rocksdb_current_version_sst_files_size/ && /table_name="(hot|queue)"/ && /namespace_name="(pinned|control)"/ {match($0,/table_name="[a-z]+"/);t=substr($0,RSTART+12,RLENGTH-13);match($0,/namespace_name="[a-z]+"/);n=substr($0,RSTART+16,RLENGTH-17);s[n"."t]+=$(NF-1)} END{for(k in s) printf "%s=%.2fGB ",k,s[k]/1e9; print ""}'; }
probe() { for db in pinned control; do
  for q in "SELECT count(*), sum(v) FROM hot" "SELECT count(*), sum(v) FROM hot WHERE yb_hash_code(k) >= 30000 AND yb_hash_code(k) < 30655" "SELECT id FROM queue ORDER BY id LIMIT 10"; do
    echo -n "$db [$q]: "; for i in 1 2 3; do $PSQL -h $SRC1 -d $db -c '\timing on' -c "$q" | grep Time | awk '{printf "%s ", $2}'; done; echo; done; done; }
{ echo "== $(date -u +%T) before (idle, $(pgrep -fc ysql_bench) bench left)"; sst; probe
  echo "compact start $(date +%s)" >> events.txt
  for db in pinned control; do for t in hot queue; do s=$(date +%s); $ADMIN -master_addresses $SRC_MASTERS compact_table ysql.$db $t 3600 2>&1 | tail -1; echo "  took $(( $(date +%s) - s ))s"; done; done
  echo "compact end $(date +%s)" >> events.txt
  sleep 30; echo "== $(date -u +%T) after"; sst; probe; } 2>&1 | tee manual_compaction.txt
