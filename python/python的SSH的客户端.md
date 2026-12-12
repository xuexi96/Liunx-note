# Paramiko 使用教程
Paramiko 是一个 Python SSH 客户端库，可以通过 Python 程序远程连接 Linux 服务器、执行 Shell 命令、上传文件、下载文件，以及管理远程服务器

## 安装
```bash
pip install paramiko
```
## 建立 SSH 连接
### 使用用户名和密码登录
```python
import paramiko

client = paramiko.SSHClient()

# 加载已信任的服务器主机密钥
client.load_system_host_keys()

# 自动接受未知服务器的主机密钥（仅建议测试时使用）
# client.set_missing_host_key_policy(paramiko.AutoAddPolicy())

# 建立 SSH 连接
client.connect(
    hostname="192.168.2.204",
    port=22,
    username="Linux的用户名",
    password="Linux对应的名",
    timeout=10
)

print("SSH 连接成功")

client.close()
```

### 使用 SSH 私钥登录
```python
import paramiko

client = paramiko.SSHClient()
client.load_system_host_keys()

client.connect(
    hostname="192.168.2.204",
    port=22,
    username="ffgy",
    key_filename="/home/ffgy/.ssh/id_ed25519",# 密钥路径
    timeout=10
)

client.close()
```

### 运行命令
```python
import paramiko

client = paramiko.SSHClient()

# 加载已信任的服务器主机密钥
client.load_system_host_keys()


# 建立 SSH 连接
client.connect(
    hostname="192.168.2.204",
    port=22,
    username="用户名",
    password="密码",
    timeout=10
)

print("SSH 连接成功")

stdin, stdout, stderr = client.exec_command("docker ps")

result = stdout.read().decode("utf-8")
error = stderr.read().decode("utf-8")
exit_code = stdout.channel.recv_exit_status()
print("执行结果:", result)
print("错误信息:", error)
print("退出状态码:", exit_code)
client.close()
```

# AsyncSSH 使用
AsyncSSH 是一个基于 Python asyncio 实现的异步 SSH 客户端和服务端库，支持 SSH 远程连接、执行命令、SFTP 文件传输、端口转发、SSH 长连接和多通道通信

## 安装
```bash
pip install asyncssh
```

## 建立 SSH 连接
### 使用用户名和密码
```python
import asyncio
import asyncssh


async def main():
    async with asyncssh.connect(
        host="192.168.2.204",
        port=22,
        username="用户名",
        password="密码"
    ) as conn:
        # 运行命令
        result = await conn.run("hostname")

        print("运行结果：",result.stdout)
        print("运行错误：", result.stderr)
        print("运行状态：",result.exit_status)


asyncio.run(main())

```

### 使用密钥
```python
import asyncio
import asyncssh


async def main():
    async with asyncssh.connect(
        host="192.168.2.204",
        port=22,
        username="用户",
        client_keys=[
            "/home/ffgy/.ssh/id_ed25519" # 密钥的路径
        ]
    ) as conn:
        # 运行命令
        result = await conn.run("docker ps")

        print(result.stdout)


asyncio.run(main())

```
