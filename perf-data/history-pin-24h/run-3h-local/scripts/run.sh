#!/bin/bash
# Same workload on both DBs (xCluster DR to TGT); only "pinned" holds a pin from BASE to BASE+PIN_SEC.
. $(dirname $(readlink -f $0))/env.sh
OUT=$E/out; BASE=${BASE:-600}; PIN_SEC=${PIN_SEC:-9000}; POST=${POST:-2700}
TOTAL=$((BASE + PIN_SEC + POST))
cd $OUT
$E/collect.sh $OUT/metrics.csv & CPID=$!
pids=()
b="$BENCH -n -T $TOTAL -P 30 --progress-timestamp --max-tries=20"
for db in pinned control; do
  $b -h $SRC -f $E/sql/upd.sql   -c 8 -j 4 -R 2000 $db > $db.upd.txt 2>&1 & pids+=($!)
  $b -h $SRC -f $E/sql/qins.sql  -c 2 -j 2 -R 200  $db > $db.qins.txt 2>&1 & pids+=($!)
  $b -h $SRC -f $E/sql/qdel.sql  -c 1 -j 1 -R 20   $db > $db.qdel.txt 2>&1 & pids+=($!)
  $b -h $SRC -f $E/sql/point.sql -c 1 -j 1 -R 50 -l --log-prefix=$OUT/$db.point $db > $db.point.txt 2>&1 & pids+=($!)
  $b -h $SRC -f $E/sql/scan.sql  -c 1 -j 1 -R 1  -l --log-prefix=$OUT/$db.scan  $db > $db.scan.txt 2>&1 & pids+=($!)
  $b -h $SRC -f $E/sql/qhead.sql -c 1 -j 1 -R 10 -l --log-prefix=$OUT/$db.qhead $db > $db.qhead.txt 2>&1 & pids+=($!)
  $b -h $TGT -f $E/sql/qhead.sql -c 1 -j 1 -R 5  -l --log-prefix=$OUT/$db.tqhead $db > $db.tqhead.txt 2>&1 & pids+=($!)
done
echo "start $(date +%s)" > events.txt
sleep $BASE
echo "pin_open $(date +%s)" >> events.txt
( echo "SET yb_db_history_retention_pin_mode = 'all';"
  echo "BEGIN ISOLATION LEVEL REPEATABLE READ;"
  echo "SELECT pg_backend_pid(), now(), count(*) AS pin_read FROM hot;"
  sleep $PIN_SEC
  echo "SELECT now(), clock_timestamp(), count(*) AS pin_reread FROM hot;"
  echo "SELECT count(*) AS pin_reread_queue FROM queue;"
  echo "COMMIT;" ) | $BR/postgres/bin/ysqlsh -X -h $SRC -d pinned > pin_session.txt 2>&1
echo "pin_close $(date +%s)" >> events.txt
wait "${pids[@]}"
echo "end $(date +%s)" >> events.txt
kill $CPID
