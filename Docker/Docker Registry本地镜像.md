# 部署本地镜像仓库

在宿主机上创建用户存储镜像的目录
```bash
sudo mkdir -p /opt/docker-registry/data
```

启动 Registry 容器(宿主机ip:92.168.2.204)

```bash
docker run -d \
  --name registry \
  --restart unless-stopped \
  -p 5000:5000 \
  -e REGISTRY_STORAGE_DELETE_ENABLED=true \ 
  -v /opt/docker-registry/data:/var/lib/registry \
  registry:3
```
REGISTRY_STORAGE_DELETE_ENABLED=true ：允许删除镜像


其他主机上面要访问这样镜像仓库需要修改
```bash
vim /etc/docker/daemon.json
```
添加
```json
{
  "insecure-registries": [
    "192.168.2.204:5000"
  ]
}
```

上传镜像到镜像仓库

给本地已有的 Docker 镜像添加一个新的名称（Tag）
```bash
docker tag agent-base:1.0 \
  192.168.2.204:5000/agent-base:1.0
```
命令结构
docker tag	给镜像添加一个新标签
agent-base:1.0	本地已有的镜像
192.168.2.204	局域网 Registry 服务器地址
5000	Registry 服务端口
/agent-base	Registry 中的镜像仓库名称
:1.0	镜像版本标签

上传镜像
```bash
docker push 192.168.2.204:5000/agent-base:1.0
```

查看所以镜像
```
curl http://192.168.2.204:5000/v2/_catalog
```
查看指定镜像的所有版本
```
curl http://192.168.2.204:5000/v2/ubuntu/tags/list
# ubuntu是镜像名，需要看其他镜像，修改这个
```

删除镜像
1.获取镜像 Digest
```bash
curl -sSI \
  -H 'Accept: application/vnd.oci.image.manifest.v1+json, application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.v2+json, application/vnd.docker.distribution.manifest.list.v2+json' \
  http://192.168.2.204:5000/v2/ubuntu/manifests/24.04

```
```text
Content-Length: 424
Content-Type: application/vnd.oci.image.manifest.v1+json
Docker-Content-Digest: sha256:a2d43bffc46670d7108bb3c0468c67c5557c4c92e83e1e34cbff1322ad1b94dc
Docker-Distribution-Api-Version: registry/2.0
Etag: "sha256:a2d43bffc46670d7108bb3c0468c67c5557c4c92e83e1e34cbff1322ad1b94dc"
Date: Sun, 25 Oct 2026 11:34:11 GMT

```
找到Docker-Content-Digest
删除镜像
```
curl -i -X DELETE \
  "http://192.168.2.204:5000/v2/ubuntu/manifests/sha256:a2d43bffc46670d7108bb3c0468c67c5557c4c92e83e1e34cbff1322ad1b94dc"
```

# 线上镜像部署
在宿主机上创建用户存储镜像的目录
```bash
sudo mkdir -p /opt/docker-registry/data
```

```bash
docker run -d \
  --name registry \
  --restart unless-stopped \
  -p 5000:5000 \
  -e REGISTRY_STORAGE_DELETE_ENABLED=true \ 
  -v /opt/docker-registry/data:/var/lib/registry \
  registry:3
```

设置nginx
```conf
worker_processes  1;

events {
    worker_connections  1024;
}

http {
   
    # ==========================================
    # 3. Docker Registry HTTP：跳转 HTTPS
    # ==========================================
    server {
        listen 80;
        server_name  registry.wugong.top;
        return 301 https://$host$request_uri;
    }

    # ==========================================
    # 4. Docker Registry HTTPS 反向代理
    # ==========================================
    server {
        listen 443 ssl http2;

        # 域名wugong.top
        server_name registry.wugong.top;

        # SSL 证书
        ssl_certificate     /etc/ssl/registry.wugong.top_nginx/registry.wugong.top_bundle.pem;
        ssl_certificate_key /etc/ssl/registry.wugong.top_nginx/registry.wugong.top.key;

        ssl_protocols TLSv1.2 TLSv1.3;

        ssl_ciphers ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384;

        ssl_prefer_server_ciphers on;

        # Docker 镜像允许上传任意大小
        client_max_body_size 0;

        # 上传缓冲
        client_body_buffer_size 2m;

        # 超时设置
        client_body_timeout 900s;

        location / {
            proxy_pass http://127.0.0.1:5000;

            proxy_http_version 1.1;

            # 请求头
            proxy_set_header Host $http_host;
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto https;

            # 大文件上传下载
            proxy_request_buffering off;
            proxy_buffering off;

            # 超时
            proxy_connect_timeout 60s;
            proxy_send_timeout 900s;
            proxy_read_timeout 900s;

            # 保持连接
            proxy_set_header Connection "";
        }
    }
}

```

