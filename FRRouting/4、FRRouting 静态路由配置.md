[读懂路由表](3、FRRouting%20路由表查询与路由选择原理.md) · [目录](README.md) · [接口和直连路由](5、FRRouting%20网络接口与直连路由.md)

# 手动指定下一跳

本章原例中有的网段经 .204 到达，最后的三机实验中 172.26.0.0/24 属于 .130。它们是两套练习。混用会导致下一跳指向错误的服务器。

**可撤销的小实验**　在独立实验路由器上，假定 .130 直连，且没有使用下面的测试前缀。在 vtysh 中逐行执行。

```text
configure terminal
ip route 198.51.100.0/24 192.168.2.130
end
show ip route 198.51.100.0/24
```

选中后应能看到 S 和下一跳 .130。这只能证明本机选了这个出口。若 .130 后面没有测试网络，目标仍然不会回应。观察结束后撤销本次添加的路由。

```text
configure terminal
no ip route 198.51.100.0/24 192.168.2.130
end
show ip route 198.51.100.0/24
```

如果重启后旧路由又出现，检查它由谁维护。OpenWrt 可用 `uci show network` 查找持久配置。由 netifd 创建的路由，即使在 FRR 里删除另一条静态路由也不会消失。


---

# FRRouting 静态路由配置
假设我们有下面的网络结构，以你之前的 OpenWrt 和 Docker 网络为例
![静态路由设置网络拓扑图.svg](image/静态路由设置网络拓扑图.svg)

OpenWrt 本身没有直接连接 172.26.0.0/24 网络，因此需要告诉 OpenWrt：
```text
如果要访问 172.26.0.0/24 网络，请将数据包发送给 192.168.2.204。
```

这就是静态路由的基本作用。

在 FRRouting 中配置：
```bash
configure terminal
ip route 172.26.0.0/24 192.168.2.204
end
```

整个静态路由涉及三个核心概念：
- Destination：目标网络。
- Next Hop：下一跳地址。
- Outgoing Interface：出口网络接口。

## 静态路由的完整命令语法
FRRouting 的静态路由主要支持以下四种配置形式
```bash
ip route NETWORK GATEWAY [DISTANCE]

ip route NETWORK IFNAME [DISTANCE]

ip route NETWORK GATEWAY IFNAME [DISTANCE] [onlink]

ip route NETWORK (Null0|blackhole|reject) [DISTANCE]
```

参数说明
|参数|	作用|	示例|
| --- | --- | --- |
|NETWORK|	目标网络|	172.26.0.0/24|
|GATEWAY|	下一跳 IP|	192.168.2.204|
|IFNAME|	出口接口|	br-lan|
|DISTANCE|	管理距离，默认 1|	100|
|onlink|	强制认为下一跳在链路上|	onlink|
|Null0|	丢弃数据包|	Null0|
|blackhole|	黑洞路由|	blackhole|
|reject|	拒绝数据包|	reject|
|tag|	路由策略标记|	tag 100|
|metric|	路由度量值|	metric 20|
|weight|	多路径权重|	weight 2|
|table|	指定相关路由表|	table 100|
|vrf|	指定路由所属 VRF|	vrf test|
|nexthop-vrf|	指定下一跳所属 VRF|	nexthop-vrf test|

### 添加静态路由
```bash
configure terminal

ip route 172.26.0.0/24 192.168.2.204

end
```
查看
```bash
show ip route static
```
### 删除静态路由
```bash
configure terminal

no ip route 172.26.0.0/24 192.168.2.204

end
```


### 修改下一跳地址
假设原来的下一跳是：
192.168.2.204


现在需要修改为：
192.168.2.205


执行：
```bash
configure terminal

no ip route 172.26.0.0/24 192.168.2.204
ip route 172.26.0.0/24 192.168.2.205

end

```


需要特别注意，如果只添加新的下一跳，而不删除旧的下一跳：
```bash
ip route 172.26.0.0/24 192.168.2.205
```


FRRouting 可能会认为你需要配置多路径路由，而不是替换原来的路由。

### 只指定出口接口
命令格式：
```bash
ip route NETWORK IFNAME
```

例如：
```bash
configure terminal

ip route 172.26.0.0/24 wg0

end
```


Linux 中类似的操作：
```bash
ip route add 172.26.0.0/24 dev wg0
```

这种方式通常适合隧道接口等场景。

#### 用于 WireGuard 接口
![添加WireGuard%20接口静态路由的网络拓扑.svg](image/添加WireGuard%20接口静态路由的网络拓扑.svg)

服务器 A 配置：
```bash
ip route 172.26.0.0/24 wg0
```


数据包进入 wg0 后，WireGuard 根据目标地址和 Peer 的 AllowedIPs 选择对应的 Peer。

但是，指定 wg0 并不意味着 WireGuard 一定能够发送数据包。

服务器 A 的对应 Peer 仍然需要包含：
```conf
[Peer]
PublicKey = <服务器B公钥>
AllowedIPs = 10.10.0.2/32, 172.26.0.0/24
```

