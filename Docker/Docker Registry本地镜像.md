# Docker Registry 私有镜像仓库

[返回目录](docker使用.md) · 上一章 [Compose](Docker%20Compose说明.md) · 下一章 [cAdvisor](cAdvisor%28容器资源监控%29.md)

Registry 存放镜像，适合让多台机器拉取同一版本。下面有三种部署方式，**一次只运行一种**，以免争用 5000 端口。第 1 节适合单机练习。第 2 节只用于可信隔离网络。第 3 节为独立的 HTTPS 和 Token 认证部署，使用单独的数据目录。

## 1. 先在本机完成一次推送和拉取

### 1.1 启动 Registry 3

```bash
# 检查端口和容器名。已有服务时不要覆盖原数据
sudo ss -lntp 'sport = :5000'
docker ps -a --filter name=lab-registry
# 宿主机目录保留镜像数据，删除容器不会删除这个目录
sudo mkdir -p /opt/docker-registry/lab-data
# 仅监听本机。为了下面的删除实验，显式启用删除功能
docker run -d --name lab-registry \
  -p 127.0.0.1:5000:5000 \
  -e REGISTRY_STORAGE_DELETE_ENABLED=true \
  -v /opt/docker-registry/lab-data:/var/lib/registry \
  registry:3
# /v2/ 是仓库 API 入口，预期 HTTP 200，响应体通常为 {}
curl --retry 5 --retry-connrefused -i http://127.0.0.1:5000/v2/
docker logs --tail 20 lab-registry
```

### 1.2 给镜像加上仓库地址

```bash
# 以下命令在同一终端执行。Docker 镜像名不带 http:// 前缀
repo=127.0.0.1:5000/lab/nginx
docker pull nginx:alpine
docker tag nginx:alpine "$repo:1.0"
docker push "$repo:1.0"
# _catalog 返回仓库名，tags/list 返回该仓库的标签
curl -fsS http://127.0.0.1:5000/v2/_catalog | jq .
curl -fsS http://127.0.0.1:5000/v2/lab/nginx/tags/list | jq .
# 去掉本地新标签再拉取，验证仓库确实能提供镜像
docker image rm "$repo:1.0"
docker pull "$repo:1.0"
docker run --rm "$repo:1.0" nginx -v
```

在 `127.0.0.1:5000/lab/nginx:1.0` 中，`127.0.0.1:5000` 是仓库服务地址，`lab/nginx` 是镜像仓库名，`1.0` 是标签。返回示例为 `{"name":"lab/nginx","tags":["1.0"]}`。镜像多时目录和标签 API 可能分页，需要继续读取响应头中 `Link` 给出的下一页。

### 1.3 区分删除标签、删除清单和回收磁盘

`docker image rm` 只清理客户端。远端操作使用 Registry HTTP API。本节使用支持按标签删除的 Distribution 3，旧版本实现可能只支持按摘要删除。先创建一个专用测试标签。

```bash
# 两个标签现在指向同一份内容
docker tag "$repo:1.0" "$repo:discard"
docker push "$repo:discard"
api=http://127.0.0.1:5000/v2/lab/nginx
# 删除测试标签，预期返回 202 Accepted，1.0 仍在
curl --fail-with-body -i -X DELETE "$api/manifests/discard"
curl -fsS "$api/tags/list" | jq .
```

以下是另一种操作。**按摘要删除清单会影响该仓库内指向它的所有标签**。有多个平台时，要确认操作对象是镜像索引还是单个平台的清单。只想删一个标签时到此为止。

```bash
# 同时接受 OCI 和 Docker 两种格式的单镜像清单及多平台索引
accept='application/vnd.oci.image.manifest.v1+json, application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.v2+json, application/vnd.docker.distribution.manifest.list.v2+json'
# 用 HEAD 获取仓库返回的 Docker-Content-Digest，不能拿本地镜像 ID 代替
headers=$(curl -fsSI -H "Accept: $accept" "$api/manifests/1.0")
printf '%s\n' "$headers"
digest=$(printf '%s\n' "$headers" | awk 'tolower($1)=="docker-content-digest:" {print $2}' | tr -d '\r')
printf '待核对的摘要 %s\n' "$digest"
# 仅演示删除方式。核对仓库和所有关联标签，确认要删除 1.0 后才取消注释
# curl --fail-with-body -i -X DELETE "$api/manifests/${digest:?缺少摘要}"
```

