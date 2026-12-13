[FRR 和 Linux 怎样分工](2、FRRouting%20架构与%20Linux%20内核的关系.md) · [目录](README.md) · [手动指定下一跳](4、FRRouting%20静态路由配置.md)

# 读懂路由表

先做一道题。软路由有两条已安装的路由，172.26.0.0/16 经 .204，172.26.0.0/24 经 .130。访问 172.26.0.3 走哪条？访问 172.26.1.3 呢？

第一台走 .130，因为 /24 覆盖 172.26.0.0 到 172.26.0.255。第二台只落在 /16 内，所以走 .204。这里假定两条路由在同一张表，且没有其他更具体的路由。

再把两条都改为 /24。此时才需要在同一前缀的候选路由中比较来源。比如你在 OpenWrt 上看到过 kernel 的距离为 0，BGP 的距离为 20。两条都有效时，zebra 会优先选那条距离为 0 的路由。即便 BGP 表里显示最佳路径，实际流量也可能继续走旧网关。

**读数技巧**　FRR 路由表里的 [20/0] 依次表示管理距离与度量值。不同协议的度量含义不同，不能拿 OSPF 的成本和 BGP 的 MED 直接比大小。Linux 的 metric 也不能直接当成 FRR 管理距离。


---

# FRRouting 路由表查询与路由选择原理

查看 FRRouting 路由表

进入 FRRouting
```bash
vtysh
```

执行：
```bash
show ip route
```
## 路由分析
![路由.svg](image/路由.svg)
|字段|	含义|
| --- |---|
|S|	静态路由|
|>|	被 FRR 选中的路由|
|*|	FIB 路由标记|
|172.26.0.0/24|	目标网络|
|1|	Administrative Distance，管理距离|
|0|	Metric，度量值|
|via 192.168.2.204|	下一跳 IP 地址|
|br-lan|	出口网络接口|

这条路由表示：当需要访问 172.26.0.0/24 网络时，可以通过 br-lan 接口将数据包发送给下一跳 192.168.2.204。

### 路由类型
执行 show ip route 时，每条路由前面都有一个字母，用来表示这条路由的来源。
|标识	|类型|	说明|
| --- | --- |---|
|K	|Kernel	|从 Linux 内核获取的路由|
|C	|Connected	|直连网络路由
|L	|Local	|本地地址路由，部分版本支持显示|
|S	|Static	|FRR 配置的静态路由|
|B	|BGP	|BGP 协议路由|
|O	|OSPF	|OSPF 协议路由|
|R	|RIP	RIP |协议路由|
|I	|IS-IS	|IS-IS 协议路由|
|T	|Table	|其他路由表导入的路由|
|N	|NHRP	|NHRP 协议路由|

#### K — 内核路由
假设在 Linux Shell 中执行：
```bash
ip route add 10.20.0.0/16 via 192.168.2.204
```


zebra 通过 Netlink 感知这条路由后，FRR 中可能显示：
```text
K>* 10.20.0.0/16 via 192.168.2.204, br-lan
```


这条路由不是 FRRouting 主动创建的，而是由 Linux 内核获取的。
#### C — 直连路由
假设 Linux 有一个接口：
```bash
ip addr show br-lan
```
```text
inet 192.168.2.1/24
```

Linux 通常会自动生成一条直连路由，FRR 中显示：
```text
C>* 192.168.2.0/24 is directly connected, br-lan
```
这意味着访问 192.168.2.0/24 网段不需要经过其他路由器。


#### S — 静态路由
通过 FRRouting 手动配置：
```bash
configure terminal
ip route 172.26.0.0/24 192.168.2.204
end
```


FRR 路由表：
```text
S>* 172.26.0.0/24 [1/0] via 192.168.2.204, br-lan
```

#### B — BGP 路由
由 bgpd 处理并提交给 zebra 的路由，例如：
```text
B>* 10.10.3.0/24 [20/0] via 10.10.0.2, wg0
```

以后当远端路由器通过 BGP 通告新的网络时，就不需要你在本地逐条添加静态路由。

根据路由类型查询
```bash
show ip route kernel
show ip route connected
show ip route static
show ip route bgp
show ip route ospf
```

### 路由状态
路由存在于 FRR 路由表中，不代表它一定能够被 Linux 内核用于转发。

FRRouting 使用不同的状态符号来表示路由的处理情况。
|符号|	英文|	含义|
| --- | --- | --- |
|>	|Selected|	zebra 选中的路由|
|*	|FIB|	具有转发平面路由标记|
|q	|Queued|	等待转发平面处理|
|r	|Rejected|	路由安装被拒绝|
|b	|Backup|	备份下一跳相关标记|
|t	|Trapped|	硬件转发相关状态|
|o	|Offload failure| 	硬件卸载失败|

