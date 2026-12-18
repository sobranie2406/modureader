# Bangumi 书籍资料关联

入口：设置 → 外观 → 书籍资料 → 关联 Bangumi。默认关闭，开关、凭据与自定义反向代理地址只保留在本机，不随全局设置导出或同步。公开资料、公开短评与公开书评只读、不需要账号；可选登录 Bangumi（OAuth）或填写个人访问令牌（PAT），读取并修改自己的收藏状态、评分、短评与阅读进度，并可浏览“我的 Bangumi 收藏”。高级用户可选填自己部署的反向代理地址。

## 使用

- 书籍详情 → Bangumi 外部资料卡片 → 关联 Bangumi，按书名与作者（或修改后的关键词）搜索。只搜索并展示书籍类条目（v0 的 type 1），请求同时声明 nsfw=false；动画、角色等非书籍结果不会出现。
- 选择候选后再次读取完整条目，显示书名、原名、作者、出版社、译者、ISBN、出版时间、页数、定价，缺失项明确显示“未提供，请自行核对”；核对版本后明确确认才绑定。
- 卡片优先读取本机缓存。启用后，打开已关联的书籍详情会加载封面，如果已登录或设置了令牌，还会查询个人收藏。可手动刷新资料、更换关联或解除关联。失败保留旧缓存并显示脱敏提示；关闭开关或更换关联后的迟到响应不写入缓存。
- 原生面板展示封面、书名/原名/作者、Bangumi 评分（0–10 原始分值，不换算为百分比）、排名、评分人数、1–10 分评分分布、标签、简介与出版信息；宽屏左右排，窄屏和大字号上下排，沿用书籍详情的标题与作者字体。
- 封面和简介分别预览、确认后采用。只更新本地书籍的封面与简介字段（沿用已有外部资料采用流程及同步上传），不覆盖本机的个人评分、书评、阅读进度、轮次或笔记。
- **公开短评/吐槽**：卡片底部有可展开的“公开短评”区。展开时才请求第一页（每页 20 条，最多 50 条），显示昵称、可选评分、日期与短评正文；有更多时显示“加载更多短评”，追加到已缓存 section，直到服务端 `total` 或缓存上限；也可“刷新短评”从第一页替换。可在已加载的短评中按评分筛选（全部/有评分/8 分及以上）或按评分排序。短评只保留文本白名单字段（id、昵称、短评、评分、更新时间），不保存头像地址、签名等。
- **我的收藏（可选）**：登录 Bangumi 或填入 PAT 后，绑定条目的卡片自动读取一次并显示“我的状态”（想看/看过/在看/搁置/抛弃）、“我的评分”（0–10 或未评分）、“我的短评”与阅读进度（章节/册数）。未收藏显示“尚未收藏此条目”；令牌无效或过期显示脱敏错误。凭据变更或清除后会重新读取或隐藏该区域。此状态只保存在内存中，不写入公开缓存、sidecar 或设置备份。
- **编辑我的收藏（写操作，需登录）**：卡片上的“加入我的收藏/编辑我的收藏”打开原生编辑框，可设置状态、评分（0–10，未评分即 0）、短评（≤2000 字）、仅自己可见，以及按总话数/总册数填写的章节/册数进度；“按本地阅读进度填入”只是把本地百分比换算后填进输入框。点“保存到 Bangumi”后还会弹出确认摘要（逐条列出将写入的改动），确认后才发送；请求成功后重新从服务器读取收藏状态，失败则保留原状态并显示脱敏错误。页面不提供删除收藏的入口（Bangumi v0 接口未公开取消收藏）。
- **同步阅读进度**：当 Bangumi 条目提供了总话数或总册数、且本地阅读进度大于 0 时，卡片提供“同步阅读进度”，把本地百分比按四舍五入换算为第几话/第几册，经确认后写入 Bangumi 的 `ep_status`/`vol_status`；这是估算值，确认框会明确写出即将写入的数字。
- **章节标记（需登录）**：卡片上的“章节标记”区展开后读取该条目的章节列表（第 100 话为上限，展示前 50 话），每话可单独标记为“看过/想看/抛弃”，也可一次把当前列出的章节全部标记为看过。写入走 `PUT /v0/users/-/collections/-/episodes/{episode_id}` 与 `PATCH /v0/users/-/collections/{subject_id}/episodes`；每次写入后重新读取服务器状态，失败则保留原状态并提示“原有状态未改变”。条目尚未加入收藏时该区域会提示先收藏（Bangumi 不接受未收藏条目的章节状态）。章节状态只存在 Bangumi 账号中，不写入本机缓存或同步。
- **长篇书评**：卡片底部可展开“长篇书评”，按页读取 next 接口的公开书评摘要（每页 10 条，最多 20 条），点“阅读全文”时再按需加载对应博客正文（最多 60,000 字）。书评只在内存中展示，不写入 sidecar 缓存，也不随书同步。
- **关联条目、制作人员与章节**：卡片底部可展开该区域，按需读取公开的关联条目、角色、制作人员与章节列表；关联条目可点击打开 bgm.tv 对应页面。仅在展开时联网，不缓存、不参与同步。
- **自定义反向代理（高级，可选）**：在设置页“自定义反向代理”中可分别填写 API、短评、封面基础地址（例如 `https://relay.example.com/bgm-api`），留空即使用官方地址。软件不内置任何镜像、公共代理或镜像列表，不自动测速或切换；只使用用户在本机明确填写的地址。保存自定义 API 地址时需要再次确认（因为个人访问令牌或 OAuth 访问令牌会经过该服务器），在已有自定义 API 地址时保存令牌也会确认。可一键“恢复官方地址”。书籍卡片会显示当前使用的自定义主机。
- **OAuth 登录（可选，需在编译期配置令牌交换代理）**：OAuth 不再在设置页填写任何应用配置。构建时通过 `--dart-define` 注入 `BANGUMI_OAUTH_CLIENT_ID`、`BANGUMI_OAUTH_REDIRECT_URI` 与 `BANGUMI_OAUTH_TOKEN_ENDPOINT`（指向你自己部署的 HTTPS 令牌交换代理，例如 Cloudflare Worker，见 [BANGUMI_OAUTH_WORKER.md](BANGUMI_OAUTH_WORKER.md)）。`client_secret` 只保存在代理服务端，应用内不含任何密钥。**只有在构建中配置了令牌交换代理（合法 HTTPS 地址）时，设置页才显示 OAuth 区块**；未配置时整块隐藏，仅保留个人访问令牌（PAT）路径。配置后设置页只显示「使用 Bangumi 登录 / 退出 OAuth 登录」与手动粘贴授权码的兜底输入框。授权前 state 存储在本机偏好并跨重启保留，冷启动回调同样校验；桌面回环回调与 `modu://bangumi/callback` 深链均支持（Android 已注册 intent-filter，iOS/macOS 已注册 `modu` scheme，Windows 运行器会把该链接转发给已开实例）。令牌交换请求发往内置的代理地址，由代理补上 `client_id`/`client_secret` 后只访问 `https://bgm.tv/oauth/access_token`；旧版本本机偏好里的 OAuth 配置仅作为回退读取。登录成功后卡片与“我的收藏”使用 OAuth 访问令牌，到期前用 refresh token 自动续期。保存 PAT 会退出 OAuth 登录（使 PAT 生效），“退出 OAuth 登录”会清除 OAuth 令牌。
- **检查凭据**：设置页“检查凭据”会调用 `GET /v0/me` 并显示当前凭据对应的昵称与用户名，失败时给出脱敏提示。
- **我的 Bangumi 收藏**：设置页按钮打开独立页面，按状态筛选（全部/想看/看过/在看/搁置/抛弃）并分页加载当前账号收藏的书籍，显示状态、评分、话/卷进度、更新日期与短评摘要；点击条目打开 bgm.tv 页面。列表只存在于内存中，不落盘、不参与同步。
- “在 Bangumi 查看条目”打开固定的官方页面 https://bgm.tv/subject/<id>，其中 id 来自已绑定的数字条目编号。

