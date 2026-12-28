#!/usr/bin/env bash
set -euo pipefail

# 构建并推送 Blender 5.2.6 专属 Runpod 镜像（目标平台固定 linux/amd64）
# 用法：
#   DOCKER_NAMESPACE=your_dockerhub_user ./build_and_push.sh
#   DOCKER_NAMESPACE=ghcr.io/your_org BLENDER_VERSION=5.2.6 PUSH=1 ./build_and_push.sh

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NAMESPACE="${DOCKER_NAMESPACE:?请先设置 DOCKER_NAMESPACE（例如 Docker Hub 用户名或 ghcr.io/你的账号）}"
BLENDER_VERSION="${BLENDER_VERSION:-5.2.6}"
BLENDER_MINOR="${BLENDER_VERSION%.*}"
TAG="${IMAGE_TAG:-blender-${BLENDER_VERSION}-optix-v1}"
IMAGE="${NAMESPACE}/moying-blender-optix:${TAG}"

echo "[1/2] Building ${IMAGE} for linux/amd64 (Blender ${BLENDER_VERSION})..."
docker build \
  --platform=linux/amd64 \
  --build-arg "BLENDER_VERSION=${BLENDER_VERSION}" \
  --build-arg "BLENDER_MINOR=${BLENDER_MINOR}" \
  -t "${IMAGE}" \
  "${SCRIPT_DIR}"

if [ "${PUSH:-0}" = "1" ]; then
  echo "[2/2] Pushing ${IMAGE}..."
  docker push "${IMAGE}"
  echo ""
  echo "推送完成！接下来在 Runpod 注册 Template（零计费，仅保存配置）："
  echo "  runpodctl template create \\"
  echo "    --name moying-blender-${BLENDER_VERSION}-optix \\"
  echo "    --image-name ${IMAGE} \\"
  echo "    --container-disk-in-gb 20 \\"
  echo "    --volume-in-gb 40 \\"
  echo "    --volume-mount-path /workspace \\"
  echo "    --ports '22/tcp,8888/http'"
else
  echo "[2/2] 构建完成（未推送；如需推送请执行 PUSH=1 DOCKER_NAMESPACE=${NAMESPACE} ./build_and_push.sh）。"
fi
