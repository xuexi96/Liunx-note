# 安装 Sysbox 并运行 Ubuntu 系统容器

[返回目录](docker使用.md) · [Dockerfile 基础](Dockerfile的说明.md) · [容器网络](Docker网络.md)

Sysbox 为系统容器提供专门的运行时 `sysbox-runc`。例如，要在 Ubuntu 容器里使用 `systemctl` 管理多个服务，可以让 systemd 作为 PID 1。只需要运行单个服务时，普通 Docker 通常够用。第 6 节另给出轻量的 dumb-init 示例。

## 1. 安装前检查

本文使用 Ubuntu 24.04、systemd 和通过 APT 安装的 Docker Engine。先按[入门页](docker使用.md)确认普通容器可以启动。Sysbox 需要宿主机内核支持，不适合直接照搬到 Docker Desktop 或 Snap 版 Docker。其他发行版请先看 [Sysbox 兼容性说明](https://github.com/nestybox/sysbox/blob/master/docs/distro-compat.md)。

```bash
# 在宿主机执行，分别查看发行版、内核、架构、PID 1 和 Docker 路径
cat /etc/os-release
uname -r
dpkg --print-architecture
ps -p 1 -o comm=
command -v docker
# 查看现有容器和运行时。若已经注册 sysbox-runc，可直接做第 3 节验证
docker ps -a
docker info --format '驱动={{.Driver}} 运行时={{json .Runtimes}}'
# 检查是否已安装旧版。首次安装查不到是正常情况
dpkg-query -W sysbox-ce
```

安装器可能修改 Docker 运行时配置并重启 Docker。优先在新的实验虚拟机操作，已有业务时先备份配置和数据，选好停机窗口。旧版升级按[官方安装说明](https://github.com/nestybox/sysbox/blob/master/docs/user-guide/install-package.md)处理，不要直接批量删除其他容器。

## 2. 下载、校验、安装

下面固定使用 [Sysbox CE v0.7.1](https://github.com/nestybox/sysbox/releases/tag/v0.7.1)，按宿主机架构选包。校验值与这个版本配套，换版本要同步更新。以下命令在同一终端执行。

```bash
# 安装器需要 jq，curl 用于下载
sudo apt update
sudo apt install -y curl jq ca-certificates
mkdir -p ~/docker-lab/sysbox
cd ~/docker-lab/sysbox
# 如果 Docker 已有配置，则在实验目录保留一份只允许 root 读取的备份
if sudo test -f /etc/docker/daemon.json; then
  sudo install -m 600 /etc/docker/daemon.json "daemon.before-$(date +%Y%m%d-%H%M%S).json"
fi
# 在子 Shell 里执行，遇到下载或校验错误就停止，不关闭你的终端
(
  set -e
  arch=$(dpkg --print-architecture)
  case "$arch" in
    amd64) sum=9d6d5484f980d0a17f86c492c1262015c2afb66280bdb97215b79fde6a0261c5 ;;
    arm64) sum=04ca894ae0b53f0fa54eaacc173ce40363c9a95ea5450f773716a84ef650a69b ;;
    *) echo "未提供 $arch 的示例包" >&2; exit 1 ;;
  esac
  pkg="sysbox-ce_0.7.1.linux_${arch}.deb"
  curl -fL "https://github.com/nestybox/sysbox/releases/download/v0.7.1/$pkg" -o "$pkg"
  printf '%s  %s\n' "$sum" "$pkg" | sha256sum -c -
  # 校验成功才安装本地 deb，按安装器提示核对 Docker 重启选项
  sudo apt install "./$pkg"
)
```

## 3. 验证系统服务和运行时

```bash
# 依次检查总服务、管理进程和文件系统服务
sudo systemctl status sysbox sysbox-mgr sysbox-fs --no-pager
# 输出的 Runtimes 中应出现 sysbox-runc，Default Runtime 可以仍为 runc
docker info | grep -i runtime
# 创建一次性容器。id 应显示容器内身份，第二条命令显示 UID 映射
docker run --rm --runtime=sysbox-runc ubuntu:24.04 sh -c 'id; cat /proc/self/uid_map'
```

容器内的 root 可以映射到宿主机的非特权 UID。若绑定目录写入失败，先核对映射，再参考[文件权限](docker容器的文件挂载.md)。不要直接把整个宿主机目录改成所有用户可写。

## 4. 构建 systemd 镜像

```bash
# 使用独立的构建目录，避免把安装包和配置备份放入构建上下文
mkdir -p ~/docker-lab/sysbox/systemd
cd ~/docker-lab/sysbox/systemd
```

保存以下文件为 `Dockerfile`。`systemd-sysv` 提供 `/sbin/init`，`procps` 提供 `ps`。这里保留开发环境常用的 Python 工具。Node.js 24 通过独立构建阶段取得，不需要 Node.js 时可以删掉第一条 FROM、COPY 和版本检查。

```dockerfile
FROM node:24-bookworm-slim AS node_runtime
FROM ubuntu:24.04

# 更新、安装、清理放在同一个构建层
RUN apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      systemd systemd-sysv dbus procps iproute2 iputils-ping net-tools \
      ca-certificates curl wget git sudo vim nano tzdata libstdc++6 \
      python3 python3-pip python3-venv python3-dev python-is-python3 build-essential && \
    rm -rf /var/lib/apt/lists/* && \
    truncate -s 0 /etc/machine-id

# 保留 Node 与 npm 的目录结构和符号链接
COPY --from=node_runtime /usr/local/ /usr/local/
RUN node --version && npm --version && python3 --version

# 正常停止时通知 systemd 关闭服务。启动时让 init 成为 PID 1
STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
```

```bash
# 在 systemd 目录执行，确认最终默认命令是 ["/sbin/init"]
docker build -t ubuntu24-systemd:1.0 .
docker image inspect -f '{{json .Config.Cmd}}' ubuntu24-systemd:1.0
```

## 5. 启动、检查并管理实际服务

```bash
# 首次创建独立网络，若已有同名网络先检查用途和地址段
docker network create agent-net
# 配置容器名、主机名、网络、重启策略和资源上限
docker run -d --runtime=sysbox-runc \
  --name agent-user-001 --hostname agent-user-001 \
  --network agent-net --restart unless-stopped \
  --memory 2g --cpus 2 \
  -p 127.0.0.1:9082:9080 ubuntu24-systemd:1.0
# 验证实际运行时和地址
docker inspect -f '{{.HostConfig.Runtime}}' agent-user-001
docker inspect -f '{{(index .NetworkSettings.Networks "agent-net").IPAddress}}' agent-user-001
# PID 1 应为 systemd。等待几秒，检查启动和失败单元
docker exec agent-user-001 ps -p 1 -o pid,comm,args
docker exec agent-user-001 systemctl is-system-running
docker exec agent-user-001 systemctl --failed --no-pager
```

`starting` 表示正在启动。`running` 表示正常。`degraded` 表示有失败单元，查看具体单元和日志再判断是否影响目标服务。不要在镜像名后追加 `bash`，否则会覆盖系统启动命令。也不需要额外添加 `--init`。

```bash
# 进入正在运行的容器，随后在容器内操作
docker exec -it agent-user-001 /bin/bash
```

在**容器内**创建一个临时的 systemd 服务，提供测试网页。

```bash
# 仅提供专用目录，避免暴露系统文件
mkdir -p /srv/lab-site
printf 'sysbox works\n' > /srv/lab-site/index.html
# systemd-run 创建临时服务单元，容器重启后不会自动重建
systemd-run --unit=lab-http /usr/bin/python3 -m http.server 9080 --bind 0.0.0.0 --directory /srv/lab-site
systemctl status lab-http --no-pager
curl -fsS http://127.0.0.1:9080/
# 退出这次 exec，不停止 systemd
exit
```

回到**宿主机**，验证端口映射。

```bash
# 应打印 sysbox works，再查看访问记录并停掉测试服务
curl -fsS http://127.0.0.1:9082/
docker exec agent-user-001 journalctl -u lab-http -n 10 --no-pager
docker exec agent-user-001 systemctl stop lab-http
```

### 可选：使用 SSH 访问

本机日常进入容器用 `docker exec` 即可。确实需要 SSH 时，在第 5 节创建容器时额外添加 `-p 127.0.0.1:2222:22`，位置在镜像名之前。以下示例仅允许本机使用现有公钥登录。不要把宿主机私钥复制到容器。

```bash
# 在宿主机执行，先确认有自己的公钥，再安装 SSH 服务并创建普通账号
ls -l ~/.ssh/id_ed25519.pub
docker exec agent-user-001 apt-get update
docker exec agent-user-001 apt-get install -y openssh-server
docker exec agent-user-001 useradd -m -s /bin/bash labuser
docker exec agent-user-001 install -d -m 700 -o labuser -g labuser /home/labuser/.ssh
# 只输入公钥，文件由 labuser 创建
docker exec -i -u labuser agent-user-001 sh -c 'umask 077; cat > /home/labuser/.ssh/authorized_keys' < ~/.ssh/id_ed25519.pub
docker exec agent-user-001 systemctl enable --now ssh
# 首次连接时核对主机密钥指纹
docker exec agent-user-001 ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
ssh -p 2222 labuser@127.0.0.1
# 登录后可用 id 确认账号。输入 exit 回到宿主机，再继续下一节
```

## 6. 独立选择：用 dumb-init 管理单个主进程

dumb-init 可以转发信号、回收退出的子进程，没有 systemd 的服务管理功能。下面单独构建另一个镜像。只需轻量 init 时，也可直接运行 `docker run --rm --init ubuntu:24.04 echo hello`。

```bash
# 两种镜像分目录保存，防止覆盖 systemd 的 Dockerfile
mkdir -p ~/docker-lab/sysbox/dumb-init
cd ~/docker-lab/sysbox/dumb-init
```

在新目录保存 `Dockerfile`。这里的 Node.js 和 npm 来自 Ubuntu 软件源，版本可能与第 4 节不同。

```dockerfile
FROM ubuntu:24.04
RUN apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      dumb-init procps ca-certificates curl git tzdata \
      python3 python3-pip python3-venv nodejs npm build-essential && \
    rm -rf /var/lib/apt/lists/*
ENTRYPOINT ["/usr/bin/dumb-init", "--"]
# 用 sleep 保持这个练习容器运行，实际部署时改成应用启动命令
CMD ["sleep", "infinity"]
```

```bash
# 构建另一标签，使用普通 Docker 即可演示
docker build -t ubuntu24-dumb-init:1.0 .
docker run -d --name lab-init ubuntu24-dumb-init:1.0
# 进程列表中应看到 PID 1 为 dumb-init，它的子进程是 sleep
docker exec lab-init ps -eo pid,ppid,comm
docker stop lab-init
docker rm lab-init
```

## 7. 排查与清理

```bash
# 运行时报 unknown runtime 时先看宿主机服务日志
sudo journalctl -u sysbox-mgr -u sysbox-fs -u docker -n 80 --no-pager
# 容器启动后马上退出，查看日志以及实际使用的入口命令
docker logs --tail 50 agent-user-001
docker inspect -f '{{.Path}} {{json .Args}}' agent-user-001
# 如果提示未使用 systemd 启动，核对 PID 1 和第 4 节的镜像标签
docker exec agent-user-001 ps -p 1 -o comm=
```

删除前先备份容器内需要保留的数据。只做了 dumb-init 练习的读者无需执行本段。

```bash
# 给 systemd 预留正常关机的时间。仅当网络由本次创建且无人使用时才删除
docker stop -t 30 agent-user-001
docker rm agent-user-001
docker network rm agent-net
# 可选，检查是否还有其他 Sysbox 容器，卸载前必须先妥善处理它们
docker ps -aq | xargs -r docker inspect -f '{{.Name}} {{.HostConfig.Runtime}}'
# 若不再需要运行时，在维护窗口手动取消下一行注释。卸载可能重启 Docker
# sudo apt purge sysbox-ce
```

参考 [Sysbox 官方 systemd 示例](https://github.com/nestybox/sysbox/blob/master/docs/quickstart/systemd.md)。
