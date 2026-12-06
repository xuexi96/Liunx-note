# FRRouting的使用

如下图所以，现在服务器A和服务B下面是后面其他网段，如果其他在192.168.2.0/24网段下的主机想服务到A和B服务器后面的网段是访问不到的，需要配置给软路由和服务器A和服务器B配置路由表才能访问，如果在有服务器C，这个时候配置路由表就变的麻烦。这时候可以通过FRRouting解决这个问题
![frr解决的问题](image/frr解决的问题.png)

## 安装FRRouting和说明
### Ubuntu Server 24.04 安装 FRRouting
```bash
sudo apt update
sudo apt install frr frr-pythontools -y
```
查看版本
```bash
sudo vtysh -c "show version"
```
查看服务状态
```bash
sudo systemctl status frr
```
设置开机自启
```bash
sudo systemctl enable --now frr
```

### 软路由OpenWrt安装
```bash
opkg install frr frr-zebra frr-bgpd frr-staticd frr-watchfrr
```



### 配置文件
FRRouting 的主要配置文件位于
```text
/etc/frr/
```
|文件	|作用|
| --- | --- |
|/etc/frr/daemons|	控制启动哪些路由协议进程|
|/etc/frr/frr.conf|	FRR 统一路由配置文件|
|/etc/frr/vtysh.conf|	vtysh 命令行配置|

编辑
```bash
sudo vim /etc/frr/daemons
```
如果需要使用 BGP
```text
bgpd=yes
ospfd=no
ospf6d=no
ripd=no
ripngd=no
isisd=no
pimd=no
ldpd=no
nhrpd=no
eigrpd=no
babeld=no
sharpd=no
pbrd=no
bfdd=no
vrrpd=no
```
这里不需要把所有协议都打开，按需启用即可
Ubuntu Server
重启服务
```bash
sudo systemctl restart frr
```
OpenWrt重启服务
```bash
# 设置开机自启动
/etc/init.d/frr enable

# 重启启动服务
/etc/init.d/frr restart

# 查看服务状态
/etc/init.d/frr status
```

## 完整的的网络配置
如下图所示，使用Docker容器模拟服务器A和B后面的网络
![网络配置](image/frr网络配置.svg)

在服务器A和服务器B创建Docker网络

服务器A，创建192.26.0.0的网络
```bash
 docker network create \
  --driver bridge \
  --subnet 172.26.0.0/24 \
  -o com.docker.network.bridge.gateway_mode_ipv4=routed \
  docker-network-1
```
服务器A，创建192.27.0.0的网络
```bash
 docker network create \
  --driver bridge \
  --subnet 172.27.0.0/24 \
  -o com.docker.network.bridge.gateway_mode_ipv4=routed \
  docker-network-2
```
服务器B，创建192.28.0.0的网络
```bash
 docker network create \
  --driver bridge \
  --subnet 172.28.0.0/24 \
  -o com.docker.network.bridge.gateway_mode_ipv4=routed \
  docker-network-1
```
服务器B，创建192.29.0.0的网络
```bash
 docker network create \
  --driver bridge \
  --subnet 172.29.0.0/24 \
  -o com.docker.network.bridge.gateway_mode_ipv4=routed \
  docker-network-2
```
### 配置BGP
在配置BGP前，先保存服务器A和服务器B、软路由网关之间可以ping通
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
查看 FRRouting 路由表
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
