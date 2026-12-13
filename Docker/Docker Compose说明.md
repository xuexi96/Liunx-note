# Docker Compose 从启动服务到更新部署

[返回目录](docker使用.md) · 上一章 [Dockerfile](Dockerfile的说明.md) · 下一章 [私有仓库](Docker%20Registry本地镜像.md)

Compose 把镜像、端口、挂载、网络和启动顺序写入 YAML。一个项目可以有多个服务。先跑通第 1～3 节。后面的 Magpie、Octop、frpc 是三个独立案例，各自在单独目录操作。

## 1. 创建能相互访问的两个服务

下面用 `web` 提供首页，`check` 在内部网络请求 `http://web/`，把结果写到卷里。这样能分别验证宿主机访问、容器间 DNS 和卷持久化。要求 Compose v2 或更新版本，安装见[安装 Docker 和 Compose](docker使用.md)。

```bash
# 只有 docker-compose 旧命令时，按安装来源补装 Compose 插件
docker compose version
mkdir -p ~/docker-lab/compose
cd ~/docker-lab/compose
# .env 供 Compose 在读取 YAML 时替换变量
printf 'WEB_PORT=8086\nWEB_IMAGE=nginx:alpine\n' > .env
# app.env 的值则由 env_file 传给 check 容器
printf 'SITE_URL=http://web/\n' > app.env
```

在该目录保存 `compose.yaml`。使用空格缩进，同级键对齐。现代 Compose 无需顶层 `version` 字段。

```yaml
name: docker-lab-site
services:
  web:
    image: "${WEB_IMAGE:-nginx:alpine}"
    restart: unless-stopped
    ports:
      # 只在宿主机回环地址发布，服务内部始终用 80
      - "127.0.0.1:${WEB_PORT:-8086}:80"
    healthcheck:
      # 在 web 容器里执行。返回码 0 表示成功
      test: ["CMD", "wget", "-q", "-O", "/dev/null", "http://127.0.0.1/"]
      interval: 5s
      timeout: 3s
      retries: 5
      start_period: 5s
    logging:
      driver: json-file
      options:
        max-size: "10m"
        max-file: "3"

  check:
    image: alpine:3.22
    depends_on:
      web:
        condition: service_healthy  # 等待健康检查成功
    env_file:
      - ./app.env
    volumes:
      - snapshots:/out
    # 这是执行完就退出的任务。$$ 将美元符号留给容器内的 sh
    command: ["sh", "-c", 'wget -qO /out/index.html "$$SITE_URL" && head -n 3 /out/index.html']

volumes:
  snapshots: {}  # 由项目创建和管理
```

未显式声明网络时，两个服务会加入同一项目的默认网络。`check` 通过服务名 `web` 找到对方，使用目标容器端口 80。短写 `depends_on: [web]` 只保证启动顺序，等待应用可用需配合健康检查。应用运行中断线仍需要自己的重试机制。

## 2. 校验、启动和观察

```bash
cd ~/docker-lab/compose
# -q 仅校验，成功时没有输出。检查通过才启动
docker compose config -q && docker compose up -d
# -a 会列出正常退出的 check 任务
docker compose ps -a
# 预期 web 为 healthy，check 为 Exited (0)，日志显示 HTML 开头
docker compose logs --tail 20 web check
curl -I http://127.0.0.1:8086/
# exec 在正在运行的服务内执行。run 启动临时容器，重用同一份卷
docker compose exec web nginx -t
docker compose run --rm --no-deps check head -n 3 /out/index.html
```

`docker compose config` 会展开变量并打印最终配置，排查路径和端口时很有用，包含密码的项目应使用 `config -q`。`check` 正常退出后不能对它用 `exec`。若希望继续跟踪请求，在另一个终端运行 `docker compose logs -f web`，按 `Ctrl+C` 退出查看。

## 3. 停止、更新和回退

```bash
# 临时停站再恢复，用同一批容器
docker compose stop web
docker compose start web
# 改了 YAML 或环境变量后，用 up 重新应用配置。restart 只重启原容器
docker compose restart web
docker compose up -d
# 更新远端镜像要先拉取，再重建发生变化的服务
docker compose pull
docker compose up -d
# 上面两条也可合为下面这条，使用本地自制镜像时不要强制远端拉取
# docker compose up -d --pull always
```

如果已完成 [Dockerfile 的两次构建](Dockerfile的说明.md)，可以不改文件就体验切换和回退。这里让当前命令的环境变量覆盖 `.env`。`--pull never` 只读取本机镜像。没有这两个镜像就跳过这段。

