# 使用 Python 操作 Docker

本教程分为两部分。前半部分使用同步 Docker SDK，从客户端通过 SSH 操作 Linux 宿主机。后半部分介绍 [Linux 上的 aiodocker 异步操作](#在-linux-上使用-aiodocker-异步操作-docker)，包括本机连接和远程连接。

示例中的远程用户名为 `ffgy`，Docker 宿主机 IP 为 `192.168.2.204`，SSH 端口为 `22`。请按实际环境替换。**宿主机**指运行 Docker Engine 的机器，**容器**是 Docker 启动的隔离环境，**客户端**是运行 Python 脚本的机器。

第一次练习端口映射时，可以直接看“创建并启动容器”中的示例二。这个例子只需要普通 Docker 环境。

## 连接前的准备

### 检查远程用户的 Docker 权限

在 **Linux 宿主机**上以目标用户执行 `docker version` 和 `docker ps`。需要能看到服务端版本并正常列出容器。若使用常规的 rootful Docker，且因套接字权限不足无法访问，可由管理员执行以下命令。

```bash
getent group docker || sudo groupadd docker
sudo usermod -aG docker ffgy
```

退出 SSH 并重新登录后，再用 `id -nG` 和 `docker ps` 验证。**加入 `docker` 组通常意味着拥有宿主机的 root 级权限**，只应授权给受信任的用户。Rootless Docker 通常使用该用户自己的套接字，无需按上述方式加组。

### 配置ssh密钥

在 **Windows PowerShell** 中查看公钥。若尚未生成密钥，先执行 `ssh-keygen -t ed25519 -C "docker-python"`，不要覆盖已有私钥。

```powershell
Get-Content "$HOME\.ssh\id_ed25519.pub"
```

以目标用户登录 **Linux 宿主机**，将上面显示的整行公钥追加到 `authorized_keys`，保留已有条目。私钥留在 Windows 本机。

```bash
mkdir -p ~/.ssh
chmod 700 ~/.ssh
vim ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys

sudo systemctl restart ssh
```


首次连接前按 [SSH 客户端教程](./python的SSH的客户端.md#首次连接前的准备) 核对服务器主机密钥指纹。在 PowerShell 中确认远程用户可以非交互地运行 Docker CLI。

```powershell
ssh -p 22 ffgy@192.168.2.204
# 登录成功后输入 exit，回到 PowerShell 再执行下面的命令
ssh -o BatchMode=yes -p 22 ffgy@192.168.2.204 "docker version && docker ps -a"
```

若私钥有口令，请先让所用 SSH 客户端能通过代理读取已解锁的密钥。多个 SSH 客户端可能使用不同的代理和配置文件。切换主机后需单独核对指纹和登录权限。

### 安装 Python 库

本节使用 Python 3.10 或更高版本。请在运行同步脚本的电脑上安装 Docker SDK 和 SSH 依赖，异步库的安装步骤见最后一章。

```powershell
python -m pip install "docker[ssh]"
```

## 同步连接并查看容器列表

`DockerClient` 连接的是远程 Docker Engine。`use_ssh_client=True` 调用本机 PATH 中的 `ssh`，并在远端运行 `docker system dial-stdio`。省略此参数时，SDK 默认使用 Paramiko。两种方式都需要远端可执行 `docker`，本机无需启动 Docker Desktop。

```python
from contextlib import closing

import docker

with closing(docker.DockerClient(
    base_url="ssh://ffgy@192.168.2.204:22",
    use_ssh_client=True,
)) as client:
    print("连接正常：", client.ping())
    print("服务端版本：", client.version()["Version"])
    # 获取容器列表，逐个读取容器的短 ID、名称和当前状态
    containers = client.containers.list(all=True)
    for container in containers:
        print({
            "id": container.short_id,  # 容器 ID 的前 12 位
            "name": container.name,    # 创建容器时指定的名称
            "status": container.status,  # 例如 running、exited
        })
```

`all=True` 包含已停止的容器。`closing()` 确保在退出代码块时调用 `client.close()`。

## 创建 Docker 网络

以下操作会修改远程主机。每节中的 Linux 命令和 Python 代码是同一操作的两种写法，任选一种即可。先检查 `docker network ls` 和宿主机路由，确保网络名不存在，所选子网与已有网段不冲突。

示例使用支持 IPv4 `routed` 网关模式的 Docker Engine（28.0 或更高版本）。

```bash
docker network create \
  --driver bridge \
  --subnet 172.26.0.0/24 \
  -o com.docker.network.bridge.gateway_mode_ipv4=routed \
  agent-routed
```

```python
from contextlib import closing

import docker
from docker.types import IPAMConfig, IPAMPool

with closing(docker.DockerClient(base_url="ssh://ffgy@192.168.2.204:22")) as client:
    # IPAM 用于管理地址池。后面分配的固定 IP 必须属于这个网段。
    ipam = IPAMConfig(pool_configs=[IPAMPool(subnet="172.26.0.0/24")])

    # 创建自定义 bridge 网络并指定 IPv4 网关模式
    network = client.networks.create(
        name="agent-routed",
        driver="bridge",
        ipam=ipam,
        options={"com.docker.network.bridge.gateway_mode_ipv4": "routed"},
    )
    print("网络 ID：", network.id)
    print("网络名称：", network.name)
```

下文同步示例使用 SDK 默认的 Paramiko 连接。若密钥只在系统 OpenSSH 中可用，可按前面的连接示例添加 `use_ssh_client=True`。

## 创建并启动容器

| 示例 | 使用场景 | 访问方式 |
| --- | --- | --- |
| 一、固定 IP | 自定义 `routed` 网络，直接访问容器 | `172.26.0.2:9080` |
| 二、固定宿主机端口 | 默认 `bridge` 网络，使用 NAT 转发 | `192.168.2.204:9090` |
| 三、挂载目录并设置环境变量 | 在示例一的基础上持久化应用配置 | `172.26.0.2:9080` |

每个示例都给出完整命令和 Python 代码，选择一种执行。示例一和三假设自定义镜像中的应用已监听 `9080` 端口。

### 示例一：固定容器 IP，使用 routed 网络发布端口

`sysbox-runc` 是额外安装的运行时，`ubuntu24-systemd:1.0` 是自定义镜像。先在目标主机上检查这些条件，并确认容器名和固定 IP 尚未使用。

```bash
docker info --format '{{range $name, $_ := .Runtimes}}{{println $name}}{{end}}'
docker image inspect ubuntu24-systemd:1.0 --format '{{.Id}}'
docker network inspect agent-routed --format '{{json .IPAM.Config}} {{json .Containers}}'
docker ps -a --filter name=agent-user-001
```

在 `routed` 模式下，`-p 0.0.0.0::9080` 发布容器的 IPv4 TCP 端口，**不会分配随机宿主机端口**。应访问 `172.26.0.2:9080`。客户端或上游路由器需要有经 Docker 宿主机到达 `172.26.0.0/24` 的路由，防火墙需允许转发，容器内服务也要监听可达的地址。若要通过宿主机 IP 和映射端口访问，请改用 `nat` 模式的网络。

```bash
docker run -d \
  --runtime=sysbox-runc \
  --name agent-user-001 \
  --hostname agent-user-001 \
  --network agent-routed \
  --restart unless-stopped \
  --ip 172.26.0.2 \
  -p 0.0.0.0::9080 \
  ubuntu24-systemd:1.0
```

使用高层接口 `client.containers.run()` 时，`networking_config` 直接传入以网络名为键的字典。SDK 会自动加上 `EndpointsConfig`。再调用低层接口的 `create_networking_config()` 会多包一层，导致 SDK 找不到网络名并忽略固定 IP 配置。

```python
from contextlib import closing

import docker

with closing(docker.DockerClient(base_url="ssh://ffgy@192.168.2.204:22")) as client:
    # 获取前面创建的网络
    network = client.networks.get("agent-routed")
    # 配置容器加入该网络时使用的固定 IP
    endpoint = client.api.create_endpoint_config(ipv4_address="172.26.0.2")

    # 创建并启动容器，detach=True 表示后台运行
    container = client.containers.run(
        image="ubuntu24-systemd:1.0",
        name="agent-user-001",
        hostname="agent-user-001",
        runtime="sysbox-runc",
        network=network.name,
        networking_config={network.name: endpoint},
        # 除非手动停止，否则 Docker 会尝试重新启动容器
        restart_policy={"Name": "unless-stopped"},
        ports={"9080/tcp": ("0.0.0.0", None)},
        detach=True,
    )
    # 启动后刷新容器信息，读取 Docker 实际分配的地址
    container.reload()
    settings = container.attrs["NetworkSettings"]
    print("容器 ID：", container.id)
    print("容器名称：", container.name)
    print("容器状态：", container.status)
    print("容器 IP：", settings["Networks"][network.name]["IPAddress"])
    print("端口发布信息：", settings["Ports"])
```

### 示例二：宿主机 9090 端口映射到容器 9080 端口

假设应用在容器内监听 `9080`，我们希望通过 `http://192.168.2.204:9090/` 访问它。这里使用默认的 `bridge` 网络（默认采用 NAT），完整参数为 `-p 0.0.0.0:9090:9080`，三个字段都用冒号分隔。

| 字段 | 含义 |
| --- | --- |
| `0.0.0.0` | 在 Docker 宿主机的所有 IPv4 接口发布端口。浏览器里填写宿主机的实际 IP。 |
| `9090` | 宿主机对外提供的端口，必须未被占用。 |
| `9080` | 容器内应用实际监听的端口。省略协议时默认为 TCP。 |

```text
浏览器 → 192.168.2.204:9090 → Docker 端口映射 → 容器:9080 → HTTP 服务
```

这个例子可单独运行，不依赖 Sysbox 或自定义网络。我们用官方 `python:3.12-alpine` 镜像启动临时 HTTP 服务，展示容器内 `/tmp` 的目录列表。首次使用需确保宿主机能拉取镜像。演示服务没有身份验证，请在受信任的测试网络使用。只允许宿主机本机访问时，用 `-p 127.0.0.1:9090:9080`。

#### 在 Linux 宿主机上使用 Docker 命令

```bash
docker run -d \
  --name web-9090 \
  --network bridge \
  -p 0.0.0.0:9090:9080 \
  python:3.12-alpine \
  python -m http.server 9080 --bind 0.0.0.0 --directory /tmp
```

这里出现了两次 `0.0.0.0`。`-p` 指定宿主机在哪些地址发布端口，`--bind` 指定 HTTP 服务在容器内监听哪些地址。如果服务只监听容器内的 `127.0.0.1`，Docker 转发到容器网卡的请求就无法到达它。

#### 使用 Python 创建同一个容器

已执行上面的 `docker run` 时请直接跳到验证步骤。再次创建会遇到容器名或端口冲突。

```python
from contextlib import closing

import docker

with closing(docker.DockerClient(base_url="ssh://ffgy@192.168.2.204:22")) as client:
    container = client.containers.run(
        image="python:3.12-alpine",
        name="web-9090",
        network="bridge",  # 默认采用 NAT 模式
        command=[
            "python", "-m", "http.server", "9080",
            "--bind", "0.0.0.0", "--directory", "/tmp",
        ],
        # 键是容器端口，值是 (宿主机 IP, 宿主机端口)
        ports={"9080/tcp": ("0.0.0.0", 9090)},
        detach=True,  # 后台运行，对应 docker run -d
    )
    container.reload()  # 刷新启动后的端口信息
    print("容器名称：", container.name)
    print("容器状态：", container.status)
    print("端口映射：", container.ports["9080/tcp"])
```

命令行先写宿主机端口 `9090`，Python 字典先写容器端口 `"9080/tcp"`。如果自己的镜像已启动监听 `9080` 的服务，可以保留 `ports`，替换镜像并去掉演示用的 `command`。不要把这组端口直接套到示例一的 `routed` 网络上。

#### 验证端口映射

在 Docker 宿主机上执行以下命令。

```bash
docker port web-9090 9080/tcp
# 预期输出 0.0.0.0:9090
curl -I http://127.0.0.1:9090/
# 服务启动后应返回 HTTP 200
```

再从其他电脑打开 `http://192.168.2.204:9090/`。如果本机也访问失败，先用 `docker ps -a --filter name=web-9090` 和 `docker logs web-9090` 检查服务。如果只有其他电脑访问失败，检查宿主机 IP、路由和防火墙。

演示结束后，确认容器名无误，可执行 `docker stop web-9090` 停止它，再用 `docker rm web-9090` 删除这个演示容器。

### 示例三：创建容器时挂载目录并设置环境变量

这是示例一的完整扩展版。两者使用同一个容器名和固定 IP，**创建时选一个版本即可**。已有容器的读者请先核对数据和配置，不要为了重跑示例直接删除原容器。

假设要把应用配置保存在宿主机，容器重新创建后仍能读取原来的文件。先在 **Docker 宿主机** 上准备以下目录，并确认运行容器的用户具备读写权限。使用 Sysbox 时还要核对用户 ID 映射。

| 宿主机目录（source） | 容器内目录（target） | 用途 |
| --- | --- | --- |
| `/home/agent_user_001/.config/opencode` | `/root/.config/opencode` | 保存 OpenCode 配置 |
| `/home/agent_user_001/.config/.szgran-cli` | `/root/.szgran-cli` | 保存命令行工具配置 |

```bash
# 在宿主机上以有权创建这些目录的用户执行
mkdir -p /home/agent_user_001/.config/opencode
mkdir -p /home/agent_user_001/.config/.szgran-cli
```

`--mount type=bind` 会将宿主机目录挂载到容器中，默认允许读写。源目录不存在时会报错。挂载后，原来位于容器目标目录中的文件会暂时被遮住。

#### 在 Linux 宿主机上用 Bash 创建容器

```bash
# 从终端读取应用密码，避免把密码写进命令历史
read -rsp '服务密码：' OPENCODE_SERVER_PASSWORD
printf '\n'
export OPENCODE_SERVER_PASSWORD

docker run -d \
  --runtime=sysbox-runc \
  --name agent-user-001 \
  --hostname agent-user-001 \
  --network agent-routed \
  --restart unless-stopped \
  --ip 172.26.0.2 \
  -p 0.0.0.0::9080 \
  --mount type=bind,src=/home/agent_user_001/.config/opencode,dst=/root/.config/opencode \
  --mount type=bind,src=/home/agent_user_001/.config/.szgran-cli,dst=/root/.szgran-cli \
  -e OPENCODE_SERVER_USERNAME=ffgy \
  -e OPENCODE_SERVER_PASSWORD \
  ubuntu24-systemd:1.0

# 清除当前 Shell 中的变量，不影响已启动的容器
unset OPENCODE_SERVER_PASSWORD
```

`-e OPENCODE_SERVER_USERNAME=ffgy` 直接设置用户名，`-e OPENCODE_SERVER_PASSWORD` 读取当前 Shell 中已导出的同名变量。镜像中的程序需要支持这两个环境变量，它们才会生效。

#### 使用 Python 创建容器

```python
from contextlib import closing
from getpass import getpass

import docker
from docker.types import Mount

with closing(docker.DockerClient(base_url="ssh://ffgy@192.168.2.204:22")) as client:
    # 查找已创建的 routed 网络，并指定容器固定 IP
    network = client.networks.get("agent-routed")
    endpoint = client.api.create_endpoint_config(ipv4_address="172.26.0.2")
    container = client.containers.run(
        image="ubuntu24-systemd:1.0",
        name="agent-user-001",
        hostname="agent-user-001",
        runtime="sysbox-runc",
        network=network.name,
        networking_config={network.name: endpoint},
        restart_policy={"Name": "unless-stopped"},
        ports={"9080/tcp": ("0.0.0.0", None)},
        # source 是宿主机路径，target 是容器内路径
        mounts=[
            Mount(type="bind", source="/home/agent_user_001/.config/opencode",
                  target="/root/.config/opencode"),
            Mount(type="bind", source="/home/agent_user_001/.config/.szgran-cli",
                  target="/root/.szgran-cli"),
        ],
        # 运行脚本时输入应用密码
        environment={
            "OPENCODE_SERVER_USERNAME": "ffgy",
            "OPENCODE_SERVER_PASSWORD": getpass("服务密码："),
        },
        detach=True,
    )
    # 重新查询容器，获取启动后的网络和挂载信息
    container.reload()
    settings = container.attrs["NetworkSettings"]
    print("容器 ID：", container.id)
    print("容器名称：", container.name)
    print("容器状态：", container.status)
    for mount in container.attrs["Mounts"]:
        print(mount["Source"], "→", mount["Destination"])
    print("容器 IP：", settings["Networks"][network.name]["IPAddress"])
    print("端口发布信息：", settings["Ports"])
```

这里输入的是应用密码，与 SSH 登录密码无关。具有 Docker 访问权限的人仍可通过 `docker inspect` 看到环境变量。应用支持时，优先使用只读挂载的密钥文件或专用密钥管理服务。

## 在容器内运行命令并写入 JSON 配置

`exec_run()` 需要目标容器正在运行。下面先创建目录，再用 `put_archive()` 写入 `/root/config/opencode.json`。请先修改 `config` 并核对路径，同名文件会被覆盖。如果希望写到上面的 OpenCode 挂载目录，请把 `target` 改为 `/root/.config/opencode`。

```python
import io
import json
import tarfile
from contextlib import closing

import docker

with closing(docker.DockerClient(base_url="ssh://ffgy@192.168.2.204:22")) as client:
    container = client.containers.get("agent-user-001")
    # 在容器内以 root 身份创建目录，-p 允许目录已存在
    target = "/root/config"
    result = container.exec_run(["mkdir", "-p", target], user="root")
    if result.exit_code != 0:
        raise RuntimeError(result.output.decode("utf-8", errors="replace"))

    # 把 Python 字典转换为 JSON，再编码为 UTF-8 字节
    config = {}
    data = json.dumps(config, ensure_ascii=False, indent=2).encode("utf-8")
    # put_archive 接收 tar 数据，这里在内存中打包，无需本地临时文件
    buffer = io.BytesIO()
    with tarfile.open(fileobj=buffer, mode="w") as tar:
        info = tarfile.TarInfo("opencode.json")
        info.size = len(data)  # tar 文件头需要准确的字节数
        info.mode = 0o600  # 仅文件所有者可读写
        tar.addfile(info, io.BytesIO(data))
    container.put_archive(path=target, data=buffer.getvalue())
    print("配置文件写入成功")
```

## 在本机与容器之间传输文件

Docker 的归档接口传输 tar 数据。这里以小文件为例，上传时会覆盖容器内的同名文件，下载时使用 `xb` 避免覆盖本机文件。

### 上传文件到容器

在本机当前目录准备普通文件 `test.txt`，容器内的目标目录 `/root` 必须存在。

```python
import io
import tarfile
from contextlib import closing
from pathlib import Path

import docker

local_file = Path("test.txt")
if local_file.is_symlink() or not local_file.is_file():
    raise ValueError("请提供普通文件")

buffer = io.BytesIO()
with tarfile.open(fileobj=buffer, mode="w") as tar:
    # arcname 只保留文件名，防止把本机的目录层级带进容器
    tar.add(local_file, arcname=local_file.name, recursive=False)

with closing(docker.DockerClient(base_url="ssh://ffgy@192.168.2.204:22")) as client:
    container = client.containers.get("agent-user-001")
    container.put_archive(path="/root", data=buffer.getvalue())
    print("上传成功")
```

### 从容器中下载文件

只读取预期的普通文件，不直接解压整个归档。大文件可将归档分块写入临时文件，减少内存占用。

```python
import io
import shutil
import tarfile
from contextlib import closing

import docker

with closing(docker.DockerClient(base_url="ssh://ffgy@192.168.2.204:22")) as client:
    container = client.containers.get("agent-user-001")
    # stream 按块返回 tar 数据，stat 包含目标文件的元信息
    stream, stat = container.get_archive("/root/test.txt")
    buffer = io.BytesIO(b"".join(stream))

with tarfile.open(fileobj=buffer, mode="r:*") as tar:
    # 查找 tar 中的目标条目，解包后保存为本机的 download.txt
    member = tar.getmember("test.txt")
    if not member.isfile():
        raise ValueError("目标不是普通文件")
    with tar.extractfile(member) as source, open("download.txt", "xb") as target:
        shutil.copyfileobj(source, target)
print("下载成功")
```

## 监听 Docker 容器事件

Docker 会在容器创建、启动、退出和删除等操作发生时产生事件。通过事件流可以主动接收变化，无需反复执行 `docker ps`。

| 事件 | 说明 |
| --- | --- |
| `create` | 容器已创建，可能还未启动 |
| `start` | 容器已启动 |
| `die` | 容器主进程退出，可查看事件中的 `exitCode` |
| `oom` | 容器出现内存不足事件 |
| `destroy` | 容器已被删除，单纯停止容器不会产生这个事件 |

### 先查看原始事件

先运行下面的程序，在另一个终端启动或停止自己的测试容器。`decode=True` 让 SDK 把每条 JSON 事件解析为 Python 字典，`filters` 限制事件类型和动作。

```python
from contextlib import closing

import docker

filters = {
    "type": "container",
    "event": ["create", "start", "die", "oom", "destroy"],
    # "container": "agent-user-001",  # 只监听这个容器时取消注释
}

try:
    with closing(docker.DockerClient(base_url="ssh://ffgy@192.168.2.204:22")) as client:
        print("正在监听 Docker 容器事件，按 Ctrl+C 退出", flush=True)
        for event in client.events(decode=True, filters=filters):
            print(event, flush=True)
except KeyboardInterrupt:
    print("已停止监听")
```

下面是一条简化的退出事件，实际返回的字段会更多。

```json
{
  "Type": "container",
  "Action": "die",
  "Actor": {
    "ID": "容器的完整 ID",
    "Attributes": {"name": "web-9090", "exitCode": "0"}
  }
}
```

### 通过事件查询容器的网络信息

通过 `event["Actor"]["ID"]` 取出容器 ID，注意 `ID` 两个字母都是大写。`destroy` 事件到来时容器已被删除，只能使用事件中的信息。其他事件也可能在查询前遇到容器被删除的情况，所以还需要捕获 `NotFound`。

下面默认监听 30 秒，便于在终端测试。去掉 `until` 可持续监听。Docker SDK 7.2.0 的 Paramiko 通道不支持主动调用 `events.close()` 取消正在读取的事件流，示例使用独立客户端，在退出时关闭整个连接。

```python
import time
from contextlib import closing

import docker

filters = {
    "type": "container",
    "event": ["create", "start", "die", "oom", "destroy"],
    # "container": "agent-user-001",  # 只监听指定容器时启用
}

with closing(docker.DockerClient(base_url="ssh://ffgy@192.168.2.204:22")) as client:
    events = client.events(decode=True, filters=filters, until=int(time.time()) + 30)
    for event in events:
        actor = event["Actor"]
        container_id = actor["ID"]
        name = actor.get("Attributes", {}).get("name", "")
        action = event["Action"]
        print(action, name, container_id, flush=True)
        if action == "destroy":
            continue
        try:
            container = client.containers.get(container_id)
        except docker.errors.NotFound:
            print("容器已不存在")
            continue
        # 容器可能加入多个网络，逐个打印网络名称及对应的 IP
        settings = container.attrs.get("NetworkSettings") or {}
        for network, endpoint in (settings.get("Networks") or {}).items():
            print(network, endpoint.get("IPAddress"))
```

如果这段时间内没有匹配的事件，程序不会打印内容。要回看近期事件，可在 `client.events()` 中增加 `since=int(time.time()) - 3600`。Docker 只保留有限的历史事件。通过 `containers.get()` 获取的是查询时的状态，可能与事件发生时不同。

## 在 Linux 上使用 aiodocker 异步操作 Docker

本章的 Python 脚本全部运行在 **Linux** 上。先从本机查询开始，再介绍如何从一台 Linux 电脑通过 SSH 操作另一台 Linux 主机。下面每段 Python 代码都可以单独保存为 `demo.py`，在终端执行 `python demo.py`。

### 1. 安装并选择连接方式

在运行脚本的 Linux 电脑上创建虚拟环境。以下示例使用 Python 3.10 或更高版本。

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install aiodocker
```

| Python 脚本的位置 | 连接地址 | 前提 |
| --- | --- | --- |
| 和 Docker 在同一台 Linux 主机 | `unix:///var/run/docker.sock` | 当前用户能访问 Docker 套接字 |
| 在另一台 Linux 电脑 | `ssh://ffgy@192.168.2.204:22` | 客户端安装 SSH 扩展，远端用户能执行 Docker CLI |

本机连接时先执行 `docker version`，确认可以看到服务端版本。再执行下面的命令查看当前 Docker 上下文使用的地址。

```bash
docker context inspect --format '{{.Endpoints.docker.Host}}'
```

如果输出为 `unix:///var/run/docker.sock`，可以直接使用下一节代码。使用 Rootless Docker 时可能是 `unix:///run/user/1000/docker.sock`，请按实际输出修改连接地址。

### 2. 连接本机 Docker 并查看所有容器

```python
import asyncio

import aiodocker


async def main():
    # 创建客户端，退出 async with 时自动关闭连接
    async with aiodocker.Docker(url="unix:///var/run/docker.sock") as client:
        # 等待 Docker 返回服务端版本
        version = await client.version()
        print("Docker 版本：", version["Version"])

        # all=True 包含已经停止的容器
        containers = await client.containers.list(all=True)
        print("容器数量：", len(containers))
        for container in containers:
            # 列表接口返回 Names 数组，名称前通常带有一个 /
            name = container["Names"][0].lstrip("/")
            print(container.id[:12], name, container["Image"], container["State"])


if __name__ == "__main__":
    asyncio.run(main())
```

- `async def` 定义协程函数。执行脚本时，`asyncio.run(main())` 启动事件循环并运行主协程。
- `await` 等待这一次请求完成。等待网络或套接字返回数据时，事件循环可以运行其他任务。
- `async with` 管理客户端的生命周期。多个请求可以共用同一客户端，离开代码块会关闭连接。
- `containers.list()` 默认只列出正在运行的容器。需要更多信息时可用 `await container.show()`，对应 `docker inspect`。注意列表中的 `State` 是字符串，详情中的 `State` 是字典，状态要取 `info["State"]["Status"]`。

### 3. 从 Linux 通过 SSH 连接另一台 Linux 主机

本节使用两台 Linux 主机。管理机 `192.168.2.130` 负责运行 Python 脚本，宿主机 `192.168.2.204` 负责运行 Docker。两台机器上的示例用户都是 `ffgy`。下文给出三种独立写法，按自己的密钥配置选择即可。

| 写法 | 适用情况 | 在哪里指定私钥 |
| --- | --- | --- |
| `SSHConnector` | 需要在代码中指定私钥、主机校验、超时和保活参数 | Python 的 `client_keys` |
| SSH 主机别名 | 多个脚本共用一套 SSH 配置 | 管理机的 `~/.ssh/config` |
| 直接使用 IP 地址 | 已配置好默认密钥登录 | 由 SSH 客户端查找默认密钥或使用代理 |

#### 3.1 准备 SSH 密钥并验证服务器身份

在**管理机**上安装 SSH 扩展。以下示例使用 `aiodocker 0.27.0` 和 `AsyncSSH 2.24.2`。请用运行脚本的同一个 Python 环境安装依赖。

```bash
# 如果已经激活了虚拟环境，直接使用 python 即可
python -m pip install "aiodocker[ssh]"
```

以下两种专用密钥写法都使用管理机上的 `~/.ssh/docker-204`。已有这把密钥且已完成授权时，跳过生成和分发步骤。新建时不要覆盖已有文件。

```bash
# 在管理机上生成一对用户密钥
mkdir -p ~/.ssh
chmod 700 ~/.ssh
ssh-keygen -t ed25519 -f ~/.ssh/docker-204 -C "docker-204"
```

首次连接时，先在 **Docker 宿主机控制台**执行以下命令，获取服务器的 Ed25519 主机密钥指纹。如果 SSH 提示其他密钥类型，应核对相应类型的指纹。

```bash
ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
```

回到**管理机**，将用户公钥添加到远端 `ffgy` 用户的 `~/.ssh/authorized_keys`。首次连接时，确认 SSH 提示的密钥类型和 SHA256 指纹与上一步一致后再输入 `yes`。如果管理员已为这把密钥设置了命令限制，请保留原有授权，跳过 `ssh-copy-id`。

```bash
ssh-copy-id -i ~/.ssh/docker-204.pub -p 22 ffgy@192.168.2.204
# 检查管理机是否已保存该服务器的主机密钥
ssh-keygen -F 192.168.2.204 -f ~/.ssh/known_hosts
```

| 管理机上的文件 | 用途 |
| --- | --- |
| `~/.ssh/docker-204` | 用户私钥。只有运行脚本的用户需要读取它，不能发给服务器或写进源码。 |
| `~/.ssh/docker-204.pub` | 用户公钥。添加到宿主机目标用户的 `authorized_keys` 中。 |
| `~/.ssh/known_hosts` | 保存已经核实的服务器主机公钥，连接时用来确认服务器身份。 |

`aiodocker` 通过 SSH 在宿主机上运行 `docker system dial-stdio`，把 Docker API 请求交给远端 Docker Engine。远端用户需要有权访问 Docker，无需对外开放 Docker TCP 端口。若专用密钥仅允许执行这条命令，直接用下一节的只读查询验证即可，普通的 `ssh ... 'docker ps'` 可能无法使用。

#### 3.2 在 Python 代码中直接配置 SSHConnector

下面是完整的 `test.py`。服务器地址、端口、用户名、私钥路径和连接参数都写在代码中，不需要先在 `~/.ssh/config` 里定义主机别名。示例假设私钥可直接读取。如果私钥有口令，请参考代码下方的说明。

```python
import asyncio
from pathlib import Path

import aiodocker
from aiodocker.ssh import SSHConnector


async def main():
    # 这些是远端 Docker 宿主机的登录信息
    host = "192.168.2.204"
    port = 22
    username = "ffgy"

    # 这些文件位于运行 Python 的管理机上
    ssh_dir = Path.home() / ".ssh"
    private_key = ssh_dir / "docker-204"
    known_hosts = ssh_dir / "known_hosts"

    # 创建 SSH 连接器。第一次调用 Docker API 时才实际建立连接。
    async with SSHConnector(
        ssh_url=f"ssh://{username}@{host}:{port}",
        client_keys=[str(private_key)],  # 指定用户私钥，不带 .pub
        agent_path=None,                 # 不尝试 SSH 代理中的其他密钥
        strict_host_keys=True,           # 要求校验服务器主机密钥
        known_hosts=str(known_hosts),    # 已核实的服务器主机密钥文件
        connect_timeout=10,              # 建立连接的总超时时间，单位为秒
        login_timeout=10,                # 登录认证超时时间，单位为秒
        keepalive_interval=30,           # 空闲 30 秒后发送保活请求
        keepalive_count_max=3,           # 连续 3 次未收到响应后断开
    ) as connector:
        # 使用刚才配置的 SSH 通道发送 Docker API 请求
        async with aiodocker.Docker(
            url="http://localhost",
            connector=connector,
        ) as client:
            version = await client.version()
            print("远端 Docker 版本：", version["Version"])

            containers = await client.containers.list(all=True)
            print("容器数量：", len(containers))
            for container in containers:
                name = container["Names"][0].lstrip("/")
                print(container.id[:12], name, container["State"])


if __name__ == "__main__":
    asyncio.run(main())
```

**为什么代码里有两个地址？** `ssh_url` 决定连接哪一台服务器。`url="http://localhost"` 是 Docker 客户端构造 HTTP 请求时使用的基础地址，实际传输由 `connector` 接管。管理机无需运行 Docker，也无需在本机启动 HTTP 服务。

```text
管理机上的 Python → SSHConnector → SSH 连接到 192.168.2.204:22
                                  → docker system dial-stdio → Docker Engine
```

- **私钥路径**。以 `ffgy` 运行时，`Path.home()` 通常是 `/home/ffgy`，所以程序会读取 `/home/ffgy/.ssh/docker-204`。这里的用户由运行 Python 的进程决定，修改远端 `username` 不会改变本机用户的主目录。
- **加密私钥**。如果生成私钥时设置了口令，在脚本开头添加 `from getpass import getpass`，并在 `SSHConnector(...)` 中添加 `passphrase=getpass("私钥口令："),`。不要把口令写入代码。
- **超时与保活**。`connect_timeout` 包括 TCP 连接、SSH 握手和认证。`login_timeout` 单独限制认证阶段，两者不会相加。保活用于发现已经失效的连接，不会自动重连。
- **关闭连接**。外层 `async with` 管理自己创建的 `SSHConnector`，内层管理 Docker 客户端。退出时先关闭客户端，再关闭 SSH 连接器。只关闭客户端可能出现 `Unclosed connector` 警告。

#### 3.3 在 SSH 配置文件中指定私钥，Python 使用别名

如果多个脚本都访问同一台宿主机，可以把下面的配置添加到**管理机**的 `~/.ssh/config`。已有同名配置时修改对应段落，保留其他主机的配置。

```sshconfig
Host docker-204
    HostName 192.168.2.204
    User ffgy
    Port 22
    IdentityFile ~/.ssh/docker-204
    IdentitiesOnly yes
    StrictHostKeyChecking yes
```

`Host docker-204` 是自己取的别名，`HostName` 是真实地址，`IdentityFile` 是管理机上的私钥路径。可用 `ssh -G docker-204` 查看 OpenSSH 解析后的配置，这条命令不会连接服务器。

下面是完整的 `test2.py`。本例由 `aiodocker` 自己创建并关闭连接器，Python 代码只需提供包含主机别名的 SSH 地址。

```python
import asyncio

import aiodocker


async def main():
    async with aiodocker.Docker(url="ssh://ffgy@docker-204:22") as client:
        version = await client.version()
        print("远端 Docker 版本：", version["Version"])
        containers = await client.containers.list(all=True)
        print("容器数量：", len(containers))
        for container in containers:
            name = container["Names"][0].lstrip("/")
            print(container.id[:12], name, container["State"])


if __name__ == "__main__":
    asyncio.run(main())
```

在管理机上进入脚本所在目录，使用安装了 `aiodocker[ssh]` 的解释器执行。以下以虚拟环境 `/usr/pyvenv` 为例。两个脚本独立运行，查询的是同一台宿主机。

```bash
cd /home/ffgy/python-project
/usr/pyvenv/bin/python test.py
/usr/pyvenv/bin/python test2.py
```

#### 3.4 使用默认密钥直接连接 IP 地址

如果已配置默认密钥（例如 `~/.ssh/id_ed25519`），并且该密钥允许执行普通命令，可以先在管理机上验证非交互登录。只配置了 `Host docker-204` 的读者请使用上面的别名写法，直接写 IP 不会匹配这个别名配置。

```bash
ssh -o BatchMode=yes -p 22 ffgy@192.168.2.204 'docker version && docker ps -a'
```

```python
import asyncio

import aiodocker


async def main():
    # ffgy 是远端 Linux 用户，22 是 SSH 服务端口
    async with aiodocker.Docker(url="ssh://ffgy@192.168.2.204:22") as client:
        version = await client.version()
        print("远端 Docker 版本：", version["Version"])
        containers = await client.containers.list(all=True)
        for container in containers:
            print(container.id[:12], container["Names"][0], container["State"])


if __name__ == "__main__":
    asyncio.run(main())
```

后面的例子默认连接本机。使用别名或默认密钥时，将 `url` 替换成对应的 SSH 地址即可。需要手动指定私钥时，保留第 3.2 节的两层 `async with`，将查询容器的代码换成要执行的 Docker 操作。镜像、容器和端口都会位于所连接的 Docker 主机上。

### 4. 异步创建并启动容器，映射 9090 到 9080

本节复现前面的端口映射示例。先在 Docker 宿主机执行 `docker pull python:3.12-alpine` 准备镜像。确认 `9090` 空闲且没有同名容器。如果前面的 `web-9090` 仍在运行，请先停止自己的演示容器，或换一个空闲的宿主机端口。

```python
import asyncio

import aiodocker


async def main():
    # aiodocker 直接使用 Docker Engine API 的配置字段
    config = {
        "Image": "python:3.12-alpine",
        "Cmd": [
            "python", "-m", "http.server", "9080",
            "--bind", "0.0.0.0", "--directory", "/tmp",
        ],
        # 声明容器使用的端口和协议
        "ExposedPorts": {"9080/tcp": {}},
        "HostConfig": {
            "NetworkMode": "bridge",
            # 把宿主机所有 IPv4 地址的 9090 端口转发到容器 9080
            "PortBindings": {
                "9080/tcp": [{"HostIp": "0.0.0.0", "HostPort": "9090"}]
            },
        },
    }

    async with aiodocker.Docker(url="unix:///var/run/docker.sock") as client:
        # create 只创建容器，start 才会启动容器中的程序
        container = await client.containers.create(config=config, name="aio-web-9090")
        print("已创建容器：", container.id)
        await container.start()

        # 获取启动后的状态和实际端口映射
        info = await container.show()
        print("运行状态：", info["State"]["Status"])
        print("端口映射：", info["NetworkSettings"]["Ports"]["9080/tcp"])


if __name__ == "__main__":
    asyncio.run(main())
```

`ExposedPorts` 声明容器端口，`PortBindings` 决定发布到哪个宿主机地址和端口。这里的 `HostPort` 按 Docker API 要求使用字符串。请仅在可信网络演示，若只需宿主机访问，将 `HostIp` 改成 `127.0.0.1`。

脚本退出时只关闭客户端，容器仍在运行。在 Docker 宿主机上执行 `docker port aio-web-9090` 和 `curl -I http://127.0.0.1:9090/` 验证。若启动失败，先用 `docker ps -a` 检查是否已留下同名容器，再决定是否清理。演示结束后可执行 `docker stop aio-web-9090` 和 `docker rm aio-web-9090`。

### 5. 异步监听容器事件

在第一个 Linux 终端运行下面的脚本。如果上一节的 `aio-web-9090` 还在运行，在第二个终端执行 `docker stop aio-web-9090`，再执行 `docker start aio-web-9090`，就可以观察 `die` 和 `start` 事件。如果已清理容器，可以重新运行上一节的创建示例来观察 `create` 和 `start` 事件。按 Ctrl+C 结束监听。

```python
import asyncio
import json

import aiodocker


async def main():
    filters = {
        "type": ["container"],
        "event": ["create", "start", "die", "oom", "destroy"],
        # "container": ["aio-web-9090"],  # 只监听指定容器时启用
    }
    async with aiodocker.Docker(url="unix:///var/run/docker.sock") as client:
        # Docker 事件接口需要 JSON 格式的过滤条件
        subscriber = client.events.subscribe(filters=json.dumps(filters))
        print("正在监听容器事件……", flush=True)
        while True:
            event = await subscriber.get()  # 没有新事件时在此等待
            if event is None:  # 事件流已结束
                break
            actor = event["Actor"]
            name = actor.get("Attributes", {}).get("name", "")
            print(event["Action"], name, actor["ID"], flush=True)


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        print("已停止监听")
```
