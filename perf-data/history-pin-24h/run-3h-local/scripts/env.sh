E=/share/pinexp-1201
W=/net/dev-server-kfranz/share/code/yugabyte-db/.claude/worktrees/bridge-cse_011vo8aMaPFLnppne4PBRiTM
BR=/net/dev-server-kfranz/share/code/yugabyte-db/.claude/worktrees/bridge-cse_011vo8aMaPFLnppne4PBRiTM/build/release-clang21-dynamic-ninja
SRC=127.0.0.121; TGT=127.0.0.122
BENCH=$BR/postgres/bin/ysql_bench
PSQL="$BR/postgres/bin/ysqlsh -X -v ON_ERROR_STOP=1"
ADMIN=$BR/bin/yb-admin
