# ============================================================
# 在 Superset 中创建 Chinook PostgreSQL 演示连接（幂等）
#
# 用法（容器内执行）：
#   podman exec -i step-superset-app python - < scripts/setup/setup-chinook-connection.py
#
# 凭据：admin 密码读 /app/.env；PG 密码读 /run/secrets/pg_password
#       （均不出现在脚本里）
# 幂等：按 database_name 查找，存在则更新 URI，不存在则创建
# ============================================================
import json
import os
import sys
import urllib.request

BASE = os.environ.get("SUPERSET_BASE_URL", "http://localhost:8088")
DB_NAME = "Chinook (PostgreSQL demo)"

def load_env():
    env = {}
    for p in ("/app/.env", os.path.join(os.getcwd(), ".env")):
        if os.path.isfile(p):
            with open(p, encoding="utf-8") as f:
                for line in f:
                    s = line.strip()
                    if s and not s.startswith("#") and "=" in s:
                        k, v = s.split("=", 1)
                        env.setdefault(k.strip(), v.strip())
            break
    return env

env = load_env()
admin = env.get("ADMIN_USERNAME", "admin")
pw = env.get("ADMIN_PASSWORD", "")
if not pw:
    print("缺少 ADMIN_PASSWORD")
    sys.exit(1)
pg_pw = open("/run/secrets/chinook_password", encoding="utf-8").read().strip()
uri = f"postgresql+psycopg2://chinook:{pg_pw}@superset_db:5432/chinook"

import http.cookiejar as cj

def req(url, data=None, headers=None, method="GET"):
    r = urllib.request.Request(url, data=json.dumps(data).encode() if data else None,
                               headers={"Content-Type": "application/json", **(headers or {})},
                               method=method)
    try:
        resp = opener.open(r, timeout=120)
        return resp.status, json.loads(resp.read().decode())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read().decode())

opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(cj.CookieJar()))
resp = urllib.request.urlopen(urllib.request.Request(
    f"{BASE}/api/v1/security/login",
    data=json.dumps({"username": admin, "password": pw, "provider": "db", "refresh": True}).encode(),
    headers={"Content-Type": "application/json"}, method="POST"), timeout=30)
token = json.loads(resp.read().decode())["access_token"]
auth = {"Authorization": f"Bearer {token}"}
csrf = json.loads(opener.open(urllib.request.Request(
    f"{BASE}/api/v1/security/csrf_token/", headers=auth), timeout=30).read().decode())["result"]
h = {**auth, "X-CSRF-Token": csrf, "Referer": BASE}

code, body = req(f"{BASE}/api/v1/database/?q=(page_size:100)", headers=auth)
existing = next((d for d in body["result"] if d["database_name"] == DB_NAME), None)
payload = {
    "database_name": DB_NAME,
    "sqlalchemy_uri": uri,
    "configuration_method": "sqlalchemy_form",
    "expose_in_sqllab": True,
}
if existing:
    code, body = req(f"{BASE}/api/v1/database/{existing['id']}", data=payload, headers=h, method="PUT")
    print("更新:", DB_NAME, "id", existing["id"], "http", code)
else:
    code, body = req(f"{BASE}/api/v1/database/", data=payload, headers=h, method="POST")
    print("创建:", DB_NAME, "id", body.get("id"), "http", code)
if code not in (200, 201):
    print(str(body)[:300])
    sys.exit(1)

db_id = existing["id"] if existing else body["id"]

# 2) 自动把 chinook 的 11 张表注册为物理数据集（图表可选，幂等）
import uuid
code, body = req(f"{BASE}/api/v1/sqllab/execute/", headers=h, data={
    "database_id": db_id,
    "sql": "SELECT tablename FROM pg_tables WHERE schemaname = 'public' ORDER BY tablename",
    "client_id": uuid.uuid4().hex[:10],
    "runAsync": False, "schema": "public", "catalog": None,
}, method="POST")
tables = [row["tablename"] for row in (body.get("data") or [])] if code == 200 else []
if not tables:
    print("警告：未能列举 chinook 表，跳过数据集注册", str(body)[:150])
    sys.exit(0)

code, body = req(f"{BASE}/api/v1/dataset/?q=(page_size:100)", headers=auth)
existing_ds = {
    (d.get("database", {}).get("id"), d.get("schema"), d.get("table_name"))
    for d in body.get("result", [])
}
created = 0
for table in tables:
    if (db_id, "public", table) in existing_ds:
        continue
    code, body = req(f"{BASE}/api/v1/dataset/", headers=h, data={
        "database": db_id, "table_name": table, "schema": "public",
    }, method="POST")
    if code == 201:
        created += 1
    else:
        print(f"  数据集创建失败 {table}: {code} {str(body)[:100]}")
print(f"数据集：新建 {created} 张，已存在 {len(tables) - created} 张（共 {len(tables)} 张表）")
