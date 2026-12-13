# Docker 使用指南

第一次使用时，先在一台 Ubuntu 主机上跑通本页，再按表格顺序学习。只想查一个操作，可以直接打开对应章节。每章会创建自己的示例资源，做完一章可以先清理再继续。

| 顺序 | 教程 | 做完能验证什么 |
|---|---|---|
| 1 | [Docker 镜像](Docker镜像.md) | 拉取 Nginx、查看默认命令、离线传输镜像 |
| 2 | [Docker 容器](Docker容器.md) | 启动网站、替换首页、查看日志、停止和恢复 |
| 3 | [docker run 参数](docker_run_参数说明.md) | 组合端口、用户、资源限制、健康检查等选项 |
| 4 | [文件挂载与数据卷](docker容器的文件挂载.md) | 修改宿主机文件让网站立即生效，备份和恢复数据 |
| 5 | [Docker 网络](Docker网络.md) | 容器之间按名称通信，从局域网访问服务 |
| 6 | [Dockerfile](Dockerfile的说明.md) | 把网页打包成可重复构建的镜像 |
| 7 | [Docker Compose](Docker%20Compose说明.md) | 一份配置启动多个服务，检查、更新和回滚 |
| 8 | [私有镜像仓库](Docker%20Registry本地镜像.md) | 推送和拉取镜像，配置 HTTPS 和访问权限 |
| 9 | [cAdvisor 监控](cAdvisor%28容器资源监控%29.md) | 按容器查看 CPU 和内存采样 |
| 10 | [Sysbox](安装sysbox.md) | 运行以 systemd 为主进程的系统容器 |

## 1. 先分清几个对象

以访问网页为例，**镜像**里有 Nginx 程序和默认首页，**容器**是用镜像创建的一次运行实例。一个镜像可以启动多个容器，每个容器有自己的可写层。停止再启动时可写层仍在，删除容器时会一起删除。需要保留的内容可以放在宿主机目录或**数据卷**中。

运行 Docker 服务的机器叫**宿主机**。终端里的 Docker 客户端把请求发送给 Docker 服务。若连接远程服务，端口和挂载路径都属于远程宿主机。本文假定客户端与服务在同一台机器。

- 示例环境为 Ubuntu 24.04、systemd、普通有 sudo 权限的用户和 Bash。Windows 上请在相应 Linux 环境中练习。Docker Desktop 用户可直接检查版本，跳过 Linux 服务配置。
- 默认在宿主机执行 Bash 代码块。`#` 开头的是注释。多行命令末尾的 `\` 必须紧贴换行，后面不能有空格。配置块要保存到文中指定的文件。
- 示例使用 `~/docker-lab` 下的独立目录。首次操作请确认同名文件、容器、卷和端口未被使用。后续步骤依赖上一步成功，遇到报错先停下排查。

## 2. 安装 Docker Engine 和 Compose

已有 Docker 的机器先执行下列检查。能看到 Client、Server 版本以及 Compose 版本，就跳到第 4 节。仅有 Client 时先看第 6 节。

```bash
# 查看客户端当前连接的环境、客户端和服务端版本
docker context show
docker version
# 本教程用空格分隔的 Compose 子命令
docker compose version
```

新机器选下面**一种**安装方式即可。不要在同一台机器上混装发行版的 `docker.io` 和 Docker 官方的 `docker-ce`。已有线上容器时，先确认安装来源和数据备份，再按对应来源升级。

### 方式 A：Ubuntu 24.04 自带软件源

```bash
# 刷新索引，检查软件包是否有可安装版本（Candidate）
sudo apt update
apt-cache policy docker.io docker-compose-v2 docker-buildx
# 安装引擎、Compose、构建插件和后续示例用到的工具
sudo apt install -y docker.io docker-compose-v2 docker-buildx curl jq openssl
```

如果没有候选版本，检查 Ubuntu 的 universe 软件源，或在未安装引擎的新机器上改用方式 B。

### 方式 B：Docker 官方 APT 源

以下适用于受支持的 Ubuntu 或 Debian 正式版。在同一个终端执行，避免把 Debian 的仓库地址写到 Ubuntu 主机上。衍生发行版请先查官方安装说明。

```bash
# 确认 ID 为 ubuntu 或 debian，并记下发行版代号，例如 noble
. /etc/os-release
printf '%s %s\n' "$ID" "$VERSION_CODENAME"
# 安装下载工具，为签名密钥准备目录
sudo apt update
sudo apt install -y ca-certificates curl jq openssl
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL "https://download.docker.com/linux/$ID/gpg" -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc

# 写入专用软件源文件。这里的 EOF 不加引号，允许 Bash 展开变量
sudo tee /etc/apt/sources.list.d/docker.sources >/dev/null <<EOF
Types: deb
URIs: https://download.docker.com/linux/$ID
Suites: $VERSION_CODENAME
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF

