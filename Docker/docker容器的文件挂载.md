# Docker文件挂载
Docker容器的文件挂载方式有两种，一种是直接挂载的宿主机上，一种是通过Docker volume

# 直接挂载宿主机的目录
```bash
docker run -d \
   -v /home/user1:/root/user1 \
   ubuntu:24.04

```
home/user1是宿主机的目录，注意宿主机的目录必须存在
/root/user1是容器的目录，如果容器/root/user1下面有文件，宿主机没有，容器中的文件将被隐藏

# 通过容器的数据卷挂载
创建数据卷的命令
```bash
docker volume create [OPTIONS] [VOLUME]

```
普通 Docker 常用参数
|参数	|默认值	| 作用|
| --- | --- | --- |
|-d, --driver|	local|	指定数据卷驱动|
|-o, --opt	|无	|设置驱动特定参数，可重复使用|
|--label	|无	|为数据卷添加元数据标签|

--opt参数说明
|选项|	作用|	示例|
| --- | --- | ---|
|type	|指定挂载文件|系统类型|	type=nfs|
|device	|指定挂载来源	device=/mnt/data|
|o	|指定 Linux mount 挂载选项|	o=bind|

使用宿主机指定目录
```bash
sudo mkdir -p /mnt/mydata

docker volume create \
  --driver local \
  --opt type=none \
  --opt device=/mnt/mydata \
  --opt o=bind \
  mydata

```
实际数据存储在 /mnt/mydata，但 docker volume inspect 中的 Mountpoint 仍通常是 Docker 管理的卷路径

使用 NFS 网络存储
```bash
docker volume create \
  --driver local \
  --opt type=nfs \
  --opt o=addr=192.168.2.100,rw \
  --opt device=:/data \
  nfsdata
```

使用 tmpfs 内存存储
```bash
docker volume create \
  --driver local \
  --opt type=tmpfs \
  --opt device=tmpfs \
  --opt o=size=100m,uid=1000 \
  tmpdata
```


## 创建数据卷
创建普通命名卷
```bash
 docker volume create mydata
```
挂载到容器
```bash
docker run -d \
    -v mydata:/root/user1
    ubuntu:24.04
```

Docker 数据卷的其他命令

查看卷
```bash
docker volume ls
```

查看卷详细配置
```bash
docker volume inspect mydata
```
## Docker 挂载的文件权限

### 1. 权限原理

假设宿主机的 `/mnt/data` 目录属于 `root:root`，Docker 容器以非 root 用户（例如 ffgy）运行。

当宿主机目录通过 Bind Mount 挂载到容器时，Docker 不会自动修改目录的所有者及访问权限。因此，如果容器运行用户没有相应的权限，就无法读取或写入该目录。

Linux 内核判断文件访问权限使用的是 **UID（用户 ID）和 GID（用户组 ID），而不是用户名**。

在普通 Docker 环境下，容器内外相同的 UID 对应相同的数字用户身份。

### 2. 获取容器运行用户的 UID 和 GID

通过下面的命令获取容器默认执行用户的 UID 和 GID，其中 `my-container` 是容器名称。

```bash
docker exec my-container id
```

输出示例：

```text
uid=65532(nonroot) gid=65532(nonroot) groups=65532(nonroot)
```

### 3. 安装 ACL 工具

在宿主机执行：

```bash
sudo apt install acl -y
```

ACL（Access Control List，访问控制列表）允许在不改变文件所有者的情况下，为指定用户或用户组单独设置访问权限。

### 4. 为指定 UID 授予权限

```bash
sudo setfacl -R -m u:65532:rwX /mnt/data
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
sudo find /mnt/data -type d \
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
getfacl /mnt/data
```

也可以通过以下命令查看数字 UID 和 GID：

```bash
ls -ldn /mnt/data
```

如果普通权限位后面出现 `+`，通常表示该目录设置了扩展 ACL。

```text
drwxrwxr-x+ 2 root root 4096 /mnt/data
```

### 7. 验证容器读写权限

假设宿主机 `/mnt/data` 挂载到容器的 `/app/data`。

```bash
docker exec my-container ls /app/data
```

测试创建文件：

```bash
docker exec my-container touch /app/data/test.txt
```

测试删除文件：

```bash
docker exec my-container rm /app/data/test.txt
```

### 8. 撤销 ACL 授权

删除指定用户的访问 ACL：

```bash
sudo setfacl -R -x u:65532 /mnt/data
```

删除指定用户的默认 ACL：

```bash
sudo find /mnt/data -type d \
  -exec setfacl -x d:u:65532 {} +
```

### 9. 注意事项

- ACL 不会改变原有文件的所有者。
- ACL 无法绕过 Docker 的只读挂载（`:ro`）限制。
- `docker exec my-container id` 获取的是默认 exec 用户，不一定是容器内部应用进程实际使用的用户。
- 如果使用 Sysbox、Rootless Docker 或 userns-remap，需要考虑容器内外 UID 和 GID 的映射关系。