具体支持的状态与 FRR 版本有关，以设备实际显示的 Codes 说明为准。
![路由状态.png](image/路由状态.png)
例如：
```text
S>* 172.26.0.0/24 [1/0] via 192.168.2.204, br-lan
B   172.26.0.0/24 [20/0] via 192.168.2.205, br-lan
```


这两条路由都存在于 RIB 中，但是静态路由被选中。

如果静态路由被删除，而 BGP 路由仍然有效，BGP 路由就可能变成：
```text
B>* 172.26.0.0/24 [20/0] via 192.168.2.205, br-lan
```


这就是动态路由故障切换的基础之一。

### Distance 与 Metric 的区别
在 FRR 路由表中，经常看到
```text
[110/20]
```
第一个数字是管理距离，第二个数字是度量值。
#### Distance：不同路由来源的比较
假设存在如下路由：
```text
S>* 10.20.0.0/16 [1/0] via 192.168.2.204
O   10.20.0.0/16 [110/10] via 192.168.2.205
```

因为静态路由的管理距离为 1，OSPF 为 110，所以优先选择静态路由。

常见默认管理距离：
|路由类型|	Distance|
|---|---|
|Connected|	0|
|Static|	1|
|eBGP|	20|
|OSPF|	110|
|IS-IS|	115|
|RIP|	120|
|iBGP|	200|

管理距离为 255 的路由不会被 zebra 安装到数据平面。

#### Metric：路径成本的比较
假设 OSPF 发现两条到达目标网络的路径。
![Metric成本.svg](image/Metric成本.svg)
两条路径的管理距离都是 110。

但是：
- A → B → D：Metric = 20
- A → C → D：Metric = 50
OSPF 会在这个简化示例中优先选择成本为 20 的路径。

不同协议的 Metric 计算方法不同。
|路由协议|	度量方式|
| --- | --- |
|Static|	通常为 0|
|RIP|	跳数 Hop Count|
|OSPF|	路径累计 Cost|
|IS-IS|	路径累计 Metric|
|BGP	|涉及 MED、AS_PATH、LOCAL_PREF 等多种属性|

BGP 并不是简单地选择 Metric 最小的路由。 它有自己独立且复杂的最佳路径选择算法。

另外，Linux ip route 显示的 metric 也不一定等于 FRR 的协议 Metric，不能直接将两者视为同一个数值。

#### 最长前缀匹配
简称 LPM，这是整个 IP 路由转发中最重要的原理之一。

假设内核中存在以下四条有效路由：
|目标网络|	下一跳	|来源|
| ---- | ----| ----|
|0.0.0.0/0|	192.168.1.1|	Kernel|
|172.16.0.0/12|	192.168.2.201|	Static|
|172.26.0.0/24|	192.168.2.204|	Static|
|172.26.0.2/32|	192.168.2.205|	BGP|

当目标 IP 为 172.26.0.2 时，这四条路由全部能够匹配。

但是，最终应该选择哪一条？
![最长前缀匹配.svg](image/最长前缀匹配.svg)
最终选择：
```text
172.26.0.2/32 via 192.168.2.205
```


因为 /32 的匹配范围最小，也是最精确的路由。

### FRRouting 路由表查询命令大全
以下是在 vtysh 特权模式中使用的常见命令。

|命令	|作用|
| --- | --- |
|show ip route|	查看 IPv4 路由表|
|show ipv6 route	|查看 IPv6 路由表|
|show ip route summary|	查看路由统计|
|show ip route static|	查看静态路由|
|show ip route connected|	查看直连路由|
|show ip route kernel|	查看内核路由|
|show ip route bgp|	查看 zebra 中的 BGP 路由|
|show ip route ospf|	查看 OSPF 路由|
|show ip route 172.26.0.2|	查询匹配指定地址的路由|
|show ip route 172.26.0.0/24|	查询指定前缀|
|show ip route json|	JSON 格式输出|
|show ip route vrf all|	查看所有 VRF 的路由|
|show ip nht|	查看下一跳跟踪状态|
|show bgp ipv4 unicast|	查看 BGP 协议路由表|
|show bgp summary|	查看 BGP 邻居摘要|

---

[FRR 和 Linux 怎样分工](2、FRRouting%20架构与%20Linux%20内核的关系.md) · [目录](README.md) · [手动指定下一跳](4、FRRouting%20静态路由配置.md)
