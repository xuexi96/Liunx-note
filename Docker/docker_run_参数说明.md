# Docker run 参数说明

[返回目录](docker使用.md) · 上一章 [容器](Docker容器.md) · 下一章 [挂载](docker容器的文件挂载.md)

## 一、先看参数位置

语法为 `docker run [OPTIONS] IMAGE [COMMAND] [ARG...]`。表格里的选项是写法片段，各节给出组合后的完整命令。除特别说明外，每个练习独立运行。

```bash
# -w 设置工作目录，镜像名之后的 -c 是传给 sh 的参数
docker run --rm -w /app -e NAME=Tom ubuntu:24.04 sh -c 'echo "$NAME" && pwd'
# 预期先打印 Tom，再打印 /app。查看本机版本支持的完整选项
docker run --help
```

这里用单引号让容器内的 Shell 展开 `$NAME`。双引号会让宿主机提前展开。

| 部分 | 作用 | 示例 |
|---|---|---|
| `docker run` | 创建并启动容器 | `docker run --rm ubuntu:24.04 echo hello` |
| `OPTIONS` | Docker 容器的配置参数 | `-d --name myc -p 8080:80` |
| `IMAGE` | 使用的镜像 | `ubuntu:24.04` |
| `COMMAND` | 覆盖镜像的默认 CMD，或作为 ENTRYPOINT 的参数 | `/bin/bash` |
| `ARG` | 传给启动命令的参数 | `-c "echo hello"` |

## 二、常用参数与组合示例

### 1. 容器基本设置

| 参数 | 作用 | 示例 |
|---|---|---|
| `--name` | 指定容器名称 | `--name myc` |
| `-d`, `--detach` | 后台运行 | `-d` |
| `-i`, `--interactive` | 保持标准输入打开 | `-i` |
| `-t`, `--tty` | 分配伪终端 | `-t` |
| `--rm` | 容器退出时自动删除 | `--rm` |
| `--hostname`, `-h` | 设置容器主机名 | `--hostname agent-001` |
| `--workdir`, `-w` | 设置容器工作目录 | `-w /app` |
| `--user`, `-u` | 指定运行用户 | `-u root` |
| `--entrypoint` | 覆盖镜像的 ENTRYPOINT | `--entrypoint /bin/bash` |
| `--pull` | 设置镜像拉取策略 | `--pull always` |
| `--init` | 在容器中运行一个轻量级 init 进程 | `--init` |
| `--stop-signal` | 指定停止信号 | `--stop-signal SIGTERM` |
| `--stop-timeout` | 指定停止等待时间 | `--stop-timeout 30` |

```bash
# 主机名和工作目录只在容器内生效。非 root 用户可以读 /app，写入还要看权限
docker run --rm --hostname worker --user 1000:1000 -w /app \
  --pull missing --entrypoint sh alpine:3.22 -c 'hostname; id; pwd'
# 交互式进入 Ubuntu，输入 exit 结束，容器随后自动删除
docker run --rm -it ubuntu:24.04 bash
# 后台启动，交给轻量 init 转发信号并回收孤儿进程
docker run -d --name run-worker --init --stop-signal SIGTERM --stop-timeout 10 \
  alpine:3.22 sleep 600
docker stop run-worker
docker rm run-worker
```

`--pull missing` 仅在本地缺少镜像时拉取，`always` 每次检查远端，`never` 只用本地镜像。`--rm` 和 `--restart unless-stopped` 不能同时使用。

### 2. 网络和端口

