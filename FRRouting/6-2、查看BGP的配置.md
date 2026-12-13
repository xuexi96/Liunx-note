[逐层读懂 BGP 配置](6-1、router%20bgp%20配置命令详解.md) · [目录](README.md) · [三台设备与四个 Docker 网段](FRRouting实践.md)

# 从邻居查到实际转发

你原来的三条命令分别看配置、过滤规则和邻居。下面把它们连成一次排查。假设软路由访问不到 A 上的 172.26.0.3。每一步都先判断结果，再决定下一步。

### 1. 在软路由上判断会话是否建立

```bash
vtysh -c "show bgp ipv4 unicast summary"
vtysh -c "show bgp neighbors 192.168.2.130"
```

看 State/PfxRcd 列。Active 表示仍在尝试连接。此时查双方地址、remote-as、路由和 TCP 179。数字 0 表示会话已经建立，当前该地址族收到并接受的前缀数为零。若出现 (Policy)，检查是否缺少所需的进出方向策略。

### 2. 在 A 上确认这条路由从哪里来

```bash
sudo vtysh -c "show ip route 172.26.0.0/24"
sudo vtysh -c "show bgp ipv4 unicast 172.26.0.0/24"
sudo vtysh -c "show bgp ipv4 unicast neighbors 192.168.2.1 advertised-routes"
```

第一条找不到，回到网桥检查。第一条有、第二条没有，核对地址族和 network。启用 network import-check 时，只有 /16 或只有某台容器的 /32 都不能代替 /24。第二条有、第三条没有，检查最佳路径、邻居激活和出口策略。

### 3. 回到软路由检查接收、选路和转发

```bash
vtysh -c "show bgp ipv4 unicast neighbors 192.168.2.130 routes"
vtysh -c "show bgp ipv4 unicast 172.26.0.0/24"
vtysh -c "show ip route 172.26.0.0/24"
ip route get 172.26.0.3
```

routes 查看从该邻居接受的路由。若 A 已发出而这里没有，查看软路由的 in 策略。若最后一行仍经 .204，核对历史静态路由。若经 .130，再测容器服务。不要一看到网页打不开就重启 BGP。


---

## 查看完整运行配置
```bash
sudo vtysh -c "show running-config"
```

## 查看路由过滤策略
```bash
sudo vtysh -c "show ip prefix-list"
```

## 查看 BGP 邻居
```bash
sudo vtysh -c "show bgp summary"
```

---

[逐层读懂 BGP 配置](6-1、router%20bgp%20配置命令详解.md) · [目录](README.md) · [三台设备与四个 Docker 网段](FRRouting实践.md)