上传镜像到registry.wugong.top上
先打标签
```bash
docker tag octop-chat-log:latest registry.wugong.top/octop-chat-log:latest
```
上传
```bash
 docker push registry.wugong.top/octop-chat-log:latest
```

### 设置认证
拉取用用认证的镜像
```bash
docker pull cesanta/docker_auth:1.14.0
```
配置认证服务
创建目录
```bash
sudo mkdir -p /mnt/docker-auth/config
sudo mkdir -p /mnt/docker-auth/certs
```
生成 Token 签名证书
```bash
cd /mnt/docker-auth/certs

sudo openssl genrsa -out auth.key 4096

生成自签名证书，签发者设置为ffgy-registry-auth
sudo openssl req -new -x509 \
  -key auth.key \
  -out auth.crt \
  -days 3650 \
  -subj "/CN=ffgy-registry-auth"
```

设置权限
```bash
sudo chmod 600 auth.key
sudo chmod 644 auth.crt
```
生成管理员密码哈希
安装
```bash
sudo apt update
sudo apt install apache2-utils -y
```
生成密码哈希
```bash
htpasswd -nB admin
```
设置密码，需要输入两次
生成类似：admin:$2y$05$VfuRMpBxc56ijXWc.SYokO1gIVcSIQ1zkxMQG/2iQk.WsIhjs5/hW

创建配置文件
```bash
sudo vim /mnt/docker-auth/config/auth_config.yml
```

auth_config.yml
```yml
# 认证服务监听配置
server:
  addr: ":5001" #服务监听地址

token:
  issuer: "ffgy-registry-auth" # 签发者
  expiration: 900 #token的有效期单位是秒

  # Token 签名证书
  certificate: "/certs/auth.crt" # 签名证书，创建容器时将签名证书复制到这个路径
  key: "/certs/auth.key" # 私钥文件，创建容器时将复制私钥文件到这个路径

  # Registry 3.x 使用新的 Key ID 格式
  disable_legacy_key_id: true # 禁用旧版 Key ID

# 用户账号配置
users:
  # 用户名
  "admin":
    password: "$2y$05$VfuRMpBxc56ijXWc.SYokO1gIVcSIQ1zkxMQG/2iQk.WsIhjs5/hW" # 使用htpasswd -nB admin 生成的
  # 匿名用户
  "": {}
# 访问控制列表
acl:
  # 匹配规则
  - match:
      account: "admin" # 匹配用户账号，admin
    actions: ["*"] # 允许执行的操作，* 所有操作，pull、push、delete

  - match:
      account: ""
    actions: ["pull"]
```

编辑认证的vim docker-compose.yml
```bash
vim /mnt/docker-auth/docker-compose.yml
```
docker-compose.yml的内容
```yml
services:
  docker-auth:
    image: cesanta/docker_auth:1.14.0
    container_name: docker-auth
    restart: unless-stopped

    command:
      - --v=2
      - --alsologtostderr
      - /config/auth_config.yml

    ports:
      - "127.0.0.1:5001:5001"

    volumes:
      - /mnt/docker-auth/config:/config:ro
      - /mnt/docker-auth/certs:/certs:ro
```

运行容器
```bash
cd /mnt/docker-auth

docker compose up -d
```

测试运行成功,返回access_token表示运行正常
```bash
curl -i http://127.0.0.1:5001/auth
```