| 参数 | 作用 | 示例 |
|---|---|---|
| `--network` | 指定 Docker 网络 | `--network agent-routed` |
| `--ip` | 指定容器 IPv4 地址 | `--ip 172.26.0.2` |
| `--ip6` | 指定容器 IPv6 地址 | `--ip6 2001:db8::10` |
| `-p`, `--publish` | 将容器端口发布到宿主机 | `-p 9080:9080` |
| `-P`, `--publish-all` | 发布镜像声明的端口 | `-P` |
| `--expose` | 在运行配置中声明容器端口 | `--expose 8080` |
| `--dns` | 指定 DNS 服务器 | `--dns 8.8.8.8` |
| `--dns-search` | 设置 DNS 搜索域 | `--dns-search example.com` |
| `--add-host` | 添加 hosts 记录 | `--add-host api.local:192.168.2.10` |
| `--network-alias` | 设置网络别名 | `--network-alias agent-api` |
| `--mac-address` | 指定 MAC 地址（受网络驱动限制） | `--mac-address 02:42:ac:11:00:02` |

**注意：** 如果 `agent-routed` 网络使用 `com.docker.network.bridge.gateway_mode_ipv4=routed`，这种模式不采用常规的宿主机端口 NAT 映射，应通过可路由的容器 IP 和容器端口访问服务。

```bash
# 先确认子网没有与现有路由重叠，再创建带自定义地址池的网桥
docker network create --subnet 172.30.87.0/24 run-net
# 在网络内可用 site 访问，在宿主机可用 8082 访问
docker run -d --name run-web --network run-net --network-alias site \
  --ip 172.30.87.10 -p 127.0.0.1:8082:80 nginx:alpine
docker run --rm --network run-net alpine:3.22 wget -qO- http://site/
curl -I http://127.0.0.1:8082/
# 查看 DNS 和 hosts 记录。DNS 地址应按实际网络替换
docker run --rm --network run-net --dns 1.1.1.1 --dns-search example.com \
  --add-host api.local:192.168.2.10 alpine:3.22 cat /etc/resolv.conf /etc/hosts
# 释放端口和网络
docker stop run-web
docker rm run-web
docker network rm run-net
```

`--expose 8080` 仅声明端口。`-P` 会将所有声明的端口发布到宿主机随机端口，默认可能向外部开放。仅在隔离实验机上尝试下例。

```bash
# Nginx 本身已声明 80/tcp，端口号以 port 命令输出为准
docker run -d --name run-random -P nginx:alpine
docker port run-random
docker stop run-random
docker rm run-random
```

如果 Linux 主机支持 IPv6，还可以在独立实验网络指定 IPv6 和 MAC 地址。`2001:db8::/32` 是文档示例前缀，只用来演示本机网络，不能用于公网部署。

```bash
# 开启网络的 IPv6 地址池，确认该前缀和地址没有被其他容器使用
docker network create --ipv6 --subnet 2001:db8:8::/64 run-v6
docker run --rm --network run-v6 --ip6 2001:db8:8::10 \
  --mac-address 02:42:ac:11:00:02 alpine:3.22 ip addr show eth0
docker network rm run-v6
```

### 3. 目录挂载和存储

| 参数 | 作用 | 示例 |
|---|---|---|
| `-v`, `--volume` | 挂载目录或命名数据卷 | `-v /host/data:/data` |
| `--mount` | 更明确地配置挂载类型和参数 | `--mount type=bind,src=/host/data,dst=/data` |
| `--volumes-from` | 使用其他容器的数据卷 | `--volumes-from myc` |
| `--read-only` | 将容器根文件系统设为只读 | `--read-only` |
| `--tmpfs` | 创建内存文件系统挂载 | `--tmpfs /tmp` |
| `--volume-driver` | 指定数据卷驱动 | `--volume-driver local` |

`-v` 可以用于两种常见情况：

