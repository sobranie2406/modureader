# 默读 Modu 1.3.14

正式版 · Build **10204**

## 简体中文

### Feat · 新功能

- **阅读翻页** 改进横排左右翻页的仿真翻页效果，翻页可随手势推进，仍可在阅读样式中关闭。感谢 [@LIU666-ai](https://github.com/LIU666-ai) 的建议。[Issue #104](https://github.com/sobranie2406/modureader/issues/104)
- **桌面阅读** 关闭阅读窗口可回到书架。正文和英文字体可直接选用电脑已安装的字体。
- **竖排 OCR** 支持把识别结果按竖排顺序重排，并保留与原页和笔记的关联。
- **本书独立样式** 可为单本书在本机保存样式面板和子菜单的设置，包括排版、字体、背景、CSS 模板、页眉页脚和翻页设置。关闭后恢复全局设置，再次开启可找回这本书的设置。
- **阅读同步** 苹果设备可在 iCloud、WebDAV 和 S3 中选择一种同步方式。各平台均可关闭「同步书籍文件」，默认开启。关闭后仍可同步阅读进度、笔记等，已在各设备导入的同哈希书籍可自动匹配。WebDAV 远程书库可独立使用。
- **阅读统计** 书籍详情可显示每日最后一次阅读结束时间，默认开启，可关闭。感谢 [@1Cookie2gavh](https://github.com/1Cookie2gavh)。[PR #105](https://github.com/sobranie2406/modureader/pull/105)
- **阅读界面** 自定义翻页区域改为带动作图标的九宫格，点任一格即可选择动作，并沿用原配置。书架工具栏的「选择」改用多选图标。
- **翻译** 阅读翻译和文言文翻译均支持仅译文、上下对照和左右对照。译文可单独设置字体、颜色、字号和字形。
- **插件调试** 桌面版新增 MCP 本机调试接口，可在选定的工作目录打包、安装和测试临时插件。感谢 [@RuizeSun](https://github.com/RuizeSun)。[PR #109](https://github.com/sobranie2406/modureader/pull/109)
- **阅读排版** EPUB 可按书忽略空白段落，横排和竖排均可使用。
- **OCR** 可设置单页识别时限，提供 15、30、60、120 秒四档，默认 30 秒。
- **Android** 新增 32 位 ARM 安装包 `armeabi-v7a`。它与常用的 64 位 ARM 包都要求 Android 8.0 或以上。
- **全书页码** 横排页眉和页脚可选择显示「当前页／全书页数」，也可继续选百分比。
- **英文字体** 字母和数字可单独选择「跟随书籍」。

### Fix · 修复

- **同步** 改善同步数据库读写失败后的重试流程，避免将未完成的合并写回书库。
- **PDF** 修复部分 JPEG 2000 图片的低位深调色板显示错误。
- **竖排阅读** 桌面左右方向键与对应的点击翻页区域一致。改善 EPUB 红框竖排的段落布局和字体回退。
- **Linux 阅读** 修复 EPUB 翻到新章节时首屏可能空白的问题。感谢 [@boreascn](https://github.com/boreascn) 提供复现和排查记录。[Issue #106](https://github.com/sobranie2406/modureader/issues/106)
- **翻译排版** 切换对照方式时立即刷新正文。翻页模式下选用左右对照时使用双栏分页，并修复后台预翻译后章末可能出现的空白页。
- **扫描 PDF** 修复纯图页面无法添加书签的问题。OCR 遇到空白页或超过单页时限时可以结束该页处理。
- **桌面图片** 普通插图可长按或右键打开大图，单击按阅读区域处理翻页和菜单。带链接的图片仍可触发原链接或脚注。关闭大图后恢复键盘翻页。
- **EPUB 字号** 开启「使用书籍中的样式」后仍可调整字号，标题和正文按原比例缩放。
- **安卓图片保存** 修复从大图和摘录卡片保存图片时可能闪退的问题。原图保存到 `Pictures/Modu`。
- **安卓应用内更新** 64 位更新包兼容 `arm64` 和 `arm64-v8a` 两种文件名。

### CI · 构建与发布

- 安卓正式发布同时校验 32 位和 64 位 APK 的架构、签名及完整性。GitHub 和 Gitee 的发布附件只包含安装包，SHA-256 校验保留在构建流程和更新清单中。

### 下载

| 安卓设备 | ABI | 安装包 |
| --- | --- | --- |
| 常用 64 位 ARM | `arm64-v8a` | `Modu-1.3.14-android-arm64.apk` |
| 32 位 ARM | `armeabi-v7a` | `Modu-1.3.14-android-armeabi-v7a.apk` |

其他平台提供 iOS ARM64、macOS ARM64 / x64、Windows ARM64 / x64、Debian 13 DEB ARM64 / x64、Linux x64 AppImage 和鸿蒙 ARM64。

iOS IPA 与鸿蒙 HAP 需自行签名。macOS 使用临时签名。Windows 需要 WebView2。AppImage 的依赖和 Ubuntu 24.04 配置见安装说明。

## English

### Feat · Features

- **Page turning** Improve the interactive page curl for horizontal paginated reading. It follows the drag gesture and can be turned off in reading styles. Thanks [@LIU666-ai](https://github.com/LIU666-ai). [Issue #104](https://github.com/sobranie2406/modureader/issues/104)
- **Desktop reading** Closing the reading window returns to the bookshelf. Choose installed fonts directly for body text and English.
- **Vertical OCR** Reflow recognized columns in vertical reading order and retain their links to source pages and notes.
- **Book-specific style** Save the reading style panel and its submenus locally for each book, including layout, fonts, backgrounds, CSS profiles, headers, footers, and page-turn controls. Turn it off to use shared settings, or back on to restore the book’s settings.
- **Reading sync** Apple devices can choose iCloud, WebDAV, or S3. Sync book files is on by default and can be turned off on all platforms. Reading progress, notes, and other reading data still sync and match books already imported with the same file hash. The WebDAV remote library remains independently available.
- **Reading statistics** Book details can show the last reading session end time for each day. This is on by default and can be turned off. Thanks [@1Cookie2gavh](https://github.com/1Cookie2gavh). [PR #105](https://github.com/sobranie2406/modureader/pull/105)
- **Reader controls** Customize tap actions in an illustrated 3×3 grid. Existing assignments carry over. The bookshelf now uses a multi-select icon in its toolbar.
- **Translation** Reading translation and Classical Chinese translation offer translation-only, stacked and side-by-side layouts. Customize the translation font, color, size and styling.
- **Plugin debugging** A local MCP interface on desktop can package, install and test temporary plugins in a selected workspace. Thanks [@RuizeSun](https://github.com/RuizeSun). [PR #109](https://github.com/sobranie2406/modureader/pull/109)
- **Reading layout** Ignore blank EPUB paragraphs per book in either horizontal or vertical layout.
- **OCR** Set a per-page limit of 15, 30, 60 or 120 seconds. The default is 30 seconds.
- **Android** Add a 32-bit ARM APK for `armeabi-v7a`. Both ARM packages require Android 8.0 or later.
- **Whole-book page numbers** Horizontal headers and footers can show the current page and total pages or the reading percentage.
- **English font** Letters and numbers can independently follow the book’s fonts.

### Fix · Fixes

- **Sync** Improve retries after sync database read or write failures and keep incomplete merges out of the library.
- **PDF** Fix low-bit-depth palettes in some JPEG 2000 images.
- **Vertical reading** Desktop arrow keys follow the corresponding tap zones. Improve EPUB paragraph layout in the ruled red frame and font fallback.
- **Linux reading** Fix an occasional blank first page when entering a new EPUB chapter. Thanks [@boreascn](https://github.com/boreascn) for the reproduction and investigation. [Issue #106](https://github.com/sobranie2406/modureader/issues/106)
- **Translation layout** Refresh the text when switching layouts. Honor side-by-side pagination and fix blank pages that could appear at chapter ends after background pretranslation.
- **Scanned PDF** Allow bookmarks on image-only pages and let OCR finish or skip a page when it is blank or the page limit is reached.
- **Desktop images** Open an ordinary illustration with a long press or right-click. A single click follows the reader’s tap zones. Linked images still open their links or footnotes. Keyboard page turning resumes when the viewer closes.
- **EPUB text size** Allow font size changes with publisher styles enabled and preserve the proportions of headings and body text.
- **Android image saving** Fix a possible crash when saving from the image viewer or an excerpt card. Original images are saved to `Pictures/Modu`.
- **Android in-app updates** Recognize both `arm64` and `arm64-v8a` filenames for the 64-bit APK.

### CI · Build and release

- Verify the architecture, signatures and integrity of both Android APKs in the release workflow. GitHub and Gitee attach installers only. SHA-256 verification remains in the build and update manifest.

### Downloads

| Android device | ABI | Installer |
| --- | --- | --- |
| Standard 64-bit ARM | `arm64-v8a` | `Modu-1.3.14-android-arm64.apk` |
| 32-bit ARM | `armeabi-v7a` | `Modu-1.3.14-android-armeabi-v7a.apk` |

Also available for iOS ARM64, macOS ARM64 / x64, Windows ARM64 / x64, Debian 13 DEB ARM64 / x64, Linux x64 AppImage, and HarmonyOS ARM64.

Sign the iOS IPA and HarmonyOS HAP before installing. macOS packages use ad-hoc signing. Windows requires WebView2. See the installation guide for AppImage dependencies and Ubuntu 24.04 setup.

[源码 / Source](https://github.com/sobranie2406/modureader/tree/v1.3.14) · [安装说明 / Installation](https://github.com/sobranie2406/modureader/blob/v1.3.14/docs/RELEASING.md) · [许可 / License](https://github.com/sobranie2406/modureader/blob/v1.3.14/LICENSE) · [致谢 / Notice](https://github.com/sobranie2406/modureader/blob/v1.3.14/NOTICE)
