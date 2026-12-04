# patch/ 说明

本目录的文件在 **`docker build` 阶段**执行，不在容器运行时执行。

## 执行机制

`Dockerfile` 把脚本复制进镜像并立即运行：

```dockerfile
COPY patch/enable_duckdb.py /tmp/enable_duckdb.py
RUN python /tmp/enable_duckdb.py
```

## 副作用：改写镜像内源码

脚本会**直接改写镜像里的 Python 源文件**，不是运行期 monkeypatch：

- `enable_duckdb.py` 改写 `/app/superset/security/analytics_db_safety.py`，注释掉 duckdb 方言黑名单那一行，使 Superset 允许连接 duckdb 数据源。

因此：

| 项 | 说明 |
|---|---|
| 生效时机 | 只在构建镜像时执行一次；改了本目录文件必须 **重建镜像** 才生效 |
| 作用范围 | 固化在镜像层；所有基于该镜像启动的容器（app / init / mcp）都带上改动 |
| 回滚方式 | 删掉 Dockerfile 里对应的 `COPY` + `RUN` 后重建镜像（源文件来自官方基础镜像，不落地到宿主机） |
| 与 `docker/` 的区别 | `docker/` 是运行期配置（`superset_config.py` + `engine_patches.py`），每次进程启动加载、restart 即生效；本目录是构建期源码改写，必须 rebuild |

## 安全前提

解除 duckdb 黑名单等于放开 Superset 对 duckdb 文件读取函数（`read_parquet` 等）的默认拦截，等价于放开本地文件系统访问。仅适用于本机 / 内网可信环境，并需配合 `docs/duckdb.md` 的三层闸门（白名单 → 关总闸 → 上锁）收窄实际可读范围；生产 / 多租户环境不要启用。

依据：`superset/security/analytics_db_safety.py`（官方黑名单实现）、`Dockerfile`、`docs/duckdb.md`。