创建docker-registry的compose
创建目录
```bash
mkdir /mnt/docker-registry -p
cd /mnt/docker-registry 
vim docker-compose.yml

```
docker-compose.yml的内容
```bash
services:
  registry:
    image: registry:3
    container_name: docker-registry

    restart: unless-stopped

    ports:
      - "127.0.0.1:5000:5000"

    volumes:
      - /opt/docker-registry/data:/var/lib/registry
      - /mnt/docker-auth/certs/auth.crt:/certs/auth.crt:ro 

    environment:
      REGISTRY_AUTH: token
      REGISTRY_AUTH_TOKEN_REALM: https://registry.wugong.top/auth 
      REGISTRY_AUTH_TOKEN_SERVICE: registry.wugong.top
      REGISTRY_AUTH_TOKEN_ISSUER: ffgy-registry-auth
      REGISTRY_AUTH_TOKEN_ROOTCERTBUNDLE: /certs/auth.crt # 
      REGISTRY_STORAGE_DELETE_ENABLED: "true"
```

```bash
docker compose up -d
```

修改nginx.conf
```conf
worker_processes  1;

events {
    worker_connections  1024;
}

http {
  server {
          listen 80;
          server_name  registry.wugong.top;
          return 301 https://$host$request_uri;
      }

  server {
      listen 443 ssl;
      http2 on;

      server_name registry.wugong.top;

      ssl_certificate     /etc/ssl/registry.wugong.top_nginx/registry.wugong.top_bundle.pem;
      ssl_certificate_key /etc/ssl/registry.wugong.top_nginx/registry.wugong.top.key;

      ssl_protocols TLSv1.2 TLSv1.3;

      client_max_body_size 0;
      client_body_timeout 900s;

      # ========================================
      # docker_auth 认证服务
      # ========================================
      location = /auth {
          proxy_pass http://127.0.0.1:5001;

          proxy_http_version 1.1;

          proxy_set_header Host $http_host;
          proxy_set_header Authorization $http_authorization;
          proxy_set_header X-Real-IP $remote_addr;
          proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
          proxy_set_header X-Forwarded-Proto $scheme;

          proxy_connect_timeout 10s;
          proxy_read_timeout 60s;
      }

      # ========================================
      # Docker Registry 镜像仓库
      # ========================================
      location / {
          proxy_pass http://127.0.0.1:5000;

          proxy_http_version 1.1;

          proxy_set_header Host $http_host;
          proxy_set_header Authorization $http_authorization;
          proxy_set_header X-Real-IP $remote_addr;
          proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
          proxy_set_header X-Forwarded-Proto $scheme;
          proxy_set_header Connection "";

          proxy_request_buffering off;
          proxy_buffering off;

          proxy_connect_timeout 60s;
          proxy_send_timeout 900s;
          proxy_read_timeout 900s;
      }
  }
}
```

获取token
```bash
curl -u admin \
  "https://registry.wugong.top/auth?service=registry.wugong.top&scope=registry:catalog:*"
```

使用 Token 查询所有镜像
```bash
curl -H "Authorization: Bearer 你的Token" \
  https://registry.wugong.top/v2/_catalog
```

获取某个镜像的tag
获取token
```bash
curl -u admin \
"https://registry.wugong.top/auth?service=registry.wugong.top&scope=repository:<镜像名称>:pull"
```

获取tag
```bash
curl -H "Authorization: Bearer 你的Token" \
  https://registry.wugong.top/v2/octop-chat-log/tags/list
```

删除tag
```bash
#!/bin/bash

set -euo pipefail

REGISTRY="registry.wugong.top"
USERNAME="admin"
IMAGE="octop-chat-log"
TAG="auth-test"

# 获取 Token
TOKEN=$(curl -fsS -u "${USERNAME}" \
  "https://${REGISTRY}/auth?service=${REGISTRY}&scope=repository:${IMAGE}:pull,delete" \
  | jq -er '.token // .access_token')

# 删除 Tag
curl --fail-with-body -i -X DELETE \
  -H "Authorization: Bearer ${TOKEN}" \
  "https://${REGISTRY}/v2/${IMAGE}/manifests/${TAG}"

# 查询剩余 Tag
curl -fsS \
  -H "Authorization: Bearer ${TOKEN}" \
  "https://${REGISTRY}/v2/${IMAGE}/tags/list" | jq
```

GC 回收没有Manifest被tag引用的数据
```bash
docker exec docker-registry \
  registry garbage-collect \
  --delete-untagged \
  /etc/distribution/config.yml
```