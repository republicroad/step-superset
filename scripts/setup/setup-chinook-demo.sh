#!/bin/bash
# ============================================================
# 重建 Chinook 演示数据库（PostgreSQL 数据源样板）
#
# 数据源：lerocha/chinook-database v1.4.5
#   ChinookDatabase/DataSources/Chinook_PostgreSql.sql（已存 demo/chinook/）
# License：见上游仓库 LICENSE.md
#
# 用法（仓库根目录）：
#   bash scripts/setup/setup-chinook-demo.sh
#
# 幂等：SQL 脚本自带 DROP DATABASE IF EXISTS chinook；
#       重复执行会整库重建（演示数据，无真实数据）。
# 密码：从 PG 容器 /run/secrets/pg_password 读取，不出现在命令行。
# ============================================================
set -e
cd "$(dirname "$0")/../.."

CID=$(podman compose ps -q superset_db)
if [ -z "$CID" ]; then
  echo "superset_db 未运行，先 podman compose up -d"
  exit 1
fi

MSYS_NO_PATHCONV=1 podman cp demo/chinook/Chinook_PostgreSql.sql "$CID":/tmp/chinook.sql
MSYS_NO_PATHCONV=1 podman exec "$CID" sh -c \
  'PGPASSWORD="$(cat /run/secrets/pg_password)" psql -U superset -d postgres \
   -v ON_ERROR_STOP=1 -f /tmp/chinook.sql' | tail -3

echo "=== Chinook 重建完成（album / track 行数）==="
MSYS_NO_PATHCONV=1 podman exec "$CID" sh -c \
  'PGPASSWORD="$(cat /run/secrets/pg_password)" psql -U superset -d chinook -t -c \
   "SELECT (SELECT count(*) FROM album) AS albums, (SELECT count(*) FROM track) AS tracks"'
