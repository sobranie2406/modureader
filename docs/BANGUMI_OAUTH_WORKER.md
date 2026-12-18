# 自建 Bangumi OAuth 令牌交换代理（Cloudflare Worker 示例，可选）

默读可以把 OAuth 的 `client_secret` 放在一个你自己部署的 HTTPS 令牌交换代理里，应用本身只内置公开的 `client_id`、回调地址和代理 URL。这样分发的构建里**不包含任何客户端密钥**。

## 工作方式

1. 应用打开 `https://bgm.tv/oauth/authorize`，用户授权后浏览器跳回 `modu://bangumi/callback?code=…&state=…`（或桌面回环地址）。
2. 应用把 `grant_type` / `code` / `state` / `redirect_uri` 以 JSON POST 到内置的 `BANGUMI_OAUTH_TOKEN_ENDPOINT`。
3. Worker 在服务端补上 `client_id`、`client_secret`，向 `https://bgm.tv/oauth/access_token` 发起 form 请求，把响应原样返回给应用。
4. 刷新令牌同理（`grant_type=refresh_token`）。令牌只保存在用户设备上，Worker 不落库、不记录。

应用要求代理地址必须是 `https://`，且请求不跟随重定向；`Content-Type: application/json`。

## Worker 代码（`src/index.js`）

```js
export default {
  async fetch(request, env) {
    if (request.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);
    let body;
    try { body = await request.json(); } catch { return json({ error: 'invalid_request' }, 400); }
    const grant = body.grant_type;
    const redirect = env.BGM_REDIRECT_URI;
    if (grant !== 'authorization_code' && grant !== 'refresh_token') {
      return json({ error: 'unsupported_grant_type' }, 400);
    }
    if (!redirect || body.redirect_uri !== redirect) {
      return json({ error: 'invalid_redirect' }, 400);
    }
    const form = new URLSearchParams();
    form.set('grant_type', grant);
    form.set('client_id', env.BGM_CLIENT_ID);
    form.set('client_secret', env.BGM_CLIENT_SECRET);
    form.set('redirect_uri', redirect);
    if (grant === 'authorization_code') {
      if (typeof body.code !== 'string' || !body.code) return json({ error: 'invalid_request' }, 400);
      form.set('code', body.code);
      if (typeof body.state === 'string' && body.state) form.set('state', body.state);
    } else {
      if (typeof body.refresh_token !== 'string' || !body.refresh_token) return json({ error: 'invalid_request' }, 400);
      form.set('refresh_token', body.refresh_token);
    }
    const upstream = await fetch('https://bgm.tv/oauth/access_token', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded',
        'Accept': 'application/json',
        'User-Agent': 'ModuReader-OAuth-Worker/1.0',
      },
      body: form.toString(),
    });
    const text = await upstream.text();
    return new Response(text, {
      status: upstream.status,
      headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' },
    });
  },
};

function json(value, status) {
  return new Response(JSON.stringify(value), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' },
  });
}
```

## `wrangler.toml` 示例

```toml
name = "modu-bangumi-oauth"
main = "src/index.js"
compatibility_date = "2026-01-01"
```

## 部署

```bash
wrangler secret put BGM_CLIENT_ID
wrangler secret put BGM_CLIENT_SECRET
wrangler secret put BGM_REDIRECT_URI   # 例如 modu://bangumi/callback，须与 bgm.tv 注册时一致
wrangler deploy
```

部署后得到 `https://modu-bangumi-oauth.<你的子域>.workers.dev`，把 `/oauth/token` 作为 `BANGUMI_OAUTH_TOKEN_ENDPOINT`。

## 构建时注入（应用内不含 secret）

```bash
flutter build windows --release --no-pub \
  --dart-define=BANGUMI_OAUTH_CLIENT_ID=你的client_id \
  --dart-define=BANGUMI_OAUTH_REDIRECT_URI=modu://bangumi/callback \
  --dart-define=BANGUMI_OAUTH_TOKEN_ENDPOINT=https://modu-bangumi-oauth.<你的子域>.workers.dev/oauth/token
```

- 只有在配置了 `BANGUMI_OAUTH_TOKEN_ENDPOINT`（且为合法 HTTPS 地址）时，设置页才显示 OAuth 登录区域；否则整块不显示，只保留个人访问令牌（PAT）。
- Worker 是公开可达的，但它只转发一次性的授权码或 refresh token 给 Bangumi，本身不存储令牌；如需限制滥用，可在自己的 Worker 里加来源校验或限流。
- 如果不想用代理，也可以继续用个人访问令牌（PAT），不需要部署任何东西。
