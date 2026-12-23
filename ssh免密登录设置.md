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
