# 月读 WebDAV 兼容夹具

`sample/` 是按月读源码测试向量构造的最小快照，用于回归解析逻辑：

- `.Moon+/books.sync`：明文 JSON 书目
- `.Moon+/Cache/测试书.epub.po`：静读天下风格进度串
- `.Moon+/Stats/devices/<md5(device_id)>/<md5(filename)>.json`：按设备分区的统计行

这些**不是用户设备上的真实文件**。拿到 Kindle 月读同步到坚果云后的真实目录时，请新开一个子目录（例如 `real-2026-11/`）原样放入 `.Moon+/`，并补一个 `README.md` 说明：

1. 月读版本与 KOReader 版本；
2. WebDAV 同步风格（静读天下 / Legado）；
3. 书目、进度、统计文件是否为压缩格式；
4. 书籍文件的完整 MD5 与对应章节/偏移，便于验证定位映射。

请勿把含个人书籍内容的文件提交到公开仓库；只提交解析所需的最小脱敏样本。
