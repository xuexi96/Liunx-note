[BGP 如何交换路由](6、FRRouting%20BGP%20协议基础与配置.md) · [目录](README.md) · [从邻居查到实际转发](6-2、查看BGP的配置.md)

# 逐层读懂 BGP 配置

读配置时先圈出三个地址。以服务器 A 为例，192.168.2.130 是本机地址，192.168.2.1 是软路由邻居，172.26.0.0/24 是准备告诉邻居的目的网段。router-id 只是标识符，即使取值和本机地址一样，也不会替接口配置地址。

**按故障选择命令**

| 现象 | 先判断 | 对应配置 |
|---|---|---|
| 对方收到的连接源地址和预期不符 | 本机从哪个地址发起连接 | update-source 指定本端源地址或接口 |
| 隧道对端直接终止内层 BGP 报文，但 /32 地址未通过直连检查 | 到邻居地址的路由已存在吗 | 单跳 eBGP 可考虑 disable-connected-check |
| 内层报文还要由一台中间路由器转发 | 双向路径是否都可达 | 普通 eBGP 可在两端按路径设置 ebgp-multihop 2 |
| 邻居正常，前缀没发出 | 本机是否有完全一致的前缀，出口策略是否允许 | 检查 network 与 out |

隧道外的公网路由器转发加密后的外层包，不能直接用公网跳数推算 BGP 的内层 TTL。先执行 `ip route get 10.10.0.2` 看出口，再确认这个对端是直接接收，还是继续转发给另一台设备。

**前缀匹配练习**　`ip prefix-list TO-GW seq 10 permit 172.26.0.0/24` 只放行这一条 /24。加上 `le 26` 后，也会匹配范围内的 /25 和 /26，仍不包括 /27。规则按序号从小到大检查，首次命中就结束，未命中默认拒绝。只写了这一条时，172.27.0.0/24 也会被挡住。


---

# router bgp 配置命令详解
在 FRRouting（FRR）中，router bgp 用于创建一个 BGP 路由协议实例，并配置 BGP 邻居、路由通告、路由属性、路由选择、路由过滤以及路由重分发等功能。
### 进入 BGP 配置模式
```bash
sudo vtysh
```

```bash
configure terminal
router bgp 65001
```

其中：
- `router bgp`：创建或进入 BGP 实例。
- `65001`：本地自治系统编号（ASN）。
- 此时进入 (config-router)# 配置模式。

### BGP 配置层级结构
![BGP 配置层级结构.svg](image/BGP%20配置层级结构.svg)

router bgp 下的配置可以分为以下几大类：
|配置类别|	主要作用|
| --- | --- |
|bgp	|BGP 全局参数设置|
neighbor	|BGP 邻居管理|
address-family	|地址族配置|
|network	|宣告本地路由|
|redistribute	|路由重分发|
|aggregate-address	|路由聚合|
|timers	|定时器设置|
maximum-paths	|多路径负载均衡|
|distance	|管理距离设置|
|route-map |引用	路由策略控制|
|no	|删除或禁用配置|

下面按照配置类别，分别讲解命令语法、参数和作用。

### BGP 全局配置（bgp）
这些命令直接在 router bgp 模式下配置，通常影响整个 BGP 实例。
#### 基础配置
|命令语法	|作用|
| --- | --- |
|bgp router-id A.B.C.D	|设置 BGP Router ID|
|bgp log-neighbor-changes	|记录邻居状态变化日志|
|bgp network import-check	|检查通告的网络是否存在于本地路由表|
|no bgp network import-check	|允许通告本地不存在的网络|
|bgp ebgp-requires-policy	|要求 eBGP 邻居配置入站和出站策略|
|no bgp ebgp-requires-policy|	取消上述策略强制要求|
|bgp default ipv4-unicast	|默认启用邻居的 IPv4 单播地址族|
|no bgp default ipv4-unicast	|要求手动激活 IPv4 单播地址族|
|bgp default local-preference VALUE	|设置默认 Local Preference|
|bgp graceful-restart	|启用 BGP 优雅重启|
|bgp graceful-restart restart-time SECONDS	|设置优雅重启时间|
|bgp graceful-restart stalepath-time SECONDS	|设置陈旧路由保留时间|
|bgp cluster-id A.B.C.D	|设置路由反射器集群 ID|
|bgp allow-martian-nexthop	|允许某些通常被视为无效的下一跳|
|bgp fast-external-failover	|直连 eBGP 链路故障时快速断开邻居|

##### bgp router-id
语法：
```bash
bgp router-id A.B.C.D
```

例如：
```bash
router bgp 65001
 bgp router-id 10.10.0.1
```

Router ID 是 BGP 路由器的唯一标识符，采用 IPv4 地址格式的 32 位数值。

