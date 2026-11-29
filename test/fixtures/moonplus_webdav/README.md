# 月读 WebDAV 兼容夹具

`sample/` 是按月读源码测试向量构造的最小快照，用于回归解析逻辑：

- `.Moon+/books.sync`：明文 JSON 书目
- `.Moon+/Cache/测试书.epub.po`：静读天下风格进度串
- `.Moon+/Stats/index.json`：旧版共享总表
- `.Moon+/Stats/devices/<md5(device_id)>/index.json`：设备分区总表，
  `device_id` 必须与目录名对上（`md5(device_id) == 目录名`），`books` 里
  的 `hash` 是对应按书统计文件正文的 md5
- `.Moon+/Stats/devices/<md5(device_id)>/books/<md5(filename)>.json`：
  按设备分区、按书存放的统计行（v0.8.1 起多一层 `books/` 子目录）

这些**不是用户设备上的真实文件**。拿到 Kindle 月读同步到坚果云后的真实目录时，请新开一个子目录（例如 `real-2026-11/`）原样放入 `.Moon+/`，并补一个 `README.md` 说明：

1. 月读版本与 KOReader 版本；
2. WebDAV 同步风格（静读天下 / Legado）；
3. 书目、进度、统计文件是否为压缩格式；
4. 书籍文件的完整 MD5 与对应章节/偏移，便于验证定位映射。

请勿把含个人书籍内容的文件提交到公开仓库；只提交解析所需的最小脱敏样本。
