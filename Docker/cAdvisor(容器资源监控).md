# cAdvisor
cAdvisor 直接与 Linux 内核交互，通过读取 cgroups（控制组）和 namespaces 来获取容器的资源使用
```bash
mkdir -p ~/cadvisor
cd ~/cadvisor
```
compose.yaml
```yaml
services:
  cadvisor:
    # 指定cadvisor:0.61.1的镜像
    image: ghcr.io/google/cadvisor:0.61.1
    # 指定容器的名称
    container_name: cadvisor
    # 设置容器自动重启
    restart: unless-stopped

    # 开启 Docker 特权模式，容器获得广泛的 Linux 权限和宿主机设备访问权限。
    privileged: true

    # 使用宿主机的 cgroup 命名空间
    cgroup: host

    ports:
      - "127.0.0.1:18080:8080"
    
    # 把宿主机的 /dev/kmsg 设备映射到容器内的同名路径
    devices:
      - /dev/kmsg:/dev/kmsg
    
    # 设置挂载
    volumes:
      - /:/rootfs:ro
      - /var/run:/var/run:ro
      - /sys:/sys:ro
      - /var/lib/docker:/var/lib/docker:ro
      - /dev/disk:/dev/disk:ro
```

```bash
docker compose up -d
docker compose ps
docker compose logs --tail=50 cadvisor
```

获取cadvisor的版本
```bash
curl -fsS http://127.0.0.1:18080/api/v2.0/version
```

一次取所有 Docker 容器，各返回最近 1 个样本
```bash
curl -fsS 'http://127.0.0.1:18080/api/v2.0/stats?type=docker&recursive=true&count=1'
```

获取所有 Docker 容器的元数据，比如名称、ID、镜像、标签和资源限制。你刚才要的容器名就在这里
```bash
curl -fsS "http://127.0.0.1:18080/api/v2.0/spec?type=docker&recursive=true"

```

只取指定容器的采样
```bash
curl -fsS "http://127.0.0.1:18080/api/v2.0/stats/my-nginx?type=docker&count=1"
```
近期资源用量摘要，不是原始采样。用 Docker 名称或 ID 时加 ?type=docker
```bash
curl -fsS "http://127.0.0.1:18080/api/v2.0/summary/<容器标识>"

```

宿主机硬件信息，比如 CPU 核数、内存容量
```bash
curl -fsS "http://127.0.0.1:18080/api/v2.0/machine"
```

宿主机硬件和软件信息，比如内核、Docker 和操作系统信息
```bash
curl -fsS "http://127.0.0.1:18080/api/v2.0/attributes"
```