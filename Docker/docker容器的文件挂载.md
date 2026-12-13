# Docker 文件挂载与数据卷

[返回目录](docker使用.md) · 上一章 [运行参数](docker_run_参数说明.md) · 下一章 [网络](Docker网络.md)

容器删除时可写层也会消失。选挂载方式时，先想清楚谁需要修改文件，以及数据要保留多久。

| 需求 | 选用方式 | 写法示例 |
|---|---|---|
| 在宿主机编辑网页或配置 | 绑定挂载（bind mount） | `-v /srv/site:/site:ro` |
| 让多个容器先后使用同一份持久数据 | 命名卷（volume） | `-v lab-data:/data` |
| 缓存只需保留到容器停止 | 临时内存挂载（tmpfs） | `--tmpfs /tmp:size=64m` |

## 一、用宿主机目录提供网页

```bash
# 在宿主机创建站点目录和首页
mkdir -p ~/docker-lab/mount/site
cd ~/docker-lab/mount
printf '%s\n' '<h1>version 1</h1>' > site/index.html
# 只读挂载，避免容器进程反过来修改宿主机网页
docker run -d --name lab-mount -p 127.0.0.1:8083:80 \
  --mount type=bind,src="$PWD/site",dst=/usr/share/nginx/html,readonly \
  nginx:alpine
# 第一次请求显示 version 1
curl --retry 5 --retry-connrefused -fsS http://127.0.0.1:8083/
# 在宿主机修改，再次请求应立即显示 version 2
printf '%s\n' '<h1>version 2</h1>' > site/index.html
curl -fsS http://127.0.0.1:8083/
# 检查 Type、Source、Destination 和 RW。只读时 RW 为 false
docker inspect -f '{{json .Mounts}}' lab-mount
docker stop lab-mount
docker rm lab-mount
```

相同目录的短写是 `-v "$PWD/site:/usr/share/nginx/html:ro"`。冒号左边是宿主机源，右边是容器内绝对路径。`ro` 表示只读，默认 `rw` 可读写。挂到非空目录会暂时遮住镜像中原有的内容。

```bash
# 在上面的 mount 目录执行，只挂一个文件，不共享同级目录
docker run --rm -v "$PWD/site/index.html:/page.html:ro" alpine:3.22 cat /page.html
# 需要写回宿主机时，让进程使用你的 UID 和 GID，避免新文件归 root 所有
docker run --rm --user "$(id -u):$(id -g)" -v "$PWD/site:/site:rw" \
  alpine:3.22 sh -c 'echo saved > /site/status.txt'
cat site/status.txt
```

路径拼错时，`-v` 可能把不存在的源路径创建为**目录**，单文件挂载就会报类型错误。`--mount type=bind` 默认在源不存在时报错，适合配置文件。源路径在 Docker 服务端解析，用远程 Docker 时先在远端准备目录。

## 二、删除容器后再读同一个卷

```bash
# 创建独立命名卷并加标签，先确认没有同名旧卷
docker volume ls
docker volume create --driver local --label project=docker-lab lab-data
# 第一个容器写入后自动删除。重定向放在引号里，由容器内的 sh 执行
docker run --rm -v lab-data:/data alpine:3.22 sh -c 'echo persisted > /data/message.txt'
# 第二个容器挂载同一个卷，应读到 persisted
docker run --rm --mount type=volume,src=lab-data,dst=/backup,readonly \
  alpine:3.22 cat /backup/message.txt
# 查看驱动、标签、Docker 管理的挂载点和占用该卷的容器
docker volume inspect lab-data
docker ps -a --filter volume=lab-data
```

`-v lab-data:/data` 左边没有斜杠，Docker 将它当卷名。只写 `-v /data` 会分配匿名卷。`--rm` 会清理随容器创建的匿名卷，命名卷仍保留。新空卷首次挂到镜像中有文件的目录时，Docker 默认把该目录内容复制进卷。需要跳过复制可写 `--mount type=volume,src=lab-data,dst=/data,volume-nocopy`。

