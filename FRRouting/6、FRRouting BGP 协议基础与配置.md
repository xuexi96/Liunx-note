[接口和直连路由](5、FRRouting%20网络接口与直连路由.md) · [目录](README.md) · [逐层读懂 BGP 配置](6-1、router%20bgp%20配置命令详解.md)

# BGP 如何交换路由

先分清两套实验。本章用测试地址演示两台设备建邻，最后的实践篇用三个 AS 交换 Docker 网段。切换时重新核对本机 AS、对端 AS 和过滤列表。只允许测试 /32 的列表会挡住 Docker 的 /24。

以实践篇为例，软路由与 A 通过 192.168.2.1 和 192.168.2.130 建立会话。两台设备先要能够相互访问，之后才通过会话传递 172.26.0.0/24。即使把 Nginx 停掉，只要该前缀仍满足通告条件，BGP 就可能继续通告它。

**读表练习**　看到 `65002 65001 i`，从软路由的角度读，左边的 65002 是向它传来这条路径的相邻 AS，右边的 65001 是本例中发起通告的 AS。末尾 i 是 ORIGIN 属性，不能据此认定会话是 iBGP。


---

# FRRouting BGP 协议基础与配置

## 为什么需要 BGP？
BGP 全称 Border Gateway Protocol（边界网关协议）。

目前通常使用的是 BGP-4。

假设有三台服务器，每台服务器都运行了独立的 Docker 容器网络。
![BGP网络1.svg](image/BGP网络1.svg)
如果使用静态路由，服务器 A 需要配置：
```bash
ip route add 172.27.0.0/24 via 10.10.0.2
ip route add 172.28.0.0/24 via 10.10.0.3
```

服务器 B 和 C 也需要配置对应路由。

如果采用每台服务器都手动维护其他所有服务器网段的方式，路由配置数量会不断增长。
|服务器数量	|每台服务器的远端路由|	总静态路由配置数量|
| ---- | --- | ---|
|2	|1	|2|
|3	|2	|6|
|10	|9	|90|
|50	|49	|2,450|
|100	|99	|9,900|

使用 BGP 后，每台服务器可以主动发布自己拥有的网络，其他路由器通过 BGP 学习这些路由。
![](image/BGP网络2.svg)
需要注意的是，BGP 自动化的是路由信息的交换、选择和撤销，而不是自动建立物理网络或者 VPN 隧道。BGP 邻居之间必须首先具备基础的 IP 连通性。

## 什么是 AS 和 ASN？
### AS：自治系统
AS 全称 Autonomous System（自治系统）。

可以简单理解为：由一个或多个网络管理者管理，并且具有统一对外路由策略的一组网络。

例如，运营商、云计算厂商、大型企业都可以拥有自己的自治系统。
![BGP-3.svg](image/BGP-3.svg)
一个 AS 不一定只包含一台路由器，也不一定只包含一个 IP 网段。

你完全可以将自己的多台服务器划分到同一个 AS，也可以为每台服务器分配独立的 AS。

### ASN：自治系统编号
ASN 全称 Autonomous System Number。

它是用于标识自治系统的数字。
ASN 支持两种编号长度：
|类型	|数值范围|
| --- | --- |
|16 位 ASN	|0 ～ 65535|
|32 位 ASN	|0 ～ 4294967295|

并不是所有编号都可以自由使用，其中包含公共、私有和保留编号。
#### 私有 ASN
类似于 IP 地址中的私有网段，ASN 也有专门用于私有网络的编号范围。
|类型	|私有 ASN 范围|
| --- | --- |
|16 位私有 ASN	|64512 ～ 65534|
|32 位私有 ASN	|4200000000 ～ 4294967294|


不需要向公网机构申请 ASN。
但是私有 ASN 不应该直接通告到全球互联网 BGP 路由系统。

