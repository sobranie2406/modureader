# 月读 WebDAV ↔ Modu 兼容模块（阶段一）

目标：Kindle 继续使用官方月读（KOReader 插件），坚果云 WebDAV 作为中转，
Modu 读取月读写出的边车文件并导入自己的书库与统计。**不需要电脑常开，不需要独立桥接服务或自建同步服务器。**

## 路线边界

- 已移除 `tools/kosyncd/` 与 `KOSYNC_zh.md`；桥接服务与 KosyncD 不再进入构建。
- 月读扩展接口已核实：第三方插件可用 `moon_source.lua`（`Registry.API = 1`）声明书源、
  进度与统计方法，可独立分发。但按长期维护优先级，主方案仍放在 Modu 侧，
  外挂方案只作为备选，不在本阶段实现。

## 月读真实数据格式（来自 `AnkioTomas/moon` 源码与其测试）

WebDAV 根目录下使用「静读天下」布局：

| 用途 | 路径 |
| --- | --- |
| 书目 | `.Moon+/books.sync`（明文 JSON 或 zlib 压缩 JSON 数组） |
| 进度 | `.Moon+/Cache/<书文件名>.po` |
| 封面 | `.Moon+/Cover/<书文件名>_2.png` |
| 笔记 | `.Moon+/Notes/<书文件名>.json`（月读自有格式：`{[device_id]: 注解数组}`） |
| 统计（v0.8.1） | `.Moon+/Stats/devices/<md5(device_id)>/index.json` 与同目录下 `books/<md5(文件名)>.json` |
| 统计（旧版） | `.Moon+/Stats/index.json`、`Stats/books/<md5>.json`、`Stats/stats.json` |

进度串：

```text
<毫秒时间戳>*<章号>[@<分卷>#<章内字符偏移>]:<百分比>%
1700000200000*4@0#4826:45.7%
```

- `章号` 是 KOReader 目录序号；PDF/DJVU/CBZ 等固定版式在此位置放页码。
- 百分比只给静读天下显示；跳转实际使用 `#` 后的章内字符数。
- 统计行字段：`filename`、`device_id`、`page`、`start_time`（秒）、
  `duration`（秒）、`total_pages`；30 天前的行折成带 `event_count` 的小时汇总行。

## 模块结构

全部代码集中在 `lib/service/moonplus_webdav/`：

- `moonplus_paths.dart`：路径与书籍身份（`webdav://<相对路径>`）
- `moonplus_progress.dart`：`.po` 编解码
- `moonplus_books_sync.dart`：`books.sync` 明文 / zlib 解析
- `moonplus_stats.dart`：统计行解析、去重、写回合并与起始时间派生
- `moonplus_identity.dart`：月读导入记录前缀、默读设备前缀、起始时间派生约定
- `moonplus_stats_writer.dart`：把默读本地阅读时长写回月读设备分区
- `moonplus_notes.dart`：笔记文件解析（暂不落库）
- `moonplus_snapshot.dart`：目录快照读取
- `moonplus_webdav_client.dart`：WebDAV 读写客户端（含 MKCOL 建目录与错误翻译）
- `moonplus_layout.dart`：在 WebDAV 上定位 `.Moon+`（月读允许把同步目录设成子文件夹）
- `moonplus_mapper.dart`：快照 → `RowSyncRecord`
- `moonplus_importer.dart`：下载、去重、备份、调用 `RowSyncStore.merge`
- `moonplus_exporter.dart`：把默读位置写回 `.po`
- `moonplus_ledger.dart`：本机台账（书名 → MD5 / 本地路径 / 上次进度），避免重复下载与无效请求
- `moonplus_puller.dart`：只读 `.po` 的轻量拉取
- `moonplus_auto_sync.dart`：回到前台时的双向位置同步

核心同步代码没有改动。写入复用与 ANX 备份导入相同的
`RowSyncStore.merge(importOnlyMissingRecords: true)`，重复同步不会覆盖 Modu 较新记录。

## 双向定位与写回

- `moonplus_epub_locator.dart` 解析 EPUB 的 OPF/NCX 与 XHTML 文本节点：
  - 月读 `章号 + 章内字符偏移` → 默读 `epubcfi(/6/<itemref>!/4/<元素步>:<文本偏移>)`
  - 默读 CFI → 月读章号与章内字符偏移
- 导入时按同一本 EPUB 算出 CFI 写入 `tb_books.last_read_position`；
  解析不出 EPUB 时退回「只同步百分比」，不写不可用的定位串。
