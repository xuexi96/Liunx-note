[从邻居查到实际转发](6-2、查看BGP的配置.md) · [目录](README.md)

# 三台设备与四个 Docker 网段

建议先读下方原实验，再用文末的验收步骤核对结果。原记录关闭了 eBGP 强制策略检查，仅用于隔离实验。若只希望两个服务器发布各自的网段，文末给出限制范围的示例。

| 设备 | 局域网地址 | AS | 本机负责的 Docker 网段 |
|---|---|---|---|
| OpenWrt | 192.168.2.1 | 65000 | 无 |
| A | 192.168.2.130 | 65001 | 172.26.0.0/24、172.27.0.0/24 |
| B | 192.168.2.204 | 65002 | 172.28.0.0/24、172.29.0.0/24 |

A 和 B 可以各有一个 docker-network-1，因为网络名由各自的 Docker 守护进程管理。跨主机转发靠目标 IP，所以两台主机的子网要分开。

---

# 完整的网络配置
如下图所示，使用Docker容器模拟服务器A和B后面的网络
![网络配置](image/frr网络配置.svg)

在服务器A和服务器B创建Docker网络

服务器A，创建 172.26.0.0/24 的网络
```bash
 docker network create \
  --driver bridge \
  --subnet 172.26.0.0/24 \
  -o com.docker.network.bridge.gateway_mode_ipv4=routed \
  docker-network-1
```
服务器A，创建 172.27.0.0/24 的网络
```bash
 docker network create \
  --driver bridge \
  --subnet 172.27.0.0/24 \
  -o com.docker.network.bridge.gateway_mode_ipv4=routed \
  docker-network-2
```
服务器B，创建 172.28.0.0/24 的网络
```bash
 docker network create \
  --driver bridge \
  --subnet 172.28.0.0/24 \
  -o com.docker.network.bridge.gateway_mode_ipv4=routed \
  docker-network-1
```
服务器B，创建 172.29.0.0/24 的网络
```bash
 docker network create \
  --driver bridge \
  --subnet 172.29.0.0/24 \
  -o com.docker.network.bridge.gateway_mode_ipv4=routed \
  docker-network-2
```
### 配置BGP
在配置BGP前，先确认服务器A和服务器B、软路由网关之间可以ping通
![BGP配置](image/BGP配置.png)

进入 FRRouting 交互式界面
```bash
sudo vtysh
```

服务器 A 配置
IP：192.168.2.130
AS：65001
```bash
sudo vtysh
```

```conf
configure terminal

router bgp 65001
 bgp router-id 192.168.2.130
 no bgp ebgp-requires-policy

 neighbor 192.168.2.204 remote-as 65002
 neighbor 192.168.2.1 remote-as 65000

 address-family ipv4 unicast
  neighbor 192.168.2.204 activate
  neighbor 192.168.2.1 activate

  network 172.26.0.0/24
  network 172.27.0.0/24
 exit-address-family

end
write memory
```

服务器 B 配置
IP：192.168.2.204
AS：65002
```bash
sudo vtysh
```

```conf
configure terminal

router bgp 65002
 bgp router-id 192.168.2.204
 no bgp ebgp-requires-policy

 neighbor 192.168.2.130 remote-as 65001
 neighbor 192.168.2.1 remote-as 65000

 address-family ipv4 unicast
  neighbor 192.168.2.130 activate
  neighbor 192.168.2.1 activate

  network 172.28.0.0/24
  network 172.29.0.0/24
 exit-address-family

end
write memory
```

软路由配置
IP：192.168.2.1
AS：65000
```bash
vtysh
```

```conf
configure terminal

router bgp 65000
 bgp router-id 192.168.2.1
 no bgp ebgp-requires-policy

 neighbor 192.168.2.130 remote-as 65001
 neighbor 192.168.2.204 remote-as 65002

 address-family ipv4 unicast
  neighbor 192.168.2.130 activate
  neighbor 192.168.2.204 activate
 exit-address-family

end
write memory
```
BGP 使用 TCP 179 端口 所以要打开防火墙，这里自行配置

