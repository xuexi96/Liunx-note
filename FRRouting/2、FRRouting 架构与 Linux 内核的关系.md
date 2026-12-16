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