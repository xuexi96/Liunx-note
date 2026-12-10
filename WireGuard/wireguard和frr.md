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

