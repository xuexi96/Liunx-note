# 本地服务器直接申请证书
使用 DNS-01 验证
安装
```bash
sudo apt update
sudo apt install certbot -y
```

## 1、执行申请命令
```bash
sudo certbot certonly \
  --manual \
  --preferred-challenges dns \
  -d ffgy.top \
  -d "*.ffgy.top"
```
`-d` 是要申请的域名

## 2、添加 DNS TXT 记录
执行后，Certbot 会提示类似
```text
Please deploy a DNS TXT record under the name:

_acme-challenge.ffgy.top

with the following value:

XXXXXXXXXXXXXXXXXXXXXXXXXXXX
```
进入域名 DNS 管理平台，添加记录：

|配置项	|内容|
| --- | ---|
|记录类型|	TXT|
|记录名称|	_acme-challenge|
|记录内容|	Certbot 提供的字符串|
|TTL	|自动或最小值|

## 3检查 DNS 记录
另外打开一个终端执行
```bash
dig @1.1.1.1 _acme-challenge.ffgy.top TXT +short
```
确认返回的内容与 Certbot 提供的一致，再回到原来的终端按回车。

如果要求添加第二条 TXT 记录，继续添加，不要删除第一条。

## 4、获取证书
申请成功后，证书保存在本地服务器
```text
/etc/letsencrypt/live/ffgy.top/
├── cert.pem
├── chain.pem
├── fullchain.pem
└── privkey.pem
```

## 5、将证书部署到服务器
```text
      ssl_certificate     fullchain.pem;
      ssl_certificate_key privkey.pem;
```