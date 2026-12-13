# Kong 网关的使用

本文使用 **Kong 3.9.3 + PostgreSQL 16**。先用 Docker Compose 搭建本地环境，转发一次真实请求，再给同一条路由添加 API Key 鉴权、按调用方限流和自定义 Lua 插件。原来的 Ubuntu APT 安装步骤保留在文末，两种安装方式任选一种，避免争用 `8000` 和 `8001`。

**已安装 Docker Compose、curl、jq 和 OpenSSL 的读者**可以直接进入 [kong-demo](./kong-demo/) 目录，在 Bash 中执行第 1.2、1.3 节，然后从第 2 节开始操作。示例已包含 [compose.yaml](./kong-demo/compose.yaml)、[schema.lua](./kong-demo/plugins/project-guard/schema.lua) 和 [handler.lua](./kong-demo/plugins/project-guard/handler.lua)。默认只加载内置插件，第 4 节再开启自定义插件。

| 想完成的操作 | 阅读位置 | 成功标志 |
| --- | --- | --- |
| 部署并初始化数据库 | 第 1 节 | `/status` 返回 `reachable: true` |
| 把请求转发给后端 | 第 2 节 | 请求 `/demo/orders`，后端收到 `/orders` |
| 选择、启用和管理内置插件 | 第 3 节 | 无密钥返回 401，超过配额返回 429 |
| 开发、测试、更新和卸载 Lua 插件 | 第 4 节 | 项目不在允许列表时返回 403，通过时能看到新请求头 |
| 排错、清理和恢复环境 | 第 5 节 | 能定位故障所在层，按需保留数据 |

## 1. 用 Docker Compose 部署数据库模式

### 1.1 请求如何流转

```text
客户端 ── 127.0.0.1:8000 ──> Kong 代理 ── 匹配 Route、执行插件 ──> Service ──> upstream:80
管理员 ── 127.0.0.1:8001 ──> Kong Admin API ── 读写配置 ──> PostgreSQL (db:5432)
```

这是传统数据库模式，`KONG_DATABASE=postgres`。Service、Route、Consumer、凭据和插件实例配置都保存在 PostgreSQL。Kong 会缓存配置，代理请求无需每次都去查配置表。Lua 源码放在容器可读的文件中，数据库备份不包含源码。选择 `KONG_DATABASE=off` 时，通常要改用声明式配置文件，本文通过 Admin API 写入配置的步骤依赖数据库模式。

示例面向本地学习，命令使用 **Bash**。在 Ubuntu 或 WSL 中准备好 Docker Engine 和支持 `--wait` 的 Compose v2 或更新版本。后续步骤在同一终端、同一个项目目录中执行，以便复用变量。

```bash
docker version
docker compose version
sudo apt update && sudo apt install -y curl jq openssl
```

已有配套文件时，在本文所在目录运行 `cd kong-demo`。从头手写时，先执行 `mkdir -p kong-demo/plugins/project-guard && cd kong-demo`，再把下面内容保存为 `compose.yaml`。

```yaml
x-kong-db: &kong-db
  KONG_DATABASE: postgres
  KONG_PG_HOST: db
  KONG_PG_PORT: "5432"
  KONG_PG_DATABASE: kong
  KONG_PG_USER: kong
  KONG_PG_PASSWORD: ${POSTGRES_PASSWORD:?Set POSTGRES_PASSWORD in .env}

services:
  db:
    image: postgres:16-alpine
    environment:
      POSTGRES_DB: kong
      POSTGRES_USER: kong
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD:?Set POSTGRES_PASSWORD in .env}
    volumes:
      - kong-data:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U kong -d kong"]
      interval: 3s
      timeout: 5s
      retries: 20
    restart: unless-stopped

  migrations:
    image: kong:3.9.3
    profiles: ["tools"]
    environment: *kong-db
    command: ["kong", "migrations", "bootstrap"]
    depends_on:
      db:
        condition: service_healthy

  upstream:
    image: traefik/whoami:v1.11.0
    restart: unless-stopped

  kong:
    image: kong:3.9.3
    environment:
      <<: *kong-db
      KONG_PROXY_LISTEN: "0.0.0.0:8000"
      KONG_ADMIN_LISTEN: "0.0.0.0:8001"
      KONG_PLUGINS: "${KONG_PLUGINS:-bundled}"
      KONG_LUA_PACKAGE_PATH: "/opt/custom/?.lua;;"
      KONG_NGINX_WORKER_PROCESSES: "2"
    volumes:
      - ./plugins:/opt/custom/kong/plugins:ro
    ports:
      - "127.0.0.1:8000:8000"
      - "127.0.0.1:8001:8001"
    depends_on:
      db:
        condition: service_healthy
    healthcheck:
      test: ["CMD", "kong", "health"]
      interval: 5s
      timeout: 5s
      retries: 20
      start_period: 10s
    restart: unless-stopped

volumes:
  kong-data:
```

