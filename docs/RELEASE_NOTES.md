# Modu 1.3.19

正式版 · Build **10225**

## 简体中文

### Feat · 新功能

- **远程书库** 新增 S3 只读书库。WebDAV、FTP 和 S3 可在服务器支持时分段下载大文件，中断后续传。 感谢 @dgggh-56 [Issue #147](https://github.com/sobranie2406/modureader/issues/147)。
- **PDF 漫画模式** 可为每本书保留原图颜色，切换主题只改变页面外的背景。还可单独旋转 PDF 页面。
- **书架搜索** 书籍、笔记、书签和设置四项可自由组合筛选。
- **原位添加** 遇到重复书籍可全部关联、全部跳过，或取消剩余导入。
- **AI 对话** 查看每条回复的用量和费用估算，切换重新生成前后的回复。费用控制支持选择分词词表插件。 感谢 @RuizeSun [PR #148](https://github.com/sobranie2406/modureader/pull/148)。
- **AI 服务** 新增 TrustedRouter、MartLLM、LiteLLM 和 Infer。AI 知识默认使用软件界面语言回答。 感谢 @jperla [PR #149](https://github.com/sobranie2406/modureader/pull/149)、@al-global-tech [PR #150](https://github.com/sobranie2406/modureader/pull/150)、@prodmanpd [PR #153](https://github.com/sobranie2406/modureader/pull/153)、@tarunspandit [PR #154](https://github.com/sobranie2406/modureader/pull/154)。
- **元旦彩蛋** 2027 年 1 月 1 日至 3 日，首次打开每个版本时送上一张新年贺卡。点按可跳过。

### Fix · 修复

- **翻页与显示** 改善高清扫描漫画翻页卡顿和竖线，修复部分设备 EPUB 翻页无响应、Windows 高分屏分栏异常，以及 Mac 切换 PDF 主题后文字消失。 感谢 @dgggh-56 [Issue #147](https://github.com/sobranie2406/modureader/issues/147)。
- **WebDAV 同步** 改善部分服务器拒绝上传、同步目录缺失和重试失败的问题。 感谢 @Dominic-KK [Issue #145](https://github.com/sobranie2406/modureader/issues/145)。
- **AI 估算** 修正输入用量重复校准和缓存命中估算，改善 DeepSeek 工具调用的上下文处理。 感谢 @RuizeSun [PR #151](https://github.com/sobranie2406/modureader/pull/151)。
- **系统朗读与查询** 校准 iOS 系统朗读倍速，修复 Mac 联网搜索无法滚动。书名和作者名缺字时优先用系统衬线字体。

### CI · 构建与发布

- **墨水屏专版** 32 位和 64 位专版保持黑白无动画。普通版开启墨水屏模式或系统减少动态效果时也会跳过元旦动画。

## English

### Feat · Features

- **Remote libraries** Browse read-only S3 libraries. WebDAV, FTP and S3 can download large files in parts and resume interrupted transfers on supported servers. Thanks to @dgggh-56 [Issue #147](https://github.com/sobranie2406/modureader/issues/147).
- **PDF comic mode** Keep the original artwork colors per book when changing the surrounding background. Rotate PDF pages independently of the screen.
- **Library search** Combine filters for books, notes, bookmarks and settings in any order.
- **In-place import** Link or skip all duplicates, or cancel the remaining imports.
- **AI chat** Check usage and estimated costs per reply, switch between regenerated answers and choose a tokenizer plugin in Cost Control. Thanks to @RuizeSun [PR #148](https://github.com/sobranie2406/modureader/pull/148).
- **AI providers** Added TrustedRouter, MartLLM, LiteLLM and Infer. AI Knowledge answers in the app language by default. Thanks to @jperla [PR #149](https://github.com/sobranie2406/modureader/pull/149), @al-global-tech [PR #150](https://github.com/sobranie2406/modureader/pull/150), @prodmanpd [PR #153](https://github.com/sobranie2406/modureader/pull/153), @tarunspandit [PR #154](https://github.com/sobranie2406/modureader/pull/154).
- **New Year greeting** From January 1 through 3, 2027, a greeting appears once per version. Tap outside the card to skip it.

### Fix · Fixes

- **Page turns and display** Reduce stutter and vertical seams in scanned comics. Fix stalled EPUB turns on some devices, column layout on high-DPI Windows screens and missing PDF text after theme changes on Mac. Thanks to @dgggh-56 [Issue #147](https://github.com/sobranie2406/modureader/issues/147).
- **WebDAV sync** Improve recovery from refused uploads, missing sync folders and failed retries on some servers. Thanks to @Dominic-KK [Issue #145](https://github.com/sobranie2406/modureader/issues/145).
- **AI estimates** Fix duplicate input calibration and cache estimates, and improve context handling for DeepSeek tool calls. Thanks to @RuizeSun [PR #151](https://github.com/sobranie2406/modureader/pull/151).
- **Speech and lookup** Correct iOS system speech speed and restore scrolling in web search on Mac. Prefer serif fonts for missing title and author characters.

### CI · Build and Release

- **E-Ink edition** Both 32-bit and 64-bit editions remain monochrome and animation-free. The standard app skips the greeting in E-Ink mode or when the system requests reduced motion.