#### ASN 与 IP 地址的区别
|概念	|作用|	示例|
| --- | --- | --- |
|ASN	|标识自治系统|	65001|
|Router ID	|标识 BGP 路由器|	10.255.0.1|
|Neighbor IP	|建立 BGP 连接的地址|	10.10.0.2|
|Network	|要发布的网络|	172.26.0.0/24|
|Next Hop	|数据包下一跳地址|	192.168.2.204|

这几个概念必须区分清楚。

ASN 不负责数据包寻址，也不是 IP 地址。

## eBGP 与 iBGP
BGP 根据通信双方所属的 AS，可以分为两种类型。
![BGP-4.png](image/BGP-4.png)
### eBGP 配置示例
Router A：
```bash
router bgp 65001
 neighbor 192.168.2.204 remote-as 65002
```

Router B：
```bash
router bgp 65002
 neighbor 192.168.2.1 remote-as 65001
```

双方 ASN 不同，因此属于 eBGP。

### iBGP 配置示例
Router A：
```bash
router bgp 65001
 neighbor 192.168.2.204 remote-as 65001
```

Router B：
```bash
router bgp 65001
 neighbor 192.168.2.1 remote-as 65001
```

双方 ASN 相同，因此属于 iBGP。

### eBGP 和 iBGP 的区别
|特性	|eBGP	|iBGP|
| --- | --- | --- |
|ASN	|不同	|相同
|默认管理距离	|20	|200|
|默认发送 TTL	|通常为 1|	通常为 255|
|默认直连要求	|通常要求|	不要求|
|AS_PATH	|通常添加本地 ASN|	不添加本地 ASN|
|NEXT_HOP	|通常修改为自身|	通常保持原值|
|路由传播	|可继续传播给其他| AS	存在 iBGP 传播限制|
|防环机制	|AS_PATH	iBGP |传播规则等|

## BGP 邻居是如何建立的
BGP 不会像普通 OSPF 那样依靠组播 Hello 自动发现邻居。

常规 BGP 配置需要明确指定邻居地址和对方的 ASN。
### BGP 使用 TCP
BGP 的传输协议是：TCP
监听端口：179
也就是说，BGP 邻居之间本质上存在一条 TCP 连接。

![BGP连接.svg](image/BGP连接.svg)
双方都可以主动发起 TCP 连接，最终 BGP 会通过连接冲突处理等机制保留适当的会话

### BGP 协议消息类型
BGP-4 定义了四种基础消息类型，另外还有后续扩展的消息类型。
RFC Editor

|编号|	消息类型|	作用|
|---|---|---|
|1	|OPEN	|建立 BGP 会话|
|2	|UPDATE	|发布、更新和撤销路由|
|3	|NOTIFICATION	|通知协议错误|
|4	|KEEPALIVE	|维持邻居会话|
|5	|ROUTE-REFRESH	|请求重新发送相关路由|

#### OPEN 消息
OPEN 消息包含建立 BGP 会话所需的信息，例如：
```text
BGP Version: 4
My AS: 65001
Hold Time: 180
BGP Identifier: 10.255.0.1
Capabilities: ...
```


双方会验证 ASN、协议版本及相关参数，并协商协议能力。

如果你配置的 remote-as 与对方实际 ASN 不匹配，BGP 会话通常无法正常建立。
#### UPDATE 消息
这是 BGP 最核心的消息。

它可以携带：
- 新发布的网络前缀。
- 被撤销的网络前缀。
- AS_PATH。
- NEXT_HOP。
- 其他路径属性。

例如，Router B 发布 Docker 网络：
```bash
NLRI: 172.26.0.0/24
AS_PATH: 65002
NEXT_HOP: 192.168.2.204
ORIGIN: IGP
```

NLRI 全称 Network Layer Reachability Information，表示网络层可达信息。
#### KEEPALIVE 消息
KEEPALIVE 用于维持 BGP 会话。

FRR 常见的默认定时器：
|定时器	|常见默认值|
| --- | --- |
Keepalive Timer	|60 秒|
Hold Timer	|180 秒|