检查 BGP 邻居关系
三台设备分别执行
```bash
vtysh -c "show ip bgp summary"
```

A服务输出类似
```text
Neighbor        V         AS   MsgRcvd   MsgSent   TblVer  InQ OutQ  Up/Down State/PfxRcd   PfxSnt Desc
192.168.2.1     4      65000       512       513        0    0    0 08:29:33            0        0 N/A
192.168.2.204   4      65002       515       515        0    0    0 08:32:33            0        0 N/A

```

B服务输出类似
```text
Neighbor        V         AS   MsgRcvd   MsgSent   TblVer  InQ OutQ  Up/Down State/PfxRcd   PfxSnt Desc
192.168.2.1     4      65000       521       521        0    0    0 08:38:59            0        0 N/A
192.168.2.130   4      65001       525       525        0    0    0 08:42:10            0        0 N/A

```


软路由输出类似
```text
Neighbor        V         AS   MsgRcvd   MsgSent   TblVer  InQ OutQ  Up/Down State/PfxRcd   PfxSnt Desc
192.168.2.130   4      65001       516       516        0    0    0 08:33:15            0        0 N/A
192.168.2.204   4      65002       516       516        0    0    0 08:33:04            0        0 N/A

```

重点关注最后一列 State/PfxRcd。
|状态|	含义|
| --- | --- |
|2	|连接成功，收到两个路由前缀|
|0	|连接成功，但没有收到路由前缀|
|Idle	|尚未建立连接|
|Active	|正在尝试建立连接|
|Connect	|正在建立 TCP 连接|
|OpenSent	|已发送 BGP OPEN 消息|
|OpenConfirm	|等待对方确认|
|(Policy)	|缺少必要的路由交换策略|

上面的State/PfxRcd 0表示连接成功，但没有收到路由前缀，是因为没有创建容器

创建容器
A服务器
```bash
docker run -d \
  --name nginx-1 \
  --network docker-network-1 \
  --ip 172.26.0.3 \
  -p 0.0.0.0::80 \
  nginx:latest
```
```bash
docker run -d \
  --name nginx-2 \
  --network docker-network-2 \
  --ip 172.27.0.3 \
  -p 0.0.0.0::80 \
  nginx:latest
```

B服务器
```bash
docker run -d \
  --name nginx-1 \
  --network docker-network-1 \
  --ip 172.28.0.3 \
  -p 0.0.0.0::80 \
  nginx:latest
```

```bash
docker run -d \
  --name nginx-2 \
  --network docker-network-2 \
  --ip 172.29.0.3 \
  -p 0.0.0.0::80 \
  nginx:latest
```

在软路由上面运行
查看 BGP 路径表
```bash
vtysh -c "show ip bgp"
```
输出
```text
     Network          Next Hop            Metric LocPrf Weight Path
 *>  172.26.0.0/24    192.168.2.130            0             0 65001 i
 *                    192.168.2.130                          0 65002 65001 i
 *>  172.27.0.0/24    192.168.2.130            0             0 65001 i
 *                    192.168.2.130                          0 65002 65001 i
 *>  172.28.0.0/24    192.168.2.204            0             0 65002 i
 *                    192.168.2.204                          0 65001 65002 i
 *>  172.29.0.0/24    192.168.2.204            0             0 65002 i
 *                    192.168.2.204                          0 65001 65002 i

```

在服务A上运行
```bash
sudo vtysh -c "show ip bgp"
```

```text
   Network          Next Hop            Metric LocPrf Weight Path
*> 172.26.0.0/24    0.0.0.0                  0         32768 i
*> 172.27.0.0/24    0.0.0.0                  0         32768 i
*  172.28.0.0/24    192.168.2.204                          0 65000 65002 i
*>                  192.168.2.204            0             0 65002 i
*  172.29.0.0/24    192.168.2.204                          0 65000 65002 i
*>                  192.168.2.204            0             0 65002 i

```

