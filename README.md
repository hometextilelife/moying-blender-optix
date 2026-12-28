# Moying Blender 5.2.6 Cycles OPTIX — Runpod 预烘焙 Pod 模板

用于消除每次开新 Runpod GPU Pod 后重复下载 350MB Blender、装系统依赖与处理 `cuda-13.2/compat` 冲突所浪费的 **5–10 分钟开机烧卡时间**，开机 30 秒直接进入 4 进程 OPTIX 渲染。

## 为什么这套镜像更快更省钱
- **零 PyTorch 冗余**：基于固定标签 `nvidia/cuda:12.4.1-runtime-ubuntu22.04`（规避 `cu1320`/570 驱动冲突），拉取体积远小于 `runpod/pytorch`。
- **运行时脱离 `/workspace` 挂载点**：Blender 5.2.6 预烘焙在 `/opt/blender/blender`，不会被持久盘覆盖，开箱直接被 `cycles-runpod-dispatch` 的 `run_on_pod.sh` 自动命中。
- **内置预算安全兜底**：支持运行时传入 `MOYING_MAX_RUNTIME_SEC`，到期自动停掉 Blender 进程。

## 1. 构建并推送镜像（`linux/amd64`）

### 方式 A（推荐，Apple Silicon Mac 零模拟摩擦）：GitHub Actions 原生 `ubuntu-latest` 构建并直推 GHCR
- 本机若为 Apple Silicon（`aarch64` Colima 且未开 Rosetta/x86_64 模拟），本地执行 `--platform=linux/amd64` 会遇到 `exec /bin/sh: exec format error`；
- 将本目录推送到任意 GitHub 仓库并将 [github-actions-build-ghcr.yml](file://./github-actions-build-ghcr.yml) 放入 `.github/workflows/`，即可在原生 `x86_64` 云机构建、自动在容器内跑通 `verify_workload.py` 并免手工配置密码直推 `ghcr.io/<你的账号>/moying-blender-optix:blender-5.2.6-optix-v1`（设为 Public 包后 Runpod 免密拉取）。

### 方式 B（具备 `x86_64` Docker / Rosetta 模拟环境时本机构建）
```bash
# 若使用 Colima 在 Apple Silicon 本地构建 x86_64 镜像，需单独起一个 x86_64 profile：
#   colima start --profile amd64 --arch x86_64 --cpu 4 --memory 8
#   docker context use colima-amd64
cd .
DOCKER_NAMESPACE=<你的 Docker Hub 用户名或 ghcr.io/账号> PUSH=1 ./build_and_push.sh
```

> 若使用私有仓库，请先在 Runpod 控制台添加 Container Registry 凭据（或在 MCP 调用 `create-registry`）。

## 2. Runpod Template 推荐参数

| 配置项 | 推荐值 | 状态 |
| :--- | :--- | :--- |
| **Container Image** | `<你的命名空间>/moying-blender-optix:blender-5.2.6-optix-v1` | 构建推送后填入 |
| **Container Disk** | `20 GB`（存放镜像与 `/tmp` 本地分片暂存） | 建议值 |
| **Volume Disk** | `40 GB`，挂载 `/workspace`（存放上传 `.tar.gz` 与输出 `out_fast_return.tar`） | 建议值 |
| **Expose Ports** | `22/tcp`（SSH），`8888/http`（仅在传入 `JUPYTER_PASSWORD` 时启动认证 JupyterLab） | 已验证配置 |
| **Min CUDA Version** | `12.8`（创建 Pod 时务必固定） | 必填 |
| **推荐 GPU** | **NVIDIA GeForce RTX 4090 (24GB)** 或 **NVIDIA L40S (48GB)**（优先支持逐帧断点续跑的 Community / Spot） | 经验优选 |
| **Environment Variables** | `PYTHONHASHSEED=0`、`MOYING_STRICT_ASSETS=1`；按需传 `PUBLIC_KEY`、`JUPYTER_PASSWORD`、`MOYING_MAX_RUNTIME_SEC=5400` | 绝不将 API Key 写死进镜像 |

## 3. 端到端一键渲染使用方式

拿到注册好的 `TEMPLATE_ID` 后，先 0 美元预演再实跑：

```bash
# 0 美元预演（自动走 Gate 0 scope-guard + 预算熔断核算 + 生成 run_on_pod.sh）
cycles-runpod-dispatch run /path/to/your-project \
  --frame-start 0 --frame-end 1799 \
  --gpu rtx4090 --max-usd 2.00 --max-minutes 90 \
  --template-id <TEMPLATE_ID>

# 确认预算无误后加 --execute 启动（try...finally 保证无论成败/超时均秒级销毁 Pod）
cycles-runpod-dispatch run /path/to/your-project \
  --frame-start 0 --frame-end 1799 \
  --gpu rtx4090 --max-usd 2.00 --max-minutes 90 \
  --template-id <TEMPLATE_ID> --execute
```

## 4. 真实渲染负载校验命令

Pod 启动后，运行内置脚本验证 GPU 光追与真实 PNG 产出（非空壳探测）：

```bash
/opt/blender/blender --background --python /opt/moying/verify_workload.py -- --out /tmp/verify.png
```

成功时输出 `MOYING_VERIFY_OK {...}`，并确认 `"backend": "OPTIX"`（或 `"CUDA"`）且 `lightpath.caustics_reflective == false`。

## 5. 存储与生命周期说明
- `/opt/blender` 与 `/opt/moying` 位于容器层，随镜像持久存在；
- `/workspace` 挂载临时 Pod Volume Disk，**Pod 销毁（Terminate）后自动清空且零持续存储扣费**；
- 务必通过 `cycles-runpod-dispatch` 的 `try...finally` 或 `cycles-runpod-dispatch terminate <pod_id>` 彻底销毁 Pod，不要仅做 Stop（Stop 仍会对 Volume Disk 计费）。