实际 Hold Time 会经过双方协商，Keepalive 发送间隔也可能随之调整。

可以在邻居级别设置：
```bash
neighbor 192.168.2.204 timers 10 30
```

含义：
```text
Keepalive = 10 秒
Hold Time = 30 秒
```

#### NOTIFICATION 消息
当出现严重协议错误时，BGP 可以发送 NOTIFICATION 消息，并关闭会话。

例如：
```text
Bad Peer AS
Hold Timer Expired
Malformed Attribute
```

### BGP 会话的完整通信过程
![](image/BGP-通信过程.svg)
BGP 建立连接之后，不需要周期性重新发送完整路由表，而是主要通过增量 UPDATE 传递路由变化。

### BGP 六种状态（FSM）
FSM 全称 Finite State Machine（有限状态机）。

BGP 的邻居关系具有六种主要状态。
![BGP的状态.svg](image/BGP的状态.svg)
|状态	|含义	|常见排查方向|
| --- | ---| ---|
|Idle	|初始或等待状态	|配置、邻居是否被关闭|
|Connect	|正在建立 TCP 连接	|网络连通性|
|Active	|尝试或等待 TCP 连接	|防火墙、端口、TTL|
|OpenSent	|已发送 OPEN	|ASN、协议协商|
|OpenConfirm	|等待确认	|KEEPALIVE、协议错误|
|Established	|邻居会话已建立	|路由发布及过滤策略|

#### Active 是不是代表连接正常？
不是。

这是初学 BGP 时最容易误解的地方。

如果执行：
```bash
show bgp summary
```

看到：
```text
Neighbor          AS       State/PfxRcd
192.168.2.204     65002    Active
```

说明 BGP 还没有成功建立会话。

如果看到：
```text
Neighbor          AS       State/PfxRcd
192.168.2.204     65002    1
```

数字 1 通常表示 BGP 会话已经建立，并且接收了对应数量的前缀。

如果显示 0，也可能已经建立邻居，只是没有接收到路由。

Established 只代表邻居建立成功，不代表一定有路由可以使用。

## BGP 的核心路径属性
BGP 不只是交换目标网络，还会交换与网络有关的路径属性。
|属性	|作用|
|--- | ---|
|AS_PATH	|记录 AS 传播路径、防止环路|
|NEXT_HOP	|指定到达目标网络的下一跳|
|LOCAL_PREF	|控制本 AS 优先选择哪个出口|
|MED	|向邻接 AS 提供入口选择建议|
|ORIGIN	|表示路由的起源类型|
|COMMUNITY	|路由分类、策略控制|
|WEIGHT	|FRR 本地选路权重，不传播给邻居|

### AS_PATH 原理与防环机制
假设有四个自治系统：
![BGP四个自治系统.svg](image/BGP四个自治系统.svg)
Router A 发布：
172.26.0.0/24


Router B 收到：
AS_PATH: 65001


Router B 将路由继续发布给 Router C 时，在 AS_PATH 前面添加自己的 ASN：
AS_PATH: 65002 65001


Router C 发布给 Router D：
AS_PATH: 65003 65002 65001


因此 Router D 可以知道，这条路由经过了哪些自治系统的传播。

AS_PATH 记录的是 AS 层面的传播路径，而不是数据包实际经过的每一台物理路由器。

#### AS_PATH 如何防止路由环路？
假设上述路由又从 Router D 发布回 Router A
![BGP路由环路.svg](image/BGP路由环路.svg)
Router A 收到：
AS_PATH: 65004 65003 65002 65001


发现路径中存在自己的 ASN 65001。

默认情况下，这条路由会被拒绝，从而避免 AS 层面的路由环路。

### NEXT_HOP 下一跳属性
NEXT_HOP 表示到达某个 BGP 网络所使用的逻辑下一跳地址。

假设：
![BGP下一跳.svg](image/BGP下一跳.svg)
Router A 发布网络给 Router B：
```text
172.26.0.0/24
NEXT_HOP: 10.0.0.1
AS_PATH: 65001
```