注意：
- 不一定是实际网卡的 IP 地址。
- 不负责数据包转发。
- 不同 BGP 路由器应使用不同的 Router ID。
- 建议使用稳定的 Loopback IP。
  
##### bgp network import-check
控制 network 命令是否检查本地路由表。

```bash

router bgp 65001
! 开启后，network 发布的网段必须在本机路由表中存在，才会进入 BGP 表并通告给邻居
bgp network import-check
```

```bash
router bgp 65001
! 关闭后，network 发布的网段不在存在本机路由表中，也会进入 BGP 表并通告给邻居
no bgp network import-check
```

##### bgp ebgp-requires-policy
它规定 eBGP 邻居必须配置路由策略，否则不收也不发任何路由
```bash
! eBGP 邻居没有入方向策略 → 收到的路由全部丢弃；没有出方向策略 → 一条路由也不发
bgp ebgp-requires-policy
```
```bash
! 没有策略就默认全收全发
no bgp ebgp-requires-policy
```

### BGP 邻居配置
#### 邻居连接配置
|命令语法	|作用|
| --- | --- |
|neighbor PEER remote-as ASN	|设置邻居的 AS 编号|
|neighbor PEER remote-as internal	|指定为 iBGP 邻居|
|neighbor PEER remote-as external	|指定为 eBGP 邻居|
|neighbor PEER description TEXT	|设置邻居描述|
|neighbor PEER update-source IP/INTERFACE	|指定连接源地址或接口，BGP通过那个IP或接口与BGP 邻居通信|
|neighbor PEER ebgp-multihop N	|允许跨多跳建立 eBGP|
|neighbor PEER disable-connected-check	|取消单跳 eBGP 的直连检查|
|neighbor PEER ttl-security hops N	|启用 TTL 安全检查|
|neighbor PEER port |PORT	指定远端 BGP TCP 端口|
|neighbor PEER password PASSWORD	|设置 TCP MD5 认证密码|
|neighbor PEER shutdown	|禁用邻居|
|no neighbor PEER shutdown	|恢复邻居|
|neighbor PEER passive	|不主动发起 TCP 连接|
|neighbor PEER bfd	|使用 BFD 检测邻居故障|
|neighbor PEER local-as ASN	|对指定邻居使用其他本地 AS 编号|

其中 PEER 通常是邻居 IP 地址，也可以是 Peer Group 名称。

##### neighbor remote-as
```bash
neighbor 10.10.0.2 remote-as 65002
```
指定远端 BGP 路由器的 AS 编号。
![remote-as.svg](image/remote-as.png)

BGP 会根据本地 AS 和远端 AS 自动判断是 iBGP 还是 eBGP

###### neighbor update-source
语法：
```bash
neighbor PEER update-source IP
```

或者：
```bash
neighbor PEER update-source INTERFACE
```

例如：
```bash
neighbor 10.10.0.2 update-source 10.10.0.1
```

也可以指定 WireGuard 网卡：
```bash
neighbor 10.10.0.2 update-source wg0
```

作用是指定建立 BGP TCP 连接时使用的源地址。
![update-source.svg](image/update-source.svg)

##### neighbor ebgp-multihop
```bash
neighbor 10.10.0.2 ebgp-multihop 5
```

默认情况下，eBGP 通常要求邻居直连，发送的 BGP 数据包 TTL 为 1。

配置 ebgp-multihop 后，可以通过中间路由器建立 BGP 邻居关系。

![ebgp-multihop.svg](image/ebgp-multihop.svg)
注意，ebgp-multihop 不会自动创建到邻居的路由，双方必须事先能够通过底层网络互通。

##### disable-connected-check
对这个 eBGP 邻居，不再要求邻居 IP 必须属于本机的直连网段。 适合两台路由器实际只隔一跳，但用各自的 Loopback IP 建立 BGP 的情况
```text
A：LAN 192.168.2.1   ─── 同一个 LAN ───   B：LAN 192.168.2.130
   Loopback 10.255.0.1                    Loopback 10.255.0.2
```
- A 和 192.168.2.130 建邻：这个 IP 在 A 的直连网段里，不用加这条。
- A 和 10.255.0.2 建邻：A 虽然可以通过 192.168.2.130 到达它，但 10.255.0.2 本身不在 A 的直连网段里。假设双方已经配好到对方 Loopback 的路由，可以在双方对各自的邻居关闭这个检查，并用 update-source 指定本端 Loopback。
  
比如 A 端：
```bash
router bgp 65001
 neighbor 10.255.0.2 remote-as 65002
 neighbor 10.255.0.2 update-source 10.255.0.1
 neighbor 10.255.0.2 disable-connected-check
```

和 ebgp-multihop 的区别：disable-connected-check 不提高 TTL，也不会替你添加路由。如果 A 到 B 中间真的还要经过第三台路由器转发，就该用 ebgp-multihop，而不是只关闭直连检查。

