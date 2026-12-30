# ssh设置免密登录

## Windows客户端生成 SSH 密钥
Windows 电脑上打开 PowerShell
```powershell
New-Item -ItemType Directory -Force -Path "$env:USERPROFILE\.ssh"
```

```powershell
ssh-keygen -t ed25519 -C "my-server" -f "$env:USERPROFILE\.ssh\my_server"
```
直接按回车键


会在`C:\Users\用户名\.ssh\`生成两个文件
```text
my_server
my_server.pub
```
|参数	|全称/含义|	作用|
| --- | ---|---|
|ssh-keygen|	SSH Key Generator	|SSH 密钥生成工具|
|-t	type|	指定密钥算法类型|
|ed25519|	算法名称|	使用 Ed25519 算法|
|-C|	comment	给密钥添加备注信息|
|"yinyun-server"|	注释内容	标识这对密钥的用途|
|-f|	file|	指定密钥文件的保存路径|
|"$env:USERPROFILE\.ssh\my_server |	文件路径|	指定私钥文件名|

在`C:\Users\用户名\.ssh\` 目录创建
config
```
# 匹配条件：执行 ssh 192.168.1.213 时套用本块配置
Host 192.168.1.213
    # 真实连接的 IP/域名
    HostName 192.168.1.213
    # 登录远程主机的用户名（等价于 vm2@192.168.1.213）
    User vm2
    # 公钥认证使用的私钥文件，对应服务器上的 authorized_keys
    IdentityFile ~/.ssh/192.168.1.213-docker
    # 只用上面指定的密钥，不尝试 ssh-agent 或默认密钥
    IdentitiesOnly yes
```
注意配置修改自己的

把my_server.pub的内容
复制到服务器的 ~/.ssh/authorized_keys
在服务器重启ssh
```bash
sudo systemctl restart ssh
```

## Linux 客户端生成 SSH 密钥
```bash
ssh-keygen -t ed25519 -C "my-server" -f ~/.ssh/my-server
```

将`~/.ssh/my-server.pub`的内容复制的服务器的`~/.ssh/authorized_keys`
在服务器重启ssh
```bash
sudo systemctl restart ssh
```

设置ssh只使用密钥登录，不使用密码登录
先备份
```bash
sudo cp /etc/ssh/sshd_config /etc/ssh/sshd_config.bak
```

```bash
sudo vim /etc/ssh/sshd_config.d/00-key-only.conf

```
00-key-only.conf
```conf
# 允许公钥认证
PubkeyAuthentication yes

# 禁止密码认证
PasswordAuthentication no

# 禁止键盘交互式认证
KbdInteractiveAuthentication no

# 只允许公钥认证
AuthenticationMethods publickey

# 公钥文件的位置
AuthorizedKeysFile .ssh/authorized_keys

# 允许 root 使用密钥登录，禁止 root 使用密码登录
PermitRootLogin prohibit-password

# 启用 PAM
UsePAM yes

# 禁止空密码登录
PermitEmptyPasswords no

```


检查没有错误,如果没有错误运行下面的命令是没有输出的
```bash
sudo sshd -t
```

重新加载 SSH
```bash
sudo systemctl reload ssh
```
# SSH 隧道
SSH 隧道（SSH Tunnel）是利用 SSH 建立的加密连接，将其他应用程序的网络流量通过这条连接进行转发的技术，也称为 SSH 端口转发（SSH Port Forwarding）

SSH 除了远程执行命令，还可以用于：
- 远程传输文件（SFTP、SCP）。
- TCP 端口转发。
- 内网穿透。
- 访问远程数据库。
- 作为 SOCKS5 代理。
- 加密原本没有加密的网络通信。
简单理解，SSH 隧道就是在两台计算机之间建立一条加密的通信通道，让其他程序的数据也可以通过这条通道传输。
## SSH 隧道的三种模式

SSH 常用的端口转发有三种。
|参数	|名称	|监听位置	|主要作用|
| --- | --- | --- | ---|
|-L	|本地端口转发	|SSH 客户端	|本地访问远程服务|
|-R	|远程端口转发	|SSH 服务端	|远程访问本地服务|
|-D	|动态端口转发	|SSH 客户端	|创建 SOCKS 代理|

### 本地端口转发（-L）
```bash
ssh -N -L [本地监听IP:]本地端口:目标IP:目标端口 用户名@SSH服务器
```
在 Ubuntu-A 执行
```bash
ssh -N -L 19080:172.28.0.3:9080 root@192.168.2.204
```
注意，172.28.0.3:9080 必须是192.168.2.204可以访问到的
```bash
curl http://127.0.0.1:19080
```

![本地端口转发（-L）](images/本地端口转发（-L）.png)

### 远程端口转发（-R）
反向 SSH 隧道（Reverse SSH Tunnel）。

常用于内网穿透。
使用场景
假设家里有一台 Ubuntu 服务器，还有一台公网服务器。
|设备	|IP	|服务|
| --- | --- | --- |
|家里服务器	|192.168.2.130|	FastAPI 8000|
|公网服务器	|公网 IP	|SSH 22|

家里的服务器没有公网 IP，公网服务器无法主动连接家里的服务器。

但是家里的服务器可以主动连接公网服务器。

这时候就可以使用 -R。
```bash
ssh -N -R [远程监听IP:]远程端口:目标IP:目标端口 用户名@SSH服务器
```

在家里的 Ubuntu 服务器上执行：
```bash
ssh -N -R 18000:127.0.0.1:8000 root@公网服务器IP
```
此时在公网服务器上执行：
```bash
curl http://127.0.0.1:18000

```
就可以访问家里的 FastAPI 服务。
![远程端口转发（-R）](images/远程端口转发（-R）.png)


### 动态端口转发（-D）
动态端口转发可以创建一个 SOCKS 代理。
如果想访问多个不同的 IP 和端口，就可以考虑 -D。
```bash
ssh -N -D 127.0.0.1:1080 root@192.168.2.204
```
这时候 Ubuntu-A 上就会出现一个 SOCKS 代理。
```text
socks5://127.0.0.1:1080
```

应用程序可以动态指定目标地址。
![动态端口转发（-D）](images/动态端口转发（-D）.png)