```bash
# 宿主机目录只读挂载。--read-only 限制根文件系统，/tmp 仍可写
mkdir -p ~/docker-lab/run
docker run --rm --read-only --tmpfs /tmp:size=16m \
  -v "$HOME/docker-lab/run:/opt/data:ro" alpine:3.22 sh -c 'ls /opt/data && touch /tmp/ok'
# 命名卷写入一条消息，第二个容器通过 --mount 只读访问
docker run --rm --volume-driver local -v run-data:/data alpine:3.22 sh -c 'echo hello > /data/msg'
docker run --rm --mount type=volume,src=run-data,dst=/data,readonly alpine:3.22 cat /data/msg
# 也可以复用另一个容器的挂载，包括它的绑定目录。这里仅共享示例卷
docker create --name run-holder -v run-data:/data alpine:3.22 true
docker run --rm --volumes-from run-holder:ro alpine:3.22 cat /data/msg
docker rm run-holder
# 确认不再需要刚才写入的消息再删卷
docker volume rm run-data
```

### 4. 环境变量和配置

| 参数 | 作用 | 示例 |
|---|---|---|
| `-e`, `--env` | 设置环境变量 | `-e TZ=Asia/Shanghai` |
| `--env-file` | 从文件加载环境变量 | `--env-file /home/vm1/app.env` |
| `--label`, `-l` | 给容器添加标签 | `--label app=hermes` |
| `--label-file` | 从文件加载标签 | `--label-file labels.txt` |

以下示例分别从文件和当前终端传值。

```bash
# 先创建两个每行一项的文件。--env-file 里的值传入进程，标签用于管理容器
mkdir -p ~/docker-lab/run
cd ~/docker-lab/run
printf 'APP_ENV=test\nTZ=Asia/Shanghai\n' > app.env
printf 'project=lab\n' > labels.txt
export OPENCODE_SERVER_USERNAME=demo
# 同名 -e 覆盖文件中的值。只写变量名时读取宿主机已导出的变量
docker run --name run-env --env-file ./app.env --label-file ./labels.txt \
  -e APP_ENV=production -e OPENCODE_SERVER_USERNAME --label role=worker \
  alpine:3.22 sh -c 'echo "$APP_ENV $TZ $OPENCODE_SERVER_USERNAME"'
# 预期看到 project 和 role 两个标签。不要把密钥写进标签或示例文件
docker inspect -f '{{json .Config.Labels}}' run-env
docker rm run-env
unset OPENCODE_SERVER_USERNAME
```

**把配置文件和环境变量一起传入容器**。以下用 Ubuntu 验证 OpenCode 配置路径和变量是否可见。示例镜像中没有安装 OpenCode，所以这里只检查运行条件。请使用测试值，Docker 管理员能通过检查容器配置看到环境变量。

```bash
mkdir -p ~/docker-lab/run/opencode
# 读取测试值且不在屏幕上回显，导出后 -e 才能取到
read -rsp '请输入测试口令 ' OPENCODE_SERVER_PASSWORD
printf '\n'
export OPENCODE_SERVER_PASSWORD
docker run --rm -e OPENCODE_SERVER_USERNAME=demo -e OPENCODE_SERVER_PASSWORD \
  -v "$HOME/docker-lab/run/opencode:/root/.config/opencode:ro" \
  ubuntu:24.04 sh -c 'test -d /root/.config/opencode && test -n "$OPENCODE_SERVER_PASSWORD" && echo ok'
unset OPENCODE_SERVER_PASSWORD
```

### 5. CPU、内存和资源限制

| 参数 | 作用 | 示例 |
|---|---|---|
| `--memory`, `-m` | 限制内存 | `--memory 2g` |
| `--memory-swap` | 限制内存加交换空间的总量 | `--memory-swap 4g` |
| `--cpus` | 限制可使用的 CPU 计算配额 | `--cpus 2.0` |
| `--cpuset-cpus` | 限制可在哪些 CPU 核心运行 | `--cpuset-cpus 0-3` |
| `--cpu-shares` | 设置 CPU 相对权重 | `--cpu-shares 512` |
| `--pids-limit` | 限制进程数量 | `--pids-limit 256` |
| `--ulimit` | 设置进程资源限制 | `--ulimit nofile=65535:65535` |
| `--shm-size` | 设置 `/dev/shm` 容量 | `--shm-size 1g` |

以下示例为一个后台任务限制资源。

