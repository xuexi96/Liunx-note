[安装与启动](安装FRRouting.md) · [目录](README.md) · [FRR 和 Linux 怎样分工](2、FRRouting%20架构与%20Linux%20内核的关系.md)

# 在 vtysh 里操作

在 Linux 终端看到 $ 或 # 时，可以运行 sudo vtysh。进入后看括号辨认位置。下面这组练习只查询和切换模式，不改变路由。

```text
show ip route
configure terminal
do show ip route
end
show running-config
exit
```

第一行和第三行查的是同一张表。第三行多了 do，因为此时你处于配置模式。end 回到管理模式，最后的 exit 才离开 vtysh。看到 Unknown command 时先看提示符，再按 ? 查看当前位置支持的命令。

配置命令通常立即改变运行状态。退出不会撤销修改。先对照修改前保存的配置，确认结果后再执行 write memory。要恢复被替换的旧值，可能需要重新输入旧命令，单用 no 往往只会回到默认值。


---

# FRRouting 交互式界面相关操作

FRR的架构图
![FRR的架构图](image/FRR管理的架构图.svg)

vtysh 本身不负责数据包转发，也不负责运行 BGP 协议，它主要负责接收命令、配置管理和展示运行状态。
真正的数据包转发还是由 Linux 内核完成

## 进入交互式界面
```bash
sudo vtysh
```
进入后现在已经不是在 Linux Shell 中了，而是在 FRRouting 的 Shell 中

## FRRouting 的命令模式
FRRouting 的命令行不是平面的，而是具有层级结构的。不同模式下，可以执行不同的命令
![frr的命令模式](image/frr的命令模式.svg)

### 用户模式
提示符：
```text
Kwrt>
```
主要用于有限的状态查询
在用户模式下要切换到Linux Shell
```bash
exit
```

### 特权模式
在用户模式进入特权模式运行
```bash
enable
```
提示符：
```text
Kwrt#
```
通常直接执行 vtysh 就会进入这个模式
主要用于查看路由、运行状态、保存配置以及进入配置模式。
```bash
show version
show running-config
show ip route
show interface
```
在特权模式切换到用户模式
```bash
disable
```

### 全局配置模式
在特权模式进入全局配置模式
```bash
configure terminal
```
进入后
```text
Kwrt(config)#
```
在全局配置模式下面，还有不同功能的子配置模式
|命令	|进入后的提示符|
| --- | ---|
|interface eth0	|(config-if)#|
|router bgp 65001	|(config-router)#|
|router ospf	|(config-router)#|
|address-family ipv4 unicast	|(config-router-af)#|
|route-map TEST permit 10	|(config-route-map)#|

![image/全局配置模式(config)配置层级](image/全局配置模式%28config%29配置层级.svg)

退出模式的两个重要命令
|命令	|作用|
| ---   | --- |
|exit	|返回上一级模式|
|end	|直接返回特权模式|
|Ctrl + Z	|通常等效于 end|
|quit	|退出当前层级或会话|

## 查询有哪些命令
### 查看命令
使用 ? 查看命令
```bash
Kwrt# ?
```
查看子命令
```bash
Kwrt# show ?
```

```bash
Kwrt# show ip ?
```

### 常用的 show 查询命令
查看 FRRouting 版本
```bash
show version
```
查看当前运行配置
```bash
show running-config
```
查看 IPv4 路由表
```bash
show ip route
```

查看网络接口
```bash
show interface
```
查看指定接口
```bash
show interface eth0
```
查看 BGP 状态
```bash
show bgp summary
```
查看 BGP 路由表
```bash
show bgp ipv4 unicast
```
查看 BGP 邻居
```bash
show bgp neighbors
```
配置模式中执行查询命令
```text
Kwrt(config)#
```

```bash
do show ip route
```
do 可以让我们在配置模式下执行特权模式的命令

## 如何删除配置
FRRouting 有一个非常重要的设计：使用 no 来撤销对应的配置。
|添加配置|	删除配置|
| --- | ---|
|ip route 192.168.100.0/24 192.168.2.254|	no ip route 192.168.100.0/24 192.168.2.254|
|router bgp 65001|	no router bgp 65001|
|neighbor 10.10.0.2 remote-as 65002|	no neighbor 10.10.0.2 remote-as 65002|
|redistribute static|	no redistribute static|
不同命令需要在对应的配置模式下执行。

还要特别注意，no router bgp 65001 会删除对应的 BGP 实例及其相关配置，并不是简单地暂停 BGP。

## 配置生效和配置保存的区别
在常规 vtysh 配置模式中，修改配置一般会立即生效，但是立即生效不代表永久保存。
![配置生效和配置保存的区别.svg](image/配置生效和配置保存的区别.svg)

### 保存配置
返回特权模式后
```bash
write memory
```

---

[安装与启动](安装FRRouting.md) · [目录](README.md) · [FRR 和 Linux 怎样分工](2、FRRouting%20架构与%20Linux%20内核的关系.md)