- `moonplus_exporter.dart` 把默读位置写回 `.Moon+/Cache/<文件名>.po`：
  - 云端 `.po` 时间戳比默读同步记录更新时跳过，避免覆盖 Kindle 刚读过的位置；
  - CFI 无法转换时只写百分比，章号写 0。
- 设置入口：`设置 → 同步 → 月读 WebDAV 同步`，复用「远程书库」里已配置的
  WebDAV 地址与凭据，提供「从坚果云导入」「把默读进度写回月读」「检查 WebDAV 目录」。

## 阅读时长的双向同步

默读与月读的阅读时长各写各的云端分区，靠月读在中间汇总：

### 默读 → 月读（写回）

`moonplus_stats_writer.dart` 按月读 v0.8.1 的 `pushStatsAsync` 语义写：

1. 只写本机分区 `.Moon+/Stats/devices/<md5(device_id)>/`，不碰别的设备目录；
2. 分区 `index.json` 必带 `device_id` 且 `md5(device_id)` 等于目录名，否则
   月读会报「阅读统计文件损坏」；`books` 里的 `hash` 是按书统计文件正文的 md5；
3. 按书写 `books/<md5(文件名)>.json`，行字段与月读一致：
   `filename`（完整相对路径）、`device_id`、`page`、`start_time`（秒）、
   `duration`（秒）、`total_pages`；
4. 写回前先读远端已有行，按月读的 statKey
   （`device_id\31filename\31start_time`，汇总行再加 `\31r`）去重追加。

三处关键取舍：

- **只写默读原生的行。** 月读导入的行带 `moonplus:` 前缀，写回时用
  `sync_id NOT LIKE 'moonplus:%'` 精确排除。Kindle 那边已经记过这一段，
  再写一份就会算两遍。
- **`start_time` 由本地稳定标识派生，不使用同步时钟。**
  `modu_sync_records.clock` 会被 `tb_reading_time` 的 UPDATE 触发器刷新
  （轮次变化就会改），用它当开始时间会让去重键漂移、云端重复计时。
  现在用 `modu_sync_records.sync_id`（缺失时回退 `row:<行号>`）派生
  「当天零点 + 日内偏移」：同一行重复写回键不变，同一天里的不同会话
  落在不同秒，日期也落在本地当天内，月读按「本地日期 × 小时」统计才对得上。
- **不做折算。** 月读折算是有损的：逐页行折成小时汇总后，就分不清它
  对应哪几次阅读，再写回只能当新行追加，时长会重复累加。默读只写逐页行。
  同一天内派生值撞键的行（一天只有 86400 个秒位，会话多了必然撞）先按
  同键合并时长再写，云端与 Kindle 看到的都是正确总时长。

### 月读 → 默读（导入）

- 导入遍历三处来源：旧版 `Stats/<目录>/*.json`、旧版 `Stats/stats.json`、
  v0.8.1 的 `Stats/devices/<分区>/books/*.json`；
- **本机自己写的设备分区整个跳过**，行级再过滤一次 `device_id` 以
  `modu-` 开头的行：默读之间的时长由 Modu 自己的同步负责，再从月读
  云端导一遍就是同一段时间记两次。Kindle 等其他设备的行照常导入；
- 导入的时长记录用 `moonplus:` 前缀标记，与迁移期的 `legacy:` 基线区分开，
  这样既不会被「旧基线取最大值」的规则吞掉时长，写回时也能精确排除。

## 目录定位与常见报错

月读的 `.Moon+` 落在它自己的 `webdavPath()` 下，而 Modu「远程书库」的根地址
常常是服务器根（坚果云是 `https://dav.jianguoyun.com/dav/`），两者不是同一个
文件夹时，所有边车都会 404。因此每次导入/写回前先定位：

1. 先试上次记住的前缀（一次 HEAD `books.sync`），失效才重新扫描；
2. 否则从根目录广度优先往下找 3 层，命中 `.Moon+` 就把前缀记进
   `moonplusWebdavPrefix`（换服务器地址自动作废）；
3. 找不到时列出根目录里实际有什么，提示去核对月读的 WebDAV 路径。

| 现象 | 原因 | 现在的处理 |
| --- | --- | --- |
| `404`，边车全读不到 | 根地址与月读同步目录不一致，或月读还没同步过 | 先定位 `.Moon+`；仍找不到就说明根目录内容与下一步建议 |
| `409`，写回失败 | 坚果云对「父目录不存在」的 PUT 回 409 | 写入前按层 MKCOL（非 2xx 都先列目录核实是否已存在），失败重试一次 |
| `404`，单本 `.po` 读不到 | 月读还没为这本书建进度文件 | 视为可新建，继续写 |

### 换服务器时的差异

