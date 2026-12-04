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
# 幂等且整库重建（演示数据，无真实数据）。
# 权限模型：chinook 专用角色（secrets/chinook_password），拥有本库 11 张表，
#           用超级用户建库并指定 owner，再用 chinook 用户导入数据。
#           该角色无 CREATEDB / SUPERUSER，且不能读 Superset 元库。
# ============================================================
set -e
cd "$(dirname "$0")/../.."

CID=$(podman compose ps -q superset_db)
if [ -z "$CID" ]; then
  echo "superset_db 未运行，先 podman compose up -d"
  exit 1
fi

# 1) 超级用户建库并指定 owner（chinook 角色自身无 CREATEDB 权限）
MSYS_NO_PATHCONV=1 podman exec "$CID" sh -c \
  'PGPASSWORD="$(cat /run/secrets/pg_password)" psql -U superset -d postgres \
   -v ON_ERROR_STOP=1 -c "DROP DATABASE IF EXISTS chinook" \
   -c "CREATE DATABASE chinook OWNER chinook"' | tail -2

# 2) 以 chinook 用户导入数据（跳过上游脚本前 33 行的 DROP/CREATE/切库）
MSYS_NO_PATHCONV=1 podman cp demo/chinook/Chinook_PostgreSql.sql "$CID":/tmp/chinook.sql
MSYS_NO_PATHCONV=1 podman cp secrets/chinook_password "$CID":/tmp/chinook_pw
MSYS_NO_PATHCONV=1 podman exec "$CID" sh -c \
  'tail -n +34 /tmp/chinook.sql > /tmp/chinook-data.sql && \
   PGPASSWORD="$(cat /tmp/chinook_pw)" psql -U chinook -d chinook \
   -v ON_ERROR_STOP=1 -f /tmp/chinook-data.sql' | tail -3

echo "=== Chinook 重建完成（当前用户 / album / track 行数）==="
MSYS_NO_PATHCONV=1 podman exec "$CID" sh -c \
  'PGPASSWORD="$(cat /tmp/chinook_pw)" psql -U chinook -d chinook -t -c \
   "SELECT current_user, (SELECT count(*) FROM album) AS albums, (SELECT count(*) FROM track) AS tracks"'

# 3) 清理容器内临时密码文件
MSYS_NO_PATHCONV=1 podman exec "$CID" rm -f /tmp/chinook_pw /tmp/chinook.sql /tmp/chinook-data.sql