| 配置 | 用途和容易出错的地方 |
| --- | --- |
| `x-kong-db` 和 `*kong-db` | 用 YAML 锚点让迁移任务与网关使用同一组连接参数。`<<` 合并这组变量，避免两个容器连到不同的库。 |
| `db`、`upstream` | Compose 在默认网络中提供服务名解析。容器里的 `127.0.0.1` 指向当前容器，所以数据库地址填 `db`，上游填 `upstream`。 |
| `POSTGRES_*` | PostgreSQL 官方镜像在空数据目录中创建初始用户和数据库。示例的初始用户有超级用户权限，生产环境应预建独立的低权限角色并授予所需迁移权限。 |
| `KONG_PG_*` | Kong 使用这些参数连接已有数据库。`pg_isready` 检查数据库能否接收连接，迁移和 `/status` 进一步验证实际连接。 |
| `profiles: ["tools"]` | 仅在显式运行迁移任务时使用。平常执行 `up` 会跳过它。 |
| `kong-data` | PostgreSQL 16 的数据卷。删除容器后仍保留网关配置。 |
| `KONG_PLUGINS` 和挂载目录 | 默认加载 `bundled` 内置插件。只读挂载的代码可以在第 4 节加入加载列表。 |

容器内 Kong 监听 `0.0.0.0` 才能接收端口映射流量。宿主机只映射到 `127.0.0.1`，数据库和回显服务都没有发布端口。**Admin API 可以改路由、读取凭据，切勿直接暴露到公网。** 同一 Compose 网络中的其他容器仍可访问它，只加入可信服务。对外提供业务时应单独配置代理端口、HTTPS 和管理网络隔离。

### 1.2 生成数据库密码并检查配置

```bash
# 仅在首次使用时创建，避免覆盖已有数据库的密码
if [ ! -e .env ]; then
  (umask 077 && printf 'POSTGRES_PASSWORD=%s\n' "$(openssl rand -hex 24)" > .env)
fi
chmod 600 .env
docker compose --profile tools config -q
```

Compose 自动读取同目录的 `.env`。`config -q` 成功时没有输出。例子使用随机十六进制字符串，避免密码中的特殊字符被误解析。请妥善保管 `.env`，不要提交到 Git，也不要分享含明文密码的 `docker compose config` 输出。生产环境应使用密钥管理服务。

### 1.3 首次初始化与启动

只在**全新的 Kong 数据库**上执行下面的初始化流程。逐行运行，任何一步失败都先查看报错。

```bash
docker compose up -d --wait db
docker compose run --rm migrations
# 迁移成功后再启动网关和测试服务
docker compose up -d --wait
docker compose ps
```

1. `db` 变为 `healthy`，表示 PostgreSQL 已可以接收连接。
2. `run --rm migrations` 执行 `kong migrations bootstrap`，在已有的 `kong` 库中建表、建索引并记录迁移版本。看到 `Database is up-to-date` 后，一次性容器自动删除。
3. `up -d --wait` 启动常驻服务。`db`、`kong` 应为 `healthy`，`upstream` 应处于运行状态。迁移容器无需常驻。

设定管理地址和代理地址，检查连接和表结构。新开终端时要重新设置这两个变量。

```bash
ADMIN=http://127.0.0.1:8001
PROXY=http://127.0.0.1:8000
curl -fsS "$ADMIN/status" | jq '.database'
docker compose exec -T db psql -U kong -d kong -c '\dt'
```

预期第一条查询输出 `{"reachable":true}`，第二条能看到 `services`、`routes`、`plugins` 等表。此时直接访问代理端口可能返回 `404 no Route matched`，需要先完成第 2 节。

### 1.4 日常启动、备份和升级

```bash
# 暂停和继续，保留容器
docker compose stop
docker compose start

# 移除容器和网络，保留数据卷。再次启动时跳过 bootstrap
docker compose down
docker compose up -d --wait
```

保持 Compose 项目名一致。改目录名或更换 `-p` 项目名可能会让 Compose 使用另一个卷。`docker compose down -v` 会删除本项目的数据卷，清空演示数据时才使用。

备份时用 `-T` 关闭伪终端，避免破坏二进制归档。备份含凭据，应限制读取权限，并在独立测试库中定期验证能否恢复。

```bash
(umask 077 && docker compose exec -T db pg_dump -U kong -d kong -Fc > "kong-$(date +%Y%m%d-%H%M%S).dump")
```

- **修改密码**时，仅更改 `.env` 不会更新旧卷里的 PostgreSQL 角色。先用 `docker compose exec db psql -U kong -d kong` 进入数据库，通过 `\password kong` 交互改密，使用 `\q` 退出，再同步更新 `.env` 并执行 `docker compose up -d --force-recreate --no-deps kong`。
- **升级 Kong** 前先备份并核对目标版本支持的升级路径。迁移任务与网关要使用匹配的镜像。按目标版本指南安排 `kong migrations up`、切换节点和 `kong migrations finish`，确认旧节点已经退出后再完成最终迁移。不要用 `bootstrap` 升级已有库。

