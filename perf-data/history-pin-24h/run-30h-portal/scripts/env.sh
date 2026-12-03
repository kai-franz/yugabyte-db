RIG=/home/yugabyte/pin24/rig; OUT=/home/yugabyte/pin24/out
SRC_NODES="src-n1 src-n2 src-n3"; SRC1=src-n1
TGT_NODES="tgt-n1 tgt-n2 tgt-n3"
SRC_MASTERS=src-n1:7100,src-n2:7100,src-n3:7100
TGT_MASTERS=tgt-n1:7100,tgt-n2:7100,tgt-n3:7100
B=/home/yugabyte/tserver; BENCH=$B/postgres/bin/ysql_bench; ADMIN=$B/bin/yb-admin
PSQL="$B/bin/ysqlsh -X -U yugabyte"
BASE=3600; PIN_SEC=90000; POST=14400
[ -f $RIG/START ] && START=$(cat $RIG/START) && END=$((START + BASE + PIN_SEC + POST))
[ -f $RIG/END_OVERRIDE ] && END=$(cat $RIG/END_OVERRIDE)