## 三、备份并实际恢复一次

下面的文件备份适合静态文件或已停止写入的卷。数据库运行期间直接打包可能得到不一致的文件，请使用数据库自身的备份工具或先正常停库。

```bash
# 宿主机接收归档，原卷始终只读。-C 避免把 data 目录本身再套一层
mkdir -p ~/docker-lab/mount/backup
cd ~/docker-lab/mount/backup
docker run --rm -v lab-data:/data:ro alpine:3.22 tar -czf - -C /data . > lab-data.tar.gz
# 检查归档，应包含 ./message.txt
tar -tzf lab-data.tar.gz
# 恢复到新空卷，防止覆盖原数据。-i 将归档从标准输入传进容器
docker volume create lab-restore
docker run --rm -i -v lab-restore:/data alpine:3.22 tar -xzf - -C /data < lab-data.tar.gz
docker run --rm -v lab-restore:/data:ro alpine:3.22 cat /data/message.txt
```

输出仍为 `persisted` 才说明恢复成功。确认不需要实验卷后，单独执行下面的删除命令，归档文件仍在宿主机。

```bash
# 不可撤销。若提示 in use，先用 docker ps -a --filter volume=lab-data 查占用者
docker volume rm lab-restore lab-data
```

## 四、按需选择其他存储

`docker volume create` 的 `--driver` 指定驱动，`--label` 添加标签，`--opt` 向驱动传递一个选项，可重复。Linux 的 local 驱动将 `type`、`device`、`o` 分别作为文件系统类型、来源和挂载选项。以下三个例子互相独立。

```bash
# 1. 为指定宿主机目录起一个卷名，实际文件保存在 /mnt/docker-lab-bind
sudo mkdir -p /mnt/docker-lab-bind
docker volume create --driver local --opt type=none \
  --opt device=/mnt/docker-lab-bind --opt o=bind lab-bind
docker run --rm -v lab-bind:/data:ro alpine:3.22 ls -la /data
docker volume rm lab-bind
```

```bash
# 2. 仅在已有 NFS 导出时使用。替换服务器和导出路径，确认该宿主机获准访问
docker volume create --driver local --opt type=nfs \
  --opt o=addr=192.168.2.100,nfsvers=4,ro --opt device=:/data lab-nfs
# 创建卷成功不代表能挂载，首次启动容器时才会实际访问 NFS
docker run --rm -v lab-nfs:/data:ro alpine:3.22 ls -la /data
docker volume rm lab-nfs
```

```bash
# 3. 为单个容器分配临时空间，容器停止时数据消失
docker run --rm --tmpfs /cache:size=64m alpine:3.22 df -h /cache
# 也可通过 local 驱动创建 tmpfs 卷，最后一次卸载后内容消失，卷名仍在
docker volume create --driver local --opt type=tmpfs \
  --opt device=tmpfs --opt o=size=100m,uid=1000 lab-tmp
docker run --rm -v lab-tmp:/cache alpine:3.22 df -h /cache
docker volume rm lab-tmp
```

## 五、绑定目录报 Permission denied 怎么办

### 1. 先确定权限问题在哪一层

先看 `docker inspect -f '{{json .Mounts}}' lab-acl` 中的 `RW`。只读挂载需要重建并改为读写。读写挂载还要满足 Linux 权限，内核按数字 UID、GID、权限位和 ACL 判断访问权限。下面以没有用户命名空间映射的普通 Linux Docker 为例。

### 2. 创建一个非 root 测试容器

```bash
# 使用全新的实验目录。若目录已存在，请另选路径，避免影响真实业务文件
sudo mkdir -m 0755 /mnt/docker-lab-acl
docker run -d --name lab-acl --user 65532:65532 \
  -v /mnt/docker-lab-acl:/app/data alpine:3.22 sleep 3600
# 预期 UID 和 GID 都是 65532，目录属于 0:0
docker exec lab-acl id
docker exec lab-acl ls -ldn /app/data
# 授权前应提示 no-write
docker exec lab-acl sh -c 'test -w /app/data || echo no-write'
```