简单记：邻居就在旁边，只是用的 IP 不在直连网段 → 关直连检查；邻居真的隔了路由器 → 用 multihop。

|场景|	建议配置|
| --- | --- |
|用同一网段的接口 IP 建邻，例如 192.168.2.1 ↔ 192.168.2.130	|两个都不用|
|两台路由器直接相连，但用 Loopback 地址建邻	|disable-connected-check，保留单跳限制|
|中间确实有一台路由器转发	|ebgp-multihop 2，不用再加 disable-connected-check|

### BGP 定时器配置
#### 全局定时器
全局定时器
```bash
timers bgp KEEPALIVE HOLDTIME
```

例如：
```bash
router bgp 65001
 timers bgp 10 30
```

|参数	|数值	|作用|
| --- | --- | ---|
|KEEPALIVE	|10 秒	|Keepalive 消息发送间隔|
|HOLDTIME	|30 秒	|邻居消息接收超时时间|

#### 邻居独立定时器
```bash
neighbor 10.10.0.2 timers 3 9
```

只针对指定邻居设置定时器，覆盖相应的全局配置。

其他定时器：
|命令语法	|作用|
| --- | --- |
|timers bgp KEEPALIVE HOLDTIME	|全局 BGP 定时器|
|neighbor PEER timers KEEPALIVE HOLDTIME	|邻居独立定时器|
|neighbor PEER timers connect SECONDS	|TCP 连接重试间隔|
|neighbor PEER advertisement-interval SECONDS	|路由通告最小间隔|

### 地址族配置（address-family）

BGP 不仅可以传输 IPv4 路由，还可以传输 IPv6、VPN 和 EVPN 等类型的路由。
#### 地址族类型
|命令	|作用|
| --- | ---|
|address-family ipv4 unicast	IPv4 |单播路由|
|address-family ipv6 unicast	IPv6 |单播路由|
|address-family ipv4 multicast	|IPv4 组播路由信息|
|address-family ipv6 multicast	|IPv6 组播路由信息|
|address-family ipv4 vpn	|IPv4 VPN 路由|
|address-family ipv6 vpn	|IPv6 VPN 路由|
|address-family ipv4 labeled-unicast	|携带 MPLS 标签的 IPv4 路由|
|address-family ipv6 labeled-unicast	|携带 MPLS 标签的 IPv6 路由|
|address-family l2vpn evpn	|EVPN 路由|
|exit-address-family	|退出地址族配置|

例如：
```bash
router bgp 65001
 bgp router-id 10.10.0.1
 no bgp default ipv4-unicast

 neighbor 10.10.0.2 remote-as 65002

 address-family ipv4 unicast
  neighbor 10.10.0.2 activate
  network 192.168.2.0/24
 exit-address-family

 address-family ipv6 unicast
  neighbor 10.10.0.2 activate
  network fd00:1::/64
 exit-address-family
```

这里同一个 BGP 邻居会话可以协商多个地址族。IPv6 路由实际转发还需要满足相应的下一跳能力及可达性要求。

#### IPv4 Unicast 下的邻居配置
以下命令通常配置在地址族内部。
|命令语法|	作用|
| --- | --- |
|neighbor PEER activate	|激活邻居的当前地址族|
|neighbor PEER next-hop-self	|将适用的通告路由下一跳设置为自己|
|neighbor PEER next-hop-self force	|也对从 iBGP 学习的路由修改下一跳|
|neighbor PEER route-reflector-client	|设置为路由反射器客户端|
|neighbor PEER route-server-client	|设置为路由服务器客户端|
|neighbor PEER default-originate	|向邻居生成默认路由|
|neighbor PEER weight VALUE	|设置接收路由的 Weight|
|neighbor PEER allowas-in N	|允许接收包含本地 AS 的路由|
|neighbor PEER remove-private-AS	|移除适用的出站私有 AS|
|neighbor PEER as-override	|替换出站 AS_PATH 中与邻居相同的 AS|
|neighbor PEER maximum-prefix N	|限制邻居接收前缀数量|
|neighbor PEER send-community	|发送 Community 属性|
|neighbor PEER soft-reconfiguration inbound	|保留未经过入站策略处理的路由副本|

##### neighbor next-hop-self
![next-hop-self.svg](image/next-hop-self.svg)
R2 将从 eBGP 学到的路由传给 iBGP 邻居 R3 时，默认保留原始下一跳。如果 R3 无法到达 10.10.0.1，该路由可能无法使用。

### 路由通告（network）
语法：
```bash
network PREFIX
```
或者：
```bash
network PREFIX route-map NAME
```

