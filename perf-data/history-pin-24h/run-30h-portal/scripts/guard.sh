#!/bin/bash
. $(dirname $(readlink -f $0))/env.sh
while [ $(date +%s) -lt $((END + 7200)) ]; do
  for ip in $SRC_NODES $TGT_NODES; do
    read a s < <(curl -s --max-time 20 http://$ip:9300/metrics | awk '/^node_filesystem_avail_bytes/ && /mountpoint="\/mnt\/d0"/ {a=$NF} /^node_filesystem_size_bytes/ && /mountpoint="\/mnt\/d0"/ {s=$NF} END {print a, s}')
    if [ -n "$s" ] && [ "$s" != "0" ] && awk -v a=$a -v s=$s 'BEGIN{exit !(a/s < 0.15)}'; then
      echo "$(date +%s) DISK_GUARD $ip avail=$a size=$s -> stopping writers" >> $OUT/guard.log
      touch $OUT/STOPPED_BY_GUARD; pkill -f "ysql_bench.*(upd|qins).sql"; echo $(date +%s) > $RIG/END_OVERRIDE
    fi
  done
  sleep 120
done