## 2. 创建 Service 和 Route，验证代理

`Service` 告诉 Kong 后端在哪里，`Route` 决定什么请求能进入这个后端。例如，客户端使用统一入口 `/demo`，后端只认识自己的业务路径。这里用 `PUT` 按名称创建或更新演示对象，重复执行会更新同名对象，请在独立实验环境中操作。

```bash
curl -fsS -X PUT "$ADMIN/services/demo-service" \
  --data 'url=http://upstream:80' | jq '{id,name,host,port}'

curl -fsS -X PUT "$ADMIN/routes/demo-route" \
  -H 'Content-Type: application/json' \
  -d '{"service":{"name":"demo-service"},"paths":["/demo"],"strip_path":true}' \
  | jq '{id,name,paths,strip_path,service}'
```

- `url` 是 Kong 访问上游的地址。Compose 中的 `upstream` 运行一个 HTTP 回显服务，会把收到的路径和请求头写回响应正文，便于排查问题。不要用它处理真实密钥或业务数据。
- `service.name` 把路由关联到刚建好的服务。一项服务可以对应多条路由，例如 `/demo` 和 `/internal` 使用不同的鉴权要求。
- `paths` 设置匹配路径，`strip_path=true` 会在转发时去掉匹配的前缀。这里没有配置额外的 Service 路径，查询参数仍会保留。

等待几秒，让代理进程加载路由，然后查看实际转发结果。

```bash
curl -i "$PROXY/demo/orders?limit=2"
```

从输出里找两行，第一行是客户端收到的响应状态，第二行是回显服务收到的请求行。

```text
HTTP/1.1 200 OK
GET /orders?limit=2 HTTP/1.1
```

如果把 `strip_path` 改成 `false`，上游会收到 `/demo/orders?limit=2`。排查路径问题时，先看上游实际收到什么，再决定调整 Route 还是 Service。

可以用下面两种方式确认配置已写入数据库。日常管理用 Admin API，数据库查询仅用于观察，直接改表可能绕过校验和缓存失效机制。

```bash
curl -fsS "$ADMIN/services/demo-service/routes" | jq '.data[] | {name,paths}'
docker compose exec -T db psql -U kong -d kong -c \
  'SELECT r.name AS route, s.name AS service, s.host, s.port FROM routes r JOIN services s ON r.service_id = s.id;'
```

## 3. 什么时候使用插件，怎样管理插件

### 3.1 选插件和作用范围

多个后端都要做相同的 HTTP 处理时，可以考虑放到网关。先看内置插件是否满足要求。需要读取订单、库存等业务数据才能做出的判断，通常留在业务服务更合适。

| 需求 | 常用内置插件 | 使用前要明确的条件 |
| --- | --- | --- |
| 识别哪个应用在调用接口 | `key-auth` | 为每个应用单独创建 Consumer 和密钥，方便独立吊销 |
| 控制调用频率 | `rate-limiting` | 按 IP、Consumer 还是其他维度计数，多个节点是否共享配额 |
| 浏览器跨域 | `cors` | 明确允许的来源、方法和请求头，检查 OPTIONS 预检是否通过 |
| 统一增删请求头 | `request-transformer` | 固定的请求头改写通常用此插件就够了 |
| 按已认证的用户组授权 | `acl` | 先完成身份认证，再配置用户组和允许或拒绝规则 |
| 采集监控指标 | `prometheus` | 规划指标采集端点的访问权限和标签数量 |

插件有两个步骤。先让 Kong 进程**加载插件代码**，然后通过 Admin API **创建插件实例**，指定生效范围和参数。`bundled` 已经包含本节的插件。以下三个请求分别查询已加载的插件名、某插件的配置结构、挂在演示路由上的实例。

```bash
curl -fsS "$ADMIN/plugins/enabled" | jq '.enabled_plugins | sort'
curl -fsS "$ADMIN/schemas/plugins/key-auth" | jq '.fields'
curl -fsS "$ADMIN/routes/demo-route/plugins" | jq '.data[] | {id,name,enabled}'
```

| 创建实例时使用的 POST 地址 | 生效范围 |
| --- | --- |
| `/plugins`，不指定关联对象 | 全局，请谨慎使用，可能影响已有接口 |
| `/services/demo-service/plugins` | 所有进入该服务的路由 |
| `/routes/demo-route/plugins` | 只影响 `demo-route`，适合第一次测试 |
| `/consumers/demo-client/plugins` | 针对已识别的调用方，要求该插件支持 Consumer 维度 |