删除引用不一定立即释放磁盘，第 5 节介绍离线回收。完成本地练习后释放端口，数据仍保留在 `/opt/docker-registry/lab-data`。

```bash
# 若要继续使用单机仓库，可跳过清理
docker stop lab-registry
docker rm lab-registry
```

## 2. 可选：仅在隔离局域网使用 HTTP

所有能访问该端口的用户都可能读取和推送镜像，传输过程也没有加密。不要在此方案中发送登录口令或敏感镜像。建议用独立的空数据目录，禁止公网访问。服务器地址示例为 `192.168.2.204`。

```bash
# 在服务器执行，确认本机有这个 IP 并且 5000 空闲
ip -br -4 addr
sudo mkdir -p /opt/docker-registry/lan-data
docker run -d --name lan-registry -p 192.168.2.204:5000:5000 \
  -v /opt/docker-registry/lan-data:/var/lib/registry registry:3
```

在**每一台执行推拉的 Docker 主机**上，先按[入口页的备份步骤](docker使用.md)保存原配置，再运行 `sudoedit /etc/docker/daemon.json`。把下面的键合并到现有 JSON 对象，保留已有镜像源和运行时配置。

```json
{
  "insecure-registries": ["192.168.2.204:5000"]
}
```

```bash
# 在客户端校验，再选维护窗口重启。先确认不会打断现有业务
sudo dockerd --validate --config-file=/etc/docker/daemon.json && sudo systemctl restart docker
docker info | grep -A 6 'Insecure Registries'
curl -i http://192.168.2.204:5000/v2/
# 客户端 A 推送
docker pull nginx:alpine
docker tag nginx:alpine 192.168.2.204:5000/lab/nginx:1.0
docker push 192.168.2.204:5000/lab/nginx:1.0
# 客户端 B 拉取
docker pull 192.168.2.204:5000/lab/nginx:1.0
```

如果 Docker 主机也是仓库服务器，重启后先确认仓库仍在运行，必要时执行 `docker start lan-registry`。结束实验后在服务器上执行 `docker stop lan-registry` 和 `docker rm lan-registry`，客户端删除本次添加的例外，重新校验并重启。

## 3. 使用域名、Nginx、HTTPS 和 Token 认证

假设使用 Linux 上的普通 Docker、Compose 和宿主机 Nginx。请把本节所有 `registry.example.com` 换成自己的域名，提前做好 DNS 解析，准备客户端信任的域名证书及私钥。对外只开放 HTTPS 服务。反向代理在宿主机访问两个回环端口。

| 地址 | 作用 |
|---|---|
| `https://registry.example.com/v2/` | Nginx 转发至 Registry 的 `127.0.0.1:5000` |
| `https://registry.example.com/auth` | Nginx 转发至 docker_auth 的 `127.0.0.1:5001` |
| `auth.key` 和 `auth.crt` | 认证服务使用私钥签发 Token，Registry 使用证书验证签名 |

### 3.1 准备签名密钥和账号

在仓库服务器执行。域名的 HTTPS 证书用于浏览器和客户端验证站点，下面另生成一套内部签名证书。请妥善备份，已有安装不能直接覆盖密钥。

```bash
sudo apt update
sudo apt install -y nginx apache2-utils openssl jq curl
mkdir -p ~/docker-lab/registry/{certs,config}
cd ~/docker-lab/registry
sudo mkdir -p /opt/docker-registry/data
# 仅首次生成，私钥只允许所有者读取
(umask 077 && test ! -e certs/auth.key && openssl genrsa -out certs/auth.key 4096)
openssl req -new -x509 -sha256 -key certs/auth.key -out certs/auth.crt \
  -days 365 -subj '/CN=lab-registry-auth'
openssl x509 -in certs/auth.crt -noout -subject -dates
# 交互输入两遍管理员密码，输出格式为 admin:加密后的哈希
htpasswd -nBC 12 admin
```

