#!/bin/sh
# ============================================================
# Chinook 演示库自动初始化（one-shot 容器内执行）
#
# 幂等：chinook 库已存在则直接跳过；不存在才建角色 + 建库 + 导数据。
# 通过 -h superset_db 连接，不需要在 PG 容器内跑脚本。
# 密码从 /run/secrets/ 读，不打印、不进命令行参数。
# ============================================================
set -e

PG="PGPASSWORD=$(cat /run/secrets/pg_password)"
SUPER="psql -h superset_db -U superset -d postgres -v ON_ERROR_STOP=1"

# 等 PG ready（最多 30 次，每次 1 秒）
i=0
until eval "$PG psql -h superset_db -U superset -d postgres -tAc 'SELECT 1'" >/dev/null 2>&1; do
  i=$((i + 1))
  [ "$i" -ge 30 ] && { echo "等待 superset_db 超时"; exit 1; }
  sleep 1
done

# 库已存在 → 跳过（重启栈不会重建演示数据）
if eval "$PG psql -h superset_db -U superset -d postgres -tAc \
  \"SELECT 1 FROM pg_database WHERE datname='chinook'\"" | grep -q 1; then
  echo "chinook 库已存在，跳过初始化"
  exit 0
fi

# 1) 专用角色（不存在才建，密码从 secret 读，不回显）
CHPW="$(cat /run/secrets/chinook_password)"
eval "$PG psql -h superset_db -U superset -d postgres -v ON_ERROR_STOP=1" <<SQL
DO \$\$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'chinook') THEN
    CREATE ROLE chinook LOGIN PASSWORD '${CHPW}';
  END IF;
END
\$\$;
SQL

# 2) 建库并指定 owner（chinook 角色无 CREATEDB 权限，由超级用户建）
eval "$PG psql -h superset_db -U superset -d postgres -v ON_ERROR_STOP=1 \
  -c 'CREATE DATABASE chinook OWNER chinook'"

# 3) 以 chinook 用户导入数据（跳过上游脚本前 33 行的 DROP/CREATE/切库）
tail -n +34 /demo/Chinook_PostgreSql.sql > /tmp/chinook-data.sql
PGPASSWORD="$CHPW" psql -h superset_db -U chinook -d chinook \
  -v ON_ERROR_STOP=1 -f /tmp/chinook-data.sql | tail -3
rm -f /tmp/chinook-data.sql

echo "chinook 自动初始化完成（库/角色/11 张表）"
