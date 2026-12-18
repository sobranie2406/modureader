# 自建 Bangumi 反向代理示例（可选）

应用不内置任何镜像或公共代理。如果你有自己可控的服务器，可以按下面的方式部署一个只做转发的 HTTPS 反向代理，再在“设置 → 外观 → 关联 Bangumi → 自定义反向代理”里填写三个基础地址。

## 填写的地址（以 `https://relay.example.com` 为例）

| 字段 | 示例值 |
| --- | --- |
| API 基础地址 | `https://relay.example.com/bgm-api` |
| 短评基础地址 | `https://relay.example.com/bgm-next` |
| 封面基础地址 | `https://relay.example.com/bgm-img` |

留空任何一项即继续使用官方地址。必须为域名配置有效 TLS 证书；应用只接受 HTTPS，不跟随重定向。

## Nginx 示例

```nginx
server {
    listen 443 ssl http2;
    server_name relay.example.com;

    ssl_certificate     /etc/letsencrypt/live/relay.example.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/relay.example.com/privkey.pem;

    # 公开资料与个人收藏（个人收藏请求会携带 Authorization）
    location /bgm-api/ {
        proxy_pass https://api.bgm.tv/;
        proxy_set_header Host api.bgm.tv;
        proxy_ssl_server_name on;
        proxy_ssl_name api.bgm.tv;
        proxy_redirect off;
        proxy_read_timeout 25s;
        client_max_body_size 2m;
        # 不要为个人接口配置共享缓存；也不要把 Authorization 写进日志。
    }

    # 公开短评
    location /bgm-next/ {
        proxy_pass https://next.bgm.tv/;
        proxy_set_header Host next.bgm.tv;
        proxy_ssl_server_name on;
        proxy_ssl_name next.bgm.tv;
        proxy_redirect off;
        proxy_read_timeout 25s;
    }

    # 公开封面
    location /bgm-img/ {
        proxy_pass https://lain.bgm.tv/;
        proxy_set_header Host lain.bgm.tv;
        proxy_ssl_server_name on;
        proxy_ssl_name lain.bgm.tv;
        proxy_redirect off;
        proxy_read_timeout 25s;
        proxy_buffering on;
    }
}
```

注意：

- 应用配置的自定义 API 地址默认也会用于读取“我的收藏”。如果你把 API 基础地址指向自己的服务器，个人访问令牌会经过该服务器，保存设置和应用保存令牌时都会再次确认。请只使用自己控制并信任的服务器，且不要记录 `Authorization` 请求头。
- 公开短评与公开资料请求不带任何凭据。若你希望进一步隔离，可以把 API 基础地址留空、只自定义短评和封面地址。
- 应用会把封面缓存为官方规范地址，下载时再按封面基础地址拼接路径；代理只需要按上表转发对应路径。
- 自定义地址只保存在当前设备，不进入设置备份、全局设置导出或书籍 sidecar 同步；在不同设备上需要分别填写。
- 自建服务器的可用性、证书续期、带宽与当地法规由部署者自行负责。应用不会在代理不可用时自动切换到任何第三方镜像。

## Cloudflare Worker 示例（备选）

如果不想维护 VPS，也可以用自己账号下的 Worker 做同样的转发（Worker 的实际可达性取决于你的网络环境）。

```js
export default {
  async fetch(request) {
    const url = new URL(request.url);
    const routes = [
      ['/bgm-api/', 'https://api.bgm.tv/'],
      ['/bgm-next/', 'https://next.bgm.tv/'],
      ['/bgm-img/', 'https://lain.bgm.tv/'],
    ];
    for (const [prefix, upstream] of routes) {
      if (!url.pathname.startsWith(prefix)) continue;
      const target = new URL(url.pathname.slice(prefix.length) + url.search, upstream);
      const headers = new Headers(request.headers);
      headers.set('Host', new URL(upstream).host);
      return fetch(new Request(target, {
        method: request.method,
        headers,
        body: request.body,
        redirect: 'manual',
      }));
    }
    return new Response('Not Found', { status: 404 });
  },
};
```

示例仅用于说明转发路径，不构成托管服务或可用性承诺；请按需自行增加限流与缓存策略，且不要缓存携带个人令牌的响应。

OAuth 的授权页、换取/刷新令牌始终直接访问官方 https://bgm.tv，不经过这里配置的 API/短评/封面代理；代理只需要转发 `/v0/...`、`/p1/...` 与封面路径。编辑收藏、同步进度等写请求同样会经过自定义 API 地址，携带的访问令牌会到达该服务器，因此只应把 API 地址指向你信任的自托管代理。
