# FRRouting 学习手册

**贯穿全书的问题**　局域网电脑访问 172.26.0.3 时，软路由怎样知道要交给 192.168.2.130？先弄懂手动选路，再让服务器用 BGP 自己报告网段。

## 阅读顺序

1. [安装与启动](安装FRRouting.md)
2. [在 vtysh 里操作](1、vtysh%20交互式界面与基本操作.md)
3. [FRR 和 Linux 怎样分工](2、FRRouting%20架构与%20Linux%20内核的关系.md)
4. [读懂路由表](3、FRRouting%20路由表查询与路由选择原理.md)
5. [手动指定下一跳](4、FRRouting%20静态路由配置.md)
6. [接口和直连路由](5、FRRouting%20网络接口与直连路由.md)
7. [BGP 如何交换路由](6、FRRouting%20BGP%20协议基础与配置.md)
8. [逐层读懂 BGP 配置](6-1、router%20bgp%20配置命令详解.md)
9. [从邻居查到实际转发](6-2、查看BGP的配置.md)
10. [三台设备与四个 Docker 网段](FRRouting实践.md)

## 按问题查阅

- 找不到命令，先读「在 vtysh 里操作」。分清 Linux 终端和 FRR 提示符。
- 想弄清 BGP 已选中但流量仍走旧线路，连读「FRR 和 Linux 怎样分工」和「读懂路由表」。
- WireGuard 两端都用了 /32，先读「接口和直连路由」，再读「逐层读懂 BGP 配置」。
- 已经搭好三台机器，可直接从最后两篇开始。先查控制层，再查实际请求。

## 阅读约定

各篇开头为新增导读和练习。后面保留原笔记的配置、配图与实验记录，修正明显笔误。实践篇文末另有验收与过滤实验。示例之间有独立拓扑，避免按全书顺序把配置叠加到同一台设备。原版文件在同级的原始版目录。解压整个包并保留 image 目录，图片才能正常显示。

## 参考手册

[FRR BGP](https://docs.frrouting.org/en/latest/bgp.html) · [FRR Zebra](https://docs.frrouting.org/en/latest/zebra.html) · [FRR 静态路由](https://docs.frrouting.org/en/latest/static.html) · [Docker 端口发布与直接路由](https://docs.docker.com/engine/network/port-publishing/)

不同版本的命令可能有差异。用 show version 确认版本，在对应模式按 ? 核对参数。
## 之前讨论的补充

以下章节根据可核对的聊天记录和问题重编，实验地址为教学示例。现场观察和预期结果分开说明。第 7、9 课使用独立实验机，第 8 课回到三机 Docker 实践。实验未在你的设备上执行。

- [从真实记录看 OpenWrt 和 WireGuard](6-3-现场排查.md)
- [第 7 课　OSPF 怎样找到另一条路](7-OSPF.md)
- [第 8 课　让邻居只收到你想发布的路由](8-路由策略.md)
- [第 9 课　把一条路由从一个协议传给另一个协议](9-路由重分发.md)