### 3. 安装 ACL 工具

在宿主机执行：

```bash
sudo apt update
sudo apt install -y acl
```

ACL（Access Control List，访问控制列表）允许在不改变文件所有者的情况下，为指定用户或用户组单独设置访问权限。

### 4. 为指定 UID 授予权限

```bash
# 只修改本次实验目录的访问权限
sudo setfacl -R -m u:65532:rwX /mnt/docker-lab-acl
```

参数说明：

| 参数 | 说明 |
|---|---|
| `-R` | 递归处理目录及其子目录、文件 |
| `-m` | 修改 ACL 权限 |
| `u` | 指定用户 |
| `65532` | 用户 UID |
| `r` | 读取权限 |
| `w` | 写入权限 |
| `X` | 为目录以及已有执行权限的文件授予执行权限 |

使用大写 `X` 而不是小写 `x`，可以避免给所有普通文件添加不必要的执行权限。

### 5. 设置默认 ACL

为了让以后在目录中创建的文件和子目录能够继承相应的 ACL，需要设置默认 ACL。

```bash
# 在已有的每层目录上设置继承规则
sudo find /mnt/docker-lab-acl -type d \
  -exec setfacl -m d:u:65532:rwx {} +
```

参数说明：

| 参数 | 说明 |
|---|---|
| `-type d` | 仅查找目录 |
| `-exec` | 对查找到的目录执行命令 |
| `d:` | 设置默认 ACL |
| `{}` | 查找到的目录路径 |
| `+` | 批量传递目录路径，减少命令执行次数 |

默认 ACL 只能够设置在目录上。新建文件和子目录会继承 ACL，但实际有效权限仍然受到文件创建模式及 ACL mask 的限制。

### 6. 查看 ACL 权限

```bash
# -n 直接显示数字 UID，注意 mask 一栏
getfacl -n /mnt/docker-lab-acl
```

也可以通过以下命令查看数字 UID 和 GID：

```bash
ls -ldn /mnt/docker-lab-acl
```

如果普通权限位后面出现 `+`，通常表示该目录设置了扩展 ACL。

```text
drwxrwxr-x+ 2 root root 4096 /mnt/docker-lab-acl
```

### 7. 验证容器读写权限

第 2 步已经将宿主机 `/mnt/docker-lab-acl` 挂载到容器的 `/app/data`。先复查映射后的目录，再尝试写入。

```bash
docker exec lab-acl ls -ldn /app/data
```

执行以下命令，宿主机应能看到 UID 65532 创建的文件。

```bash
# 在容器内写入，在宿主机确认数字 UID 和 GID，然后删除测试文件
docker exec lab-acl touch /app/data/test.txt
ls -ln /mnt/docker-lab-acl/test.txt
docker exec lab-acl rm /app/data/test.txt
```

### 8. 撤销 ACL 授权

删除指定用户的访问 ACL：

```bash
sudo setfacl -R -x u:65532 /mnt/docker-lab-acl
```

删除指定用户的默认 ACL：

```bash
sudo find /mnt/docker-lab-acl -type d \
  -exec setfacl -x d:u:65532 {} +
```

### 9. 注意事项

- ACL 不会改变原有文件的所有者。
- ACL 无法绕过 Docker 的只读挂载（`:ro`）限制。
- `docker exec lab-acl id` 获取的是默认 exec 用户，不一定是容器内部应用进程实际使用的用户。
- 如果使用 Sysbox、Rootless Docker 或 userns-remap，需要考虑容器内外 UID 和 GID 的映射关系。


```bash
# 再次检查写权限，预期回到 no-write。只移除空的实验目录
docker exec lab-acl sh -c 'test -w /app/data || echo no-write'
docker stop lab-acl
docker rm lab-acl
sudo rmdir /mnt/docker-lab-acl
```