记录证书到期日，提前安排更新。在 `config/auth_config.yml` 中把密码字段替换为上一步输出中 `admin:` 后的**整个 bcrypt 哈希**，包括所有 `$`。该文件由认证服务直接读取，无需 Compose 转义。

```yaml
server:
  addr: ":5001"
token:
  issuer: "lab-registry-auth"
  expiration: 900  # 秒
  certificate: /certs/auth.crt
  key: /certs/auth.key
  disable_legacy_key_id: true  # 匹配 Registry 3 的密钥标识格式
users:
  admin:
    password: '替换为刚生成的完整哈希'
acl:
  - match: {account: admin}
    actions: ["*"]
```

默认仅授权管理员。若确实需要匿名只读，在 `users` 中增加 `"": {}`，并在 `acl` 末尾追加 `- {match: {account: ""}, actions: ["pull"]}`。这会允许匿名拉取匹配的镜像，私有仓库不应启用。参考 [docker_auth 配置说明](https://github.com/cesanta/docker_auth/blob/1.14.0/examples/reference.yml)。

### 3.2 同时启动两个后端

保存为 `~/docker-lab/registry/compose.yaml`。`ISSUER` 必须与上面的 `issuer` 完全相同。`REALM` 必须是客户端可访问的签发地址。签名私钥仅挂给认证服务。

```yaml
name: private-registry
services:
  docker-auth:
    image: cesanta/docker_auth:1.14.0
    restart: unless-stopped
    command: ["--alsologtostderr", "/config/auth_config.yml"]
    ports: ["127.0.0.1:5001:5001"]
    volumes:
      - ./config:/config:ro
      - ./certs:/certs:ro
  registry:
    image: registry:3
    restart: unless-stopped
    ports: ["127.0.0.1:5000:5000"]
    volumes:
      - /opt/docker-registry/data:/var/lib/registry
      - ./certs/auth.crt:/certs/auth.crt:ro
    environment:
      REGISTRY_AUTH: token
      REGISTRY_AUTH_TOKEN_REALM: https://registry.example.com/auth
      REGISTRY_AUTH_TOKEN_SERVICE: registry.example.com
      REGISTRY_AUTH_TOKEN_ISSUER: lab-registry-auth
      REGISTRY_AUTH_TOKEN_ROOTCERTBUNDLE: /certs/auth.crt
      REGISTRY_STORAGE_DELETE_ENABLED: "true"  # 无删除需求时关闭
```

```bash
cd ~/docker-lab/registry
chmod 600 config/auth_config.yml certs/auth.key
docker compose config -q && docker compose up -d
docker compose ps
docker compose logs --tail 30 docker-auth registry
# 未携带 Token，正常应返回 401，响应头 WWW-Authenticate 中包含 realm 和 service
curl -i http://127.0.0.1:5000/v2/
```

### 3.3 在宿主机配置 HTTPS 入口

用 `sudoedit /etc/nginx/conf.d/registry.conf` 新建站点。示例假设该目录已被 Nginx 的 `http` 块引入。替换证书路径，不要覆盖其他站点的主配置。

```nginx
server {
    listen 443 ssl;
    server_name registry.example.com;
    ssl_certificate     /etc/letsencrypt/live/registry.example.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/registry.example.com/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;

    # 按单次上传请求的大小调整，避免大镜像层触发 413
    client_max_body_size 2g;
    client_body_timeout 900s;
    proxy_http_version 1.1;
    proxy_set_header Host $http_host;
    proxy_set_header Authorization $http_authorization;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header Connection "";

    location = /auth {
        proxy_pass http://127.0.0.1:5001;
    }
    location /v2/ {
        proxy_pass http://127.0.0.1:5000;
        proxy_request_buffering off;
        proxy_buffering off;
        proxy_send_timeout 900s;
        proxy_read_timeout 900s;
    }
}
```

```bash
# 在服务器上验证配置，成功后平滑重载
sudo nginx -t && sudo systemctl reload nginx
# 在客户端检查 HTTPS。未登录时仍应返回带 Bearer 提示的 401
curl -i https://registry.example.com/v2/
# 交互登录，不把密码写进命令历史
docker login registry.example.com -u admin
docker pull nginx:alpine
docker tag nginx:alpine registry.example.com/lab/nginx:auth-test
docker push registry.example.com/lab/nginx:auth-test
docker pull registry.example.com/lab/nginx:auth-test
docker logout registry.example.com
```

## 4. 使用带权限范围的 Token 查询 API

`docker login` 供 Docker 客户端使用。直接使用 curl 时需自行申请 Token。下面的函数在同一个 Bash 终端定义一次，每次调用会提示输入密码。`service` 要与 Compose 中的设置一致。

```bash
registry=registry.example.com
registry_token() {
  # --data-urlencode 负责转义路径、冒号和星号
  curl -fsS -u admin -G "https://$registry/auth" \
    --data-urlencode "service=$registry" --data-urlencode "scope=$1" |
    jq -er '.token // .access_token'
}
# 申请目录权限，列出仓库
catalog_token=$(registry_token 'registry:catalog:*')
curl -fsS -H "Authorization: Bearer $catalog_token" "https://$registry/v2/_catalog" | jq .
# 单独申请仓库读取权限并查询标签
read_token=$(registry_token 'repository:lab/nginx:pull')
curl -fsS -H "Authorization: Bearer $read_token" "https://$registry/v2/lab/nginx/tags/list" | jq .
unset catalog_token read_token
```

确认不要测试标签后，再执行以下操作。不要把 Token 贴到日志或聊天记录里。

```bash
# 只删除刚推送的 auth-test 标签，预期返回 202
delete_token=$(registry_token 'repository:lab/nginx:pull,delete')
curl --fail-with-body -i -X DELETE -H "Authorization: Bearer $delete_token" \
  "https://$registry/v2/lab/nginx/manifests/auth-test"
unset delete_token
```

## 5. 停写、备份、预演，再回收空间

以下只用于第 3 节的单实例、本地文件系统部署。先确认没有其他 Registry 实例写同一目录，预留足够的备份空间。回收期间推拉不可用。删除标签后清单可能仍被保留，默认 GC 只回收没有任何清单引用的块。

```bash
cd ~/docker-lab/registry
# 先正常停止写入端，认证服务可以保持运行
docker compose stop registry
# 把数据备份到仓库目录外，另行安全备份 compose.yaml、config 和 certs
backup="$PWD/registry-data-$(date +%Y%m%d-%H%M%S).tar"
sudo tar -C /opt/docker-registry -cf "$backup" data
sudo tar -tf "$backup" >/dev/null
# 临时容器使用同一挂载。先 dry-run，检查哪些数据会被清除
docker compose run --rm --no-deps --entrypoint /bin/registry registry \
  garbage-collect --dry-run /etc/distribution/config.yml
```

只有备份完整、预演结果符合预期时才执行实际回收。如果跳过回收或遇到异常，也要恢复服务。`--delete-untagged` 会扩大删除范围，可能影响依赖摘要引用的版本或多平台镜像，使用前需对相同参数重新预演。

```bash
# 可选的实际回收。若只做演练，跳过这一条
docker compose run --rm --no-deps --entrypoint /bin/registry registry \
  garbage-collect /etc/distribution/config.yml
# 恢复服务并复查 401 认证挑战，随后用保留的标签测试实际拉取
docker compose start registry
docker compose ps
curl -i https://registry.example.com/v2/
```

| 现象 | 排查方向 |
|---|---|
| HTTP response to HTTPS client | 检查客户端是否误把第 2 节的明文地址当成 HTTPS |
| x509 证书错误 | 核对域名、证书链、有效期和客户端信任库 |
| 登录后仍然 401 或 403 | 对照 realm、service、issuer、证书、账号 ACL 和系统时间 |
| 413 或 502 | 检查 Nginx 上传大小限制和两个后端的运行状态 |
| 删除返回 405 | 确认 Registry 版本、删除开关和请求路径，旧版本可能只接受摘要 |

参考 [Distribution 垃圾回收说明](https://distribution.github.io/distribution/about/garbage-collection/) 和 [Registry HTTP API](https://distribution.github.io/distribution/spec/api/)。
