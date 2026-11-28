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
| 统计 | `.Moon+/Stats/index.json`、`Stats/books/<md5>.json`、`Stats/stats.json`；新版为 `Stats/devices/<md5(device_id)>/index.json` 与同目录下的按书 JSON |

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
- `moonplus_stats.dart`：统计行解析与去重
- `moonplus_notes.dart`：笔记文件解析（暂不落库）
- `moonplus_snapshot.dart`：目录快照读取
- `moonplus_webdav_client.dart`：只读 WebDAV 客户端
- `moonplus_mapper.dart`：快照 → `RowSyncRecord`
- `moonplus_importer.dart`：下载、去重、备份、调用 `RowSyncStore.merge`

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
- 设置入口：`设置 → 同步 → 月读 WebDAV 兼容`，复用「远程书库」里已配置的
  WebDAV 地址与凭据，分别提供「从坚果云导入」与「把默读进度写回月读」。

## 当前限制

1. 笔记先解析保留，尚未映射到 `tb_notes`。
2. 章号来自 NCX 目录；没有 NCX 时按 spine 序号兜底，可能与 KOReader 目录序号有偏差。
3. 夹具来自月读源码测试向量与合成 EPUB，不是用户真机文件。真机样本到位后仍需做双向定位回归。

## 验证

```bash
flutter analyze lib/service/moonplus_webdav
flutter test test/moonplus_webdav
```

GitHub Actions 中 `moonplus-check.yml` 会在 `moon-webdav` 分支上执行同样检查。