Router B 通过普通 eBGP 会话将路由发布给 Router C 时，通常会将 NEXT_HOP 修改为自己用于相关会话的地址：
```text
172.26.0.0/24
NEXT_HOP: 10.0.1.1
AS_PATH: 65002 65001
```

但是 iBGP 通常不会自动修改已经学习到的 NEXT_HOP。

#### 为什么需要 next-hop-self？
假设下面的网络：
![BGP-next-hop-self.svg](image/BGP-next-hop-self.svg)
Router B 从 eBGP 邻居 A 学到路由，再通过 iBGP 发布给 Router C。

但是 NEXT_HOP 仍然可能是 A。

为了解决这个问题，可以在 Router B 上配置：
```bash
router bgp 65002
 address-family ipv4 unicast
  neighbor 10.0.1.2 next-hop-self
 exit-address-family
```


这样 Router B 会在相应的路由通告中，将 NEXT_HOP 修改为自己。

FRR 还支持：
```bash
neighbor 10.0.1.2 next-hop-self force
```

其中 force 可以进一步应用于从 iBGP 学习的路由。

不过 next-hop-self force 并不能取消 iBGP 本身的路由传播限制。

### iBGP 的路由传播限制
假设三台路由器都在同一个 AS：
```text
A —— B —— C
```
```text
AS 65001
```

A 通过 iBGP 将自己的网络发布给 B。

默认情况下，B 不会再将这条从 iBGP 学习到的路由通过普通 iBGP 会话发布给 C。
![iBGP的路由传播限制.svg](image/iBGP的路由传播限制.svg)

因为 iBGP 不会向 AS_PATH 添加本地 ASN，所以不能单纯依赖 AS_PATH 检测 AS 内部的传播环路。

常见解决方案：
|方案	|说明|
| --- | --- |
|Full Mesh	|所有 iBGP 路由器相互建立邻居|
|Route Reflector	|通过路由反射器传播 iBGP 路由|
|Confederation	|将大型 AS 划分成内部子 AS|

### BGP 最佳路径选择算法
假设同一个网络 172.26.0.0/24，BGP 从两个邻居学习到了不同路径。
![BGP最佳路径.svg](image/BGP最佳路径.svg)
FRR 常见的 BGP 最佳路径选择顺序，可简化理解为：
|顺序	|属性	|通常优先选择|
| --- | --- | --- |
|1	|Weight	|越大越优先|
|2	|LOCAL_PREF	|越大越优先|
|3	|本地产生的路由	|本地起源优先|
|4	|AS_PATH	|越短越优先|
|5	|ORIGIN	|IGP 优于 EGP，EGP 优于 Incomplete|
|6	|MED	|满足比较条件时越小越优先|
7	|eBGP | iBGP	eBGP 优先|
|8	|IGP 到下一跳的成本	|越小越优先|
|9	|其他决胜规则	|Router ID、邻居地址等|

#### LOCAL_PREF
用于控制本 AS 内部的出口选择。

通常默认值：
```text
100
```

越大越优先。
#### MED
MED 全称 Multi-Exit Discriminator。

用于向其他 AS 表达期望的入口路径。

通常越小越优先，但默认并非所有不同邻居 AS 的 MED 都会相互比较。

## FRRouting BGP 核心配置命令
1、创建 BGP 实例
```bash
configure terminal

router bgp 65001
```
进入：
```text
Kwrt(config-router)#
```
其中 65001 就是本地 AS 编号

2、设置 Router ID
```bash
bgp router-id 10.255.0.1
```
为当前 BGP 实例设置逻辑标识

3、添加 BGP 邻居
```bash
neighbor 192.168.2.204 remote-as 65002
```
参数含义：
|参数	|作用|
|--- | --- |
|neighbor	|配置 BGP 邻居|
|192.168.2.204	|邻居连接地址|
|remote-as	|指定邻居 ASN|
|65002	|邻居所属的 AS|

