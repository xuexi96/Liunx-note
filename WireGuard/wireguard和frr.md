## 使用FRR实现对WireGuanrd的路由管理
网络拓扑
![网络拓扑-1.svg](image/网络拓扑-1.svg)

公网上服务器
/etc/wireguard/wg-a.conf
```conf
[Interface]
Address = 10.10.0.32/32
ListenPort = 51820
PrivateKey = <公网上服务器私钥>
Table = off

# 在 WireGuard 接口启动完成后，自动添加或替换一条 Linux 内核路由，这个告诉Linux通过接口
PostUp = ip route replace 10.10.0.134/32 dev %i

# 在 WireGuard 接口关闭之前，自动删除这条路由
PreDown = ip route del 10.10.0.134/32 dev %i

[Peer]
PublicKey = <a对端的公钥>
AllowedIPs = 0.0.0.0/0

```


/etc/wireguard/wg-b.conf
```conf
[Interface]
Address = 10.10.0.33/32
ListenPort = 51821
PrivateKey = <公网上服务器私钥>
Table = off

# 在 WireGuard 接口启动完成后，自动添加或替换一条 Linux 内核路由，这个告诉Linux通过接口
PostUp = ip route replace 10.10.0.135/32 dev %i

# 在 WireGuard 接口关闭之前，自动删除这条路由
PreDown = ip route del 10.10.0.135/32 dev %i

[Peer]
PublicKey = <b对端的公钥>
AllowedIPs = 0.0.0.0/0

```
启动 WireGuard
```bash
sudo wg-quick up wg-a
sudo wg-quick up wg-b
```


A端
/etc/wireguard/wg-0.conf
```conf
[Interface]
Address = 10.10.0.134/32
PrivateKey = <私钥>
Table = off

# 在 WireGuard 接口启动完成后，自动添加或替换一条 Linux 内核路由，这个告诉Linux通过接口
PostUp = ip route replace 10.10.0.32/32 dev %i

# 在 WireGuard 接口关闭之前，自动删除这条路由
PreDown = ip route del 10.10.0.32/32 dev %i

[Peer]
PublicKey = <公网上服务器公钥>
AllowedIPs = 0.0.0.0/0
Endpoint = <公网上服务器IP>:51820
PersistentKeepalive = 25

```
```bash
sudo wg-quick up wg-0
```


B端
```conf
[Interface]
Address = 10.10.0.135/32
PrivateKey = <B端私钥>
Table = off

# 在 WireGuard 接口启动完成后，自动添加或替换一条 Linux 内核路由，这个告诉Linux通过接口
PostUp = ip route replace 10.10.0.33/32 dev %i

# 在 WireGuard 接口关闭之前，自动删除这条路由
PreDown = ip route del 10.10.0.33/32 dev %i

[Peer]
PublicKey = <公网上服务器公钥>
AllowedIPs = 0.0.0.0/0
Endpoint = <公网上服务器IP>:51821
PersistentKeepalive = 25

```

```bash
sudo wg-quick up wg-0
````

A 服务器的FRR设置
```bash
sudo vtysh
```

```bash
configure terminal

ip prefix-list TO-WG-PUBLIC seq 10 permit 172.26.0.0/24
ip prefix-list FROM-WG-PUBLIC seq 10 permit 10.10.0.32/32

router bgp 65001

 neighbor 10.10.0.32 remote-as 65003
 neighbor 10.10.0.32 description WireGuard-Public
 neighbor 10.10.0.32 update-source 10.10.0.134
 neighbor 10.10.0.32 disable-connected-check

 address-family ipv4 unicast
  network 172.26.0.0/24
  neighbor 10.10.0.32 activate
  neighbor 10.10.0.32 prefix-list TO-WG-PUBLIC out
  neighbor 10.10.0.32 prefix-list FROM-WG-PUBLIC in
 exit-address-family

exit
end
write memory
```
公网服务器
```bash
sudo vtysh
```

```bash
configure terminal
! 设置过滤，通知过滤，如果要设置多个，设置seq 20 ，相同的seq 会被覆盖
ip prefix-list TO-WG-PUBLIC seq 10 permit 172.26.0.0/24

！ 设置过滤，接收过滤
ip prefix-list FROM-WG-PUBLIC seq 10 permit 10.10.0.32/32

router bgp 65001
！ 设置邻居的 AS 编号
 neighbor 10.10.0.32 remote-as 65003

！
 neighbor 10.10.0.32 description WireGuard-Public

! 修改BGP的源地址
 neighbor 10.10.0.32 update-source 10.10.0.134
 
 ! 关闭针对指定 eBGP 邻居的直连网络检查，允许与不在同一直连子网中的邻居建立单跳 eBGP 连接
 neighbor 10.10.0.32 disable-connected-check

 address-family ipv4 unicast
  network 172.26.0.0/24
  neighbor 10.10.0.32 activate
  neighbor 10.10.0.32 prefix-list TO-WG-PUBLIC out
  neighbor 10.10.0.32 prefix-list FROM-WG-PUBLIC in
 exit-address-family

exit
end
write memory
```