```bash
# 切到 v2，等 web 健康后请求首页
WEB_IMAGE=lab-site:2.0 docker compose up -d --pull never --wait web
curl -fsS http://127.0.0.1:8086/
# 回退到 v1，预期正文从 v2 变成 v1
WEB_IMAGE=lab-site:1.0 docker compose up -d --pull never --wait web
curl -fsS http://127.0.0.1:8086/
# 重新读取 .env 里的默认版本，并强制重新执行一次 check
docker compose up -d --force-recreate
docker compose logs --tail 5 check
```

要让某个版本在下次执行时仍然生效，把对应的 `WEB_IMAGE=lab-site:1.0` 保存到 `.env`。命令前的变量只影响本次调用。

```bash
# 删除项目容器和默认网络，保留 snapshots 命名卷
docker compose down
# 再次启动会复用同一个卷。若只想验证旧快照，可单独执行读取任务
docker compose run --rm --no-deps check head -n 3 /out/index.html
# 仅在确认不要实验快照时执行。-v 会删除项目管理的卷
docker compose down -v
```

## 4. 从 docker run 对照 Compose 字段

下表均为服务层字段示例，按需要组合。字段值用 YAML 行内形式表达，完整定义参考 [Compose 服务规范](https://docs.docker.com/reference/compose-file/services/)。

| docker run 选项 | YAML 写法 | 说明 |
|---|---|---|
| 镜像、`--name` | `image: redis:7-alpine`、`container_name: lab-redis` | 通常只写镜像，让 Compose 自动命名，固定容器名会限制扩容 |
| `--hostname`、`-u`、`-w` | `hostname: worker`、`user: "1000:1000"`、`working_dir: /app` | 主机名、运行身份、工作目录 |
| `-i`、`-t`、`--init` | `stdin_open: true`、`tty: true`、`init: true` | 标准输入、终端和轻量 init |
| `--entrypoint` 和镜像后的参数 | `entrypoint: ["sh", "-c"]`、`command: ["sleep 600"]` | 需要 Shell 语法时显式指定解释器 |
| `-e`、`--env-file` | `environment: {APP_ENV: demo}`、`env_file: [./app.env]` | 同名时 environment 优先 |
| `-p`、`--expose` | `ports: ["127.0.0.1:8086:80"]`、`expose: ["80"]` | expose 不向宿主机发布 |
| `--dns`、`--add-host` | `dns: [1.1.1.1]`、`extra_hosts: ["api.local:192.168.2.10"]` | DNS 和静态地址 |
| `--network host` | `network_mode: host` | 不再配置 ports 或 networks |
| `-v`、`--tmpfs`、`--read-only` | `volumes: ["./site:/site:ro"]`、`tmpfs: [/tmp]`、`read_only: true` | 绑定目录、临时目录和只读根文件系统 |
| `--memory`、`--memory-reservation` | `mem_limit: 512m`、`mem_reservation: 256m` | 内存上限和软限制 |
| `--cpus`、`--cpu-shares`、`--cpuset-cpus` | `cpus: 1.5`、`cpu_shares: 512`、`cpuset: "0-1"` | 计算配额、竞争权重和允许使用的核 |
| `--pids-limit`、`--shm-size` | `pids_limit: 200`、`shm_size: 64m` | 限制进程和共享内存 |
| `--runtime`、`--privileged` | `runtime: runc`、`privileged: false` | 运行时及特权开关 |
| `--cap-add`、`--cap-drop` | `cap_add: [CHOWN]`、`cap_drop: [NET_RAW]` | 按需增减 Linux 能力 |
| `--security-opt`、`--group-add` | `security_opt: ["no-new-privileges:true"]`、`group_add: ["1000"]` | 禁止额外提权、添加附加组 |
| `--device`、`--sysctl` | `devices: ["/dev/fuse:/dev/fuse"]`、`sysctls: {net.ipv4.ip_forward: "0"}` | 设备和命名空间内支持的内核参数 |

### 用文件提供配置和密钥

下面是单独的 `files.yaml`，顶层声明来源，服务内声明谁能读。文件方式的 secrets 仍需保护宿主机源文件，应用要能从文件路径读取密钥。

```yaml
name: docker-lab-files
services:
  reader:
    image: alpine:3.22
    configs: [app_config]
    secrets: [app_secret]
    # 仅验证文件存在，不打印其内容
    command: ["sh", "-c", "test -s /app_config && test -s /run/secrets/app_secret && echo ok"]
configs:
  app_config:
    file: ./config.json
secrets:
  app_secret:
    file: ./secret.txt
```

```bash
# 在存放 files.yaml 的独立实验目录生成两个测试文件
printf '{}\n' > config.json
(umask 077 && openssl rand -hex 24 > secret.txt)
docker compose -f files.yaml run --rm reader
docker compose -f files.yaml down
```

## 5. Magpie 示例：已有网络上的应用

以下案例需要先核对你使用的镜像版本、入口命令和应用要求。示例沿用原笔记的服务端口。使用 [Docker 网络第 4 节](Docker网络.md) 中的 `agent-routed`，先清理占用 `172.26.0.2` 的 `web-routed`。尚未建网时可在宿主机执行下面的创建命令一次。

```bash
# 已存在就只查看，不要重复创建同名网络
docker network inspect agent-routed || docker network create --driver bridge \
  --subnet 172.26.0.0/24 -o com.docker.network.bridge.gateway_mode_ipv4=routed agent-routed
mkdir -p ~/docker-lab/magpie/config
cd ~/docker-lab/magpie
# 首次初始化才生成密钥，重复生成会使旧密钥失效。不要提交 .env
(umask 077 && test ! -e .env && printf 'MAGPIE_WEB_KEY=%s\n' "$(openssl rand -hex 32)" > .env)
```

### 5.1 对照原来的 docker run 写法

如果只想使用 Compose，可跳到 5.2。以下命令与后面的服务占用同一 IP，不能同时运行。`--env-file` 读取刚才创建的单行配置，不会把密钥明文写进 Shell 历史。

```bash
# 只在确认有 .env 且 MAGPIE_WEB_KEY 已设置时启动
docker run -d --name magpie-server --restart unless-stopped \
  --network agent-routed --ip 172.26.0.2 -p 0.0.0.0::3430 \
  --env-file .env -v "$PWD/config:/config" \
  ghcr.io/yetone/magpie:latest web --addr 0.0.0.0:3430 --no-open
# 检查日志，验证后释放地址，挂载目录里的数据仍在
docker logs --tail 30 magpie-server
docker stop magpie-server
docker rm magpie-server
```

### 5.2 改用 Compose 管理

把下面内容保存为 `magpie.yaml`。现有配置若放在 `/home/ffgy/magpie-config`，应把 `./config` 换成原路径，并确认应用运行用户可写。环境变量可能出现在容器检查结果中，保护 Docker 访问权限。

```yaml
name: magpie
services:
  magpie-server:
    image: ghcr.io/yetone/magpie:latest
    restart: unless-stopped
    command: ["web", "--addr", "0.0.0.0:3430", "--no-open"]
    environment:
      MAGPIE_WEB_KEY: "${MAGPIE_WEB_KEY:?请先在 .env 中设置密钥}"
    ports:
      - "0.0.0.0::3430"  # routed 模式访问容器 IP 的 3430
      # - "0.0.0.0::3425"  # 确有第二个监听服务时再开放
    volumes:
      - ./config:/config
    networks:
      agent-routed:
        ipv4_address: 172.26.0.2
networks:
  agent-routed:
    external: true  # 网络由项目外部创建，down 时保留
```

```bash
# 文件名不是 compose.yaml，每次都显式指定 -f
docker compose -f magpie.yaml config -q && docker compose -f magpie.yaml up -d
docker compose -f magpie.yaml ps
docker compose -f magpie.yaml logs --tail 30 magpie-server
# 在路由可达的机器上检查 HTTP 响应，认证页或 401 也说明服务端口可达
curl -I http://172.26.0.2:3430/
# 更新时拉取新镜像并应用。生产部署建议改为已验证的版本标签
docker compose -f magpie.yaml up -d --pull always
# 停用时执行，宿主机 config 目录仍然保留
docker compose -f magpie.yaml down
```

只在受控网络使用明文 HTTP，不要通过不可信链路提交密钥。如果希望由 Compose 自己建网，用下面的定义**替换**上面的整个顶层 `networks`。此时不要再手工创建同一子网，先确认没有网段冲突。Octop 跨项目复用时更适合前面的外部网络方式。

```yaml
networks:
  agent-routed:
    driver: bridge
    driver_opts:
      com.docker.network.bridge.gateway_mode_ipv4: routed
    ipam:
      config:
        - subnet: 172.26.0.0/24
```

## 6. Octop 示例：先构建再启动

```bash
# 本例需要前面手工建立的外部网络和空闲地址 172.26.0.5
docker network inspect agent-routed
mkdir -p ~/docker-lab/octop/data
cd ~/docker-lab/octop
# 将数据目录排除在构建上下文之外
printf 'data/\n.env\n' > .dockerignore
# 先核对基础镜像的系统、用户、入口和默认命令
docker pull ghcr.io/tencentcloud/octop:latest
docker image inspect -f '{{.Config.User}} {{json .Config.Entrypoint}} {{json .Config.Cmd}}' ghcr.io/tencentcloud/octop:latest
docker run --rm --entrypoint sh ghcr.io/tencentcloud/octop:latest -c 'cat /etc/os-release; id; command -v node || true'
```

以下 `Dockerfile` 假设当前版本基于兼容的 Debian 或 Ubuntu、具备常用运行库，且需要补装 Node.js 24。已有合适版本时可直接使用上游镜像。若基础镜像的 `/usr/local` 已有同名文件，先评估覆盖影响。这里从官方 Node 镜像复制程序，继承 Octop 的启动命令。不同基础系统的动态库可能不兼容，构建时用版本检查及早发现问题。

```dockerfile
FROM node:24-bookworm-slim AS node_runtime
FROM ghcr.io/tencentcloud/octop:latest
# 整体复制 Node 的安装目录，保留 npm 等工具使用的相对符号链接
COPY --from=node_runtime /usr/local/ /usr/local/
RUN node --version && npm --version
```

同目录保存 `octop.yaml`。如果镜像实际监听端口或数据目录不同，按应用日志调整。旧数据目录可将 `./data` 替换为 `/home/ffgy/octop-data`。

```yaml
name: octop
services:
  octop-server:
    build:
      context: .
      dockerfile: Dockerfile
    image: octop-node24:local
    restart: unless-stopped
    environment:
      TZ: Asia/Shanghai
      HOME: /data
    volumes:
      - ./data:/data/.octop
    ports:
      - "0.0.0.0::8088"
    networks:
      agent-routed:
        ipv4_address: 172.26.0.5
networks:
  agent-routed:
    external: true
```

```bash
# 检查配置并分步构建，构建成功后使用本地标签启动
docker compose -f octop.yaml config -q
docker compose -f octop.yaml build
docker compose -f octop.yaml up -d --pull never
docker compose -f octop.yaml exec octop-server node --version
docker compose -f octop.yaml logs --tail 30 octop-server
# 更新 Dockerfile 后也可以一步完成构建和启动
docker compose -f octop.yaml up -d --build
# 停用时执行
docker compose -f octop.yaml down
```

## 7. frpc 示例：校验下载包并挂载配置

示例针对 Linux amd64，使用 [frp v0.71.1 发布包](https://github.com/fatedier/frp/releases/tag/v0.71.1)。其他架构要同时更换文件名和 SHA256。启动客户端需要已有的 frps 服务及获准使用的连接配置。

```bash
mkdir -p ~/docker-lab/frpc
cd ~/docker-lab/frpc
# 不要把连接配置发给镜像构建器
printf 'frpc.toml\n.env\n' > .dockerignore
# 示例从旧安装目录复制已有配置。源路径不同请替换，注意文件所属用户
install -m 600 /usr/frp_0.71.1_linux_amd64/frpc.toml ./frpc.toml
```

将以下内容保存为 `Dockerfile`。

```dockerfile
FROM ubuntu:24.04

WORKDIR /frp

ENV TZ=Asia/Shanghai

ARG FRP_VERSION=0.71.1

RUN apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        ca-certificates \
        wget \
        tzdata && \
    rm -rf /var/lib/apt/lists/*

# 下载文件与校验值必须对应同一版本和架构
RUN wget -O frp.tar.gz \
        "https://github.com/fatedier/frp/releases/download/v${FRP_VERSION}/frp_${FRP_VERSION}_linux_amd64.tar.gz" && \
    echo "1d9875210972a5d1a62b2dc4c48df45ab0af05d3ca1b5e494a014428259df803  frp.tar.gz" | sha256sum -c - && \
    tar -xzf frp.tar.gz --strip-components=1 && \
    rm -f frp.tar.gz frps frps.toml

ENTRYPOINT ["/frp/frpc"]

CMD ["-c", "/frp/frpc.toml"]
```

同目录的 `frpc.yaml` 如下。仅在需要访问宿主机回环服务时采用 host 模式。此模式共享宿主机网络，不能同时设置端口映射。

```yaml
name: frpc
services:
  frpc-client:
    build:
      context: .
      dockerfile: Dockerfile
    image: frpc:0.71.1
    restart: unless-stopped
    environment:
      TZ: Asia/Shanghai
    volumes:
      - type: bind
        source: ./frpc.toml
        target: /frp/frpc.toml
        read_only: true
        bind:
          create_host_path: false  # 路径拼错时立即报错
    network_mode: host
```

```bash
# 检查 Compose 与应用两层配置，verify 子命令由 ENTRYPOINT 中的 frpc 执行
docker compose -f frpc.yaml config -q
docker compose -f frpc.yaml build
docker compose -f frpc.yaml run --rm frpc-client verify -c /frp/frpc.toml
# 仅在配置校验成功且确认允许连接目标服务后启动
docker compose -f frpc.yaml up -d --pull never
docker compose -f frpc.yaml ps
docker compose -f frpc.yaml logs --tail 30 frpc-client
# 重新挂载替换过的单文件配置并重建容器
docker compose -f frpc.yaml up -d --force-recreate --pull never
# 停用时执行
docker compose -f frpc.yaml down
```
