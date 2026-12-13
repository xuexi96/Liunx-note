[目录](README.md) · [在 vtysh 里操作](1、vtysh%20交互式界面与基本操作.md)

# 安装与启动

假设电脑能访问服务器 A 的 192.168.2.130，却打不开 A 上的 172.26.0.3。电脑按默认路由把包交给了软路由。软路由如果只知道局域网和上网出口，就可能把这个包也发往外网。我们希望 A 主动告诉软路由，去 172.26.0.0/24 可以交给我。先让负责传递这条消息的程序运行起来。

Ubuntu 装好软件后，查看 /etc/frr/daemons 中的 bgpd 开关。只改需要的项，保留系统原有参数。OpenWrt 下先确认固件使用的包管理器，下面的 opkg 命令适用于提供 opkg 的固件。重启 FRR 会中断现有邻居会话，在实验环境操作。

```bash
vtysh -c "show version"
vtysh -c "show daemons"
```

Ubuntu 普通用户可在命令前加 sudo。能看到版本说明管理工具能用。准备做 BGP 实验时，还要在第二条输出里找 zebra 和 bgpd。缺 bgpd 时先查软件包、启动配置和日志，先不用排查远端。


---

# FRRouting的使用

图中的 A 和 B 各自连接其他网段。局域网主机若经软路由访问这些网段，软路由就需要知道每个网段归哪台服务器。增加服务器 C 时，通过动态路由可以减少逐台维护静态路由的工作。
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

---

[目录](README.md) · [在 vtysh 里操作](1、vtysh%20交互式界面与基本操作.md)