同一个插件命中多个作用范围时，Kong 按作用范围优先级选择配置。例如只存在全局、Service 和 Route 三种同名配置时，匹配的 Route 配置优先，参数不会逐层合并。不同插件在同一阶段通常按 `PRIORITY` 从大到小执行，创建顺序不决定执行顺序。

### 3.2 用 key-auth 保护 /demo

`Consumer` 表示调用方，`Credential` 是它用于证明身份的凭据。一个 Consumer 可以有多个凭据，便于轮换。这里创建 `demo-client`，让 Kong 随机生成密钥并暂存在当前 Bash 变量里。只使用本地测试凭据，避免开启 `set -x` 或打印密钥。

```bash
curl -fsS -X PUT "$ADMIN/consumers/demo-client" \
  --data 'username=demo-client' | jq '{id,username}'

CREDENTIAL=$(curl -fsS -X POST "$ADMIN/consumers/demo-client/key-auth")
API_KEY=$(jq -er '.key' <<< "$CREDENTIAL")
CRED_ID=$(jq -er '.id' <<< "$CREDENTIAL")
unset CREDENTIAL

AUTH_ID=$(curl -fsS -X POST "$ADMIN/routes/demo-route/plugins" \
  -H 'Content-Type: application/json' \
  -d '{"name":"key-auth","config":{
    "key_names":["apikey"],"key_in_header":true,
    "key_in_query":false,"key_in_body":false,"hide_credentials":true
  }}' | jq -er '.id')
```

`key_names` 指定请求头名称。只允许从请求头取密钥，关闭查询参数和请求体取值，降低密钥进入 URL 日志的风险。`hide_credentials=true` 会在转发前去掉认证用的头。实际对外使用时还要启用 HTTPS。

Admin API 写入完成和代理端生效之间可能有几秒延迟。先不带密钥轮询，**确认输出 401 再继续**，避免把密钥发给还未受保护的回显服务。

```bash
for i in {1..15}; do
  code=$(curl -sS -o /dev/null -w '%{http_code}' "$PROXY/demo/")
  [ "$code" = 401 ] && break
  sleep 1
done
echo "无密钥请求返回 $code"
```

先试一个错误值，再用刚申请的密钥访问。

```bash
curl -sS -o /dev/null -w '%{http_code}\n' -H 'apikey: wrong' "$PROXY/demo/"
curl -si -H "apikey: $API_KEY" "$PROXY/demo/"
```

错误密钥返回 `401`。正确密钥返回 `200`，回显正文应出现 `X-Consumer-Username: demo-client`，不应出现 `Apikey` 请求头。这样既验证了身份，也验证了凭据没有转发给后端。

**重复操作时要注意**，`POST` 凭据会签发另一把密钥。相同作用范围重复 `POST` 同一插件通常会返回 `409`。此时用第 3.1 节查询实例 ID，使用 `PATCH /plugins/{id}` 修改。遇到失败可将 `curl -fsS` 暂时改成 `curl -si` 并移除后面的 `jq`，查看 HTTP 状态码和错误正文，注意隐藏凭据。

### 3.3 按 Consumer 每分钟限流 3 次

保留 `key-auth`。它会先识别调用方，`rate-limiting` 再按 `consumer` 计数。同一个 Consumer 的多把密钥共享这里的配额。

```bash
RATE_ID=$(curl -fsS -X POST "$ADMIN/routes/demo-route/plugins" \
  -H 'Content-Type: application/json' \
  -d '{"name":"rate-limiting","config":{
    "minute":3,"limit_by":"consumer","policy":"local"
  }}' | jq -er '.id')
```

等几秒后连续发四次请求，尽量在同一分钟内完成。

```bash
for i in 1 2 3 4; do
  curl -sS -o /dev/null -w "第 $i 次  HTTP %{http_code}\n" \
    -H "apikey: $API_KEY" "$PROXY/demo/"
done
```

新计数窗口内，预期依次得到 `200、200、200、429`。用 `curl -si -H "apikey: $API_KEY" "$PROXY/demo/"` 查看 `RateLimit-Remaining`、`Retry-After` 等响应头。若正好跨分钟，计数会重置。

| `config.policy` | 计数存放位置 | 如何选择 |
| --- | --- | --- |
| `local` | 当前 Kong 节点内存 | 本地测试开销小。多节点分别计数，重建节点可能重置计数 |
| `cluster` | Kong 数据库 | 适用于本文的传统数据库模式。多节点共享，数据库读写压力会上升 |
| `redis` | 额外的 Redis 服务 | 多节点共享计数，需要另行配置 Redis 地址、认证和可用性 |

### 3.4 修改、停用和删除插件

先把上限提高到 30，再保留配置并暂停限流。重新启用时把 `enabled=false` 改成 `enabled=true`。

```bash
curl -fsS -X PATCH "$ADMIN/plugins/$RATE_ID" \
  -H 'Content-Type: application/json' -d '{"config":{"minute":30}}' \
  | jq '{enabled,config}'

curl -fsS -X PATCH "$ADMIN/plugins/$RATE_ID" \
  --data 'enabled=false' | jq '{name,enabled}'
```

