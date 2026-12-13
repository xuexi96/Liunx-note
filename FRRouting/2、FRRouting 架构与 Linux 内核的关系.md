[在 vtysh 里操作](1、vtysh%20交互式界面与基本操作.md) · [目录](README.md) · [读懂路由表](3、FRRouting%20路由表查询与路由选择原理.md)

# FRR 和 Linux 怎样分工

用一条消息串起四个角色。服务器 A 向软路由通告 172.26.0.0/24。软路由上的 bgpd 选出自己最满意的 BGP 路径，交给 zebra。zebra 再和静态路由等来源比较，把选中的路由交给 Linux。真正收到访问 172.26.0.3 的数据包时，由 Linux 查表转发。vtysh 是你查看这些过程的入口。

| 想知道什么 | 在软路由终端执行 |
|---|---|
| BGP 学到了哪些走法 | `vtysh -c "show bgp ipv4 unicast 172.26.0.0/24"` |
| FRR 最终选了谁 | `vtysh -c "show ip route 172.26.0.0/24"` |
| 本机发包会交给谁 | `ip route get 172.26.0.3` |

如果前两行答案不同，先看第二行有没有来源为 K 或 S 的同前缀路由。第三行模拟本机发包。转发流量有源地址或入接口策略时，还要结合 ip rule 和相应路由表判断。


---

# FRRouting 架构与 Linux 内核的关系

![linux和ffr路由的工作方式](image/linux和ffr路由的工作方式.svg)

Linux 的 ip route 主要用于直接操作内核路由表，而 FRRouting 可以自动学习、计算、选择、管理和通告路由。

|功能	|Linux ip route|	FRRouting|
| --- | --- | ---|
|添加静态路由|	支持|	支持|
|删除路由|	支持|	支持|
|查看内核路由表|	支持|	可获取内核路由信息|
|BGP 动态路由|	不负责|	支持|
|OSPF 动态路由|	不负责|	支持|
|路由协议之间重分发|	不负责|	支持|
|自动学习远端网络|	不负责|	支持|
|路由策略管理|	内核层面的策略路由|	路由协议层面的策略|
|实际数据包转发|	Linux 内核|	交给 Linux 内核|

FRRouting 不是为了替换 Linux 内核的路由功能，而是为了管理路由并赋予 Linux 动态路由协议能力。

## FRRouting 的整体架构
FRRouting 并不是一个单独的进程，而是由多个相互协作的守护进程组成的系统。每个路由协议由对应的进程负责，zebra 则负责协调路由决策以及与转发平面通信。
![image/frr核心路由架构.svg](image/frr核心路由架构.svg)

### FRRouting 的主要守护进程
|进程	|作用|
| --- | ---|
|zebra	|核心路由管理、路由选择、内核通信|
|bgpd	|BGP 动态路由协议|
|staticd	|静态路由管理|
|ospfd	|OSPF IPv4 动态路由协议|
|ospf6d	|OSPFv3 路由协议|
|ripd	|RIP 路由协议|
|ripngd	|RIPng 路由协议|
|isisd	|IS-IS 路由协议|
|bfdd	|BFD 快速故障检测|
|pbrd	|基于策略的路由|
|mgmtd	|集中化配置管理|
|watchfrr	|守护进程监控与生命周期管理|
|vtysh	|统一命令行交互程序，非守护进程|

### 控制平面和数据平面
![](image/控制层与数据层.png)

---

[在 vtysh 里操作](1、vtysh%20交互式界面与基本操作.md) · [目录](README.md) · [读懂路由表](3、FRRouting%20路由表查询与路由选择原理.md)
