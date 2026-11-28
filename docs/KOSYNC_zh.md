# KOReader 进度同步（kosync）

默读内置了 KOReader 的进度同步协议，可以在不改动 KOReader 的前提下，
让 **Kindle / Kobo 上的 KOReader** 与 **安卓 / Windows 上的默读** 共用阅读进度。

默读原有的 WebDAV / S3 云同步不受影响，两者可以同时开启。

## 使用

### 1. 默读端

设置 → 云端同步 → **KOReader / Kindle 进度同步**：

| 字段 | 说明 |
| --- | --- |
| 同步服务器地址 | 官方 `https://sync.koreader.rocks`，或自建服务器地址 |
| 用户名 / 密码 | 点「注册」创建账号；已有账号点「登录」 |
| 设备名称 | 其他设备上显示的来源名，默认 `Modu Android` / `Modu Windows` |
| 按文件名匹配书籍 | 默认关闭。关闭时用文件内容指纹匹配（更准确），需与 KOReader 的「文档匹配方式」一致 |

### 2. KOReader 端

工具 → 进度同步 → 自定义同步服务器，填入**同一个地址**，注册/登录**同一个账号**。

「文档匹配方式」保持默认的「二进制」即可（与默读默认行为一致）。

### 3. 行为

- **打开书**：拉取远端进度，只有远端时间戳比本地新、且百分比差异超过 0.2% 时才跳转；
- **阅读中**：每次位置写入后上报，带 8 秒节流，进度变化小于 0.05% 时跳过；
- **退出**：`saveReadingProgress` 会再补一次，避免丢掉最后几页。

## 实现

| 文件 | 作用 |
| --- | --- |
| `lib/service/kosync/kosync_client.dart` | kosync 四个端点（注册 / 认证 / 推送 / 拉取） |
| `lib/service/kosync/kosync_service.dart` | 配置读写、节流上报、打开时拉取 |
| `lib/service/kosync/partial_md5.dart` | KOReader `partialMD5` 文档指纹（12×1KB 采样） |
| `lib/service/kosync/kosync_position.dart` | XPointer ⇄ CFI 结构换算 |
| `lib/service/kosync/epub_spine.dart` | 从 EPUB 解析元素标签名，供 CFI→XPointer 使用 |
| `lib/page/settings_page/kosync_setting_page.dart` | 设置界面 |

接入点只有三处：`epub_player.dart` 的 `onLoadEnd`（拉取）、位置写入回调（上报）、
`sync.dart` 的设置入口。

## 已知限制

- **EPUB 位置是段落级近似**：XPointer 与 CFI 的元素层级在复杂排版下可能相差一层，
  百分比始终准确；纯文本/常规 EPUB 通常能落在同一段。
- **PDF 只同步百分比**：KOReader 传页码，默读用另一套 PDF 定位，无法互译。
- **必须同一份文件**：内容指纹模式下文件字节需完全一致；否则改用「按文件名匹配」。
- **私密书籍不参与**。
- 自建服务器需自行保证可达（公网或局域网）。
