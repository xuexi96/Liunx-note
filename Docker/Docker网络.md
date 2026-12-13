# Docker 网络与局域网访问

[返回目录](docker使用.md) · 上一章 [挂载](docker容器的文件挂载.md) · 下一章 [Dockerfile](Dockerfile的说明.md)

先确定**谁访问谁**。前两节适合常规服务。只有需要让局域网机器直接访问容器 IP 时，才需要第 4 节的静态路由。示例使用原生 Linux Docker Engine，Docker Desktop 的网桥在虚拟机内，访问方式可能不同。

| 访问方 | 访问地址举例 | 需要的配置 |
|---|---|---|
| 同一个自定义网络内的容器 | `http://net-web:80` | 容器加入同一网络，通过内置 DNS 解析名称 |
| 宿主机上的程序 | `http://127.0.0.1:8084` | 发布到回环地址 |
| 普通局域网客户端 | `http://192.168.2.204:8084` | 发布到宿主机局域网地址，放行对应端口 |
| 有容器网段路由的客户端 | `http://172.26.0.2:9080` | routed 网桥、端口放行、转发和回程路由 |

## 1. 在同一网络内用名字访问

```bash
# 查看现有网络，再创建一个自定义 bridge 网络
docker network ls
docker network create --driver bridge lab-net
# 容器间用 80，宿主机用 8084，互不影响
docker run -d --name net-web --network lab-net \
  -p 127.0.0.1:8084:80 nginx:alpine
# 从另一个容器解析 net-web 并读取首页。-O- 表示写到标准输出
docker run --rm --network lab-net alpine:3.22 wget -qO- http://net-web/
# 回到宿主机验证发布地址
curl -I http://127.0.0.1:8084/
```

自定义 bridge 网络支持按容器名或网络别名访问。默认的 `bridge` 通常没有这种名字解析能力。容器内的 `127.0.0.1` 指向它自己，访问另一个独立容器要写对方的名称。即使不发布 8084，同一网络中的客户端仍能访问 `net-web:80`。

```bash
# 查看网段、网关和已连接容器
docker network inspect lab-net
# 容器可以接多个网络，按网络名取对应 IPv4 地址
docker inspect -f '{{(index .NetworkSettings.Networks "lab-net").IPAddress}}' net-web
# 已在运行的容器也能加入第二个网络，并设置别名
docker network create lab-extra
docker network connect --alias site lab-extra net-web
docker run --rm --network lab-extra alpine:3.22 wget -qO- http://site/
# 断开第二个网络，不影响原网络
docker network disconnect lab-extra net-web
docker network rm lab-extra
# 顺便验证共享网络命名空间。此时测试容器与 net-web 共用回环地址
docker run --rm --network container:net-web alpine:3.22 wget -qO- http://127.0.0.1/
# 完成后先删容器再删网络，释放 8084
docker stop net-web
docker rm net-web
docker network rm lab-net
```

`docker network prune` 会批量清理未被容器引用的自定义网络，可能包含其他项目预建的网络。这里按名字清理即可。`container:net-web` 模式不单独发布端口，端口配置写在提供网络的容器上。提供方被重建后，共享方也应重新创建。

## 2. 常用方案：把端口发布到宿主机局域网地址

假设 Docker 主机是 `192.168.2.204`，路由器是 `192.168.2.1`，客户端是 `192.168.2.50`。请替换为自己的实际地址。先确认网络可信、访问范围符合要求，Docker 的端口发布规则可能绕过某些主机防火墙前端的默认策略。

```bash
# 在宿主机查看局域网网卡地址，确认 192.168.2.204 确实属于本机
ip -br -4 addr
# 默认使用 nat 网桥。只发布到指定网卡地址，省略 IP 通常会监听所有地址
docker run -d --name web-nat -p 192.168.2.204:8084:80 nginx:alpine
docker port web-nat
# 在宿主机先测一次，再在同一局域网的另一台机器上执行相同的 curl
curl -I http://192.168.2.204:8084/
```

