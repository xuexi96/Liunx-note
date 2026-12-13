# Docker 容器的创建、排查与清理

[返回目录](docker使用.md) · 上一章 [镜像](Docker镜像.md) · 下一章 [docker run 参数](docker_run_参数说明.md)

本章用一个名为 `lab-web` 的 Nginx 容器完成整个练习。需要本机 8080 端口空闲。没有本地镜像时，Docker 会自动拉取。

## 1. 先理解容器为什么退出

`docker run [Docker 选项] 镜像 [命令及参数]` 会**创建并启动新容器**。主进程结束，容器就会停止。可先运行一条短命令体验这个过程。

```bash
# 主进程 echo 打印完就退出，--rm 在退出后删除容器
docker run --rm ubuntu:24.04 echo 'hello docker'
# 交互实验。-i 保持标准输入打开，-t 分配伪终端
docker run --rm -it ubuntu:24.04 /bin/bash
```

提示符变化后，在**容器内**执行下面两行。此时 Bash 是容器主进程，退出会结束这个临时容器。

```bash
# 查看容器内的发行版，随后回到宿主机
cat /etc/os-release
exit
```

## 2. 后台运行一个网站

回到**宿主机**。`-d` 让客户端返回终端，实际维持运行的是镜像默认启动的 Nginx 前台进程。`-p` 等 Docker 选项必须放在镜像名之前。

```bash
# 只允许本机访问，8080 是宿主机端口，80 是 Nginx 监听端口
docker run -d \
  --name lab-web \
  -p 127.0.0.1:8080:80 \
  -e APP_ENV=lab \
  nginx:alpine
# 查看运行中的容器，再查看包括已退出容器的完整列表
docker ps
docker ps -a
# 查询 80/tcp 对应的宿主机地址，预期为 127.0.0.1:8080
docker port lab-web 80/tcp
# 预期看到 HTTP/1.1 200 OK
curl -I http://127.0.0.1:8080/
```

如果要把创建和启动分开，可以用以下独立练习。`create` 完成后状态是 `created`，`start -a` 启动并显示程序输出。

```bash
# 只创建，不立即执行
docker create --name lab-job alpine:3.22 echo 'job done'
docker start -a lab-job
# 此时任务已经结束，查看退出码，正常是 0
docker inspect -f '{{.State.ExitCode}}' lab-job
docker rm lab-job
```

## 3. 观察容器的运行状态

```bash
# 最近 10 行标准输出及错误输出，加上时间戳
docker logs --tail 10 --timestamps lab-web
# 查看进程列表和一次资源采样
docker top lab-web
docker stats --no-stream lab-web
# 查看完整配置以及两个常用字段
docker inspect lab-web
docker inspect -f '{{json .Mounts}}' lab-web
docker inspect -f '状态={{.State.Status}} 退出码={{.State.ExitCode}} 内存不足={{.State.OOMKilled}}' lab-web
# 仅打印示例变量，避免把完整环境中的口令发到日志
docker exec lab-web printenv APP_ENV
```

本例没有挂载，`.Mounts` 应是 `[]`。要连续观察，可分别在两个终端执行下面的命令。按 `Ctrl+C` 结束观察，网站继续运行。需要历史趋势时看 [cAdvisor](cAdvisor%28容器资源监控%29.md)。

```bash
# 终端 A 跟踪新日志，在浏览器刷新页面即可看到请求记录
docker logs -f --tail 5 lab-web
# 终端 B 实时查看 CPU、内存和网络用量
docker stats lab-web
```

## 4. 进入运行中的容器

```bash
# 在容器里单独执行一条命令，检查 Nginx 配置语法
docker exec lab-web nginx -t
# 再启动一个交互式 Shell。Alpine 镜像通常带 sh，没有 bash
docker exec -it lab-web sh
```

在**容器内**查看首页所在目录，然后退回宿主机。

```bash
# 查看当前身份和网站目录
id
ls -l /usr/share/nginx/html
exit
```

`exec` 启动了额外的进程，退出这个 Shell 后 Nginx 仍在运行。`docker attach lab-web` 会连接原有主进程的输入输出，按 `Ctrl+C` 可能把信号传给主进程。只读日志时用上节的 `logs`。

## 5. 在宿主机和容器之间复制文件

```bash
# 在宿主机创建练习目录，先把容器的默认首页备份出来
mkdir -p ~/docker-lab/container
cd ~/docker-lab/container
docker cp lab-web:/usr/share/nginx/html/index.html ./original.html
# 再从宿主机复制一份新首页进去
printf '%s\n' '<h1>Hello from lab-web</h1>' > index.html
docker cp ./index.html lab-web:/usr/share/nginx/html/index.html
# 应返回刚写入的 HTML
curl -fsS http://127.0.0.1:8080/
```

带 `容器名:` 的一端表示容器路径，另一端表示宿主机路径。目标父目录需已存在。`docker cp` 也能操作已停止的容器。复制只发生一次，以后改本地文件不会同步更新网站。持续共享文件请用[目录挂载](docker容器的文件挂载.md)。

## 6. 暂停、停止、再次启动

```bash
# 暂停所有进程，内存仍保留，期间网站不会正常响应
docker pause lab-web
docker ps --filter name=lab-web
# 恢复进程
docker unpause lab-web
# 通知主进程正常退出，等待最多 15 秒，超时后强制终止
docker stop -t 15 lab-web
# 此时应看到 Exited
docker ps -a --filter name=lab-web
# 使用原配置启动同一个容器，页面内容依然存在
docker start lab-web
curl --retry 5 --retry-connrefused -fsS http://127.0.0.1:8080/
# restart 相当于对同一个容器做一次停止和启动
docker restart lab-web
```

`start` 和 `restart` 不会更换镜像、端口或挂载。要改这些创建时的配置，先保存需要的数据，再用新参数重建容器。

## 7. 删除后重新创建，验证哪些文件会丢失

```bash
# 仅删除本章的容器。上面复制进去的新首页会随可写层消失
docker stop lab-web
docker rm lab-web
# 从同一个镜像重建，进入网站目录查看默认首页的前 3 行
docker run --rm nginx:alpine head -n 3 /usr/share/nginx/html/index.html
# 宿主机上的两份文件仍在
ls -l ~/docker-lab/container/
```

必要时可用 `docker rm -f lab-web` 强制结束并删除运行中的实验容器。服务可能来不及落盘，优先正常停止。若希望把改动做成镜像，删除前先阅读 [docker commit 示例](Docker镜像.md)。

## 8. 按症状排查

| 现象 | 示例命令 | 重点看什么 |
|---|---|---|
| 容器名已占用 | `docker ps -a --filter name=lab-web` | 已停止容器仍占用名字，可直接启动或另取名 |
| 后台启动后不见了 | `docker logs --tail 50 lab-web` | 检查主进程是否完成任务、命令是否拼错 |
| 网站无法访问 | `docker port lab-web` | 先核对宿主机端口，再确认应用监听容器内的对外接口 |
| 进程被终止 | `docker inspect -f '{{.State.OOMKilled}}' lab-web` | 为 true 时结合内存上限和宿主机日志排查 |
| 需要运行 systemd | `docker info --format '{{json .Runtimes}}'` | 查看已注册的运行时，再参考 [Sysbox 实例](安装sysbox.md) |
