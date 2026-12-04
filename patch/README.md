# patch/ 说明

## 当前状态：已退役（构建期源码改写不再使用）

`enable_duckdb.py` 曾用于**构建期**改写镜像内源码（注释掉 `analytics_db_safety.py` 的 duckdb 方言黑名单行）。该做法已从 `Dockerfile` 移除，文件仅作历史参考 / 回退备用。

现行方案是**运行期 monkeypatch**：`docker/engine_patches.py` 的 `_unblock_duckdb()` 在每次 Superset 进程启动时从 `BLOCKLIST` 中移除 duckdb 正则——改 `docker/` 文件 + restart 即生效，无需重建镜像，也不改写任何镜像内源码。详见 `docs/duckdb.md`。

## 若需要回退到构建期方案

在 `Dockerfile` 恢复以下两行后重建镜像：

```dockerfile
COPY patch/enable_duckdb.py /tmp/enable_duckdb.py
RUN python /tmp/enable_duckdb.py
```

## 两者的本质区别（供取舍）

| 维度 | 构建期改源码（本目录，已退役） | 运行期 monkeypatch（现行） |
|---|---|---|
| 执行时机 | `docker build` 的 `RUN` 阶段 | 每次 Superset 进程启动（`superset_config.py` → `apply()`） |
| 是否改镜像文件 | 是，改写 `site-packages` 中的 `.py` | 否，只改内存中的模块级集合 |
| 生效方式 | 必须 rebuild 镜像 | restart 容器即生效 |
| 安全性 | 相同——都是主动解除官方保护，依赖三层闸门收窄实际可读范围 | 同左 |

## 安全前提（两种方案共同）

解除 duckdb 黑名单等于放开 Superset 对 duckdb 文件读取函数（`read_parquet` 等）的默认拦截，等价于放开本地文件系统访问。仅适用于本机 / 内网可信环境，并需配合三层闸门（白名单 → 关总闸 → 上锁）；生产 / 多租户环境不要解除。

依据：`superset/security/analytics_db_safety.py`（官方黑名单实现）、`Dockerfile`、`docker/engine_patches.py`、`docs/duckdb.md`。
