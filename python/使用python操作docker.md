# 设置用户运行Docker权限

在运行docker的主机上运行
```bash
sudo usermod -aG docker vm1
# vm1 是要运行docker的用户
```
如果提示 docker 组不存在，先执行
```bash
sudo groupadd docker
sudo usermod -aG docker vm1
```

# 配置ssh密钥
在需要连接docker的主机创建密钥
Windows 生成 SSH 密钥
```powershell
ssh-keygen -t ed25519 -C "docker-python"
```
查看公钥
```powershell
Get-Content "$HOME\.ssh\id_ed25519.pub"
```

在运行docker的主机上运行(主机地址：192.168.1.61)
```bash
mkdir -p ~/.ssh
chmod 700 ~/.ssh
vim ~/.ssh/authorized_keys # 将公钥复制到这个文件
```
设置权限
```bash
chmod 600 ~/.ssh/authorized_keys
```

在Windows运行
```powershell
ssh vm1@192.168.1.61
```

# docker的操作

## 连接docker容器

需要安装

```bash
pip install paramiko
pip install docker
```
代码在Windows运行
```python
import docker

client = docker.DockerClient(
    base_url="ssh://vm1@192.168.1.61"
)

print(client.ping())

containers = client.containers.list(all=True)

for container in containers:
    print(container.name, container.status)
```

### 创建docker网络
```bash
docker network create \
  --driver bridge \
  --subnet 172.26.0.0/24 \
  -o com.docker.network.bridge.gateway_mode_ipv4=routed \
  agent-routed
```
对应python代码
```python

import docker
from docker.types import IPAMConfig, IPAMPool

# 连接远程 Docker
client = docker.DockerClient(
    base_url="ssh://vm1@192.168.1.61",
    use_ssh_client=True,
)

# 配置网络地址池
ipam = IPAMConfig(
    pool_configs=[
        IPAMPool(subnet="172.26.0.0/24")
    ]
)

# 创建 Docker 网络
network = client.networks.create(
    name="agent-routed",
    driver="bridge",
    ipam=ipam,
    options={
        "com.docker.network.bridge.gateway_mode_ipv4": "routed"
    }
)

print("网络 ID:", network.id)
print("网络名称:", network.name)

```

### 创建容器
```bash
sudo docker run -d \
  --runtime=sysbox-runc \
  --name agent-user-001 \
  --hostname agent-user-001 \
  --network agent-routed \
  --restart unless-stopped \
  --ip 172.26.0.2 \
  -p 0.0.0.0::9080 \
  ubuntu24-systemd:1.0
```

使用python
```python
import docker

client = docker.DockerClient(
    base_url="ssh://vm1@192.168.2.204",
    use_ssh_client=True,
)

try:
    container = client.containers.run(
        image="ubuntu24-systemd:1.0",
        name="agent-user-001",
        hostname="agent-user-001",
        runtime="sysbox-runc",
        network="agent-routed",
        networking_config={
            "agent-routed": client.api.create_endpoint_config(
                ipv4_address="172.26.0.2"
            )
        },
        restart_policy={
            "Name": "unless-stopped"
        },
        ports={
            "9080/tcp": ("0.0.0.0", None) 
        },
        detach=True
    )

    container.reload()

    print("容器 ID:", container.id)
    print("容器名称:", container.name)
    print("容器状态:", container.status)

    print(
        "容器 IP:",
        container.attrs["NetworkSettings"]["Networks"]["agent-routed"]["IPAddress"]
    )

    print(
        "端口映射:",
        container.attrs["NetworkSettings"]["Ports"]
    )

finally:
    client.close()
```

