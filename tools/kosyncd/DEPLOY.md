# KosyncD 部署指南

KOReader 进度同步服务端。跑在 OpenWrt / NAS 上，Kindle 上的 KOReader 与
安卓、PC 上的默读通过同一个地址 + 同一个账号共用阅读进度。

不依赖官方服务器（`sync.koreader.rocks` 目前返回 522，源站不可用），
也不依赖电脑常开。

---

## 一、它是什么

一个纯 Python 标准库实现的 kosync 服务端，协议与 KOReader 自带的
kosync server 完全一致：

| 方法 | 路径 | 用途 |
| --- | --- | --- |
| POST | `/users/create` | 注册账号 |
| GET | `/users/auth` | 认证（`x-auth-user` / `x-auth-key`） |
| PUT | `/syncs/progress` | 上报进度 |
| GET | `/syncs/progress/{document}` | 拉取进度 |
| PUT | `/users/password` | 修改密码 |
| DELETE | `/users/me` | 注销账号并删除其进度 |
| GET | `/healthcheck` | 健康检查 |

`x-auth-key` 是 `md5(密码)`，由客户端本地计算，服务端不存明文。

存储用本地 SQLite（读写毫秒级），可选把快照异步备份到坚果云 WebDAV，
用于换机恢复。**服务不会上传书籍内容**，只记录阅读位置与百分比。

---

## 二、快速开始（OpenWrt）

### 1. 装依赖

```sh
opkg update
opkg install python3 python3-sqlite3 libsqlite3 curl
```

### 2. 拷文件

把 `kosyncd.py` 和 `deploy/` 目录传到路由器，例如 `/opt/kosyncd/`：

```sh
# 在电脑上
scp kosyncd.py root@192.168.15.1:/opt/kosyncd/
scp -r deploy root@192.168.15.1:/opt/kosyncd/
```

### 3. 安装

```sh
cd /opt/kosyncd
sh install.sh
```

脚本会：建目录 `/opt/kosyncd`、`/etc/kosyncd`、`/var/lib/kosyncd`；
生成 `/etc/kosyncd/config.json`；注册开机自启。

### 4. 改配置

```sh
vi /etc/kosyncd/config.json
```

至少改这两项：

```json
{
  "listen": {
    "host": "127.0.0.1",
    "port": 8788,
    "publicUrl": "https://你的域名"
  },
  "kosync": {
    "allowRegister": false
  }
}
```

- `allowRegister`：**注册完账号后改成 false**，否则任何人都能在你的服务上注册。
- `host` 保持 `127.0.0.1`（配合反代）；若要在局域网内直接用，改成 `0.0.0.0`。

### 5. 启动

```sh
/etc/init.d/kosyncd start
/etc/init.d/kosyncd enable     # 开机自启
logread -e kosyncd             # 看日志
```

### 6. 本机验证

```sh
curl http://127.0.0.1:8788/healthcheck
# 期望 {"state":"OK"}
```

---

## 三、快速开始（NAS / 通用 Linux）

```sh
# Debian / Ubuntu
apt install python3

# 安装
sudo sh install.sh
sudo systemctl start kosyncd
sudo systemctl enable kosyncd
sudo journalctl -u kosyncd -f
```

配置在 `/etc/kosyncd/config.json`，数据库默认在 `/var/lib/kosyncd/kosyncd.sqlite3`。

---

## 四、用域名 + HTTPS 对外提供（推荐）

Kindle 在家、默读在办公室这类跨网场景，必须走公网。**不要把 8788 端口
直接暴露到公网**（明文 HTTP，账号密钥会裸奔），正确做法是：

```
公网 :443 ──Caddy/nginx(自动 TLS)──> 127.0.0.1:8788 (KosyncD)
```

### 前提

1. 域名解析到你的公网 IP（或用 DDNS 动态更新）；
2. 路由器把 80 / 443 端口转发到这台机器；
3. 80 / 443 从公网可达（签发证书需要）。

### 方案 A：Caddy（推荐，证书全自动）

```sh
opkg install caddy
```

编辑 `/etc/caddy/Caddyfile`（参考 `deploy/Caddyfile.example`）：