```bash
# CPU 配额相当于半个核心，内存最多 128 MiB，限制进程数和文件描述符
docker run -d --name run-limits --cpus 0.5 --memory 128m --memory-swap 128m \
  --pids-limit 64 --ulimit nofile=1024:2048 --shm-size 32m alpine:3.22 sleep 600
docker stats --no-stream run-limits
docker exec run-limits sh -c 'ulimit -n; df -h /dev/shm'
docker stop run-limits
docker rm run-limits
```

当内核支持交换限制时，`--memory-swap` 与 `--memory` 相等表示不允许额外使用交换空间。CPU 超限通常会被限流，内存耗尽时进程可能被终止。`--cpuset-cpus 0-3` 要求这些逻辑 CPU 确实可用。

### 6. 权限和安全

| 参数 | 作用 | 示例 |
|---|---|---|
| `--runtime` | 指定容器运行时 | `--runtime=sysbox-runc` |
| `--privileged` | 授予容器广泛的额外权限 | `--privileged` |
| `--cap-add` | 添加 Linux Capability | `--cap-add NET_ADMIN` |
| `--cap-drop` | 移除 Linux Capability | `--cap-drop NET_RAW` |
| `--security-opt` | 设置安全选项 | `--security-opt no-new-privileges:true` |
| `--device` | 将宿主机设备提供给容器 | `--device /dev/fuse` |
| `--group-add` | 添加附加用户组 | `--group-add 1000` |

**安全建议：** 不要因为 Agent 需要运行 Bash，就直接使用 `--privileged`。尤其是运行不可信代码时，应尽量保留最小权限。

```bash
# 以非 root 身份运行，丢弃全部能力并阻止通过执行程序获得额外权限
docker run --rm --user 1000:1000 --group-add 2000 --cap-drop ALL \
  --security-opt no-new-privileges=true alpine:3.22 id
```

上例的组列表应包含 2000。`--runtime=sysbox-runc` 需要额外安装，详见 [Sysbox](安装sysbox.md)。设备映射还要求宿主机上有对应设备并允许访问。

### 7. 容器生命周期与健康检查

| 参数 | 作用 | 示例 |
|---|---|---|
| `--restart` | 自动重启策略 | `--restart unless-stopped` |
| `--health-cmd` | 健康检查命令 | `--health-cmd "curl -f http://localhost:8080/health"` |
| `--health-interval` | 健康检查间隔 | `--health-interval 30s` |
| `--health-timeout` | 单次健康检查超时 | `--health-timeout 5s` |
| `--health-retries` | 连续失败多少次判定不健康 | `--health-retries 3` |
| `--health-start-period` | 启动宽限期 | `--health-start-period 30s` |
| `--log-driver` | 日志驱动 | `--log-driver json-file` |
| `--log-opt` | 日志配置 | `--log-opt max-size=10m` |

```bash
# 检查命令在容器里执行，此处使用 Alpine 自带的 wget
docker run -d --name run-health --restart unless-stopped \
  --health-cmd 'wget -qO- http://127.0.0.1/ >/dev/null || exit 1' \
  --health-interval 10s --health-timeout 3s --health-retries 3 --health-start-period 5s \
  --log-driver json-file --log-opt max-size=10m --log-opt max-file=3 nginx:alpine
# 等待第一次采样，再看状态和最近几次命令的退出码
docker inspect -f '{{.State.Health.Status}}' run-health
docker inspect -f '{{json .State.Health.Log}}' run-health
# 手动停止后，unless-stopped 会保持停止状态
docker stop run-health
docker rm run-health
```

健康状态通常从 `starting` 变为 `healthy`。连续失败会标为 `unhealthy`，普通 Docker 不会单凭这个状态重启容器。重启策略针对主进程退出，默认 `no` 不重启，`on-failure:3` 仅在非零退出时最多重试三次，`always` 会在 Docker 服务重启后再次启动手动停止的容器。
