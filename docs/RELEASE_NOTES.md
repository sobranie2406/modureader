# Modu 1.3.15

正式版 · Build **10206**

## 简体中文

- Feat(reader): 英文两端对齐时，只有词间距过宽才尝试断开长词，减少行尾连字符。
- Feat(pdf): 「本书页码」可读取 PDF 自带页码或识别目录边界，也可手动分段，让前言、目录和正文分别使用字母、罗马数字和阿拉伯数字。
- Feat(tts): 朗读前可用 AI 区分旁白和角色对话，并为这一步单独选择 AI 服务。 感谢 [@1Cookie2gavh](https://github.com/1Cookie2gavh)。 [PR #112](https://github.com/sobranie2406/modureader/pull/112) [PR #116](https://github.com/sobranie2406/modureader/pull/116)
- Feat(fonts): 管理和选择本地字体时，优先显示字体内置的中文名或本地化名称。
- Feat(plugins): 获授权的阅读插件可以读取当前章节、在正文上添加标记，并在切换章节后更新标记。 感谢 [@RuizeSun](https://github.com/RuizeSun)。 [PR #118](https://github.com/sobranie2406/modureader/pull/118)
- Feat(ai): 新增 AI/ML API 服务预设，已停用的服务仍保持关闭。 感谢 [@Lookoff-AIMLAPI](https://github.com/Lookoff-AIMLAPI)。 [PR #120](https://github.com/sobranie2406/modureader/pull/120)
- Feat(settings): 搜索时选择「设置」，可以按名称或关键词查找设置项，点结果直接定位。 感谢 [@1Cookie2gavh](https://github.com/1Cookie2gavh)。 [PR #122](https://github.com/sobranie2406/modureader/pull/122)
- Feat(pdf): 每本 PDF 都能单独选择纯色或纸张配色，也能自定义纸色和文字颜色。反色时可保留彩色插图。 感谢 [@gewuagewua](https://github.com/gewuagewua)。 [Issue #123](https://github.com/sobranie2406/modureader/issues/123)
- Feat(appearance): 各平台统一使用默读青图标。支持的平台可手动换色或开启「跟随主题」，默认关闭跟随。
- Feat(reader): 在「设置 → 阅读 → 阅读弹出菜单」里统一调整字典释义、百科摘要、译文和 AI 回复的字体与字号。菜单和输入框保持原样，点「恢复默认」即可还原。
- Fix(android): 修复书名过长时图片无法保存到相册的问题。
- Fix(ios): 修复查看大图时缺少当前序号、全书图片总数和切换按钮的问题。
- Fix(pdf): 修复连续滚动时适宽页面横移露白的问题。
- Fix(epub): 开启「忽略空白段落」后，标题或段落后的连续换行和重复空段也会被清理。
- Fix(sync): WebDAV 探测请求遇到重定向时，改用逐条同步。
- Fix(plugins): 更新官方插件目录的签名验证，兼容新签名的目录。
- Fix(sync): 修复书籍恢复或重新导入后，旧的删除请求仍可能删除云端书籍的问题。
- Fix(bookshelf): 改进书库备份与恢复，批量导入时单个文件无法读取不再影响其余书籍。
- Fix(tts): 改进小数、缩写和引号附近的朗读断句与定位。
- Perf(pdf): 连续滚动时优先准备即将显示的扫描页，停稳后再补充高清细节。
- Perf(pdf): 本地导入大 PDF 时按需读取文件内容，减少导入时的等待和内存占用。
- Ci(icons): 增加多平台图标资源检查。

### 下载

| 安卓设备 | ABI | 安装包 |
| --- | --- | --- |
| 常用 64 位 ARM | `arm64-v8a` | `Modu-1.3.15-android-arm64.apk` |
| 32 位 ARM | `armeabi-v7a` | `Modu-1.3.15-android-armeabi-v7a.apk` |

其他平台提供 iOS ARM64、macOS ARM64 / x64、Windows ARM64 / x64、Debian 13 DEB ARM64 / x64、Linux x64 AppImage 和鸿蒙 ARM64。

iOS IPA 与鸿蒙 HAP 需自行签名。macOS 使用临时签名。Windows 需要 WebView2。AppImage 的依赖和 Ubuntu 24.04 配置见安装说明。

## English

- Feat(reader): Hyphenate long English words only when justified lines would otherwise have large gaps.
- Feat(pdf): Use embedded PDF page labels or detect the table of contents. Add custom breaks to number front matter, contents and main text separately with letters, Roman numerals or digits.
- Feat(tts): Use AI to distinguish narration from dialogue before reading aloud. Choose a separate AI service for this step. Thanks [@1Cookie2gavh](https://github.com/1Cookie2gavh). [PR #112](https://github.com/sobranie2406/modureader/pull/112) [PR #116](https://github.com/sobranie2406/modureader/pull/116)
- Feat(fonts): Show localized font names when managing and selecting installed fonts.
- Feat(plugins): Authorized reader plugins can read the current chapter, add marks to the text and refresh them when you change chapters. Thanks [@RuizeSun](https://github.com/RuizeSun). [PR #118](https://github.com/sobranie2406/modureader/pull/118)
- Feat(ai): Add an AI/ML API preset and preserve disabled services. Thanks [@Lookoff-AIMLAPI](https://github.com/Lookoff-AIMLAPI). [PR #120](https://github.com/sobranie2406/modureader/pull/120)
- Feat(settings): Select Settings in search to find a control by name or keyword and jump to it. Thanks [@1Cookie2gavh](https://github.com/1Cookie2gavh). [PR #122](https://github.com/sobranie2406/modureader/pull/122)
- Feat(pdf): Choose solid or paper colors per PDF, customize paper and text colors, and preserve color illustrations when inverting pages. Thanks [@gewuagewua](https://github.com/gewuagewua). [Issue #123](https://github.com/sobranie2406/modureader/issues/123)
- Feat(appearance): Use the new teal Modu icon across platforms. On supported platforms, pick a color or turn on Follow theme, which is off by default.
- Feat(reader): In Settings → Reading → Reader popups, change the font and size of definitions, encyclopedia excerpts, translations and AI replies. Menus and input fields stay unchanged. Use Reset to defaults to restore previous styles.
- Fix(android): Fix saving images to the gallery when a book has a long title.
- Fix(ios): Restore the image index, book-wide count and navigation arrows in the image viewer.
- Fix(pdf): Keep fit-to-width PDF pages aligned during continuous scrolling.
- Fix(epub): When Ignore blank paragraphs is on, collapse extra breaks and empty blocks after headings and paragraphs.
- Fix(sync): Fall back to record-by-record sync when a WebDAV probe is redirected.
- Fix(plugins): Verify the official plugin catalog with its new signing key.
- Fix(sync): Prevent stale deletion requests from removing cloud copies after a book is restored or reimported.
- Fix(bookshelf): Improve library backup and restore. Continue importing other books when one file is unreadable.
- Fix(tts): Improve sentence boundaries and reading positions around decimals, abbreviations and closing quotes.
- Perf(pdf): Prioritize upcoming scanned pages during scrolling and refine details after scrolling stops.
- Perf(pdf): Read local PDFs in ranges during import to reduce the time and memory needed for large files.
- Ci(icons): Check app icon assets across platforms.

### Downloads

| Android device | ABI | Installer |
| --- | --- | --- |
| Standard 64-bit ARM | `arm64-v8a` | `Modu-1.3.15-android-arm64.apk` |
| 32-bit ARM | `armeabi-v7a` | `Modu-1.3.15-android-armeabi-v7a.apk` |

Also available for iOS ARM64, macOS ARM64 / x64, Windows ARM64 / x64, Debian 13 DEB ARM64 / x64, Linux x64 AppImage, and HarmonyOS ARM64.

Sign the iOS IPA and HarmonyOS HAP before installing. macOS packages use ad-hoc signing. Windows requires WebView2. See the installation guide for AppImage dependencies and Ubuntu 24.04 setup.

[源码 / Source](https://github.com/sobranie2406/modureader/tree/v1.3.15) · [安装说明 / Installation](https://github.com/sobranie2406/modureader/blob/v1.3.15/docs/RELEASING.md) · [许可 / License](https://github.com/sobranie2406/modureader/blob/v1.3.15/LICENSE) · [致谢 / Notice](https://github.com/sobranie2406/modureader/blob/v1.3.15/NOTICE)
