#!/usr/bin/env bash
set -euo pipefail

# 1. 初始化 SSH（支持 Runpod 注入 PUBLIC_KEY）
mkdir -p /root/.ssh /var/run/sshd /workspace
chmod 700 /root/.ssh
if [ -n "${PUBLIC_KEY:-}" ]; then
  printf '%s\n' "${PUBLIC_KEY}" > /root/.ssh/authorized_keys
  chmod 600 /root/.ssh/authorized_keys
fi
ssh-keygen -A >/dev/null 2>&1 || true

# 2. 打印 GPU 与预烘焙 Blender 自检信息
echo "[MOYING TEMPLATE] Blender: $(/opt/blender/blender --version | head -n1)"
nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader 2>/dev/null || echo "[MOYING TEMPLATE] No NVIDIA GPU attached (CPU mode)"

# 3. 可选：Pod 级硬性最大运行时长兜底看门狗（仅当运行时显式传入 MOYING_MAX_RUNTIME_SEC > 0）
WATCHDOG_PID=""
if [ "${MOYING_MAX_RUNTIME_SEC:-0}" -gt 0 ] 2>/dev/null; then
  echo "[MOYING TEMPLATE] Arming Pod safety watchdog: ${MOYING_MAX_RUNTIME_SEC}s"
  (
    sleep "${MOYING_MAX_RUNTIME_SEC}"
    echo "[MOYING TEMPLATE WATCHDOG] Exceeded MOYING_MAX_RUNTIME_SEC=${MOYING_MAX_RUNTIME_SEC}s!" >&2
    pkill -TERM -f "blender" 2>/dev/null || true
    sleep 5
    pkill -KILL -f "blender" 2>/dev/null || true
    if [ -n "${RUNPOD_API_KEY:-}" ] && [ -n "${RUNPOD_POD_ID:-}" ]; then
      curl -sS -X DELETE -H "Authorization: Bearer ${RUNPOD_API_KEY}" \
        "https://rest.runpod.io/v1/pods/${RUNPOD_POD_ID}" >/dev/null || true
    fi
  ) &
  WATCHDOG_PID=$!
fi

cleanup() {
  if [ -n "${WATCHDOG_PID}" ] && kill -0 "${WATCHDOG_PID}" 2>/dev/null; then
    kill "${WATCHDOG_PID}" 2>/dev/null || true
  fi
}
trap cleanup EXIT SIGTERM SIGINT

# 4. 启动守护进程：仅当显式提供 JUPYTER_PASSWORD 时才暴露带 Token 认证的 8888 端口，杜绝无鉴权裸奔
if [ -n "${JUPYTER_PASSWORD:-}" ]; then
  /usr/sbin/sshd
  echo "[MOYING TEMPLATE] Starting sshd + authenticated JupyterLab on 0.0.0.0:8888 (root=/ for /workspace compatibility)"
  exec jupyter lab \
    --ip=0.0.0.0 \
    --port=8888 \
    --no-browser \
    --allow-root \
    --notebook-dir=/ \
    --ServerApp.token="${JUPYTER_PASSWORD}" \
    --ServerApp.allow_origin="*"
else
  echo "[MOYING TEMPLATE] Starting sshd foreground (set JUPYTER_PASSWORD env to enable authenticated port 8888)"
  exec /usr/sbin/sshd -D -e
fi
