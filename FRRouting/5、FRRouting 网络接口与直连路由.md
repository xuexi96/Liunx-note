[手动指定下一跳](4、FRRouting%20静态路由配置.md) · [目录](README.md) · [BGP 如何交换路由](6、FRRouting%20BGP%20协议基础与配置.md)

# 接口和直连路由

为什么 A 能直接访问容器，软路由却需要学路由？Docker 在 A 上创建网桥并配置网关地址。假设网桥地址是 172.26.0.1/24，Linux 通常会生成覆盖该网段的直连路由。软路由没有接入这座网桥，所以需要知道下一跳是 A。

```bash
docker network inspect docker-network-1
ip -br address
ip route show 172.26.0.0/24
sudo vtysh -c "show ip route 172.26.0.0/24"
```

依次对照 Docker 子网、网桥地址、Linux 路由与 FRR 记录。看到 linkdown 时检查是否有运行中的容器接入，再观察启动前后的变化。网桥名称可能是 br- 加一段网络 ID。不要仅凭网络名猜接口。

WireGuard 的 /32 又不同。10.10.0.1/32 只标明本端这一个地址。要发给 10.10.0.2，先查 Linux 会不会把包交给 wg0，再查 wg0 能否按 AllowedIPs 选中正确的对端。


---

# FRRouting 网络接口与直连路由

## 什么是网络接口
网络接口（Network Interface）是 Linux 内核中用于接收和发送网络数据包的逻辑对象。

网络接口不一定对应真实的物理网卡。

![Linux网络接口.svg](image/Linux网络接口.svg)
|接口类型|	示例|	主要用途|
| --- | --- | ---|
|Ethernet|	eth0、enp3s0|	物理以太网通信|
|Wireless|	wlan0|	无线网络通信|
|Bridge|	br-lan、docker0|	二层网络桥接|
|WireGuard|	wg0	|加密 VPN 隧道|
|Loopback|	lo|	本地回环通信|
|Veth|	vethxxxx|	容器与网络命名空间通信|
|Dummy|	dummy0|	虚拟接口、逻辑地址|
|VLAN|	eth0.100|	VLAN 网络隔离|
|TUN/TAP|	tun0、tap0|	用户空间虚拟网络|

对 FRRouting 来说，这些接口都是可以感知和管理的 Linux 网络接口，但各类接口的实际传输能力和工作方式并不相同。

## FRRouting 如何感知 Linux 网络接口
FRRouting 中的 zebra 进程通过 Netlink 与 Linux 内核通信，从而获取网络接口的信息。

当 Linux 中发生以下变化时，zebra 可以收到相关通知：
- 创建或删除网络接口。
- 网络接口启用或关闭。
- 添加或删除 IP 地址。
- 网络链路状态发生变化。
- 网络接口的 MTU 发生变化。

![frr感知linxu接口.svg](image/frr感知linxu接口.svg)

例如，在 Linux 中执行：
```bash
ip addr add 192.168.100.1/24 dev eth0
```

zebra 就能够感知接口地址的变化，并更新相关的直连路由信息。

反过来，在 FRRouting 中配置接口 IP 地址，也可以通过 zebra 修改 Linux 内核中的接口地址。

## 查看网络接口
### Linux 中查看接口
查看所有网络接口：
```bash
ip link show
```

查看所有接口及 IP 地址：
```bash
ip addr show
```

查看指定接口：
```bash
ip addr show br-lan
```

查看接口详细属性：
```bash
ip -d link show br-lan
```

### FRRouting 中查看接口
进入 vtysh
```bash
vtysh
```

查看所有接口
```bash
show interface brief
```

查看指定接口
```bash
show interface br-lan
```

## FRRouting 接口配置模式
在 vtysh 中进入全局配置模式
```bash
configure terminal
```
进入指定接口
```bash
interface br-lan
```
提示符变成
```text
Kwrt(config-if)#
```
查看支持的接口配置命令
```bash
?
```
常见接口命令包括
|命令	|作用|
| --- | --- |
|description TEXT	设|置接口描述|
|ip address ADDRESS/PREFIX	|添加 IPv4 地址|
|ipv6 address ADDRESS/PREFIX	|添加 IPv6 地址|
|shutdown	|关闭接口|
|no shutdown	|启用接口|
|link-detect	|启用链路状态检测|
|no link-detect	|禁用相关链路检测|
|exit	|返回上一级模式|

### 设置接口描述
```bash
configure terminal

interface wg0
 description WireGuard-to-Server-B
exit

end
```
接口描述主要用于标记接口用途，不会改变数据包转发行为

### 设置接口 IP 地址
```bash
configure terminal

interface eth1
 ip address 192.168.100.1/24
exit

end
```


Linux 中类似的操作：
```bash
ip addr add 192.168.100.1/24 dev eth1
```

删除地址：
```bash
configure terminal

interface eth1
 no ip address 192.168.100.1/24
exit

end
```

注意，进入 interface eth1 配置模式本身，并不意味着 Linux 中会自动创建对应的物理网卡或虚拟接口

关闭接口
```bash
configure terminal

interface eth1
 shutdown
exit

end
```

对应 Linux：
```bash
ip link set eth1 down
```
恢复接口：
```bash
configure terminal

interface eth1
 no shutdown
exit

end
```

对应 Linux：
```bash
ip link set eth1 up
```

---

[手动指定下一跳](4、FRRouting%20静态路由配置.md) · [目录](README.md) · [BGP 如何交换路由](6、FRRouting%20BGP%20协议基础与配置.md)
