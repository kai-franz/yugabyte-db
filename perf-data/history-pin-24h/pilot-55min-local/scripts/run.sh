#!/bin/bash
# Same workload on both DBs; only "pinned" gets a held pin from t=PIN_START to t=PIN_START+PIN_SEC.
E=$(dirname $(readlink -f $0)); OUT=$E/out
W=/net/dev-server-kfranz/share/code/yugabyte-db/.claude/worktrees/bridge-cse_011vo8aMaPFLnppne4PBRiTM
BENCH=$W/build/release-clang21-dynamic-ninja/postgres/bin/ysql_bench
PSQL=$W/bin/ysqlsh
TOTAL=${TOTAL:-3300}; PIN_START=${PIN_START:-180}; PIN_SEC=${PIN_SEC:-1800}
cd $OUT
$E/collect.sh $OUT/metrics.csv & CPID=$!
pids=()
for db in pinned control; do
  b="$BENCH -h 127.0.0.61 -n -T $TOTAL -P 30 --progress-timestamp --max-tries=20"
  $b -f $E/sql/upd.sql   -c 8 -j 4 -R 2000 $db > $OUT/$db.upd.txt 2>&1 & pids+=($!)
  $b -f $E/sql/qins.sql  -c 2 -j 2 -R 200  $db > $OUT/$db.qins.txt 2>&1 & pids+=($!)
  $b -f $E/sql/qdel.sql  -c 1 -j 1 -R 20   $db > $OUT/$db.qdel.txt 2>&1 & pids+=($!)
  $b -f $E/sql/point.sql -c 1 -j 1 -R 50 -l --log-prefix=$OUT/$db.point $db > $OUT/$db.point.txt 2>&1 & pids+=($!)
  $b -f $E/sql/scan.sql  -c 1 -j 1 -R 2  -l --log-prefix=$OUT/$db.scan  $db > $OUT/$db.scan.txt 2>&1 & pids+=($!)
  $b -f $E/sql/qhead.sql -c 1 -j 1 -R 20 -l --log-prefix=$OUT/$db.qhead $db > $OUT/$db.qhead.txt 2>&1 & pids+=($!)
done
START=$(date +%s); echo "start $START" > $OUT/events.txt
sleep $PIN_START
echo "pin_open $(date +%s)" >> $OUT/events.txt
( echo "SET yb_db_history_retention_pin_mode = 'all';"
  echo "BEGIN ISOLATION LEVEL REPEATABLE READ;"
  echo "SELECT count(*) AS pin_read FROM hot;"
  sleep $PIN_SEC
  echo "SELECT count(*) AS pin_reread FROM hot;"
  echo "COMMIT;" ) | $PSQL -h 127.0.0.61 -X -d pinned > $OUT/pin_session.txt 2>&1
echo "pin_close $(date +%s)" >> $OUT/events.txt
wait "${pids[@]}"
echo "end $(date +%s)" >> $OUT/events.txt
kill $CPID
