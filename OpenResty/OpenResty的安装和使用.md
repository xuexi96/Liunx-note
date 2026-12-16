# 安装

[OpenResty® Linux Packages](https://link.zhihu.com/?target=https%3A//openresty.org/en/linux-packages.html)

Ubuntu 24安装

如果安装了nginx 下停止nginx
```bash
sudo systemctl disable nginx
sudo systemctl stop nginx

```
安装依赖
```bash
sudo apt-get -y install --no-install-recommends wget gnupg ca-certificates lsb-release
```
设置gpg
```bash
wget -O - https://openresty.org/package/pubkey.gpg | sudo gpg --dearmor -o /usr/share/keyrings/openresty.gpg
```

```bash
echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/openresty.gpg] http://openresty.org/package/ubuntu $(lsb_release -sc) main" | sudo tee /etc/apt/sources.list.d/openresty.list > /dev/null
```


更新
```bash
sudo apt-get update
```
下载
```bash
sudo apt-get -y install openresty
```
启动
```bash
systemctl start openresty
```
设置开机启动
```bash
systemctl enable openresty
```

配置文件
```bash
/etc/openresty/nginx.conf
```
默认的网页目录
```text
/usr/local/openresty/nginx/html
```
设置证书
```conf
http {
   server {
	# 端口
        listen  80;
		
	# 域名
        server_name  ffgy.net;
		
        # 当访问80端口时重定向到443端口
	return 301 https://$host$request_uri; 
    }

    server {
	# 端口
        listen 443 ssl http2;
		
         # 域名
        server_name ffgy.net;
		
	# cloudflare 申请的证书
	ssl_certificate     /etc/ssl/ffgy.net/ffgy.net.pem; 
		
	# cloudflare 申请的key
        ssl_certificate_key /etc/ssl/ffgy.net/ffgy.net.key; 
		
        ssl_protocols       TLSv1.2 TLSv1.3;
        ssl_ciphers         ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384;
        ssl_prefer_server_ciphers on; 



	location / {
            root   html;
            index  index.html index.htm;
    	}

     # ws 反向代理
        location /ray {
        proxy_redirect off;
        proxy_pass http://127.0.0.1:10000;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_read_timeout 300s;
        proxy_send_timeout 300s;
     }

    location /api/ {
    	proxy_pass http://127.0.0.1:9700/;
	proxy_set_header   Host              $host;
        proxy_set_header   X-Real-IP         $remote_addr;
        proxy_set_header   X-Forwarded-For   $proxy_add_x_forwarded_for;
        proxy_set_header   X-Forwarded-Proto $scheme;
    
    }


    }

}

```