设置邻居描述：
```bash
neighbor 192.168.2.204 description Ubuntu-Agent-Server
```
4、指定连接源地址
```bash
neighbor 192.168.2.204 update-source 192.168.2.1
```
或者指定接口
```bash
neighbor 192.168.2.204 update-source br-lan
```
这个参数控制 BGP TCP 连接使用的本地源地址。

它不是用来配置业务路由的 NEXT_HOP 的。

5、ebgp-multihop
默认情况下，eBGP 通常要求邻居直接可达，并使用 TTL 1。

如果 BGP 邻居之间需要经过其他三层路由器，可以配置：
```bash
neighbor 10.255.0.2 ebgp-multihop 5
```

表示允许相应的多跳 eBGP 连接。

6、Address Family 地址族
BGP 不仅可以交换普通 IPv4 路由，还可以交换多种类型的网络信息。
|地址族|	作用|
| --- | --- |
|ipv4 unicast|	IPv4 单播路由|
|ipv6 unicast|	IPv6 单播路由|
|l2vpn evpn|	EVPN 网络信息|
|ipv4 vpn|	IPv4 VPN 路由|
|ipv6 vpn|	IPv6 VPN 路由|

进入 IPv4 地址族后：
```bash
Kwrt(config-router-af)#
```

启用指定邻居的 IPv4 单播路由交换：
```bash
neighbor 192.168.2.204 activate
```

退出地址族：
```bash
exit-address-family
```

### network 命令
假设 Ubuntu 服务器存在 Docker 直连路由：
```bash
C>* 172.26.0.0/24 is directly connected, br-xxxxxxxx
```

希望将这个网络发布给 BGP 邻居：
```bash
router bgp 65002

 address-family ipv4 unicast
  network 172.26.0.0/24
 exit-address-family
```
#### network 命令不会创建 Linux 路由
很多人容易误解：
```bash
network 172.26.0.0/24
```

并不是：
```bash
ip route add 172.26.0.0/24
```

它的含义是让 BGP 按相关条件产生并发布指定前缀。

在现代 FRR 默认配置中，通常要求 RIB 中存在对应的精确前缀，这由 bgp network import-check 等行为控制。
![](image/BGP-5.svg)
例如：
|RIB 中存在的路由	|BGP network 配置	|是否满足精确前缀条件|
| --- | --- | --- |
|172.26.0.0/24	|172.26.0.0/24	|是|
|172.26.0.0/16	|172.26.0.0/24	|否|
|172.26.0.2/32	|172.26.0.0/24	|否|
|无相关路由	|172.26.0.0/24	|否|

#### network 与 redistribute 的区别
```bash
network 172.26.0.0/24
```

明确指定一个网络。
```bash
redistribute connected
```

将符合条件的直连路由重分发到 BGP。
```bash
redistribute static
```

将符合条件的静态路由重分发到 BGP。
|命令	|发布范围|	控制粒度|
| --- | --- | --- |
|network	|指定前缀|	精细|
|redistribute |connected|	直连路由	|较广|
|redistribute |static|	静态路由	|较广|

## OpenWrt 与 Ubuntu 建立 eBGP

### 实验网络拓扑
![BGP实验网络拓扑.svg](image/BGP实验网络拓扑.svg)

|参数	|Router A|	Router B|
| --- | --- | --- |
|系统	|OpenWrt|	Ubuntu|
|LAN IP	|192.168.2.1|	192.168.2.204|
|ASN	|65001|	65002|
|Router ID|	10.255.0.1|	10.255.0.2|
|测试地址|	198.51.100.1/32|	203.0.113.1/32|

```bash
sudo vim /etc/frr/daemons
```
```conf
zebra=yes
bgpd=yes
staticd=yes
```

### 检查基础网络连通性
OpenWrt：
```bash
ping -c 3 192.168.2.204
```