### 在某个容器内运行命令
```python
import docker
import io
import tarfile
import json

client = docker.DockerClient(
    base_url="ssh://vm1@192.168.2.204",
    use_ssh_client=True,
)

try:
    # 获取容器 
    container = client.containers.get("agent-user-001")

    # 创建目录
    result = container.exec_run(
        ["mkdir", "-p", "/root/config"],
        user="root"
    )
    if result.exit_code != 0:
        raise RuntimeError(result.output.decode())

    # 配置内容
    config = {}

    content = json.dumps(config, ensure_ascii=False, indent=2)
    file_data = content.encode("utf-8")

    # 在内存中创建 tar 文件
    buffer = io.BytesIO()

    with tarfile.open(fileobj=buffer, mode="w") as tar:
        info = tarfile.TarInfo("opencode.json")
        info.size = len(file_data)
        info.mode = 0o600

        tar.addfile(info, io.BytesIO(file_data))

    buffer.seek(0)

    # 上传文件到容器
    container.put_archive(
        path="/root/config",
        data=buffer.getvalue()
    )

    print("配置文件创建成功")

finally:
    client.close()

```

### 查看容器列表
```python
import docker

client = docker.DockerClient(
    base_url="ssh://vm1@192.168.2.61",
    use_ssh_client=True,
  
)

try:
    containers = client.containers.list(all=True)

    for container in containers:
        print({
            "id": container.short_id, # 容器id
            "name": container.name, # 容器名称
            "status": container.status # 容器状态
        })
finally:
    client.close()

```

```bash
sudo docker run -d \
  --runtime=sysbox-runc \
  --name agent-user-001 \
  --hostname agent-user-001 \
  --network agent-routed \
  --restart unless-stopped \
  --ip 172.26.0.2 \
  -p 0.0.0.0::9080 \
  -v /home/agent_user_001/.config/opencode:/root/.config/opencode \
  -v /home/agent_user_001/.config/.szgran-cli:/root/.szgran-cli \
  -e OPENCODE_SERVER_USERNAME=ffgy \
  -e OPENCODE_SERVER_PASSWORD=a123 \
  ubuntu24-systemd:1.0
```


```python
import docker
client = docker.DockerClient(
    base_url="ssh://vm1@192.168.1.61",
    use_ssh_client=True,
)

# 获取 Docker 网络
network = client.networks.get("agent-routed")

# 配置固定 IP
endpoint_config = client.api.create_endpoint_config(
    ipv4_address="172.26.0.2"
)

networking_config = client.api.create_networking_config({
    network.name: endpoint_config
})

# 创建并启动容器
container = client.containers.run(
    image="ubuntu24-systemd:1.0",
    name="agent-user-001",
    hostname="agent-user-001",
    runtime="sysbox-runc",
    network=network.name,
    networking_config=networking_config,
    restart_policy={"Name": "unless-stopped"},
    ports={
        "9080/tcp": ("0.0.0.0", None)
    },
    # 设置文件挂载
    volumes={
        # 注意宿主机的/home/agent_user_001/.config/opencode目录必须存在
        "/home/agent_user_001/.config/opencode": {
            "bind": "/root/.config/opencode",
            "mode": "rw",
        },
        # 注意宿主机的/home/agnet_user_001/.config/.szgran-cli目录必须存在
        "/home/agent_user_001/.config/.szgran-cli": {
            "bind": "/root/.szgran-cli",
            "mode": "rw",
        },
    },
    # 设置环境变量
    environment={
        "OPENCODE_SERVER_USERNAME": "ffgy",
        "OPENCODE_SERVER_PASSWORD": "a123",
    },
    detach=True,
)

# 刷新容器信息并显示结果
container.reload()

print("容器名称：", container.name)
print("容器 ID：", container.id)
print("容器状态：", container.status)
print(
    "容器 IP：",
    container.attrs["NetworkSettings"]["Networks"][network.name]["IPAddress"]
)
print("端口映射：", container.attrs["NetworkSettings"]["Ports"])


```
### 上传文件到容器
```python
import docker
import io
import tarfile
from pathlib import Path

client = docker.DockerClient(
    base_url="ssh://vm1@192.168.2.204",
    use_ssh_client=True,
)

container = client.containers.get("agent-user-001")

local_file = Path("test.txt")

# 创建 tar 归档
tar_stream = io.BytesIO()

with tarfile.open(fileobj=tar_stream, mode="w") as tar:
    tar.add(str(local_file), arcname=local_file.name)

tar_stream.seek(0)

# 目标目录必须已经存在
container.put_archive(
    path="/root",
    data=tar_stream.getvalue(),
)

print("上传成功")
client.close()
```

