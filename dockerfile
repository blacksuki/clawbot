# FROM ubuntu:22.04
FROM debian:bookworm-slim

# ---------- root 阶段：系统依赖 ----------
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    bash \
    git \
    gnupg \
    && rm -rf /var/lib/apt/lists/*

# ---------- Node.js 22 ----------
RUN curl -fsSL https://deb.nodesource.com/setup_22.x | bash - \
    && apt-get install -y --no-install-recommends nodejs \
    && node -v \
    && npm -v \
    && rm -rf /var/lib/apt/lists/*

# ---------- 非 root 用户 ----------
RUN useradd -m -s /bin/bash openclaw
USER openclaw
WORKDIR /home/openclaw

# ---------- 避免 sharp / libvips 问题 ----------
ENV SHARP_IGNORE_GLOBAL_LIBVIPS=1

# ---------- 安装 openclaw ----------
RUN curl -fsSL https://openclaw.ai/install.sh | bash

ENV PATH="/home/openclaw/.local/bin:${PATH}"

CMD ["openclaw", "agent"]

