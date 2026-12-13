[返回目录](README.md)

# 第 7 课　OSPF 怎样找到另一条路

假设三台路由器组成三角形。R1 到 R3 有直达线路，也可以经过 R2。我们希望平时走两段便宜的线路，其中一段中断时再走较贵的直达线路。下面用独立实验网演示，地址不沿用家里的 OpenWrt。

## 从发现邻居到算出最短路

![SPF 选路 · 从 R1 到 R3](image/ospf-1.svg)


1. 接口定期发送 Hello。双方在对方的 Hello 中看到自己，进入 2-Way。
2. 需要同步数据库的邻居依次经过 ExStart、Exchange、Loading，先协商交换，再比目录、补缺失的记录，最后达到 Full。完整顺序从 Down、Init 开始。Attempt 主要见于特定非广播网络。
3. 每份链路状态通告叫 LSA，描述一部分网络状态。同一区域内的路由器把这些记录汇成链路状态数据库 LSDB。区域 Area 限制部分信息的传播范围。这个实验只用骨干区域 0。
4. 每台路由器以自己为起点运行 SPF。Dijkstra 算法先记录当前已知的最小代价，再沿已确定的节点尝试更新其他目的地。R1 先记下 R2 为 10、R3 为 50，经过 R2 发现 10 加 10 等于 20，于是把到 R3 的下一跳改成 R2。

在广播网里，DR 和 BDR 是指定路由器和备用指定路由器，帮助减少需要完全同步的邻接关系。两台普通路由器之间停在 2-Way 可以正常。下面使用点对点模式，每条链路两端都应达到 Full。

## 三台空白实验机

![OSPF 区域 0 · 三条点对点链路](image/ospf-0.svg)


准备三台 Linux 实验机，使用独立管理口，启用 zebra、ospfd 和 IPv4 转发。把表中相同编号的链路两端接到一起。示例假设 eth1、eth2 是专用空闲接口。下面每台先配置 Linux 地址，再把 FRR 部分输入 vtysh。测试地址临时生效。

| 链路 | 一端 | 另一端 | 双向各自的开销 |
|---|---|---|---|
| 12 | R1 eth1 10.0.12.1/30 | R2 eth1 10.0.12.2/30 | 10 |
| 23 | R2 eth2 10.0.23.1/30 | R3 eth1 10.0.23.2/30 | 10 |
| 13 | R1 eth2 10.0.13.1/30 | R3 eth2 10.0.13.2/30 | 50 |

### R1

```bash
ip address add 10.255.0.1/32 dev lo
ip link set eth1 up
ip address add 10.0.12.1/30 dev eth1
ip link set eth2 up
ip address add 10.0.13.1/30 dev eth2
```

```text
configure terminal
router ospf
 ospf router-id 10.255.0.1
 passive-interface lo
exit
interface lo
 ip ospf area 0
exit
interface eth1
 ip ospf network point-to-point
 ip ospf cost 10
 ip ospf area 0
exit
interface eth2
 ip ospf network point-to-point
 ip ospf cost 50
 ip ospf area 0
exit
end
```

### R2

```bash
ip address add 10.255.0.2/32 dev lo
ip link set eth1 up
ip address add 10.0.12.2/30 dev eth1
ip link set eth2 up
ip address add 10.0.23.1/30 dev eth2
```

```text
configure terminal
router ospf
 ospf router-id 10.255.0.2
 passive-interface lo
exit
interface lo
 ip ospf area 0
exit
interface eth1
 ip ospf network point-to-point
 ip ospf cost 10
 ip ospf area 0
exit
interface eth2
 ip ospf network point-to-point
 ip ospf cost 10
 ip ospf area 0
exit
end
```

### R3

```bash
ip address add 10.255.0.3/32 dev lo
ip link set eth1 up
ip address add 10.0.23.2/30 dev eth1
ip link set eth2 up
ip address add 10.0.13.2/30 dev eth2
```

```text
configure terminal
router ospf
 ospf router-id 10.255.0.3
 passive-interface lo
exit
interface lo
 ip ospf area 0
exit
interface eth1
 ip ospf network point-to-point
 ip ospf cost 10
 ip ospf area 0
exit
interface eth2
 ip ospf network point-to-point
 ip ospf cost 50
 ip ospf area 0
exit
end
```

## 验证与切换

![链路 23 中断 · 等待 OSPF 收敛](image/ospf-2.svg)


在 R1 的 vtysh 执行以下命令。

```text
show ip ospf interface
show ip ospf neighbor
show ip ospf database
show ip route 10.255.0.3/32
```

应看到两个 Full 邻居。到 R3 环回地址的下一跳预期为 10.0.12.2。比较路径时两边还有相同的末端网络成本，显示值未必恰为 20。先在 R1 运行 `ping -I 10.255.0.1 10.255.0.3`。仅在隔离实验的 R2 上关闭通往 R3 的专用口 `ip link set eth2 down`。收敛后在 R1 重查，预期改走 10.0.13.2。随后立即在 R2 执行 `ip link set eth2 up`，确认邻接恢复并重新选回低成本路径。

没有邻居先查接口状态、Area、Hello/Dead 时间与 IP 协议 89。卡在 ExStart 或 Exchange 可查 MTU 和重复 Router ID。有路由却 ping 不通，要检查中间机转发与回程。

[FRR OSPFv2 手册](https://docs.frrouting.org/en/latest/ospfd.html)

[返回目录](README.md)
