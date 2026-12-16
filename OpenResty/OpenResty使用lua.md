# OpenResty 使用 Lua

## OpenResty 的工作原理

## 直接在 nginx.conf 中使用 Lua
OpenResty 安装目录为
```bash
/usr/local/openresty/
```
编辑配置文件
```bash
vim /usr/local/openresty/nginx/conf/nginx.conf
```

完整示例
```conf
worker_processes auto;

events {
    worker_connections 1024;
}

http {
    server {
        listen 8080;

        location /hello {
            default_type text/plain;

            content_by_lua_block {
                local name = "OpenResty"
                ngx.say("Hello, " .. name)
            }
        }
    }
}
```
检查配置并重新加载
```bash
openresty -t
openresty -s reload
```

测试
```bash
curl http://127.0.0.1:8080/hello
```

返回
```text
Hello, OpenResty
```

## 使用独立的 Lua 文件
实际项目中，不建议将大量 Lua 代码直接写在 nginx.conf 中
```bash
mkdir -p /usr/local/openresty/nginx/lua
```

建议目录结构
```text
/usr/local/openresty/nginx/
├── conf/
│   └── nginx.conf
├── logs/
└── lua/
    ├── hello.lua
    ├── auth.lua
    ├── router.lua
    └── modules/
        ├── docker.lua
        └── redis.lua
```

编写 Lua 文件
```bash
vim /usr/local/openresty/nginx/lua/hello.lua
```

```lua
local args = ngx.req.get_uri_args()

local name = args.name or "World"

ngx.say("Hello, " .. name)
```

配置 nginx.conf
```conf
http {
    lua_package_path "/usr/local/openresty/nginx/lua/?.lua;;";

    server {
        listen 8080;

        location /hello {
            default_type text/plain;

            content_by_lua_file /usr/local/openresty/nginx/lua/hello.lua;
        }
    }
}
```
测试
```bash
curl "http://127.0.0.1:8080/hello?name=ffgy"
```
返回
```text
Hello, ffgy
```

## OpenResty 常用 Lua 指令
|指令	|执行阶段	|主要用途|
| --- | --- | ---|
|init_by_lua_block	|配置加载	|初始化模块、配置|
|init_worker_by_lua_block	|Worker 启动	|初始化定时任务|
|set_by_lua_block	|Rewrite	|设置| Nginx 变量|
|rewrite_by_lua_block	|Rewrite|	URL 重写|
|access_by_lua_block	|Access	|认证、权限校验|
|content_by_lua_block	|Content	|业务逻辑、生成响应|
|balancer_by_lua_block	|上游服务器选择	|动态负载均衡|
|header_filter_by_lua_block	|响应头过滤	|修改响应头|
|body_filter_by_lua_block	|响应体过滤	|修改响应内容|
|log_by_lua_block	|Log	|日志记录|

这些指令也有对应的 _file 形式，可以加载外部 Lua 文件。


常用 Lua API
OpenResty 提供了大量 ngx API，用来操作 HTTP 请求和 Nginx。
|API	|作用|
| --- | --- |
|ngx.say()	|输出响应内容并换行|
|ngx.print()	|输出响应内容|
|ngx.exit()	|结束当前请求|
|ngx.status	|设置 HTTP 状态码|
|ngx.var	|读取或设置 Nginx 变量|
|ngx.header	|设置响应头|
|ngx.req.get_headers()	|获取请求头|
|ngx.req.get_method()	|获取请求方法|
|ngx.req.get_uri_args()	|获取 URL 参数|
|ngx.req.read_body()	|读取请求体|
|ngx.req.get_body_data()	|获取内存中保存的请求体|
|ngx.log()	|写入日志|
|ngx.shared	|访问共享内存|
|ngx.location.capture()	|发起 Nginx 内部子请求|
|ngx.sleep()|	非阻塞等待|


### 获取 HTTP 请求信息并返回 JSON
```lua
local cjson = require "cjson"

local data = {
    method = ngx.req.get_method(),
    uri = ngx.var.uri,
    remote_addr = ngx.var.remote_addr,
    args = ngx.req.get_uri_args(),
    headers = ngx.req.get_headers()
}

ngx.header["Content-Type"] = "application/json"

ngx.say(cjson.encode(data))
```

### 使用 Lua 进行身份校验
```conf
location /api/ {
    access_by_lua_block {
        local headers = ngx.req.get_headers()
        local token = headers["Authorization"]

        if token ~= "Bearer test-token" then
            ngx.status = 401
            ngx.say("Unauthorized")
            return ngx.exit(401)
        end
    }

    proxy_pass http://127.0.0.1:8000;
}
```

执行流程
![openresty的身份校验流程.svg](image/openresty的身份校验流程.svg)


### 使用 Lua 动态设置反向代理
```conf
location /agent/ {
    set $backend "";

    access_by_lua_block {
        local headers = ngx.req.get_headers()
        local user_id = headers["X-User-ID"]

        local users = {
            ["user001"] = "172.26.0.2:9080",
            ["user002"] = "172.28.0.3:9080"
        }

        local backend = users[user_id]

        if not backend then
            return ngx.exit(404)
        end

        ngx.var.backend = backend
    }

    proxy_buffering off;
    proxy_http_version 1.1;
    proxy_pass http://$backend;
}
```

测试
```bash
curl -H "X-User-ID: user001" http://127.0.0.1:8080/agent/
```

请求将转发到
```bash
http://172.26.0.2:9080/agent/
```

## OpenResty 常用 Lua 扩展库
|扩展库	|作用|
| --- | --- |
|lua-resty-http	|发送 HTTP 请求|
|lua-resty-redis	|操作 Redis|
|lua-resty-mysql	|操作 MySQL|
|lua-resty-lock	|共享内存锁|
|lua-resty-jwt	|JWT 认证|
|lua-cjson	|JSON 编解码|
|lua-resty-websocket	|WebSocket 通信|
|lua-resty-lrucache	|Worker 进程内缓存|

例如安装 HTTP 请求库：
```bash
opm get ledgetech/lua-resty-http
```

Lua 中引用：
```conf
local http = require "resty.http"

local httpc = http.new()

httpc:set_timeout(5000)

local res, err = httpc:request_uri(
    "http://192.168.2.204:8000/api/docker_status",
    {
        method = "GET"
    }
)

if not res then
    ngx.log(ngx.ERR, err)
    return ngx.exit(502)
end

ngx.status = res.status
ngx.print(res.body)

```