FRRouting 负责将数据包的路由指向 WireGuard，WireGuard 负责选择 Peer 并进行加密。


### 同时指定下一跳和出口接口

命令格式：
```bash
ip route NETWORK GATEWAY IFNAME
```

例如：
```bash
configure terminal

ip route 172.26.0.0/24 192.168.2.204 br-lan

end
```

Linux 对应命令：
```bash
ip route add 172.26.0.0/24 \
    via 192.168.2.204 \
    dev br-lan
```

这相当于同时告诉 FRRouting：

目标网络是 172.26.0.0/24，下一跳是 192.168.2.204，并且必须使用 br-lan 接口。

|配置方式	|下一跳|	出口接口|
| --- | --- | ---|
|ip route NET IP	|手动指定|	自动解析|
|ip route NET IFNAME	|无独立网关地址|	手动指定|
|ip route NET IP IFNAME	|手动指定|	手动指定|

### onlink 参数的作用
假设 Linux 网络接口配置为：
```bash
eth0: 192.168.2.100/24
```

但是你的下一跳是：
```text
192.168.3.254
```

两个地址并不属于同一个 IP 子网。

如果没有其他相关路由，直接向 Linux 添加：
```bash
ip route add 10.20.0.0/16 \
    via 192.168.3.254 dev eth0
```

可能会得到错误：
```text
Error: Nexthop has invalid gateway.
```

此时可以指定 onlink：
```bash
ip route add 10.20.0.0/16 \
    via 192.168.3.254 dev eth0 onlink
```

FRRouting 对应配置：
```bash
configure terminal

ip route 10.20.0.0/16 192.168.3.254 eth0 onlink

end
```

![onlink.svg](image/onlink.svg)

onlink 的本质是让内核将指定的网关视为该接口上的链路可达地址，而不要求网关满足通常的直连前缀检查。

但是它不能：
- 让原本无法通信的设备突然可以通信。
- 自动创建二层网络连接。
- 自动建立 WireGuard 隧道。
- 自动让目标设备响应 ARP。
所以，即使路由成功安装，也不代表数据包一定可以转发成功。

常见应用场景包括云服务器特殊网关、跨子网二层网络、特殊 /32 地址配置等。

### 浮动静态路由
浮动静态路由是通过不同的管理距离实现主备路径选择。

假设你有两台网关服务器，都能够到达 Docker 网络。
![浮动静态路由.svg](image/浮动静态路由.svg)
配置主备路由
```bash
configure terminal

ip route 172.26.0.0/24 192.168.2.204 1
ip route 172.26.0.0/24 192.168.2.205 100

end
```
查看
```bash
show ip route 172.26.0.0/24
```
浮动静态路由只解决了路由优先级和有效候选路径切换的问题，并不天然具备端到端的故障检测能力

### 静态 ECMP 多路径路由
如果两条静态路由使用相同管理距离：
```bash
configure terminal

ip route 172.26.0.0/24 192.168.2.204 1
ip route 172.26.0.0/24 192.168.2.205 1

end

```


在满足等价多路径条件时，两条路径可以同时安装。
![静态ECMP多路径路由.svg](image/静态ECMP多路径路由.svg)

查询 FRR：
```bash
show ip route static
```

可能输出：
```text
S>* 172.26.0.0/24 [1/0] via 192.168.2.204, br-lan
  *                     via 192.168.2.205, br-lan

```
查询 Linux：
```bash
ip route show 172.26.0.0/24
```

可能输出：
```text
172.26.0.0/24 proto static
    nexthop via 192.168.2.204 dev br-lan weight 1
    nexthop via 192.168.2.205 dev br-lan weight 1

```
#### ECMP 与浮动静态路由的区别

|特性|	ECMP|	浮动静态路由|
| --- | --- |---|
|管理距离|	相同|	不同|
|正常情况下|	多条路径同时使用|	优先使用主路径|
|主要目的|	负载分担|	主备切换|
|备用链路利用率|	可以参与转发|	通常不参与|
|自动故障检测|	需要额外机制|	需要额外机制|

### 特殊静态路由
除了正常的下一跳，还可以配置特殊的路由行为。
Null0
```bash
ip route 198.51.100.0/24 Null0
```

丢弃匹配的数据包。
blackhole
```bash
ip route 198.51.100.0/24 blackhole
```

静默丢弃匹配的数据包。
reject
```bash
ip route 198.51.100.0/24 reject
```

拒绝匹配的数据包，通常返回 ICMP 目标不可达信息。

Null0 和 blackhole 在 FRR 静态路由中具有相同的黑洞用途，而 reject 用于明确拒绝流量。

![](image/特殊路由-正常路由.png)
![](image/特殊路由-null.png)
![](image/特殊路由-r.png)

---

[读懂路由表](3、FRRouting%20路由表查询与路由选择原理.md) · [目录](README.md) · [接口和直连路由](5、FRRouting%20网络接口与直连路由.md)