继续做 Lua 实验前，删除这个限流实例，避免旧计数干扰测试。预期返回 `204 No Content`。保留 `key-auth` 和终端中的 `API_KEY`。

```bash
curl -i -X DELETE "$ADMIN/plugins/${RATE_ID:?请先确认限流插件实例 ID}"
```

## 4. 从零编写 Lua 插件 project-guard

### 4.1 先把需求写成可验证的规则

假设一个接口接收多个项目的请求，网关需要检查 `X-Project` 是否在这条路由的允许列表里，通过后统一给后端附加 `X-Demo-Project`。下面会用这个例子演示如何校验插件配置、在转发前拒绝请求，以及在响应中添加头。

| 请求条件 | 预期结果 | 由谁处理 |
| --- | --- | --- |
| 缺少或用错 API Key | 401 | 前一节的 `key-auth` |
| 密钥正确，缺少 `X-Project` 或值为空 | 400 | 自定义插件 `access` |
| 密钥正确，项目为 `unknown` | 403 | 自定义插件 `access` |
| 密钥正确，项目为 `shop` | 200，上游收到 `X-Demo-Project: shop` | `access` 放行后调用上游 |
| 开启 `echo_project` 且校验通过 | 客户端响应头包含 `X-Accepted-Project: shop` | 自定义插件 `header_filter` |

**客户端可以自行填写 `X-Project`。** 此示例只校验允许的值，所有通过鉴权的 Consumer 都能选择列表里的项目。真实的项目授权还要把已认证的 Consumer 与其有权访问的项目关联，可先评估 `acl`，或用 `kong.client.get_consumer()` 获取身份后再按可信映射检查。

### 4.2 创建目录，理解 Kong 如何找到代码

```text
kong-demo/
├── .env
├── compose.yaml
└── plugins/
    └── project-guard/
        ├── schema.lua
        └── handler.lua
```

Kong 按模块名 `kong.plugins.project-guard.handler` 加载 Lua 代码。Compose 把 `./plugins` 挂载到 `/opt/custom/kong/plugins`，并把 `/opt/custom/?.lua;;` 加入 Lua 搜索路径。模块名中的点转换成目录分隔符后，最终找到 `/opt/custom/kong/plugins/project-guard/handler.lua`。结尾的 `;;` 保留默认搜索路径，内置模块仍然可用。

**目录名、`schema.lua` 中的 `name`、`KONG_PLUGINS` 中的名称和创建实例时提交的 `name` 必须一致。** 本例只使用 Kong 原有的插件配置表，无需自建业务表或运行新的数据库迁移。

### 4.3 编写 schema.lua，限制可以提交哪些配置

保存为 [plugins/project-guard/schema.lua](./kong-demo/plugins/project-guard/schema.lua)。

```lua
local typedefs = require "kong.db.schema.typedefs"

return {
  name = "project-guard",
  fields = {
    { consumer = typedefs.no_consumer },
    { protocols = typedefs.protocols_http },
    { config = {
        type = "record",
        fields = {
          { allowed_projects = {
              type = "array",
              required = true,
              len_min = 1,
              elements = {
                type = "string",
                len_min = 1,
                len_max = 32,
                match = "^[a-z0-9_-]+$",
              },
          } },
          { echo_project = { type = "boolean", default = false } },
        },
    } },
  },
}
```

- `typedefs.no_consumer` 禁止把这个插件直接挂到某个 Consumer 上。示例通过 Route 启用，仍然可以和认证插件一起使用。
- `typedefs.protocols_http` 指定 HTTP 系列协议。这里的请求头操作不适用于原始 TCP 流量。
- `config` 是一个 `record`。`allowed_projects` 必填且至少有一项。每项长度为 1 到 32 个字符，只允许小写字母、数字、下划线和短横线。`match` 使用 Lua 模式。
- `echo_project` 为布尔值，省略时默认 `false`。这让调试回显成为可选功能。

配置校验发生在管理端写入时。合法的参数会作为 `conf` 传给插件，处理每个请求时直接读取 `conf.allowed_projects` 即可。

### 4.4 编写 handler.lua，决定请求和响应如何处理

保存为 [plugins/project-guard/handler.lua](./kong-demo/plugins/project-guard/handler.lua)。

```lua
local ProjectGuard = {
  VERSION = "1.0.0",
  PRIORITY = 950,
}

function ProjectGuard:access(conf)
  local project = kong.request.get_header("X-Project")
  if not project or project == "" then
    return kong.response.exit(400, { message = "X-Project is required" })
  end

  for _, allowed in ipairs(conf.allowed_projects) do
    if project == allowed then
      -- 覆盖客户端可能伪造的同名头，上游只读取这个字段。
      kong.service.request.set_header("X-Demo-Project", allowed)
      kong.ctx.plugin.project = allowed
      return
    end
  end

  return kong.response.exit(403, { message = "project is not allowed" })
end

function ProjectGuard:header_filter(conf)
  local project = kong.ctx.plugin.project
  if conf.echo_project and project then
    kong.response.set_header("X-Accepted-Project", project)
  end
end

return ProjectGuard
```

