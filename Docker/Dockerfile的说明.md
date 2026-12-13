# Dockerfile 构建镜像

[返回目录](docker使用.md) · 上一章 [网络](Docker网络.md) · 下一章 [Compose](Docker%20Compose说明.md)

[挂载练习](docker容器的文件挂载.md)中，网页留在宿主机。现在把网页复制到镜像，换一台机器只要拿到镜像就能启动同样的网站。需要构建 `ubuntu24-systemd:1.0` 的读者可直接看 [Sysbox 系统镜像](安装sysbox.md)。

## 1. 准备构建目录

```bash
# 所有操作都在独立目录进行，构建时只把需要的文件放在这里
mkdir -p ~/docker-lab/site
cd ~/docker-lab/site
printf '%s\n' '<h1>Docker lab v1</h1>' > index.html
# 限制构建上下文，避免把凭据、仓库历史或日志发给构建器
printf '%s\n' '.git' '.env' '*.key' '*.log' > .dockerignore
```

在这个目录新建文件 `Dockerfile`，文件名没有扩展名。保存以下内容。

```dockerfile
# syntax=docker/dockerfile:1
# 继承 Nginx 原来的启动入口和默认命令
FROM nginx:alpine

# 构建参数可由 --build-arg 传入，这里把版本写入镜像元数据
ARG VERSION=1.0
LABEL org.opencontainers.image.version="$VERSION"

# COPY 的源相对于构建上下文，目标 ./ 相对于 WORKDIR
WORKDIR /usr/share/nginx/html
COPY index.html ./
# 构建时就检查首页存在且非空，检查失败会停止构建
RUN test -s index.html

# 声明应用端口，实际发布由运行容器时的 -p 决定
EXPOSE 80
# 这个命令在容器内部执行，镜像里需要有对应工具
HEALTHCHECK --interval=10s --timeout=3s --retries=3 \
  CMD wget -qO- http://127.0.0.1/ >/dev/null || exit 1
```

## 2. 构建、运行、检查

```bash
cd ~/docker-lab/site
# 最后的点不可省略，它表示用当前目录作为构建上下文
docker build -f Dockerfile --build-arg VERSION=1.0 -t lab-site:1.0 .
# 查看标签和构建历史
docker image inspect -f '{{json .Config.Labels}}' lab-site:1.0
docker history lab-site:1.0
# 在后台启动，不挂载任何网页目录
docker run -d --name built-site -p 127.0.0.1:8085:80 lab-site:1.0
curl --retry 5 --retry-connrefused -fsS http://127.0.0.1:8085/
# 刚启动时是 starting，首次成功采样后为 healthy
docker inspect -f '{{.State.Health.Status}}' built-site
```

页面应返回 `<h1>Docker lab v1</h1>`。如果报 `COPY ... not found`，确认构建命令末尾指定的目录中有源文件，并检查 `.dockerignore`。`-f` 选择 Dockerfile，不会改变 `COPY` 的取文件位置。

## 3. 改动源码后为什么页面没变

```bash
# 只改本地文件。此时运行中的服务仍显示 v1
printf '%s\n' '<h1>Docker lab v2</h1>' > index.html
curl -fsS http://127.0.0.1:8085/
# 构建另一个标签，保留旧版供回退
docker build --build-arg VERSION=2.0 -t lab-site:2.0 .
# 直接读取新镜像内的首页，不占用端口
docker run --rm lab-site:2.0 cat /usr/share/nginx/html/index.html
# 替换旧容器，复用同一宿主机端口
docker stop built-site
docker rm built-site
docker run -d --name built-site -p 127.0.0.1:8085:80 lab-site:2.0
curl --retry 5 --retry-connrefused -fsS http://127.0.0.1:8085/
# 验证 v2 后清理容器，保留镜像和源码给 Compose 使用
docker stop built-site
docker rm built-site
```

修改 `index.html` 会使对应的 `COPY` 及后面的构建步骤重新执行。安装依赖耗时较长时，可先复制依赖清单并安装，再复制经常变化的业务代码。需要排除缓存影响时，可运行 `docker build --pull --no-cache -t lab-site:debug .`，其中 `--pull` 检查基础镜像更新，`--no-cache` 禁用步骤缓存。

## 4. 分清 RUN、CMD 和 ENTRYPOINT

| 指令 | 何时生效 | 作用 |
|---|---|---|
| `RUN` | 构建时，可有多条 | 执行命令，保留文件系统变更 |
| `ENTRYPOINT` | 启动时，最后一条生效 | 指定主程序，通常使用 JSON 数组形式 |
| `CMD` | 启动时，最后一条生效 | 提供默认命令，或作为入口程序的默认参数 |

