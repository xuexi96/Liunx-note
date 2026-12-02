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