Kong 提供的插件开发接口称为 PDK。读这段代码时，可以按一次请求的处理顺序看。

1. `VERSION` 标识代码版本。`PRIORITY=950` 指定执行优先级。Kong 3.9.3 中，`key-auth` 为 1250，`rate-limiting` 为 910。三者同时开启时，默认先认证，再检查项目，最后限流。若业务要求失败请求也占额度，要重新安排计数位置。
2. `access` 在转发给后端之前运行。`kong.request.get_header` 读取客户端请求。`return kong.response.exit(...)` 直接返回指定状态码和 JSON，当前请求不会到达后端。
3. 匹配成功后，`kong.service.request.set_header` 覆盖发往上游的同名头。上游读 `X-Demo-Project` 即可。原始 `X-Project` 仍会转发，如需删除可在成功分支调用 `kong.service.request.clear_header("X-Project")`。
4. `kong.ctx.plugin` 保存本次请求中此插件的数据，供下一阶段使用。不要把当前请求的项目名保存在模块级变量中，多个请求可能在同一个 worker 中交错执行。
5. `header_filter` 在响应头发给客户端之前执行。只有校验成功且开启回显时才写响应头。这里使用 `kong.response.set_header`，与第 3 步操作的方向不同。

其他常见阶段包括 `init_worker`（工作进程初始化）、`body_filter`（分块处理响应体，可能执行多次）和 `log`（请求结束后记录指标）。按需求实现对应函数即可。编写代码时先查 PDK 文档中各函数允许使用的阶段，避免在请求路径中执行阻塞式文件访问或无限等待的网络调用。

### 4.5 加载插件并检查配置规则

确认两个文件都已保存。首次添加时执行下面的命令。若 `.env` 已有 `KONG_PLUGINS`，请修改原行并保留其他已用插件，避免出现重复定义。

```bash
printf '\nKONG_PLUGINS=bundled,project-guard\n' >> .env
docker compose up -d --wait --force-recreate --no-deps kong

curl -fsS "$ADMIN/plugins/enabled" | jq '.enabled_plugins | contains(["project-guard"])'
curl -fsS "$ADMIN/schemas/plugins/project-guard" | jq '.fields'
```

第一条查询应返回 `true`。`bundled` 保留内置插件，缺少它会影响已配置的 `key-auth`。修改 `.env` 后需要重建容器，单纯 `restart` 仍沿用旧容器的环境变量。

先向校验接口故意提交一个空数组，确认 `schema.lua` 生效。此接口不会保存实例。

```bash
curl -si -X POST "$ADMIN/schemas/plugins/validate" \
  -H 'Content-Type: application/json' \
  -d '{"name":"project-guard","config":{"allowed_projects":[]}}'
```

预期返回 `400`，错误中包含 `config.allowed_projects: length must be at least 1`。这是**管理端配置错误**，与业务请求缺少头导致的 `400` 可以通过端口和响应正文区分。

### 4.6 给路由启用插件，验证三条分支

```bash
GUARD_ID=$(curl -fsS -X POST "$ADMIN/routes/demo-route/plugins" \
  -H 'Content-Type: application/json' \
  -d '{"name":"project-guard","config":{
    "allowed_projects":["shop","billing"],"echo_project":true
  }}' | jq -er '.id')
curl -fsS "$ADMIN/plugins/$GUARD_ID" | jq '{name,enabled,config}'
```

等几秒后，用第 3 节签发的密钥测试。最后一次请求故意携带伪造的 `X-Demo-Project`，用来验证覆盖逻辑。

```bash
curl -si -H "apikey: $API_KEY" "$PROXY/demo/"
curl -si -H "apikey: $API_KEY" -H 'X-Project: unknown' "$PROXY/demo/"
curl -si -H "apikey: $API_KEY" -H 'X-Project: shop' \
  -H 'X-Demo-Project: forged' "$PROXY/demo/orders"
```

前两次分别得到 `400` 和 `403`，正文包含 `X-Project is required` 和 `project is not allowed`。第三次返回 `200`，重点看响应头和回显正文中不同的字段。

```text
HTTP/1.1 200 OK
X-Accepted-Project: shop

GET /orders HTTP/1.1
X-Consumer-Username: demo-client
X-Demo-Project: shop
```

上面省略了无关字段。空行前是返回客户端的响应头，空行后是上游在响应正文中展示的请求信息。`X-Demo-Project` 的值应是 `shop`，不能是 `forged`。