# 重新读取软件源，再安装同一来源的一组软件包
sudo apt update
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
```

参考 [Ubuntu 官方安装步骤](https://docs.docker.com/engine/install/ubuntu/) 和 [Debian 官方安装步骤](https://docs.docker.com/engine/install/debian/)。

## 3. 启动服务并配置权限

```bash
# 立即启动，并设置开机自动启动
sudo systemctl enable --now docker
# 预期输出 active，随后能看到服务端版本
sudo systemctl is-active docker
sudo docker version
docker compose version
docker buildx version
```

后续示例假设当前用户可以运行 Docker。你可以继续给 Docker 命令加 `sudo`。如果是自己的开发机，也可以将可信用户加入 `docker` 组。该组权限接近宿主机 root，不能随意授予共享机器上的普通账号。

```bash
# 可选。-aG 表示追加附加组，保留原有组
sudo usermod -aG docker "$USER"
# 重新登录即可生效，也可先打开一个使用新组的子 Shell
newgrp docker
```

## 4. 第一次运行

```bash
# 打印 Hello from Docker! 后程序正常退出，--rm 自动删除这个临时容器
docker run --rm hello-world
# 在后台启动 Nginx，仅把宿主机本地的 8080 转到容器的 80
docker run -d --name first-web -p 127.0.0.1:8080:80 nginx:alpine
# 查看状态和端口。第一次启动可能需要等几秒
docker ps --filter name=first-web
curl -I http://127.0.0.1:8080/
# 查看刚才那次请求的日志
docker logs --tail 5 first-web
```

看到 `HTTP/1.1 200 OK`，说明从宿主机到容器内网站的访问已打通。浏览器也可以打开 <http://127.0.0.1:8080/>。如果在服务器上通过 SSH 操作，浏览器中的 `127.0.0.1` 指向浏览器所在的机器。

```bash
# 释放 8080，供下一章使用。已下载的镜像保留
docker stop first-web
docker rm first-web
```

## 5. 可选配置 Docker Hub 镜像加速

能正常拉取时可跳过。加速地址由可信的镜像服务提供商提供，只针对 Docker Hub。自建推送仓库见[私有镜像仓库](Docker%20Registry本地镜像.md)。下面用示例域名演示格式，**保存前换成实际可用的地址**。原笔记中的第三方地址如 `https://docker.1ms.run`、`https://docker.m.daocloud.io`、`https://docker.xuanyuan.me` 需自行确认可用性和信任关系。

```bash
# 只针对 Linux 系统服务。若原配置存在，先保留一份带时间戳的备份
sudo mkdir -p /etc/docker
if sudo test -f /etc/docker/daemon.json; then
  backup="/etc/docker/daemon.json.$(date +%Y%m%d-%H%M%S).bak"
  sudo cp -a /etc/docker/daemon.json "$backup"
  printf '备份路径 %s\n' "$backup"
fi
# 已有其他配置时，仅在最外层对象内合并 registry-mirrors 键
sudoedit /etc/docker/daemon.json
```

新文件的格式如下。JSON 不支持注释，同级键之间用逗号分隔，最后一项没有尾逗号。

```json
{
  "registry-mirrors": ["https://mirror.example.com"]
}
```

```bash
# 验证通过才重启。重启可能中断运行中的服务，请选维护时段
sudo dockerd --validate --config-file=/etc/docker/daemon.json && sudo systemctl restart docker
# 查看 Registry Mirrors 配置，再实际拉取一次
docker info --format '{{json .RegistryConfig.Mirrors}}'
docker pull nginx:alpine
```

修改 `daemon.json` 无需重新加载 systemd 单元。如果重启失败，查看日志，恢复本次备份或在编辑器里撤销刚新增的键，再验证和启动。

```bash
# 仅在同一终端且本次确实创建了备份时执行恢复
if [ -n "${backup:-}" ] && sudo test -f "$backup"; then
  sudo cp -a "$backup" /etc/docker/daemon.json
  sudo dockerd --validate --config-file=/etc/docker/daemon.json && sudo systemctl restart docker
fi
```

## 6. 常见问题

| 现象 | 先执行的检查 | 处理方法 |
|---|---|---|
| Cannot connect to the Docker daemon | `sudo systemctl status docker --no-pager` | 检查服务状态和当前 context，确认连的是本机 |
| 服务启动失败 | `sudo journalctl -u docker -n 60 --no-pager` | 找到首条配置错误，回到第 5 节验证 JSON |
| docker.sock 权限不足 | `id -nG` | 检查是否有 docker 组，重新登录或使用 sudo |
| 拉取超时 | `curl -I https://registry-1.docker.io/v2/` | 返回 401 说明该终端能连到认证入口，继续检查守护进程的代理和 DNS |
| 8080 已占用 | `sudo ss -lntp 'sport = :8080'` | 换成 `-p 127.0.0.1:8081:80`，访问时同步改成 8081 |
| 磁盘不足 | `docker system df -v` | 先定位占用空间的对象，确认数据归属后再清理 |

下一步阅读 [Docker 镜像](Docker镜像.md)，了解第一次运行时 Docker 下载了什么。
