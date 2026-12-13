# Docker 镜像的获取、检查和迁移

[返回目录](docker使用.md) · 下一章 [运行容器](Docker容器.md)

本章只需已经启动的 Docker。先下载网站镜像，再给它起别名、导出、恢复，最后演示如何把临时改动保存为镜像。

## 1. 搜索并拉取镜像

镜像引用的一般形式为 `仓库地址/命名空间/镜像名:标签`。`nginx:alpine` 是 `docker.io/library/nginx:alpine` 的简写。省略标签会使用 `latest`，这个名字不保证一定是最新发布的版本。

```bash
# 在 Docker Hub 搜索，最多返回 5 条，关注 NAME 和 OFFICIAL 列
docker search --limit 5 nginx
# 下载 Alpine 版本。已有的相同镜像层会复用
docker pull nginx:alpine
# 列出本地镜像。第二行用简写，只看 nginx
docker image ls
docker images nginx
# 只输出本地镜像 ID，便于在脚本里引用
docker images -q nginx:alpine
```

拉取时提示 `Image is up to date` 表示本地已是该标签当前指向的版本。重新拉取只更新本地标签，已创建的容器仍用旧镜像，更新服务要重新创建容器。

## 2. 看懂镜像的默认设置

```bash
# 完整元数据是一个 JSON 数组
docker image inspect nginx:alpine
# 只取启动入口、默认参数和声明的端口
docker image inspect -f '入口={{json .Config.Entrypoint}} 参数={{json .Config.Cmd}} 端口={{json .Config.ExposedPorts}}' nginx:alpine
# 查看构建历史，定位体积较大的层
docker history nginx:alpine
# 查看系统、CPU 架构和仓库摘要
docker image inspect -f '{{.Os}}/{{.Architecture}} {{json .RepoDigests}}' nginx:alpine
```

正常会看到端口 `80/tcp` 和包含 `nginx`、`daemon off;` 的启动参数。端口声明不会自动向宿主机开放端口。关于启动参数的覆盖规则见 [Dockerfile](Dockerfile的说明.md)。

**标签**可以更新，**仓库摘要**定位具体内容。要在其他机器拉取同一版本，可记录实际的 `仓库名@sha256:…`。本地构建但未推送的镜像可能没有仓库摘要。

```bash
# 从刚拉取的镜像提取完整引用，确认后按摘要再次拉取
ref=$(docker image inspect -f '{{index .RepoDigests 0}}' nginx:alpine)
printf '%s\n' "$ref"
docker pull "$ref"
```

## 3. 添加标签，导出和恢复

```bash
# 为相同镜像增加本地标签，不会再复制一份镜像层
docker tag nginx:alpine lab-nginx:1.0
docker images --filter reference='lab-nginx:*'
# 在宿主机准备目录，将镜像连同指定标签保存到 tar 包
mkdir -p ~/docker-lab/images
cd ~/docker-lab/images
docker save -o lab-nginx.tar lab-nginx:1.0
# 生成校验文件，跨主机传输时两个文件一起复制
sha256sum lab-nginx.tar > lab-nginx.tar.sha256
# 删除刚加的别名，原来的 nginx:alpine 仍然可用
docker rmi lab-nginx:1.0
# 在接收端的文件目录内执行。也可在本机模拟恢复
sha256sum -c lab-nginx.tar.sha256 && docker load -i lab-nginx.tar
docker run --rm lab-nginx:1.0 nginx -v
```

看到 `Loaded image: lab-nginx:1.0` 和 Nginx 版本即为成功。`save/load` 搬运镜像、层和标签，不包含容器可写层或挂载数据。`export/import` 只搬运容器文件系统快照，会丢失镜像历史和原有启动配置。需要备份数据卷时看[卷备份与恢复](docker容器的文件挂载.md)。

### 可选：通过 SSH 直接传输

将示例中的 `vm1@192.168.2.130` 换成有 Docker 权限且能 SSH 登录的目标账号。目标平台需要能运行该镜像。

```bash
# 源主机导出并压缩，远端 Docker 直接从标准输入读压缩流
set -o pipefail
docker save lab-nginx:1.0 | gzip | ssh vm1@192.168.2.130 'docker load'
# 在远端确认镜像和标签
ssh vm1@192.168.2.130 'docker image ls lab-nginx:1.0'
```

## 4. 用 commit 保存容器内的临时修改

以下练习用一个会自动退出的 Alpine 容器。先向可写层写文件，再让新镜像默认读取它。已停止的容器也能提交。

```bash
# 这里特意不加 --rm，保留退出后的容器供 commit 使用
docker run --name image-draft alpine:3.22 sh -c 'mkdir -p /app && echo hello > /app/message.txt'
# A 表示新增，C 表示修改，D 表示删除
docker diff image-draft
# 简单提交，随后显式指定读取命令
docker commit image-draft agent-base:1.0
docker run --rm agent-base:1.0 cat /app/message.txt
# 在提交时设置新镜像的工作目录、环境变量和默认命令
docker commit \
  --change 'WORKDIR /app' \
  --change 'ENV APP_ENV=demo' \
  --change 'CMD ["cat", "message.txt"]' \
  image-draft agent-base:1.1
# 不再指定命令，也应该打印 hello
docker run --rm agent-base:1.1
```

`--change` 每次接受一条支持的 Dockerfile 指令，可以重复使用。其他例子有 `--change 'USER 1000'`、`--change 'EXPOSE 8080'`、`--change 'LABEL version=1.1'`、`--change 'VOLUME /data'`、`--change 'ENTRYPOINT ["cat"]'` 和 `--change 'ONBUILD RUN echo hello'`。使用入口程序时注意同时调整默认参数。

提交不会保留运行中进程的内存、挂载内容、网络、端口映射、重启策略或资源上限。写进可写层的密钥和镜像环境变量可能随镜像传播。长期维护时推荐用 [Dockerfile](Dockerfile的说明.md) 记录每一步。

## 5. 删除示例资源

```bash
# 先找依赖指定镜像的容器，包括停止状态
docker ps -a --filter ancestor=agent-base:1.1
# 只删除本章创建的草稿容器和三个本地标签
docker rm image-draft
docker image rm agent-base:1.0 agent-base:1.1 lab-nginx:1.0
# 确认下一章要用的原始镜像仍在
docker image ls nginx:alpine
```

按标签删除时，若还有其他标签指向同一镜像，通常只移除这个名字。遇到 `conflict` 先确认容器和其他标签的归属。`docker rmi -f lab-nginx:1.0` 是强制移除示例，可能同时影响引用关系，也无法解决所有冲突。练习中无需执行。备份文件仍在 `~/docker-lab/images`。