### 4.7 修改配置、调试代码和卸载

**只改配置**时，用 `PATCH` 缩小允许范围并关闭回显，无需重启。生效后，`billing` 应返回 `403`，`shop` 仍返回 `200`，响应头中不再有 `X-Accepted-Project`。

```bash
curl -fsS -X PATCH "$ADMIN/plugins/$GUARD_ID" \
  -H 'Content-Type: application/json' \
  -d '{"config":{"allowed_projects":["shop"],"echo_project":false}}' \
  | jq '.config'
```

**只改 Lua 源码**时，挂载文件会更新，但工作进程可能仍缓存旧模块。在这个单节点实验中可以重启 Kong，短暂中断期间无法代理请求。等健康检查通过后重复第 4.6 节的请求测试，保留已有实例即可。

```bash
docker compose restart kong
docker compose ps
docker compose logs --tail 80 kong
```

调试时可以在 `access` 中加入 `kong.log.notice("project-guard access")` 确认是否命中。不要记录 API Key 或整个请求头。修改 `schema.lua` 时要确保旧配置仍能通过校验。多节点发布应先把同版本插件分发到所有节点，再创建实例。可将代码打进自定义镜像，确保重建后使用同一版本。

**卸载插件**时，先删除数据库中的实例。仅把 `enabled` 设为 `false` 仍会保留记录。

```bash
curl -si -X DELETE "$ADMIN/plugins/${GUARD_ID:?请先确认自定义插件实例 ID}"
curl -fsS "$ADMIN/plugins" | jq '{remaining:[.data[] | select(.name=="project-guard") | .id],next}'
```

在本实验中应看到删除返回 `204`，随后 `remaining` 为空数组且 `next` 为 `null`。若有多页，沿 `next` 查完所有页，确认没有其他实例依赖此插件。再把 `.env` 中的配置改回 `KONG_PLUGINS=bundled`，最后执行下面的命令。

```bash
docker compose up -d --wait --force-recreate --no-deps kong
```

此时只带正确的 API Key 就能再次访问 `/demo/`。若先移除代码导致 Kong 启动失败，先恢复代码和加载列表，启动后再按以上顺序处理。

## 5. 常见问题和清理

### 5.1 从哪里开始排查

```bash
docker compose ps -a
docker compose logs --tail 80 db kong
curl -sS "$ADMIN/status" | jq '.database'
curl -sS "$ADMIN/routes/demo-route" | jq '{name,paths,service}'
curl -sS "$ADMIN/routes/demo-route/plugins" | jq '.data[] | {id,name,enabled}'
```

| 现象 | 建议检查 |
| --- | --- |
| 启动时报 `address already in use` | 检查本机已有的 Kong 和其他容器是否占用 8000 或 8001。修改宿主机映射时同步调整 `ADMIN` 和 `PROXY`。 |
| `password authentication failed` | 确认连接的库、用户名和密码。旧卷不会重新应用 `POSTGRES_PASSWORD`，参照第 1.4 节改密，保留已有数据。 |
| `Database needs bootstrapping` | 确认迁移任务与网关的连接参数相同。新空库执行第 1.3 节，已有数据先检查项目名、卷和版本。 |
| `404 no Route matched` | 确认请求发到 8000、路径匹配 `/demo`。刚写入时等几秒再测。若返回上游自己的 404，检查 `strip_path`。 |
| `502` 或 `503` | 检查 `upstream` 容器状态、Service 的 `host` 和 `port`，查看 Kong 日志区分 DNS 失败和连接被拒绝。 |
| `401`、`403` 或 `429` | 依次检查密钥、项目允许列表和限流计数。返回 401 时，优先级更低的自定义校验还未执行。 |
| `plugin is enabled but not installed` | 核对插件名、挂载路径、文件权限与 `KONG_LUA_PACKAGE_PATH`。查看日志中首条 Lua 加载错误。 |
| `plugin is in use but not enabled` | 数据库中仍有实例。先恢复插件的源码和 `KONG_PLUGINS`，再按第 4.7 节卸载。 |

新开终端时，先回到 `kong-demo` 并重新设置第 1.3 节的两个地址变量。以下命令可找回路由上插件的 ID，凭据列表只显示 ID 和创建时间。若测试密钥已丢失，可单独重做第 3.2 节中的凭据签发步骤，再按 ID 吊销旧凭据。

```bash
curl -fsS "$ADMIN/routes/demo-route/plugins" | jq '.data[] | {id,name}'
curl -fsS "$ADMIN/consumers/demo-client/key-auth" | jq '.data[] | {id,created_at}'
```

### 5.2 清理本次实验

如果准备继续练习，执行 `docker compose stop` 即可。下面是**可选的删除操作**，只在确认这些对象都属于本次演示时执行。先吊销测试密钥，再删除路由、服务和调用方。删除路由会同时移除绑定在该路由上的插件实例。

