# Python SSH 客户端使用教程

编写同步脚本时可以用 Paramiko。如果项目使用 `asyncio`，或需要并发连接多台服务器，可以用 AsyncSSH。下面以从本机连接 Linux 服务器为例。

## 安装

建议使用 Python 3.10 或更高版本。在运行脚本的 Python 环境中执行对应的安装命令，两个库可以单独使用。

```bash
python -m pip install paramiko
python -m pip install asyncssh
```

## 首次连接前的准备

示例中的服务器地址为 `192.168.2.204`，端口为 `22`，远程用户名为 `ffgy`。请替换成自己的连接信息。

1. 先通过服务器控制台或管理员获取服务器的 SSH 主机密钥指纹。如果服务器使用 Ed25519 主机密钥，可以在**服务器控制台**执行以下命令查看指纹。

   ```bash
   ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
   ```

2. 在**本机**用运行 Python 脚本的同一用户执行以下命令。首次连接时，核对提示中的密钥类型和 SHA256 指纹，确认一致后再输入 `yes`。登录成功后输入 `exit` 退出。

   ```bash
   ssh -p 22 ffgy@192.168.2.204
   ```

OpenSSH 通常会把已确认的主机密钥写入本机的 `~/.ssh/known_hosts`。下面的 Paramiko 示例通过 `load_system_host_keys()` 读取它，AsyncSSH 默认也会检查这个文件。连接时请保持主机名或 IP 地址、端口与上面一致。不要用 `AutoAddPolicy()` 自动信任未知主机，也不要用 `known_hosts=None` 关闭校验。