```
kosync.你的域名.com {
	encode zstd gzip

	handle /users/* {
		reverse_proxy 127.0.0.1:8788
	}
	handle /syncs/* {
		reverse_proxy 127.0.0.1:8788
	}
	handle /healthcheck {
		reverse_proxy 127.0.0.1:8788
	}

	# 管理接口只允许内网
	@local remote_ip 192.168.0.0/16 10.0.0.0/8 172.16.0.0/12 127.0.0.1/8
	handle /api/* {
		@denied not remote_ip @local
		respond @denied 403
		reverse_proxy 127.0.0.1:8788
	}

	handle {
		respond "KosyncD is running. See /healthcheck." 200
	}
}
```

```sh
/etc/init.d/caddy enable && /etc/init.d/caddy start
```

Caddy 会自动申请并续期 Let's Encrypt 证书。

### 方案 B：nginx（已在用 nginx 时选它）

参考 `deploy/nginx.conf.example`，用 certbot 签证书：

```sh
certbot --nginx -d kosync.你的域名.com
nginx -t && nginx -s reload
```

### 验证

```sh
curl -H "Accept: application/vnd.koreader.v1+json" \
     https://kosync.你的域名.com/healthcheck
# 期望 {"state":"OK"}
```

---

## 五、在默读和 KOReader 里填什么

两边填**完全相同**的地址，用**同一组**用户名 / 密码。

### 默读（安卓 / PC）

设置 → 云端同步 → **KOReader / Kindle 进度同步**

| 字段 | 填写 |
| --- | --- |
| 同步服务器地址 | `https://kosync.你的域名.com` |
| 用户名 / 密码 | 先在一端点「注册」，另一端点「登录」 |
| 设备名称 | 默认 `Modu Android` / `Modu Windows` 即可 |
| 按文件名匹配书籍 | 默认关闭（用文件内容指纹，更准确） |

### KOReader（Kindle / Kobo）

工具 → 进度同步 → **自定义同步服务器**，填同一个地址，用同一账号登录。

「文档匹配方式」保持默认的**二进制**（与默读默认一致）。

> ⚠️ **必须是同一份文件**：内容指纹模式要求两端的书籍字节完全一致。
> 如果 Kindle 和电脑上的书是不同来源，用「按文件名匹配」。

---

## 六、坚果云备份（可选）

进度只存在路由器本机的 SQLite 里。加一层坚果云备份，换机时可恢复：

```json
{
  "webdav": {
    "enabled": true,
    "url": "https://dav.jianguoyun.com/dav",
    "username": "你的坚果云账号",
    "password": "你的应用密码",
    "root": "kosyncd",
    "backupInterval": 300
  }
}
```

备份在后台线程进行，不阻塞任何请求。手动触发：

```sh
curl -X POST http://127.0.0.1:8788/api/backup
```

从备份恢复（换机后）：

```sh
curl -X POST http://127.0.0.1:8788/api/restore
```

---

## 七、常见问题

**Q: 默读报「无法连接服务器 / 超时」**
- 域名不通：先在电脑上 `curl https://你的域名/healthcheck` 测；
- 端口没转发：检查路由器的 80/443 转发规则；
- 证书问题：KOReader 和默读都要求 https 证书有效，自签证书不行。

**Q: 注册返回 402「用户名已存在」**
正常，说明这个账号已存在 —— 改用「登录」。

**Q: 注册返回 402「本服务已关闭自助注册」**
`allowRegister` 是 false。先在一处改成 true 注册账号，再改回 false。

**Q: 两边进度不同步**
- 确认文档匹配方式两边一致；
- 确认是同一份文件（内容指纹模式）；
- 看服务端日志 `logread -e kosyncd`，确认有上报记录。

**Q: 进度位置不准（差一段）**
XPointer 与 EPUB CFI 的层级在复杂排版下可能差一层，百分比始终准确。

**Q: 能同时给多台设备用吗**
可以，但注意 kosync 的设计是**一个账号一份进度**。
多台设备用同一账号会互相覆盖进度；想分别记录需要多个账号。

---

## 八、自测

```sh
python3 tests/test_kosyncd.py    # 协议与存储层，50 项
python3 tests/test_e2e_sync.py   # KOReader ⇄ 默读 端到端，16 项
```

端到端测试会复刻 KOReader 的 partialMD5 采样算法，验证两端算出同一个
document 键，从而命中同一条进度记录。