客户端看到 `200 OK` 就完成了。这里不需要给路由器加容器网段路由。只绑定局域网 IP 时，应使用该 IP 测试。若仅供本机使用，改回第 1 节的 `127.0.0.1`。Docker Engine 28 之前的版本存在同一二层网络中其他机器可能访问回环发布端口的已知问题，敏感服务应使用受支持的新版本并限制网络访问。

```bash
# 在 Docker 宿主机清理
docker stop web-nat
docker rm web-nat
```

## 3. 其他网络模式

```bash
# host 直接共用 Linux 宿主机网络，应用占用宿主机的 9081，不加 -p
# 只提供空的 /srv 目录，并限制本机访问
docker run -d --name web-host --network host -w /srv python:3.12-alpine \
  python -m http.server 9081 --bind 127.0.0.1
curl --retry 5 --retry-connrefused -I http://127.0.0.1:9081/
docker stop web-host
docker rm web-host
# none 只保留回环接口，适合不需要连网的任务
docker run --rm --network none alpine:3.22 ip addr
```

host 模式下没有独立容器 IP，两个程序无法同时独占同一地址和端口。bridge 驱动还可以按 IP 版本分别选择网关模式。

| 网关模式 | 地址转换 | 对外访问特点 |
|---|---|---|
| `nat` | 有 | 默认值，通常通过宿主机发布端口访问 |
| `routed` | 无 | 直接路由到容器 IP，Docker 仍过滤未发布端口 |
| `nat-unprotected` | 有 | 有直达路由时，未发布端口也可能可达，需谨慎 |
| `isolated` | 无 | 配合 `--internal` 使用，网桥本身不分配网关地址 |

## 4. 进阶方案：局域网直接访问容器 IP

使用支持 `gateway_mode_ipv4=routed` 的新版 Docker Engine。本例的路径为 `客户端 192.168.2.50 → Docker 主机 192.168.2.204 → 容器 172.26.0.2:9080`。客户端也可以先把流量交给已配置静态路由的网关。网段不能和宿主机 LAN、VPN、其他 Docker 网络重叠。

### 4.1 在 Docker 主机创建网桥和测试服务

```bash
# 检查版本和现有路由，先排除网段重叠
docker version --format '{{.Server.Version}}'
ip -4 route
docker network create --driver bridge --subnet 172.26.0.0/24 \
  -o com.docker.network.bridge.gateway_mode_ipv4=routed agent-routed
# 检查 Options、IPAM 和内核直连路由，通常由 Docker 自动配置
docker network inspect agent-routed
ip -br addr show type bridge
ip route show 172.26.0.0/24
# 只发布 IPv4 的容器端口 9080。实际运行一个监听该端口的 HTTP 服务
docker run -d --name web-routed --network agent-routed --ip 172.26.0.2 \
  -p 0.0.0.0::9080 -w /srv python:3.12-alpine \
  python -m http.server 9080 --bind 0.0.0.0
# 在宿主机直连容器，预期为 200 OK
docker inspect -f '{{json .NetworkSettings.Ports}}' web-routed
curl --retry 5 --retry-connrefused -I http://172.26.0.2:9080/
```

**这里没有随机宿主机端口。** 在 routed 模式下，`0.0.0.0` 选择 IPv4，空的宿主机端口表示只开放容器的 9080。普通 nat 网络里同样的短写才会动态分配宿主机端口。不能用 `192.168.2.204:9080` 验证本例。

### 4.2 检查宿主机转发

```bash
# 预期 net.ipv4.ip_forward = 1
sysctl net.ipv4.ip_forward
```

若已是 1 就跳过下面这段。转发影响整台机器，确认安全策略允许后才开启，同时让防火墙仅允许需要的来源和目的端口。不要清空 Docker 自动维护的规则。

```bash
# 仅在原值为 0 且需要长期转发时使用，先确认目标文件未被占用
echo 'net.ipv4.ip_forward=1' | sudo tee /etc/sysctl.d/90-docker-lab-forward.conf
sudo sysctl -p /etc/sysctl.d/90-docker-lab-forward.conf
```