**主机密钥用于确认服务器身份，用户密钥用于登录账号。** 如果使用私钥登录，需先将本机用户公钥（如 `id_ed25519.pub`）添加到服务器目标用户的 `~/.ssh/authorized_keys`。私钥 `id_ed25519` 留在本机。配置步骤见[配置 SSH 密钥](./使用python操作docker.md#配置ssh密钥)。下面用 `Path.home()` 定位本机用户主目录，适用于 Windows 和 Linux。

## Paramiko

### 使用密码登录

在终端运行脚本，按提示输入远程用户的密码。`allow_agent=False` 和 `look_for_keys=False` 分别关闭 SSH 代理和本地默认私钥的自动尝试，便于确认密码登录是否成功。

```python
from getpass import getpass

import paramiko

with paramiko.SSHClient() as client:
    client.load_system_host_keys()
    client.connect(
        hostname="192.168.2.204",
        port=22,
        username="ffgy",
        password=getpass("SSH 登录密码："),
        allow_agent=False,
        look_for_keys=False,
        timeout=10,
        banner_timeout=10,
        auth_timeout=15,
    )
    print("SSH 连接成功")
```

`timeout`、`banner_timeout` 和 `auth_timeout` 分别限制 TCP 连接、等待 SSH 服务端标识和等待认证响应的时间，单位为秒。退出 `with` 时会自动关闭连接，即使代码抛出异常也会清理资源。

### 使用私钥登录并执行命令

先用 `hostname` 验证连接。要查看远程 Docker 容器，可把命令替换为 `docker ps`，前提是服务器已安装 Docker 且该用户有访问权限。

```python
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import paramiko


def run_command(client, command):
    stdin, stdout, stderr = client.exec_command(command, timeout=30)
    stdin.close()  # 这条命令不需要输入

    # 同时读取两路输出，避免其中一路写满后阻塞远程进程。
    with ThreadPoolExecutor(max_workers=2) as pool:
        out = pool.submit(stdout.read)
        err = pool.submit(stderr.read)
        output = out.result().decode("utf-8", errors="replace")
        error = err.result().decode("utf-8", errors="replace")

    return stdout.channel.recv_exit_status(), output, error


with paramiko.SSHClient() as client:
    client.load_system_host_keys()
    client.connect(
        hostname="192.168.2.204",
        port=22,
        username="ffgy",
        key_filename=str(Path.home() / ".ssh" / "id_ed25519"),
        allow_agent=False,
        look_for_keys=False,
        timeout=10,
        banner_timeout=10,
        auth_timeout=15,
    )
    code, output, error = run_command(client, "hostname")
    print("标准输出：", output)
    print("标准错误：", error)
    print("退出状态码：", code)
```

- 如果私钥有口令，在脚本开头添加 `from getpass import getpass`，并在 `connect()` 中添加参数 `passphrase=getpass("私钥口令：")`。AsyncSSH 也支持这个参数。
- 使用密码登录时也可以复用 `run_command()`。把函数定义放在 `with` 之前，在连接成功后调用 `run_command(client, "hostname")`。
- `exec_command(timeout=30)` 设置通道操作的超时时间，不能保证整个命令在 30 秒内结束。示例会把输出全部读入内存，适合输出量有限的命令。

## AsyncSSH

### 使用密码登录并执行命令

```python
import asyncio
from getpass import getpass

import asyncssh


async def main(password):
    async with asyncssh.connect(
        host="192.168.2.204",
        port=22,
        username="ffgy",
        password=password,
        client_keys=None,  # 禁用用户公钥认证，仍然校验服务器主机密钥
        connect_timeout=15,
    ) as conn:
        result = await conn.run("hostname", timeout=30)
        print("标准输出：", result.stdout)
        print("标准错误：", result.stderr)
        print("退出状态码：", result.exit_status)


if __name__ == "__main__":
    asyncio.run(main(getpass("SSH 登录密码：")))
```

`connect_timeout` 限制建立连接的总时间，包括 SSH 握手和认证。`conn.run(timeout=30)` 最多等待远程进程完成 30 秒。默认情况下，`stdout` 和 `stderr` 已经是字符串，无需调用 `decode()`。

### 使用私钥登录并处理命令失败

```python
import asyncio
from pathlib import Path

import asyncssh


async def main():
    async with asyncssh.connect(
        host="192.168.2.204",
        port=22,
        username="ffgy",
        client_keys=[str(Path.home() / ".ssh" / "id_ed25519")],
        agent_path=None,  # 不尝试 SSH 代理中的其他密钥
        connect_timeout=15,
    ) as conn:
        try:
            result = await conn.run("docker ps", check=True, timeout=30)
        except asyncssh.ProcessError as exc:
            print("命令失败，退出状态码：", exc.exit_status)
            print("标准错误：", exc.stderr)
            raise
        print(result.stdout)


if __name__ == "__main__":
    asyncio.run(main())
```

`conn.run()` 默认使用 `check=False`，命令返回非零状态码时仍会返回结果。设置 `check=True` 后，非零状态码会触发 `asyncssh.ProcessError`。上例打印错误后重新抛出异常，方便调用方识别失败。

## 使用 SFTP 上传和下载文件

先在本机当前工作目录准备一个 `example.txt`，并确认服务器启用了 SFTP。以下片段放在对应示例的连接代码块内，保持相同的缩进。`put(本地路径, 远程路径)` 用于上传，`get(远程路径, 本地路径)` 用于下载。目标文件已存在时可能被覆盖。

### Paramiko

放在 `with paramiko.SSHClient() as client:` 内、`client.connect(...)` 之后。

```python
    with client.open_sftp() as sftp:
        sftp.put("example.txt", "ssh-example.txt")
        sftp.get("ssh-example.txt", "downloaded.txt")
```

### AsyncSSH

放在 `async with asyncssh.connect(...) as conn:` 内。

```python
        async with conn.start_sftp_client() as sftp:
            await sftp.put("example.txt", "ssh-example.txt")
            await sftp.get("ssh-example.txt", "downloaded.txt")
```

## 常见问题

| 现象 | 排查方法 |
| --- | --- |
| 提示主机密钥未知或不受信任 | 检查运行脚本的本机用户、主机地址和端口，再按首次连接步骤核对指纹。 |
| 提示主机密钥与已有记录不符 | 先停止连接，向管理员确认服务器是否重装或更换了密钥。核实新指纹后再更新对应记录。 |
| 出现 `AuthenticationException` 或 `asyncssh.PermissionDenied` | 检查远程用户名、服务器允许的认证方式、密码或用户公钥是否匹配。 |
| SSH 登录成功，但命令执行失败 | 查看退出状态码和标准错误。通常 `0` 表示成功，标准错误中也可能只有警告。若提示找不到命令，检查远程非交互式 Shell 的 `PATH`。 |
| 执行 `cd` 后，下一条命令仍在原目录运行 | 每次 `exec_command()` 或 `conn.run()` 都会打开新通道。可以把操作写在同一条命令中，如 `cd /var/log && pwd`，或直接使用绝对路径。 |