例如：
```bash
router bgp 65001
 address-family ipv4 unicast
  network 192.168.2.0/24
  network 172.26.0.0/24
 exit-address-family
```

作用：将指定的网络前缀引入 BGP。

需要注意，network 并不是：
- 创建网卡。
- 创建静态路由。
- 扫描整个网段。
- 自动通告所有子网。

如果启用了 import-check，本地必须存在与 network 精确匹配的路由。

|本地路由	|network 配置	|是否匹配|
| --- | --- | --- |
|192.168.2.0/24	|192.168.2.0/24	|是|
|192.168.2.0/25	|192.168.2.0/24	|否|
192.168.0.0/16	|192.168.2.0/24	|否|
|192.168.2.1/32	|192.168.2.0/24	|否|

### 路由重分发
将其他路由来源引入 BGP
#### 命令语法
```bash
redistribute PROTOCOL
```

带路由策略：
```bash
redistribute PROTOCOL route-map NAME
```

带 Metric：
```bash
redistribute PROTOCOL metric VALUE
```

#### 支持的常见路由来源
|命令	|作用|
| --- | --- |
|redistribute connected	|导入直连路由|
|redistribute static	|导入静态路由|
|redistribute kernel	|导入 Zebra 识别为 kernel 类型的路由|
|redistribute ospf	|导入 OSPF 路由|
|redistribute ospf6	|导入 OSPFv3 路由|
|redistribute rip	|导入 RIP 路由|
|redistribute isis	|导入 IS-IS 路由|
|redistribute eigrp	|导入 EIGRP 路由|

![redistribute.svg](image/redistribute.svg)
```bash
router bgp 65001
 address-family ipv4 unicast
  redistribute connected
  redistribute static
  redistribute ospf
 exit-address-family
```
生产环境不建议不加限制地重分发所有路由。
#### network 与 redistribute 的区别
|对比	|network	|redistribute|
| --- | --- | --- |
|导入范围	|指定网络	|指定路由来源|
|自动发现新增路由|	否，需要匹配已配置前缀	|是|
|默认 Origin 属性|	IGP（i）	|Incomplete|
|精确控制	|较容易	|建议结合 Route Map|
|适用场景	|明确知道需要通告哪些网段|	动态导入其他协议路由|

### 路由过滤和路由策略
#### 命令语法
|命令	|作用|
| --- | --- |
|neighbor PEER prefix-list NAME in	|使用前缀列表过滤接收路由|
|neighbor PEER prefix-list NAME out	|使用前缀列表过滤发送路由|
|neighbor PEER distribute-list NAME in	|使用 ACL 过滤接收路由|
|neighbor PEER distribute-list NAME out	|使用 ACL 过滤发送路由|
|neighbor PEER filter-list NAME in	|使用 AS_PATH 列表过滤接收路由|
|neighbor PEER filter-list NAME out	|使用 AS_PATH 列表过滤发送路由|
|neighbor PEER route-map NAME in	|对接收路由执行策略|
|neighbor PEER route-map NAME out	|对发送路由执行策略|

#### in 和 out 的含义
![in_out.svg](image/in_out.svg)
in 和 out 的方向始终以当前配置的本地路由器为准，不是实际业务数据包的方向。

#### 完整配置示例
只允许向邻居发送 172.26.0.0/24：
```bash
ip prefix-list EXPORT-LIST seq 10 permit 172.26.0.0/24

route-map EXPORT permit 10
 match ip address prefix-list EXPORT-LIST
exit

router bgp 65001
 address-family ipv4 unicast
  neighbor 10.10.0.2 route-map EXPORT out
 exit-address-family

```
这里：
- ip prefix-list 定义匹配条件。
- route-map 定义如何处理匹配的路由。
- neighbor ... route-map 将策略应用到邻居。
  
没有被 Route Map 允许的其他路由将被隐式拒绝。

### 路由聚合
将多个小网段聚合为一个大网段。
#### 命令语法
aggregate-address PREFIX


常见扩展：
```bash
aggregate-address PREFIX summary-only
aggregate-address PREFIX as-set
aggregate-address PREFIX route-map NAME
aggregate-address PREFIX suppress-map NAME
aggregate-address PREFIX matching-MED-only
```

|参数|	作用|
| --- | --- |
|不带参数|	生成聚合路由，保留明细路由的通告|
|summary-only|	抑制明细路由通告|
|as-set|	在聚合路由中保留 AS 集合信息，属于传统机制|
|route-map NAME|	修改聚合路由属性|
|suppress-map NAME|	选择性抑制明细路由|
|matching-MED-only|	仅在组成路由的 MED 满足一致条件时聚合|

---

[BGP 如何交换路由](6、FRRouting%20BGP%20协议基础与配置.md) · [目录](README.md) · [从邻居查到实际转发](6-2、查看BGP的配置.md)
