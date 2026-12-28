# Moying 3D — 预烘焙 Blender Cycles OPTIX 专用 Runpod Pod 镜像
# 设计原则：
#   1. 基于固定版本官方 nvidia/cuda:12.4.1-runtime-ubuntu22.04（零 PyTorch 冗余，规避 cu1320/570 宿主机驱动冲突）；
#   2. Blender 稳定运行时预装在 /opt/blender（置于 /workspace 挂载点之外，绝不被持久盘遮挡）；
#   3. 开机 30 秒直接进入 OPTIX 4 进程渲染，省掉每次开机 5-10 分钟重复下载与装包烧钱。
FROM nvidia/cuda:12.4.1-runtime-ubuntu22.04

ARG BLENDER_VERSION=5.2.6
ARG BLENDER_MINOR=5.2

ENV DEBIAN_FRONTEND=noninteractive \
    PYTHONUNBUFFERED=1 \
    PYTHONHASHSEED=0 \
    MOYING_STRICT_ASSETS=1 \
    NVIDIA_VISIBLE_DEVICES=all \
    NVIDIA_DRIVER_CAPABILITIES=compute,utility,graphics \
    BLENDER_BIN=/opt/blender/blender \
    PATH="/opt/blender:${PATH}"

# 1. 系统依赖层（Cycles 无头渲染 + FFmpeg 4:4:4 回传压制 + SSH + Python）
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        xz-utils \
        ffmpeg \
        openssh-server \
        python3 \
        python3-pip \
        procps \
        pigz \
        zstd \
        libxrender1 \
        libxi6 \
        libxkbcommon0 \
        libsm6 \
        libgl1 \
        libegl1 \
        libxxf86vm1 \
        libxfixes3 \
        libgomp1 \
    && rm -rf /var/lib/apt/lists/* \
    && mkdir -p /var/run/sshd /workspace /opt/moying

# 2. 轻量 JupyterLab（仅在运行时显式传入 JUPYTER_PASSWORD 时开启认证服务，供 runpod_jlab.py 断点分片传输）
RUN pip3 install --no-cache-dir jupyterlab==4.3.5

# 3. 预烘焙 Blender Linux x64 运行时至 /opt/blender（脱离 /workspace 持久挂载点）
RUN set -eux; \
    TAR_NAME="blender-${BLENDER_VERSION}-linux-x64.tar.xz"; \
    curl -fL --retry 3 --retry-delay 5 \
      "https://download.blender.org/release/Blender${BLENDER_MINOR}/${TAR_NAME}" \
      -o "/tmp/${TAR_NAME}"; \
    mkdir -p /opt/blender; \
    tar -xf "/tmp/${TAR_NAME}" --strip-components=1 -C /opt/blender; \
    rm -f "/tmp/${TAR_NAME}"; \
    /opt/blender/blender --version

# 4. 校验与启动脚本放在最后一层，保证小改脚本复用前面全部重型层缓存
COPY verify_workload.py /opt/moying/verify_workload.py
COPY start.sh /usr/local/bin/start.sh
RUN chmod +x /usr/local/bin/start.sh /opt/moying/verify_workload.py

WORKDIR /workspace
EXPOSE 22 8888

CMD ["/usr/local/bin/start.sh"]
