#!/bin/bash
set -x
. $(dirname $(readlink -f $0))/env.sh
for h in $SRC1 tgt-n1; do for db in pinned control; do $PSQL -h $h -c "CREATE DATABASE $db"; done; done
$ADMIN -master_addresses $SRC_MASTERS create_xcluster_checkpoint rg pinned,control automatic_ddl_mode
$ADMIN -master_addresses $SRC_MASTERS is_xcluster_bootstrap_required rg pinned,control
$ADMIN -master_addresses $SRC_MASTERS setup_xcluster_replication rg $TGT_MASTERS
for db in pinned control; do $PSQL -h $SRC1 -d $db -v ON_ERROR_STOP=1 -f $RIG/sql/schema.sql; done
for db in pinned control; do
  for c in 0 1 2 3 4 5 6 7 8 9; do
    $PSQL -h $SRC1 -d $db -c "INSERT INTO hot SELECT g, 0, md5(g::text) FROM generate_series($((c*100000+1)), $(((c+1)*100000))) g" &
  done; wait
done
sleep 30
for h in $SRC1 tgt-n1; do for db in pinned control; do $PSQL -h $h -d $db -Atc "select '$h $db', count(*) from hot"; done; done
$ADMIN -master_addresses $TGT_MASTERS get_xcluster_safe_time include_lag_and_skew