### 4.1 RUN 的 Shell 状态

每条 Shell 形式的 `RUN` 会启动新的 Shell。希望在一条命令里使用的临时变量可以用 `export`，跨步骤保留的工作目录和环境变量分别用 `WORKDIR`、`ENV`。在 `~/docker-lab/site` 保存以下文件为 `Dockerfile.cli`。

```dockerfile
FROM ubuntu:24.04
WORKDIR /app
# 两次 RUN 共享写入的文件，第二次已经没有临时变量 NAME
RUN export NAME=Tom && echo "$NAME" > greeting.txt
RUN test -z "$NAME" && test -s greeting.txt
ENV APP_ENV=demo
# 显式指定要执行的程序，默认参数是要读的文件名
ENTRYPOINT ["cat"]
CMD ["greeting.txt"]
```

```bash
cd ~/docker-lab/site
docker build -f Dockerfile.cli -t lab-cli:1.0 .
# 实际执行 cat greeting.txt，输出 Tom
docker run --rm lab-cli:1.0
# 镜像名后的参数替换 CMD，实际执行 cat /etc/os-release
docker run --rm lab-cli:1.0 /etc/os-release
# 覆盖入口，实际执行 sh -c ...，输出 /app、demo
docker run --rm --entrypoint sh lab-cli:1.0 -c 'pwd; echo "$APP_ENV"'
```

若只写 `CMD ["cat", "greeting.txt"]` 且没有继承入口，`docker run --rm lab-cli:1.0 pwd` 在**重新构建这个变体后**会直接执行 `pwd`。若只写 `ENTRYPOINT ["cat"]`，则需提供文件名或标准输入。JSON 数组形式不会自动展开 `$APP_ENV`，需要 Shell 功能时显式调用 `sh -c`。

### 4.2 在同一层安装并清理 APT 索引

保存为 `Dockerfile.curl`。把更新索引、安装、清理放进同一条 `RUN`，避免旧索引缓存在先前镜像层中。`DEBIAN_FRONTEND` 只作用于安装命令。

```dockerfile
FROM ubuntu:24.04
RUN apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      ca-certificates curl git && \
    rm -rf /var/lib/apt/lists/*
ENTRYPOINT ["curl"]
CMD ["--version"]
```

```bash
# 默认打印版本，传参时改为请求一个网站的响应头
docker build -f Dockerfile.curl -t lab-curl:1.0 .
docker run --rm lab-curl:1.0
docker run --rm lab-curl:1.0 -I https://example.com/
```

## 5. 其他指令速查

以下是单条指令写法，使用时按基础镜像的文件、用户和程序调整。

| 指令 | 写法 | 注意事项 |
|---|---|---|
| `FROM` | `FROM alpine:3.22 AS builder` | 为构建阶段命名，可以有多个阶段 |
| `COPY` | `COPY --from=builder /out/app /usr/local/bin/app` | 从前一阶段复制产物，减少最终镜像中的工具 |
| `ADD` | `ADD app.tar.gz /app/` | 可解包本地 tar 归档，普通复制优先用 COPY |
| `ARG` | `ARG VERSION=1.0` | 构建期变量，不自动成为运行时环境变量 |
| `ENV` | `ENV TZ=Asia/Shanghai` | 保留在镜像配置里，时区数据需由镜像提供 |
| `USER` | `USER 1000:1000` | 影响后续 RUN 与默认运行身份，确保目录可写 |
| `VOLUME` | `VOLUME ["/data"]` | 声明卷挂载点，运行时可指定命名卷 |
| `STOPSIGNAL` | `STOPSIGNAL SIGTERM` | 定义正常停止时发给主进程的信号 |
| `SHELL` | `SHELL ["/bin/bash", "-c"]` | 调整后续 Shell 形式指令的解释器，镜像内必须有 Bash |
| `ONBUILD` | `ONBUILD COPY . /app` | 下游镜像以这个镜像为基础时触发 |

不要用 `ARG`、`ENV` 或先复制再删除的方式传递密钥。构建期凭据可用 [BuildKit secret 挂载](https://docs.docker.com/build/building/secrets/)。

```bash
# 可选清理。确认这些标签没有被其他容器使用后再执行
docker image rm lab-cli:1.0 lab-curl:1.0
# 如果不继续做 Compose 的版本切换练习，也可删除两版网站镜像
# docker image rm lab-site:1.0 lab-site:2.0
```
