# 用 cAdvisor 查看 Docker 容器资源

[返回目录](docker使用.md) · 上一章 [镜像仓库](Docker%20Registry本地镜像.md) · 下一章 [Sysbox](安装sysbox.md)

只想临时看用量，用 `docker stats` 就够了。需要网页、HTTP API 或 Prometheus 指标时，可以在 Linux 宿主机部署 cAdvisor。它从 cgroups 等内核接口采集数据，并从容器运行时获取容器名、镜像和标签。

## 1. 准备一台测试主机

本例按原生 Linux Docker Engine、默认 Docker 数据目录和 Compose v2.15 以上版本编写。需要 `curl` 和 `jq`，安装见[入门页](docker使用.md)。

```bash
# 确认 Compose 版本、Docker 数据目录和 cgroup 版本
docker compose version
docker info --format '数据目录={{.DockerRootDir}} cgroup={{.CgroupVersion}}'
# 确认路径存在，尤其是字符设备 /dev/kmsg 和 Docker 通信套接字
ls -ld /dev/kmsg /dev/disk /var/run/docker.sock /sys/fs/cgroup
# 创建一个有明确名称的测试容器，不向宿主机发布任何端口
docker run -d --name metrics-web --memory 128m --cpus 0.5 nginx:alpine
docker stats --no-stream metrics-web
mkdir -p ~/docker-lab/cadvisor
cd ~/docker-lab/cadvisor
```

**权限说明**：下面的服务使用特权模式，能够访问宿主机文件、设备及 Docker 套接字。只读挂载也不能阻止通过套接字发出管理请求。仅在受信任的机器上运行可信镜像，端口保持本机监听。托管容器、Rootless Docker 或缺少设备的虚拟环境不能直接套用这份配置。

## 2. 创建监控服务

保存为 `~/docker-lab/cadvisor/compose.yaml`。如果 Docker 数据目录不同，把对应挂载的源和目标一起换成实际路径。主机没有 `/dev/disk` 时可移除这一项，相关磁盘信息可能不完整。

```yaml
name: docker-lab-monitor
services:
  cadvisor:
    image: ghcr.io/google/cadvisor:0.61.1
    restart: unless-stopped
    privileged: true  # 能访问宿主机设备，部署前确认风险
    cgroup: host      # 查看宿主机的 cgroup 层级
    ports:
      - "127.0.0.1:18080:8080"
    devices:
      - /dev/kmsg:/dev/kmsg
    volumes:
      - /:/rootfs:ro                        # 宿主机根文件系统
      - /var/run:/var/run:ro                # 包含 Docker 套接字
      - /sys:/sys:ro                        # 内核与 cgroup 信息
      - /var/lib/docker:/var/lib/docker:ro  # 容器文件系统信息
      - /dev/disk:/dev/disk:ro              # 磁盘设备标识
```

```bash
# 在 compose.yaml 所在目录执行，先验证结构，再启动
docker compose config -q && docker compose up -d
docker compose ps
docker compose logs --tail 50 cadvisor
# 预期返回版本信息。能访问此接口只代表 HTTP 服务已经启动
curl --retry 5 --retry-connrefused -fsS http://127.0.0.1:18080/api/v2.0/version
```

在宿主机浏览器打开 <http://127.0.0.1:18080/containers/>。如果部署在远程服务器，在自己的电脑上运行 `ssh -N -L 18080:127.0.0.1:18080 vm1@192.168.2.204`，把账号和地址换成实际值。保持 SSH 终端打开，再访问本机同一网址。

## 3. 从所有容器中找到测试对象

在宿主机**同一个 Bash 终端**执行。查询参数含 `&` 时给整个 URL 加引号，避免 Shell 将前半段命令放到后台。

```bash
api=http://127.0.0.1:18080/api/v2.0
# 查看硬件和软件信息，只选取需要的字段
curl -fsS "$api/machine" | jq '{num_cores, memory_capacity}'
curl -fsS "$api/attributes" | jq 'keys'
# 查看所有 Docker 容器的元数据。先看键名，避免在共享终端展示业务标签
curl -fsS "$api/spec?type=docker&recursive=true" | jq 'keys'
# 每个容器只取最近 1 条样本，统计返回的容器数量
curl -fsS "$api/stats?type=docker&recursive=true&count=1" | jq 'length'
# 用名称找到测试容器，也可以用 Docker 提供的完整 ID
cid=$(docker inspect -f '{{.Id}}' metrics-web)
curl -fsS "$api/spec/metrics-web?type=docker" | jq .
curl -fsS "$api/stats/$cid?type=docker&count=1" | jq .
```

`type=docker` 表示按 Docker 名称或 ID 查询。`recursive=true` 用于从根端点查询全部容器。`count=1` 表示最近一条记录。返回的 JSON 对象以容器路径为键，`stats` 下每个值是样本数组。刚启动时等几个采集周期再查看。

## 4. 读懂 CPU、内存和时间

```bash
# 在测试容器内产生几次本地 HTTP 请求
docker exec metrics-web sh -c 'for i in 1 2 3; do wget -qO- http://127.0.0.1/ >/dev/null; done'
# 用 .[][] 展开最外层容器映射和每个容器的样本数组
curl -fsS "$api/stats/metrics-web?type=docker&count=2" |
  jq '.[][] | {timestamp, cpu_ns: .cpu.usage.total, memory_bytes: .memory.usage, working_set: .memory.working_set}'
# 查看近期摘要。数据积累不足或当前构建不支持时，可使用上面的原始样本
curl -fsS "$api/summary/metrics-web?type=docker" | jq .
# Prometheus 抓取的是 /metrics，输出为文本格式，筛选测试容器的工作集指标
curl -fsS http://127.0.0.1:18080/metrics | grep '^container_memory_working_set_bytes{' | grep 'metrics-web'
```

- `cpu.usage.total` 是累计 CPU 时间，单位为纳秒。两次采样相隔 2 秒，CPU 累计时间增加 5 亿纳秒，平均占用约为 `0.5 ÷ 2 × 100% = 25%` 的单核算力。多核并行时可以超过 100%。
- `memory.usage` 和 `memory.working_set` 单位为字节，除以 `1024 × 1024` 得到 MiB。两者对缓存的处理不同，和 `docker stats` 也可能有差异。
- cAdvisor 默认只在内存中保留近期采样。要查看数天趋势，需要另行配置 Prometheus 等系统定期抓取并保存指标。

## 5. 排查和清理

| 现象 | 检查方法 |
|---|---|
| 18080 连接被拒绝 | `docker compose logs --tail 80 cadvisor` 查看端口冲突、设备和权限报错 |
| 版本能查到，却没有容器名 | `docker inspect metrics-web` 核对容器是否存在，再核对套接字、运行时版本和目录挂载 |
| 指定名称查询失败 | `docker ps --no-trunc --filter name=metrics-web` 获取完整 ID 后重试 |
| 只有一条或没有样本 | 等待采集后重复 `curl -fsS "$api/stats/$cid?type=docker&count=2"` |

```bash
# 只清理本章创建的监控项目和测试容器
cd ~/docker-lab/cadvisor
docker compose down
docker stop metrics-web
docker rm metrics-web
```

参考 [cAdvisor v0.61.1 API](https://github.com/google/cadvisor/blob/v0.61.1/docs/api_v2.md) 和 [运行参数](https://github.com/google/cadvisor/blob/v0.61.1/docs/runtime_options.md)。