- 存在性判断统一用 `PROPFIND Depth: 0`（存在=207，不存在=404），HEAD 只作退路：
  坚果云认 HEAD，pCloud 这类服务不一定，PROPFIND 是 WebDAV 必备方法。
- MKCOL 除 200/201/204/405 外，其余状态码（403/409 等）先列一次目录，
  真存在就当成功——不同服务商对「已存在的目录」回码不一致。
- pCloud 端点是分区的：`ewebdav.pcloud.com`（欧盟）与 `webdav.pcloud.com`（美国），
  填错不会 404，只会像密码错一样连不上。

## 自动同步

「回到前台时自动同步位置」默认关闭，在月读同步页里打开后：

1. App 回到前台时触发（`MoonplusAutoSync.runIfDue()`，最短间隔 3 分钟）；
2. 先**拉**：列一次 `.Moon+/Cache`，只读 `getlastmodified` 变了的 `.po`，
   按台账里的文件名 → MD5 映射找到本地书，只写 `position` 一种记录；
3. 再**推**：位置签名（CFI + 百分比）没变的书直接跳过，连 EPUB 都不打开。

因此日常一次同步通常是「1 次 PROPFIND + 0～2 次 GET + 0～2 次 PUT」，
不下载书、不动书目与统计、不改 Modu 的同步数据库之外的东西。

台账 `moonplusLedger` 存在本机 SharedPreferences：
`{url, books: {文件名: {m: md5, p: path, o: 上次 .po, s: 位置签名, t: 云端 mtime}}}`。
换服务器地址时自动作废，避免把另一台服务器的书对上号。

## 与 Moon v0.8.1 源码核对的结果

按 tag `v0.8.1` 而非 main 源码核对，以下假设成立：`.Moon+` 位于 `webdavPath()`
之下（`webdavPath()` 默认 `Apps/Books`）、`stable_id = webdav://<相对路径>`、
边车按 basename 寻址、`.po` 为 `<ms>*<章号>@<卷>#<偏移>:<百分比>%`、
统计按 `Stats/devices/<md5(device_id)>/` 分栏且去重写行带 `\31r` 后缀。

需要特别区分的差异：

- `books.sync` **读取**接受明文或 zlib，**写入固定 zlib**；本模块不写书目，
  只解析。v0.8.1 另有 `.moon-koreader/reading/<source_id>/` 兜底根，本模块未覆盖。
- `.po` 无有效字符偏移时写短格式 `<ms>*<章号>:<百分比>%`（不写 `#0`）；
  固定版式在章号位置写物理页码并附 `@0#0`。本模块已支持短格式解析，
  **PDF 物理页码的双向转换尚未实现**。
- 月读在偏移漂移超过 0.001 时丢弃旧偏移；本模块尚未做该校验。
- v0.8.1 的统计去重键为 `device_id\31filename\31start_time`，汇总行追加
  `\31r`；月读推给云端的是本地 `reading_stats` 里 `sync_status=0` 的逐页行，
  折算只发生在它**读**远端时。默读写回因此不折算、只写逐页行，
  并按 `moonplus:` 前缀排除导入行，避免同一段时长在 Kindle 上算两遍。
- 远端没有 ETag/If-Match 条件写入；并发靠客户端串行与乐观锁。
  本模块的自动同步也未复用 `WebdavRequestPolicy` 的坚果云令牌桶。

## 当前限制

1. 笔记先解析保留，尚未映射到 `tb_notes`。
2. 章号来自 NCX 目录；没有 NCX 时按 spine 序号兜底，可能与 KOReader 目录序号有偏差。
3. 夹具来自月读源码测试向量与合成 EPUB，不是用户真机文件。真机样本到位后仍需做双向定位回归。
4. **PDF 物理页码的双向转换未实现**；`.moon-koreader` 兜底根未覆盖。
5. 自动同步失败后只在下次回前台重试，没有跨进程的待办队列与坚果云退避共享。
6. 写回的时长行 `page`/`total_pages` 暂填 0：默读只有百分比与 CFI，
   没有稳定的物理页码可用；月读侧按小时统计不受影响，但 Kindle 的
   「读到第几页」不会因为默读的时长而变化。
7. 写回不写 `books.sync`：月读每次写书目都会盖 `syncVersion`/`syncDevice`
   并 zlib 压缩，默读参与写会破坏月读的版本谱系。月读书目由 Kindle 侧维护。

## 验证

```bash
flutter analyze lib/service/moonplus_webdav
flutter test test/moonplus_webdav
```

GitHub Actions 中 `moonplus-check.yml` 会在 `moon-webdav` 分支上执行同样检查。