## 数据与网络边界

- 默认公开资料请求发往官方 https://api.bgm.tv：POST /v0/search/subjects、GET /v0/subjects/{id}，以及关联资料所需的 GET /v0/subjects/{id}/subjects、/characters、/persons、GET /v0/episodes?subject_id=…；公开短评发往 https://next.bgm.tv/p1/subjects/{id}/comments?limit=20&offset=0，公开书评摘要发往 https://next.bgm.tv/p1/subjects/{id}/reviews（limit 最大 20），正文发往 https://next.bgm.tv/p1/blogs/{entryId}。offset 均为 0 起的行偏移，`total` 为总条数而非页数。封面只接受并下载 https://lain.bgm.tv 或 *.bgm.tv 的 HTTPS 链接，不携带认证信息。配置自定义基础地址后，对应路径前缀保留（如 API 请求发往 `https://relay.example.com/bgm-api/v0/...`）。
- 自定义地址必须是 `https://host[:port][/path]`：拒绝 HTTP、URL 中的用户名密码、查询参数、片段、空白、反斜杠与 `.`/`..` 路径段；不跟随重定向。合法性不明的本机配置回退官方地址，绝不回退到第三方镜像。自定义地址仅允许 HTTPS 主机作为额外封面来源，其他封面域名仍然拒绝。封面缓存中保存官方规范 URL，下载时才按当前封面基础地址改写，因此切换或恢复地址不会使已有缓存失效。
- 个人请求的路由矩阵经过真实账号实测，两条路径各管一段：**读收藏**用 `GET /v0/users/{username}/collections/{subject_id}`（先 `GET /v0/me` 取用户名；`-` 简写对这条 GET 恒 404，正文 user doesn't exist，即使已收藏）；**写收藏**用 `PATCH /v0/users/-/collections/{subject_id}`（首次收藏用 `POST`；显式用户名路径对 PATCH 恒 404）；**章节状态**三条路由（`GET /v0/users/-/collections/{subject_id}/episodes`、`PUT /v0/users/-/collections/-/episodes/{episode_id}`、`PATCH /v0/users/-/collections/{subject_id}/episodes`）只接受 `-` 简写（用户名路径返回 400）。请求体只含白名单字段 type/rate/comment/private/ep_status/vol_status/tags，本地校验取值范围；我的收藏列表 `GET /v0/users/{username}/collections`（`subject_type=1`，可带 `type`）。写请求的 `Content-Type` 必须**精确为 `application/json`**，带 `; charset=utf-8` 会被 415 Unsupported Media Type 拒绝；写接口成功时首次 `POST` 返回 `202 Accepted`（空响应体），更新已有收藏的 `PATCH` 返回 `204 No Content`，两种都按成功处理。这些请求只在请求头附带 `Authorization: Bearer <凭据>`；404 视为未收藏，401/403 归一为凭据无效。凭据不进入 URL、日志、异常文本、缓存或同步快照；默认只发送到 api.bgm.tv，指向自定义 API 地址或在该状态下保存令牌都必须经过用户再次确认。短评、书评、关联资料与公开资料请求不带任何凭据。
- 写操作包括“编辑我的收藏”“同步阅读进度”与“章节标记”，均须用户再次确认后才发送；读接口的 400 与写接口的 400 分别映射为 `invalidQuery`/`invalidRequest`，不把服务器正文透出。
- OAuth 只访问 `https://bgm.tv/oauth/authorize` 与 `https://bgm.tv/oauth/access_token`（form 编码，grant_type=authorization_code / refresh_token），回调服务器只监听回环地址并校验 state；客户端密钥与令牌保存在系统安全存储（不可用时退回本机应用偏好），都不进入设置导出、导入、同步或公开缓存。
- User-Agent 标识为 ModuReader/<版本> (https://github.com/sobranie2406/modureader)。拒绝重定向、限制响应大小（搜索与我的收藏 2 MiB、详情与收藏 1 MiB、短评与书评列表 1 MiB、书评正文 2 MiB、封面 5 MiB）与 20 秒超时；错误只暴露稳定错误码，不带响应正文或请求头。遇到 429 提示稍后重试，不做无限重试或批量爬取。
- 原生客户端使用应用 HTTP 客户端，因此“设置 → 高级 → 网络 → HTTP 代理”的代理设置适用于 Bangumi 请求；插件网络层强制直连的限制不适用于此原生模块。
- 不会上传本地正文、笔记或本地书评，也不会自动修改 Bangumi 收藏；只有用户在确认框中确认后才会写入状态/评分/短评/进度。凭据保存在系统安全存储（Windows 凭据管理器/DPAPI、macOS Keychain、Android Keystore、Linux libsecret 等；不可用时退回本机应用偏好），不进入公开缓存或同步；公用设备建议用完即清除。

## 缓存与同步

- 关联与公开缓存是独立 sidecar：modu/bangumi-metadata-v1/<原书 MD5>/，本地缓存在应用支持目录的 bangumi-metadata 下；按本地书籍标识分文件，与微信读书缓存互不覆盖。
- 关联带独立代号：首次绑定、更换条目、解除关联都会生成新代号，旧代号的迟到响应和旧缓存不会被合并。解除关联保留墓碑并清理本机分区，确保同步到其他设备；重新关联会清空旧条目的短评 section。
- 缓存包含 `info` 与 `comments` 两个独立 section，各自带 stamp；同代号的并发更新按 section 合并。短评缓存最多 200 条、单条最多 400 字，达到上限后不再提示加载更多；每页累积时按 id 去重、保持服务端顺序。写入时校验当前关联代号，迟到的旧页不会污染新关联。
- 公开缓存随原书同步：正常同步、下载原书后以及释放原书前处理。只要书仍在书库且以原书 MD5 标识，即使本机暂未保存原文件也可同步公开资料与短评；已删除书籍不参与，私密书籍由现有隐私检查排除，不发起同步请求。
- 不可变快照以 SHA-256 命名并在上传后读回校验，再回收已合并输入；失败保留待重试发布。快照只包含白名单公开字段（info 与 comments），不包含凭据、个人收藏状态、个人评分/短评、阅读进度、书评、关联资料、本地位置或笔记。

## 核验

- 2026-12-15 通过本机系统代理（127.0.0.1:7890）实测：GET https://next.bgm.tv/p1/subjects/9585/comments?limit=3&offset=0 返回 HTTP 200，JSON 为 `{data: [...], total: 267}`，含 id/user/rate/comment/updatedAt；limit=20/50/100 可用，offset 分页有效，错误 limit=0 返回 400，不存在的条返回 404。GET https://api.bgm.tv/v0/users/-/collections/9585 不带凭据返回 404，带无效凭据返回 401（错误正文含未经验证字段，客户端只暴露错误码）。公开搜索/详情/封面接口此前已实测通过。
- 2026-12-15 已在 Windows 桌面使用真实 Bangumi 个人访问令牌验证：卡片成功读取并显示个人收藏状态、评分与短评。
- 2026-12-16 通过本机系统代理实测（公开只读接口）：GET /v0/users/sai/collections?subject_type=1 返回 `{data,total,limit,offset}`；GET /v0/subjects/9585/subjects、/persons 返回数组（/characters 对书籍为空数组）；GET /v0/episodes?subject_id=9585&type=0 返回 `{data:[],total:0}`；GET /v0/subjects/9585 不含取消收藏等写接口的替代。next 书评：`GET https://next.bgm.tv/p1/subjects/9585/reviews?limit=20&offset=0` 返回 `{data,total}`（limit 25 返回 400）；`GET https://next.bgm.tv/p1/blogs/378357` 返回正文约 18.8 KB。`POST https://bgm.tv/oauth/access_token` 对无效 client 返回 400 `invalid_client`，说明官方 token 端点为 https://bgm.tv/oauth/access_token、支持 form/JSON。旧的 `https://api.bgm.tv/subject/9585/reviews` 已返回 404，因此长评使用 next 接口。
- 2026-12-18 真实 bgm.tv OAuth 登录已在 Windows 上验证（真实注册应用，回调 `modu://bangumi/callback`，scope `write:collection`）：浏览器授权页 → 系统确认打开 Modu → 深链转发到已运行实例 → 换取令牌 → `/v0/me` 返回真实账号 → 令牌保存到 Windows 安全存储、重启后仍登录；存下的 access token 另行通过 `/v0/me`、收藏列表与一次幂等 PATCH（204）验证。该次走的是本机偏好凭据回退直连（构建未配置令牌端点，设置页 OAuth 区块隐藏），已部署的 Worker 代理换令牌与设置页登录按钮路径尚未实测。另有 OAuth 全链路自动化验证：本地模拟授权服务器（`/oauth/authorize` 302 到回调并带 code/state，`/oauth/access_token` 校验 code/refresh_token 并返回 access_token/refresh_token/expires_in/user_id）驱动真实的回环回调服务器与 OAuth 客户端，跑通“打开授权页 → 浏览器跳转 → 回环收到 code → 换取令牌 → 刷新令牌”，并验证过期 code 与 state 不匹配会被拒绝（`oauthRejected`）。深链接路径同样有覆盖：`modu://bangumi/callback?code=…&state=…` 会被解析，state 与本地保存值一致才换取令牌，不一致或无关链接都不会发出任何请求。
- 2026-12-16 用真实账号（经本机代理）实测：`GET /v0/me` 返回当前用户；`GET /v0/users/{username}/collections/{subject_id}` 能读到已在收藏的记录，而 `GET /v0/users/-/collections/{subject_id}` 返回 404 `user doesn't exist or has been removed`；`POST /v0/users/-/collections/{不存在的条目}` 在带 charset 的 JSON 头下返回 415（body must set content-type to application/json），改为精确 `application/json` 后返回 404 `subject not found`；`POST /v0/users/-/collections/{subject_id}` 空对象 {} 返回 202 并把该条目加为 type=3（在看）；`PATCH /v0/users/-/collections/{subject_id}` 更新已有收藏返回 204（空响应体）。这些实测直接催生了上面的 Content-Type、202/204 与用户名路径修复。
- OAuth 授权页需要在 bgm.tv/dev/app/create 自行注册应用；本次真实登录已确认授权页会接受与注册值完全一致的自定义 scheme 回调。章节状态与收藏写入的成功路径由 MockClient 测试与上述 curl 实测覆盖，未在应用界面用真实账号逐项点测。
- 自动化测试覆盖：API 请求形状与筛选、UTF-8 中文、0–10 评分不缩放、ID/类型校验、封面域名白名单、错误脱敏、短评分页/去重/截断/缓存上限、短评 section 写入与关联代号保护、缓存代数/墓碑/合并、sidecar 同步与并发回读、PAT 本机化（不进入导出/同步/导入）、自定义地址严格校验/三个域名路由/封面规范化/封面请求改写、自定义地址本机化与导入导出排除、设置页自定义地址保存确认/令牌路由确认/一键恢复官方、卡片显示自定义主机、设置页令牌校验/遮罩/清除、窄宽屏原生卡片、候选确认、简介/封面采用确认、刷新失败保留缓存、关闭后丢弃迟到响应、短评展开/分页/缓存复用/刷新失败保留旧缓存、个人状态/评分/短评展示与令牌轮换；新增：saveCollection 的方法/URL/JSON 请求体/202 与 204 处理/本地校验/400 与 401 脱敏、/v0/me 白名单、我的收藏列表（先 /v0/me 再按用户名与筛选分页）、章节列表/章节状态/批量更新、书评列表与正文白名单、关联条目/角色/人物、OAuth 授权 URL/换取令牌/刷新/错误脱敏/回环回调 state 校验、编辑收藏确认与失败保留旧状态、按本地进度同步、书评展开与全文、关联资料按需加载、我的收藏筛选、OAuth 待处理 state 持久化、令牌存储与导出排除。
- 测试数量：9 个 Bangumi 测试文件（test/service/bangumi/*、test/service/sync/bangumi_metadata_sync_test.dart、test/widgets/bangumi_test.dart、test/widgets/bangumi_extra_test.dart）共 86 项全部通过。
- 未覆盖/未验证：已部署的 OAuth 令牌交换代理与设置页「使用 Bangumi 登录」按钮 → 浏览器路径、真实自建反向代理的连通性与缓存策略、章节状态写入的真实账号实测（自动化覆盖了请求路径与本地校验）、真实账号在应用界面逐项点测所有写操作、不同 Bangumi 条目信息框字段差异的全面抽样、社区资料准确性与 Bangumi 服务条款下的展示授权。Bangumi 评分、短评与信息框由社区维护，采用前请自行核对版本。自建代理示例见 [BANGUMI_RELAY.md](BANGUMI_RELAY.md)。
