#!/bin/bash
set -ex
. $(dirname $(readlink -f $0))/env.sh
cd $E
for ip in $SRC $TGT; do
  n=${ip##*.}
  $W/bin/yb-ctl create --data_dir $E/data-$n --binary_dir $BR --rf 1 --ip_start $n \
    --master_flags flagfile=$E/master.flags --tserver_flags flagfile=$E/tserver.flags
done
for ip in $SRC $TGT; do
  for i in $(seq 60); do $PSQL -h $ip -c 'select 1' >/dev/null 2>&1 && break; sleep 2; done
  for db in pinned control; do $PSQL -h $ip -c "CREATE DATABASE $db"; done
done
$ADMIN -master_addresses $SRC:7100 create_xcluster_checkpoint rg pinned,control automatic_ddl_mode || true
$ADMIN -master_addresses $SRC:7100 is_xcluster_bootstrap_required rg pinned,control || true
$ADMIN -master_addresses $SRC:7100 setup_xcluster_replication rg $TGT:7100
for db in pinned control; do $PSQL -h $SRC -d $db -f $E/sql/schema.sql; done
sleep 20
for db in pinned control; do $PSQL -h $TGT -d $db -c "select count(*) from hot"; done
$ADMIN -master_addresses $TGT:7100 get_xcluster_safe_time include_lag_and_skew
