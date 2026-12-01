# Modu 1.3.13

Build / 构建：**10195** · Stable / 正式版

### English

- Feat(ocr): Add vertical OCR for scanned books and an optional RT-DETR-V2 + MangaOCR model pack for Japanese speech bubbles. Translations can appear in place. HarmonyOS supports vertical PP-OCR.
- Feat(reader): Add an optional paper-fold effect for horizontal page turns, off by default. ([Issue #104](https://github.com/sobranie2406/modureader/issues/104)) Thanks [@LIU666-ai](https://github.com/LIU666-ai).
- Feat(statistics): Show reading session start and end times to the minute.
- Fix(reader): Turn vertically typeset pages horizontally in paginated mode.
- Fix(reader): Fit standalone EPUB covers to the reader window while preserving their proportions.
- Fix(reader): Improve text selection and use the book’s language for word boundaries when it is available.
- Fix(reader): Open Duokan EPUB footnotes in a popup.
- Fix(notes): Export Markdown return links on a separate line for better rendering in apps such as Obsidian.
- Fix(linux): Bundle libmanette in the x64 AppImage.

### 简体中文

- Feat(ocr): 支持扫描书籍的竖排 OCR，并可下载 RT-DETR-V2 + MangaOCR 模型识别日文漫画气泡。译文可在原页显示。鸿蒙支持竖排 PP-OCR。
- Feat(reader): 新增左右翻页的「仿真翻页」开关，默认关闭。([Issue #104](https://github.com/sobranie2406/modureader/issues/104)) 感谢 [@LIU666-ai](https://github.com/LIU666-ai)。
- Feat(statistics): 阅读记录显示每次阅读的开始和结束时间，精确到分钟。
- Fix(reader): 竖排文字在分页模式下按左右方向翻页。
- Fix(reader): 独立 EPUB 封面按原比例适配阅读窗口。
- Fix(reader): 改善划词体验，书籍声明语言时按该语言选词。
- Fix(reader): 多看格式的 EPUB 脚注支持弹窗显示。
- Fix(notes): Markdown 笔记的回跳链接单独成行，改善在 Obsidian 等应用中的显示。
- Fix(linux): x64 AppImage 内置 libmanette。

### Downloads / 下载

Android ARM64 · iOS ARM64 · macOS ARM64 / x64 · Windows ARM64 / x64 · Debian 13 DEB ARM64 / x64 · Linux x64 AppImage · HarmonyOS ARM64.

Sign the iOS IPA and HarmonyOS HAP before installing. macOS packages use ad-hoc signing. Windows requires WebView2. For AppImage dependencies and Ubuntu 24.04's Bubblewrap profile, see the installation guide.

iOS IPA 和鸿蒙 HAP 需自行签名。macOS 安装包使用临时签名。Windows 需要 WebView2。AppImage 运行依赖及 Ubuntu 24.04 的 Bubblewrap 启用步骤见安装说明。

[Source / 源码](https://github.com/sobranie2406/modureader/tree/v1.3.13) · [Installation / 安装说明](https://github.com/sobranie2406/modureader/blob/v1.3.13/docs/RELEASING.md) · [License](https://github.com/sobranie2406/modureader/blob/v1.3.13/LICENSE) · [Notice](https://github.com/sobranie2406/modureader/blob/v1.3.13/NOTICE)
