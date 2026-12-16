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