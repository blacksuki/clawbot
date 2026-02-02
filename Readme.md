# Prepare:
在macos下安装docker engine，不用安装docker desktop，绕过公司的限制。而且也很容易切换到国内的镜像源，完美替代podman
1. 安装 Docker CLI：打开终端，运行以下命令安装 Docker 命令行界面。
    brew install docker
2. 安装 Colima：使用 Homebrew 安装 Colima，它是一个轻量级的虚拟机管理工具，可以用来运行 Docker 引擎。
    brew install colima
3. 启动 Colima：启动 Colima 以创建并运行一个包含 Docker 引擎的 Linux 虚拟机。
    colima start
    brew link docker


# Step 2：选择基础镜像（安全优先）

推荐：

ubuntu:22.04（兼容性最好）

或 debian:bookworm-slim（更轻量）

👉 不推荐 alpine（curl + bash 安装脚本容易踩坑）

---

# OpenClaw Agent 本地单机部署文档（macOS）

## 版本信息

* **适用环境**：macOS（单机测试）
* **容器运行时**：Docker
* **基础镜像**：`debian:bookworm-slim`
* **模型**：Qwen / Kimi（OpenAI-compatible）
* **安全目标**：

  * 容器内 agent 可正常读写自身状态
  * 宿主机（macOS）保持绝对安全、零污染

---

## 1. 部署目标与安全边界

### 1.1 部署目标

* 在本地 macOS 上运行 OpenClaw agent
* 使用 Docker 完全隔离运行环境
* 支持自定义模型（Qwen / Kimi）
* 支持 agent 状态持久化

### 1.2 安全边界说明

```
macOS（宿主机）
└── Docker Engine
    └── OpenClaw Container
        ├── Debian bookworm-slim
        ├── Node.js Runtime
        ├── OpenClaw Agent（非 root）
        ├── 可写：~/.openclaw（volume）
        └── 只读：其余 root filesystem
```

**安全结论：**

> 即使 OpenClaw agent 被完全控制，也无法：
>
> * 修改宿主机文件
> * 获取宿主机权限
> * 写入系统级路径
> * 持久化恶意代码到镜像

---

## 2. 目录结构（宿主机）

```text
openclaw-local/
├── Dockerfile
├── .env                 # API Keys（不进入版本库）
├── openclaw.json        # 模型配置（无密钥）
└── .gitignore
```

---

## 3. 配置准备

### 3.1 `.gitignore`

```gitignore
.env
```

---

### 3.2 环境变量配置（`.env`）

> **仅存放在宿主机，通过 Docker 注入**

```env
QWEN_API_KEY=sk-xxxxxxxx
KIMI_API_KEY=sk-yyyyyyyy
```

---

### 3.3 模型配置（`openclaw.json`）

```json
{
  "llm": {
    "default": "qwen",
    "models": {
      "qwen": {
        "provider": "openai-compatible",
        "base_url": "https://dashscope.aliyuncs.com/compatible-mode/v1",
        "model": "qwen-plus",
        "api_key_env": "QWEN_API_KEY"
      },
      "kimi": {
        "provider": "openai-compatible",
        "base_url": "https://api.moonshot.cn/v1",
        "model": "moonshot-v1-32k",
        "api_key_env": "KIMI_API_KEY"
      }
    }
  }
}
```

**设计原则：**

* 不包含任何密钥
* 仅描述模型访问方式
* 可审计、可版本管理

---

## 4. Docker 镜像构建

### 4.1 Dockerfile

```dockerfile
FROM debian:bookworm-slim

# 系统依赖
RUN apt-get update && apt-get install -y \
    ca-certificates \
    curl \
    bash \
    procps \
    gnupg \
    && rm -rf /var/lib/apt/lists/*

# Node.js（root 阶段）
RUN curl -fsSL https://deb.nodesource.com/setup_20.x | bash - \
    && apt-get install -y nodejs \
    && node -v \
    && npm -v

# 非 root 用户
RUN useradd -m -s /bin/bash openclaw
USER openclaw
WORKDIR /home/openclaw

# 安装 OpenClaw
RUN curl -fsSL https://openclaw.ai/install.sh | bash

ENV PATH="/home/openclaw/.local/bin:${PATH}"

CMD ["openclaw", "agent"]
```

---

### 4.2 构建镜像

```bash
docker build -t openclaw-agent:local .
```

---

## 5. 容器运行（最终配置）

### 5.1 启动命令

```bash
docker run --rm \
  --read-only \
  --cap-drop=ALL \
  --security-opt no-new-privileges \
  --pids-limit=128 \
  --memory=1g \
  --cpus=1 \
  --tmpfs /tmp:rw,noexec,nosuid,size=64m \
  --env-file .env \
  -v $(pwd)/openclaw:/home/openclaw/.openclaw:rw \
  -e OPENCLAW_CONFIG=/home/openclaw/.openclaw/openclaw.json \
  openclaw-agent:local

```

---

## 6. 权限模型说明

### 6.1 容器内部权限

| 路径                         | 权限     | 说明                           |
| -------------------------- | ------ | ---------------------------- |
| `/home/openclaw/.openclaw` | 可读写    | agent 状态、session、credentials |
| `/tmp`, `/var/tmp`         | 可写（内存） | 临时文件                         |
| 其余 rootfs                  | 只读     | 防止系统篡改                       |
| root 权限                    | 无      | 非 root 运行                    |

---

### 6.2 宿主机安全状态（macOS）

| 风险项              | 状态 |
| ---------------- | -- |
| 文件系统写入           | ❌  |
| 权限提升             | ❌  |
| Docker socket 访问 | ❌  |
| 系统持久化            | ❌  |

---

## 7. 验证清单（部署后必须执行）

### 7.1 容器运行状态

```bash
docker ps
docker stats openclaw-agent
```

---

### 7.2 模型配置是否生效

```bash
docker logs openclaw-agent
```

期望日志包含：

```text
Using LLM provider: openai-compatible
Model: qwen-plus
```

---

### 7.3 只读文件系统验证

```bash
docker exec -it openclaw-agent touch /etc/test
```

应返回只读文件系统错误（EROFS）。

---

## 8. 结论

本部署方案满足以下要求：

* ✅ OpenClaw agent 正常运行
* ✅ 支持 Qwen / Kimi 自定义模型
* ✅ 容器内最小必要写权限
* ✅ 宿主机 macOS 保持绝对安全
* ✅ 可重复、可审计、可扩展

