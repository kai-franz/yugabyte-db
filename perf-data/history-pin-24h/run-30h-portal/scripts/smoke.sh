#!/bin/bash
. $(dirname $(readlink -f $0))/env.sh
D=/home/yugabyte/pin24/smoke; rm -rf $D; mkdir -p $D; cd $D
cpu() { for ip in $SRC_NODES $TGT_NODES; do curl -s http://$ip:9300/metrics | awk -v ip=$ip '/^node_cpu_seconds_total/ && !/idle/ {b+=$NF} /^node_cpu_seconds_total/ {t+=$NF} END {print ip, b, t}'; done; }
for db in pinned control; do
  for h in $SRC_NODES; do $BENCH -h $h -n -T 120 -P 60 -f $RIG/sql/upd.sql -c 12 -j 4 -R 1667 --max-tries=50 $db > upd.$db.$h.txt 2>&1 & done
  $BENCH -h $SRC1 -n -T 120 -f $RIG/sql/range.sql -c 1 -R 0.5 $db > range.$db.txt 2>&1 &
  $BENCH -h $SRC1 -n -T 120 -f $RIG/sql/qins.sql -c 2 -R 100 $db > qins.$db.txt 2>&1 &
  $BENCH -h $SRC1 -n -T 120 -f $RIG/sql/point.sql -c 1 -R 34 $db > point.$db.txt 2>&1 &
done
sleep 50; cpu > cpu1; sleep 40; cpu > cpu2; wait
paste cpu1 cpu2 | awk '{printf "%s busy %.1f%%\n", $1, 100*($5-$2)/($6-$3)}'
for f in upd.*.txt range.*.txt qins.*.txt point.*.txt; do echo "$f: $(grep -E '^tps' $f | head -1 | cut -c1-30) | $(grep 'latency average' $f) | $(grep -c -i error $f) errs"; done