在服务B上运行
```bash
sudo vtysh -c "show ip bgp"
```
```text
   Network          Next Hop            Metric LocPrf Weight Path
*  172.26.0.0/24    192.168.2.130                          0 65000 65001 i
*>                  192.168.2.130            0             0 65001 i
*  172.27.0.0/24    192.168.2.130                          0 65000 65001 i
*>                  192.168.2.130            0             0 65001 i
*> 172.28.0.0/24    0.0.0.0                  0         32768 i
*> 172.29.0.0/24    0.0.0.0                  0         32768 i

```
## 怎样验收这套网络

### 第一步，比较两个时间点

前面的 summary 记录里，邻居在线时间已经超过八小时，但收发计数都是 0。后面的 BGP 表已经有四个网段。两段输出展示了不同状态，单凭截图不能确定变化原因。可以在容器启动前后各查一次网桥、精确 /24 路由和 advertised-routes，记录哪一步先出现变化。

### 第二步，读懂软路由上的两条路径

![两条 BGP 路径 · 为什么下一跳相同？](image/same-hop.svg)


| 去 172.26.0.0/24 | AS_PATH | NEXT_HOP |
|---|---|---|
| 带 *> 的最佳路径 | 65001 | 192.168.2.130 |
| 带 * 的另一条有效路径 | 65002 65001 | 192.168.2.130 |

第二行的 Network 留空，沿用上一行的目的网段。两条路径的其他高优先级条件相同时，较短的 AS_PATH 胜出。三台设备在同一局域网，B 向软路由转告 A 的消息时可以保留 A 的下一跳。因此软路由即使从 B 学到这条路，数据也可能直接发往 A。若 A 整机掉电，两条记录都无法让 A 上的容器继续工作。

### 第三步，沿请求方向测端口

```bash
# 在 A 上
docker ps
docker network inspect docker-network-1
curl -I --connect-timeout 3 http://172.26.0.3:80/

# 在有 curl 的局域网客户端上
curl -I --connect-timeout 3 http://172.26.0.3:80/
curl -I --connect-timeout 3 http://172.28.0.3:80/
```

routed 模式下，原命令的 `-p 0.0.0.0::80` 发布容器的 TCP 80。直接访问容器 IP 和端口。HTTP 200 表示本例首页响应成功。即使是 404，也说明已有 HTTP 服务回应。若 A 本机成功、客户端超时，依次检查客户端网关、软路由下一跳、A 的 IPv4 转发和 Docker 转发规则，以及容器回到客户端的路径。ping 只测 ICMP，不能替代上述端口测试。

### 进阶实验，只让 A 向软路由发布自己的两个网段

下面是在已有配置上增加的片段，只影响 A 向 .1 发出的 IPv4 路由。先检查是否已有同方向过滤配置。在隔离环境操作，记录原策略，暂不保存。

```text
configure terminal
ip prefix-list A-OWN seq 10 permit 172.26.0.0/24
ip prefix-list A-OWN seq 20 permit 172.27.0.0/24
router bgp 65001
 address-family ipv4 unicast
  neighbor 192.168.2.1 prefix-list A-OWN out
 exit-address-family
end
show bgp ipv4 unicast neighbors 192.168.2.1 advertised-routes
```

若两个本地前缀都已进入 BGP 且可发布，应只看到这两条。软路由仍可从 B 直接学习 172.28 和 172.29 两个网段，但经 A 转告的这两个备选路径会消失。这个变化说明过滤规则也会影响备用路径。这个单向示例没有覆盖其他邻居和入站策略。

若实验前没有同方向列表且 A-OWN 是新建的，按下面的顺序撤销。若之前有策略，请恢复原绑定。

```text
configure terminal
router bgp 65001
 address-family ipv4 unicast
  no neighbor 192.168.2.1 prefix-list A-OWN out
 exit-address-family
exit
no ip prefix-list A-OWN
end
```


---

[从邻居查到实际转发](6-2、查看BGP的配置.md) · [目录](README.md)