Ubuntu：
```bash
ping -c 3 192.168.2.1
```
### 创建测试网络地址
OpenWrt：
```bash
ip addr add 198.51.100.1/32 dev lo
```

Ubuntu：
```bash
sudo ip addr add 203.0.113.1/32 dev lo
```

两边都执行：
```bash
vtysh -c "show ip route connected"
```

确认相关测试前缀存在。

### OpenWrt 完整 BGP 配置
进入：
```bash
vtysh
```

执行：
```bash
configure terminal

! ========================================
! BGP 路由过滤策略
! ========================================

! 只允许从 Router-B 接收指定路由
ip prefix-list FROM-B seq 10 permit 203.0.113.1/32

! 只允许向 Router-B 宣告指定路由
ip prefix-list TO-B seq 10 permit 198.51.100.1/32

! ========================================
! BGP 实例配置
! 本地自治系统编号：65001
! ========================================

router bgp 65001

 ! 设置本地 BGP Router ID
 bgp router-id 10.255.0.1

 ! 配置 BGP 邻居及其自治系统编号
 neighbor 192.168.2.204 remote-as 65002

 ! 设置邻居描述信息
 neighbor 192.168.2.204 description Ubuntu-Router-B

 ! Keepalive 时间为 10 秒
 ! Hold Time 时间为 30 秒
 neighbor 192.168.2.204 timers 10 30

 ! =====================================
 ! IPv4 单播地址族配置
 ! =====================================

 address-family ipv4 unicast

  ! 宣告本地路由
  network 198.51.100.1/32

  ! 激活邻居的 IPv4 单播路由交换
  neighbor 192.168.2.204 activate

  ! 入站路由过滤
  neighbor 192.168.2.204 prefix-list FROM-B in

  ! 出站路由过滤
  neighbor 192.168.2.204 prefix-list TO-B out

 exit-address-family

exit
end

! 保存配置
write memory
```

### Ubuntu 完整 BGP 配置
进入：
```bash
sudo vtysh
```

执行：
```bash
configure terminal

! ========================================
! BGP 路由过滤策略
! ========================================

! 只允许从 Router-A 接收 198.51.100.1/32
ip prefix-list FROM-A seq 10 permit 198.51.100.1/32

! 只允许向 Router-A 宣告 203.0.113.1/32
ip prefix-list TO-A seq 10 permit 203.0.113.1/32

! ========================================
! BGP 实例配置
! 本地自治系统编号：65002
! ========================================

router bgp 65002

 ! 设置本地 BGP Router ID
 bgp router-id 10.255.0.2

 ! 配置 BGP 邻居 IP 地址及远端自治系统编号
 neighbor 192.168.2.1 remote-as 65001

 ! 设置 BGP 邻居描述信息
 neighbor 192.168.2.1 description OpenWrt-Router-A

 ! Keepalive：每隔 10 秒发送保活消息
 ! Hold Time：30 秒未收到有效 BGP 消息则断开会话
 neighbor 192.168.2.1 timers 10 30

 ! ======================================
 ! IPv4 单播地址族配置
 ! ======================================

 address-family ipv4 unicast

  ! 将本地路由引入 BGP 并参与路由宣告
  ! 本地路由表中需要存在对应的精确前缀
  network 203.0.113.1/32

  ! 激活该邻居的 IPv4 单播路由交换
  neighbor 192.168.2.1 activate

  ! 入站路由过滤：控制从邻居接收哪些路由
  neighbor 192.168.2.1 prefix-list FROM-A in

  ! 出站路由过滤：控制向邻居宣告哪些路由
  neighbor 192.168.2.1 prefix-list TO-A out

 ! 退出 IPv4 单播地址族配置模式
 exit-address-family

! 退出 BGP 实例配置模式
exit

! 退出全局配置模式
end

! 保存运行配置
write memory
```

---

[接口和直连路由](5、FRRouting%20网络接口与直连路由.md) · [目录](README.md) · [逐层读懂 BGP 配置](6-1、router%20bgp%20配置命令详解.md)