从容器中下载文件
```python
import docker
import io
import tarfile
import shutil

client = docker.DockerClient(
    base_url="ssh://vm1@192.168.2.204",
    use_ssh_client=True,
)

container = client.containers.get("agent-user-001")

# 获取容器中的文件（返回 tar 数据流）
stream, stat = container.get_archive("/root/test.txt")

tar_data = io.BytesIO()

for chunk in stream:
    tar_data.write(chunk)

tar_data.seek(0)

# 从 tar 中读取文件
with tarfile.open(fileobj=tar_data, mode="r:") as tar:
    member = tar.getmember("test.txt")
    source = tar.extractfile(member)

    if source is None:
        raise ValueError("目标不是普通文件")

    with source, open("download.txt", "wb") as target:
        shutil.copyfileobj(source, target)

print("下载成功")
client.close()
```


### 监督docker容器的事件
```python
import docker
def main():
    print("正在连接")
    client = docker.DockerClient(
        base_url="ssh://ffgy@192.168.2.204",
        use_ssh_client=True,
    )
    print("连接成功")
    # 设置筛选条件
    filters = {
            # 只要与容器类型相关的事件
            "type": "container",
            # 只要容器"create"(容器创建)、"start"(容器启动)、 "die"(容器主进程退出)、 "oom"(容器发生内存不足事件)、"destroy"(	容器被删除了，不只是停止)
            "event": ["create", "start", "die", "oom", "destroy"],
            # 只监听某一个容器时取消下一行注释：
            # "container": "agent-user-001",
        }
    try:
        with_events = client.events(decode=True, filters=filters)
        try:
            print("正在监听 Docker 容器事件...", flush=True)
            for event in with_events:
                print(event) # {# 'Type': 'container', 'Action': 'die', 'Actor': {'ID': '3cc2951175048244a4b5273d130670cca0f7c1195f157976ed1f03aa83adb449', 'Attributes': {'execDuration': '283', 'exitCode': '0', 'image': 'nginx:latest', 'maintainer': 'NGINX Docker Maintainers <docker-maint@nginx.com>', 'name': 'my-nginx'}}, 'scope': 'local', 'time': 1797048997, 'timeNano': 1797048997050118962}
               
        finally:
            with_events.close()
    except KeyboardInterrupt:
        pass
    finally:
        client.close()

main()

```

### 通过容器事件获取容器的相关信息
```python
from datetime import datetime,timezone
import docker

def main():
    print("正在连接")
    client = docker.DockerClient(
        base_url="ssh://ffgy@192.168.2.204",
        use_ssh_client=True,
    )
    print("连接成功")
    # 设置筛选条件
    filters = {
            # 只要与容器类型相关的事件
            "type": "container",
            # 只要容器"create"(容器创建)、"start"(容器启动)、 "die"(容器主进程退出)、 "oom"(容器发生内存不足事件)、"destroy"(	容器被删除了，不只是停止)
            "event": ["create", "start", "die", "oom", "destroy"],
            # 只监听某一个容器时取消下一行注释：
            # "container": "agent-user-001",
        }
    try:
        with_events = client.events(decode=True, filters=filters)
        try:
            print("正在监听 Docker 容器事件...", flush=True)
            for event in with_events:
                actor = event["Actor"]
                container_id = actor["ID"]  # ID 全大写，Python 字典键区分大小写
                name = actor.get("Attributes", {}).get("name", "")
                action = event["Action"]
                if action == "destroy":
                    # 容器已经删除，只能用事件里的信息
                    print(action, name, container_id)
                    continue

                try:
                    container = client.containers.get(container_id)
                except docker.errors.NotFound:
                    # 事件到达后、查询前，容器可能已被删除
                    print(action, name, container_id, "容器已不存在")
                    continue

                print("容器ID:",container_id)
                print("容器名称:", name)
                network_settings = container.attrs.get("NetworkSettings") or {}
                print("容器的网络信息：",network_settings)
        finally:
            with_events.close()
    except KeyboardInterrupt:
        pass
    finally:
        client.close()

main()
```

# aiodocker

```bash
aiodocker[ssh]
```