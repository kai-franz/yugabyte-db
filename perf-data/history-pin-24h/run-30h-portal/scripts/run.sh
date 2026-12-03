#!/bin/bash
# 30 h: 1 h baseline, pin held 25 h in "pinned" (cap 24 h), 4 h after release.
. $(dirname $(readlink -f $0))/env.sh
mkdir -p $OUT; cd $OUT
echo "start $(date +%s)" >> events.txt
setsid $RIG/collect.sh > collect.log 2>&1 < /dev/null &
setsid $RIG/guard.sh > guard.out 2>&1 < /dev/null &
set -- $SRC_NODES; S=($@); set -- $TGT_NODES; T=($@)
for db in pinned control; do
  for i in 0 1 2; do
    setsid $RIG/keep.sh $db.upd.$i ${S[$i]} $db upd.sql 12 1667 < /dev/null > /dev/null 2>&1 &
    setsid $RIG/keep.sh $db.point.$i ${S[$i]} $db point.sql 1 34 -l --sampling-rate=0.5 --log-prefix=$OUT/$db.point.$i < /dev/null > /dev/null 2>&1 &
  done
  setsid $RIG/keep.sh $db.qins ${S[0]} $db qins.sql 2 100 < /dev/null > /dev/null 2>&1 &
  setsid $RIG/keep.sh $db.qdel ${S[1]} $db qdel.sql 1 2 < /dev/null > /dev/null 2>&1 &
  setsid $RIG/keep.sh $db.qhead ${S[2]} $db qhead.sql 1 2 -l --log-prefix=$OUT/$db.qhead < /dev/null > /dev/null 2>&1 &
  setsid $RIG/keep.sh $db.range ${S[0]} $db range.sql 1 0.2 -l --log-prefix=$OUT/$db.range < /dev/null > /dev/null 2>&1 &
  PGOPTIONS="-c statement_timeout=1200000" setsid $RIG/keep.sh $db.scan ${S[1]} $db scan.sql 1 0.000833 -l --log-prefix=$OUT/$db.scan < /dev/null > /dev/null 2>&1 &
  setsid $RIG/keep.sh $db.tpoint ${T[0]} $db point.sql 1 20 -l --log-prefix=$OUT/$db.tpoint < /dev/null > /dev/null 2>&1 &
  setsid $RIG/keep.sh $db.trange ${T[1]} $db range.sql 1 0.2 -l --log-prefix=$OUT/$db.trange < /dev/null > /dev/null 2>&1 &
  setsid $RIG/keep.sh $db.tqhead ${T[2]} $db qhead.sql 1 2 -l --log-prefix=$OUT/$db.tqhead < /dev/null > /dev/null 2>&1 &
done
sleep $BASE
echo "pin_open $(date +%s)" >> events.txt
( echo "SET yb_db_history_retention_pin_mode = 'all';"
  echo "BEGIN ISOLATION LEVEL REPEATABLE READ;"
  echo "SELECT pg_backend_pid(), inet_server_addr(), now(), count(*) AS pin_read FROM hot;"
  sleep $PIN_SEC
  echo "SELECT now(), clock_timestamp(), count(*) AS pin_reread FROM hot;"
  echo "COMMIT;" ) | $PSQL -h $SRC1 -d pinned > pin_session.txt 2>&1
echo "pin_close $(date +%s)" >> events.txt
while [ $(date +%s) -lt $END ]; do sleep 60; done
sleep 30; echo "end $(date +%s)" >> events.txt