### 4.3 选择一处添加去程路由

**方法 A，只有一台 Linux 客户端需要访问。** 在客户端执行，下一跳必须是本机可直接到达的 Docker 宿主机。临时路由通常在重启后消失。

```bash
# 先检查是否已经有该路由，已有时不要重复添加
ip route show 172.26.0.0/24
sudo ip route add 172.26.0.0/24 via 192.168.2.204
# 预期输出包含 via 192.168.2.204
ip route get 172.26.0.2
curl -I http://172.26.0.2:9080/
```

**方法 B，整个局域网使用同一台 OpenWrt 网关。** 在网关管理界面添加静态路由，或在网关终端用以下 UCI 命令。假定 LAN 接口名为 `lan`，且没有同名配置或未提交的修改。网络重载可能中断远程连接。

```bash
# 在 OpenWrt 以管理员执行，先核对现有配置
uci show network
uci set network.docker_lab=route
uci set network.docker_lab.interface='lan'
uci set network.docker_lab.target='172.26.0.0/24'
uci set network.docker_lab.gateway='192.168.2.204'
uci commit network
/etc/init.d/network reload
# 查看实际下一跳
ip route get 172.26.0.2
```

从使用该网关的客户端执行 `curl -I http://172.26.0.2:9080/`。如果宿主机能访问而客户端超时，依次核对客户端路由、网关转发策略、Docker 主机转发和端口发布。仅想访问一个网站且不能修改任何路由时，用第 2 节。

### 4.4 容器主动出网时检查回程

routed 网络保留容器源地址。上游设备需要知道如何返回 `172.26.0.0/24`，访问互联网还需边界设备做相应地址转换。只给一台客户端加路由无法解决整个网段出网的问题。

```bash
# 在 Docker 主机确认实际出口设备，例子假定为 ens33
ip -4 route get 223.5.5.5
# 在容器内单独检查 DNS 和 HTTPS，避免只依据 ping 结果判断
docker exec web-routed python -c 'import socket; print(socket.gethostbyname("example.com"))'
docker exec web-routed python -c 'import urllib.request; print(urllib.request.urlopen("https://example.com", timeout=5).status)'
```

若上游无法配置回程，优先考虑普通 nat 网络。必须保留此 routed 网段、且宿主机确实使用 iptables 时，可以临时对出站流量做源地址转换。以下规则排除本例 LAN，**其他经 ens33 发出的匹配流量都会改写源地址**。先核对网卡、网段和已有规则，只添加一次。

```bash
# 查看现有源地址转换规则，再按需添加。-s 匹配源网段，-o 匹配出口
sudo iptables -t nat -S POSTROUTING
sudo iptables -t nat -A POSTROUTING -s 172.26.0.0/24 ! -d 192.168.2.0/24 -o ens33 -j MASQUERADE
# 复测上一段 HTTPS 后，删除本次临时规则
sudo iptables -t nat -D POSTROUTING -s 172.26.0.0/24 ! -d 192.168.2.0/24 -o ens33 -j MASQUERADE
```

### 4.5 撤销本次实验

只执行与实际改动对应的部分。若还要使用 [Compose 进阶示例](Docker%20Compose说明.md)，删掉测试容器释放 `172.26.0.2`，保留它需要的网络和路由。

```bash
# 方法 A，在添加路由的客户端执行
sudo ip route del 172.26.0.0/24 via 192.168.2.204
```

```bash
# 方法 B，在 OpenWrt 网关执行
uci delete network.docker_lab
uci commit network
/etc/init.d/network reload
```

```bash
# 在 Docker 主机停止测试服务，确认无其他依赖后再删网桥
docker stop web-routed
docker rm web-routed
docker network rm agent-routed
# 仅当原值是 0、本次创建了该文件且其他服务不需要转发时，才执行下面两行
# sudo rm /etc/sysctl.d/90-docker-lab-forward.conf
# sudo sysctl -w net.ipv4.ip_forward=0
```

参考 [Docker 端口发布与网关模式](https://docs.docker.com/engine/network/port-publishing/)。
