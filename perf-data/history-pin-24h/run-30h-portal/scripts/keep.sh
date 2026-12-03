#!/bin/bash
# keep.sh <name> <host> <db> <sqlfile> <clients> <rate> [extra ysql_bench args...]
. $(dirname $(readlink -f $0))/env.sh
name=$1 host=$2 db=$3 sql=$4 c=$5 r=$6; shift 6
j=$(( c < 4 ? c : 4 )); n=0
while [ $(date +%s) -lt $END ]; do
  if [ -f $OUT/STOPPED_BY_GUARD ] && { [ $sql = upd.sql ] || [ $sql = qins.sql ]; }; then break; fi
  rem=$(( END - $(date +%s) )); [ $rem -lt 5 ] && break
  echo "$(date +%s) start#$n rem=$rem" >> $OUT/$name.restarts
  $BENCH -h $host -n -T $rem -P 60 --progress-timestamp --max-tries=50 -f $RIG/sql/$sql -c $c -j $j -R $r "$@" $db >> $OUT/$name.txt 2>&1
  echo "$(date +%s) exit#$n rc=$?" >> $OUT/$name.restarts; n=$((n+1)); sleep 5
done