```bash
curl -si -X DELETE "$ADMIN/consumers/demo-client/key-auth/${CRED_ID:?请先确认凭据 ID}"
curl -si -X DELETE "$ADMIN/routes/demo-route"
curl -si -X DELETE "$ADMIN/services/demo-service"
curl -si -X DELETE "$ADMIN/consumers/demo-client"
unset API_KEY CRED_ID AUTH_ID RATE_ID GUARD_ID
docker compose down
```

## 附录　在 Ubuntu 24.04 上通过 APT 安装 Kong

本节适合需要在宿主机上直接运行 Kong 的情况。使用 Ubuntu Noble 和 Kong 3.9 软件源，数据库也在本机。已完成 Compose 部署的读者可以跳过。

### A. 安装基础工具、PostgreSQL 和 Kong

```bash
sudo apt update

sudo apt install -y \
  curl \
  ca-certificates \
  gnupg \
  lsb-release jq postgresql

# 导入签名密钥，添加 Noble 软件源
curl -1sLf \
  "https://packages.konghq.com/public/gateway-39/gpg.B9DCD032B1696A89.key" \
  | gpg --dearmor \
  | sudo tee /usr/share/keyrings/kong-gateway-39-archive-keyring.gpg > /dev/null

curl -1sLf \
  "https://packages.konghq.com/public/gateway-39/config.deb.txt?distro=ubuntu&codename=noble&component=main" \
  | sudo tee /etc/apt/sources.list.d/kong-gateway-39.list > /dev/null

sudo apt update
apt-cache policy kong
```

先确认软件源中有目标版本，再按列表中的完整版本号安装。以下沿用 3.9.3。

```bash
sudo apt install -y kong=3.9.3
kong version
```

### B. 准备本机数据库和配置文件

以下创建角色和数据库的命令只需执行一次。`--pwprompt` 会要求输入并确认密码，后面填写到 `pg_password`。已有独立数据库时，可直接配置现有连接信息。

```bash
sudo systemctl enable --now postgresql
sudo -u postgres createuser --pwprompt kong
sudo -u postgres createdb --owner=kong kong
psql -h 127.0.0.1 -U kong -d kong -W -c 'SELECT current_database(), current_user;'

sudo cp -n /etc/kong/kong.conf.default /etc/kong/kong.conf
sudo chown root:kong /etc/kong/kong.conf
sudo chmod 640 /etc/kong/kong.conf
sudoedit /etc/kong/kong.conf
```

将下面的配置写入 `/etc/kong/kong.conf`，把密码占位符换成刚才设置的密码。宿主机的 `127.0.0.1` 可以访问本机 PostgreSQL。

```conf
database = postgres
pg_host = 127.0.0.1
pg_port = 5432
pg_user = kong
pg_password = REPLACE_WITH_DATABASE_PASSWORD
pg_database = kong

proxy_listen = 0.0.0.0:8000
admin_listen = 127.0.0.1:8001
log_level = notice
```

### C. 初始化、启动并检查端口

```bash
sudo kong check /etc/kong/kong.conf
# 仅全新的 Kong 数据库执行下一行
sudo kong migrations bootstrap
sudo kong start
sudo kong health
sudo ss -lntp | grep -E '8000|8001'
```

检查成功时能看到 `configuration at /etc/kong/kong.conf is valid`、`Kong started` 和 `Kong is healthy at /usr/local/kong`。如果提示 `ulimit` 只有 1024，可检查启动进程的文件描述符限制，按提示提高到至少 4096。按上面配置，业务端口监听 `0.0.0.0:8000`，管理端口应只监听 `127.0.0.1:8001`。

已有后端在本机 `9080` 端口运行时，保留原来的本地 Service 写法。随后执行第 2 节的 **Route** 创建命令，使用 `curl -i "$PROXY/demo/"` 测试。返回内容取决于你的后端。Compose 专用的服务名和挂载路径只适用于容器部署。

```bash
ADMIN=http://127.0.0.1:8001
PROXY=http://127.0.0.1:8000
curl -fsS -X PUT "$ADMIN/services/demo-service" \
  --data 'url=http://127.0.0.1:9080' | jq '{id,name,host,port}'
```

## 官方参考

- [安装方式](https://developer.konghq.com/gateway/install/) · [版本升级](https://developer.konghq.com/gateway/upgrade/)
- [插件作用范围和优先级](https://developer.konghq.com/gateway/entities/plugin/) · [Key Authentication](https://developer.konghq.com/plugins/key-auth/) · [Rate Limiting](https://developer.konghq.com/plugins/rate-limiting/)
- [编写 schema.lua](https://developer.konghq.com/custom-plugins/schema.lua/) · [编写 handler.lua](https://developer.konghq.com/custom-plugins/handler.lua/) · [Lua PDK 函数参考](https://developer.konghq.com/gateway/pdk/reference/)
