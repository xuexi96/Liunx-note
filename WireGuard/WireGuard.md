# Ubuntu安装WireGuard
更新软件包
```bash
sudo apt update
```
安装 WireGuard
```bash
sudo apt install wireguard -y
```

# 生成公钥和私钥
创建配置目录
```bash
sudo mkdir -p /etc/wireguard
sudo chmod 700 /etc/wireguard
```
生成服务器密钥
```bash
sudo sh -c 'umask 077; wg genkey > /etc/wireguard/server.key'
```
从私钥生成公钥
```bash
sudo sh -c 'wg pubkey < /etc/wireguard/server.key > /etc/wireguard/server.pub'
```
创建客户端密钥目录
```bash
sudo mkdir -p /etc/wireguard/clients
sudo chmod 700 /etc/wireguard/clients
cd /etc/wireguard/clients
```
生成其他的客户端的公钥和私钥
```bash
sudo bash -c 'umask 077; wg genkey | tee windows_a.key | wg pubkey > windows_a.pub'
```


配置 WireGuard 服务端
sudo vim /etc/wireguard/wg0.conf


公网上面的Linux的wg0.conf
```conf
[Interface]
Address = 10.10.0.1/32 # 指定分配的IP地址
ListenPort = 51820 # wireguard端口
PrivateKey = <服务器私钥>

# Windows 客户端
[Peer]
PublicKey = <Windows公钥>
AllowedIPs = 10.10.2.1/32 # 设置

# Linux 客户端及其后面的 Docker 网段
[Peer]
PublicKey = <Linux公钥>
AllowedIPs = 10.10.3.1/32, 172.26.0.0/24

```
开启转发
```bash
sudo vim vim /etc/sysctl.conf
```
把文件里面的`net.ipv4.ip_forward`改成1，没有则添加
```conf
net.ipv4.ip_forward=1
```
```bash
sudo sysctl --system
```


如果有ufw防火墙， 打开防火墙
```bash
sudo ufw allow 51820/udp
```

设置运行端口转发
允许 WireGuard 客户端之间通过服务器互相通信，不限制 TCP、UDP、ICMP 等协议。
```bash
sudo ufw route allow in on wg0 out on wg0 \
  from 10.10.0.0/16 to 10.10.0.0/16
```
sudo ufw	使用管理员权限管理 UFW 防火墙
route allow	允许经过本机转发的数据包（FORWARD）
in on wg0	数据包从 wg0 接口进入
out on wg0	数据包从 wg0 接口发出
from 10.10.0.0/16	源 IP 必须属于 10.10.0.0/16
to 10.10.0.0/16	目标 IP 必须属于 10.10.0.0/16


启动 WireGuard
```bash
sudo systemctl start wg-quick@wg0
```
设置开机启动
```bash
sudo systemctl enable wg-quick@wg0
```
检查运行状态
```bash
sudo systemctl status wg-quick@wg0
```
查看 WireGuard 接口
```bash
ip addr show wg0
```
查看连接信息
```bash
sudo wg show
```
wg0是wg0.conf 是配置名称，如果是其他的名称注意修改

内网的Windows 客户端
```conf
[Interface]
PrivateKey = <Windows私钥>
Address = 10.10.2.1/32

[Peer]
PublicKey = <服务器公钥>
Endpoint = <公网IP>:51820

# Windows 访问 Linux 及其 Docker 网络
AllowedIPs = 10.10.3.1/32, 172.26.0.0/24

# 定期发送保活包，维持 NAT 映射
PersistentKeepalive = 25
```

内网的Linxu运行(Docker地址172.26.0.1)
```conf
[Interface]
PrivateKey = <Linux私钥>
Address = 10.10.3.1/32

[Peer]
PublicKey = <服务器公钥>
Endpoint = <公网IP>:51820

# Windows 的 VPN 地址：用于返回响应数据
AllowedIPs = 10.10.2.1/32

# NAT 保活
PersistentKeepalive = 25
```

## 如果有两个服务器在公网上面
公网服务器A(10.10.0.1)的wg0.conf
```conf
[Interface]
Address = 10.10.0.1/32 
ListenPort = 51820
PrivateKey = <服务器A私钥>

# Windows 客户端
[Peer]
PublicKey = <Windows 客户端公钥>
AllowedIPs = 10.10.2.1/32 # 设置


#公网服务器 B 及其后面的网络
[Peer]
PublicKey = <服务器B公钥>
AllowedIPs = 10.10.0.2/32,10.10.3.1/32,172.26.0.0/24
Endpoint = <服务器B公网IP>:51820
```

公网服务器B(10.10.0.2)的wg0.conf
```conf
[Interface]
Address = 10.10.0.2/32
ListenPort = 51820
PrivateKey = <服务器B私钥>

# Linux 客户端及其后面的 Docker 网络
[Peer]
PublicKey = <Linux客户端公钥>
AllowedIPs = 10.10.3.1/32, 172.26.0.0/24

# 公网服务器 A(10.10.0.1) 及其后面的网络
[Peer]
PublicKey =  <服务器A公钥>
AllowedIPs = 10.10.0.1/32, 10.10.2.1/32
Endpoint = <服务器A公网IP>:51820
```

Windows 客户端的wg0.conf
```conf
[Interface]
PrivateKey = <Windows私钥>
Address =  10.10.2.1/32

[Peer]
PublicKey = <服务器A公钥>
Endpoint = <服务器A的IP>:51820
AllowedIPs = 10.10.0.2/32,10.10.3.1/32,172.26.0.0/24 
#可以简化成 AllowedIPs = 10.10.0.0/16, 172.26.0.0/24 

PersistentKeepalive = 25
```

Linux客户端的wg0.conf
```conf
[Interface]
PrivateKey = <Linux客户端私钥>
Address =  10.10.3.1/32

[Peer]
PublicKey = <服务器B公钥>
Endpoint = <服务器B的IP>:51820
AllowedIPs = 10.10.0.1/32,10.10.2.1/32,10.10.0.2
# 可以简化为AllowedIPs = 10.10.0.0/16

PersistentKeepalive = 25
```


如果使用FRRouting接管路由
```conf
[Interface]
Address = 10.10.0.133/32
ListenPort = 51820
PrivateKey = <服务器私钥>

# 禁止 wg-quick 根据 AllowedIPs 自动添加路由
Table = off

[Peer]
PublicKey = <Linux公钥>
AllowedIPs = 0.0.0.0/0
```
