# Modu changelog

Latest stable: **1.3.19+10225**. Updated 2026-12-31.

[Settings](../docs/SETTINGS.md) · [中文设置指南](../docs/SETTINGS_zh.md) · [Published releases](https://github.com/sobranie2406/modureader/releases)

Older sections retain their original version scope; they are not current acceptance reports.

## 1.3.19

### 简体中文

#### Feat · 新功能

- **远程书库** 新增 S3 只读书库。WebDAV、FTP 和 S3 可在服务器支持时分段下载大文件，中断后续传。 感谢 @dgggh-56 [Issue #147](https://github.com/sobranie2406/modureader/issues/147)。
- **PDF 漫画模式** 可为每本书保留原图颜色，切换主题只改变页面外的背景。还可单独旋转 PDF 页面。
- **书架搜索** 书籍、笔记、书签和设置四项可自由组合筛选。
- **原位添加** 遇到重复书籍可全部关联、全部跳过，或取消剩余导入。
- **AI 对话** 查看每条回复的用量和费用估算，切换重新生成前后的回复。费用控制支持选择分词词表插件。 感谢 @RuizeSun [PR #148](https://github.com/sobranie2406/modureader/pull/148)。
- **AI 服务** 新增 TrustedRouter、MartLLM、LiteLLM 和 Infer。AI 知识默认使用软件界面语言回答。 感谢 @jperla [PR #149](https://github.com/sobranie2406/modureader/pull/149)、@al-global-tech [PR #150](https://github.com/sobranie2406/modureader/pull/150)、@prodmanpd [PR #153](https://github.com/sobranie2406/modureader/pull/153)、@tarunspandit [PR #154](https://github.com/sobranie2406/modureader/pull/154)。
- **元旦彩蛋** 2027 年 1 月 1 日至 3 日，首次打开每个版本时送上一张新年贺卡。点按可跳过。

#### Fix · 修复

- **翻页与显示** 改善高清扫描漫画翻页卡顿和竖线，修复部分设备 EPUB 翻页无响应、Windows 高分屏分栏异常，以及 Mac 切换 PDF 主题后文字消失。 感谢 @dgggh-56 [Issue #147](https://github.com/sobranie2406/modureader/issues/147)。
- **WebDAV 同步** 改善部分服务器拒绝上传、同步目录缺失和重试失败的问题。 感谢 @Dominic-KK [Issue #145](https://github.com/sobranie2406/modureader/issues/145)。
- **AI 估算** 修正输入用量重复校准和缓存命中估算，改善 DeepSeek 工具调用的上下文处理。 感谢 @RuizeSun [PR #151](https://github.com/sobranie2406/modureader/pull/151)。
- **系统朗读与查询** 校准 iOS 系统朗读倍速，修复 Mac 联网搜索无法滚动。书名和作者名缺字时优先用系统衬线字体。

#### CI · 构建与发布

- **墨水屏专版** 32 位和 64 位专版保持黑白无动画。普通版开启墨水屏模式或系统减少动态效果时也会跳过元旦动画。

### English

#### Feat · Features

- **Remote libraries** Browse read-only S3 libraries. WebDAV, FTP and S3 can download large files in parts and resume interrupted transfers on supported servers. Thanks to @dgggh-56 [Issue #147](https://github.com/sobranie2406/modureader/issues/147).
- **PDF comic mode** Keep the original artwork colors per book when changing the surrounding background. Rotate PDF pages independently of the screen.
- **Library search** Combine filters for books, notes, bookmarks and settings in any order.
- **In-place import** Link or skip all duplicates, or cancel the remaining imports.
- **AI chat** Check usage and estimated costs per reply, switch between regenerated answers and choose a tokenizer plugin in Cost Control. Thanks to @RuizeSun [PR #148](https://github.com/sobranie2406/modureader/pull/148).
- **AI providers** Added TrustedRouter, MartLLM, LiteLLM and Infer. AI Knowledge answers in the app language by default. Thanks to @jperla [PR #149](https://github.com/sobranie2406/modureader/pull/149), @al-global-tech [PR #150](https://github.com/sobranie2406/modureader/pull/150), @prodmanpd [PR #153](https://github.com/sobranie2406/modureader/pull/153), @tarunspandit [PR #154](https://github.com/sobranie2406/modureader/pull/154).
- **New Year greeting** From January 1 through 3, 2027, a greeting appears once per version. Tap outside the card to skip it.

#### Fix · Fixes

- **Page turns and display** Reduce stutter and vertical seams in scanned comics. Fix stalled EPUB turns on some devices, column layout on high-DPI Windows screens and missing PDF text after theme changes on Mac. Thanks to @dgggh-56 [Issue #147](https://github.com/sobranie2406/modureader/issues/147).
- **WebDAV sync** Improve recovery from refused uploads, missing sync folders and failed retries on some servers. Thanks to @Dominic-KK [Issue #145](https://github.com/sobranie2406/modureader/issues/145).
- **AI estimates** Fix duplicate input calibration and cache estimates, and improve context handling for DeepSeek tool calls. Thanks to @RuizeSun [PR #151](https://github.com/sobranie2406/modureader/pull/151).
- **Speech and lookup** Correct iOS system speech speed and restore scrolling in web search on Mac. Prefer serif fonts for missing title and author characters.

#### CI · Build and Release

- **E-Ink edition** Both 32-bit and 64-bit editions remain monochrome and animation-free. The standard app skips the greeting in E-Ink mode or when the system requests reduced motion.

## 1.3.18

### 简体中文

#### Feat · 新功能

- **EPUB 目录识别** 导入时根据书籍语言信息或正文判断中英文。优先使用书内目录，缺失时按章节标题生成，支持英文数字词、罗马数字和简繁中文。
- **按书修正目录** 在「书籍详情 → 目录识别」选择自动识别、仅用书内目录或按中文、英文章节重建。重新打开本书后生效。
- **书签备注与颜色** 长按 PDF 或 EPUB 书签可添加、修改备注，支持用 11 种颜色分类和筛选。感谢 @dgggh-56。[Issue #142](https://github.com/sobranie2406/modureader/issues/142)
- **搜索书签** 在本书中搜索书签文字、备注和章节。全局搜索也可单独查看书签。感谢 @dgggh-56。[Issue #142](https://github.com/sobranie2406/modureader/issues/142)
- **独立夜间配色** 夜间背景和文字颜色可单独设置或恢复默认，支持本书独立样式和定时切换，保留白天的背景图片。感谢 @115MicroRGB。[Issue #144](https://github.com/sobranie2406/modureader/issues/144)
- **从图片回到正文** 在大图中长按或右键选择「在正文中定位」。同一张图多次出现时，可回到所选的那一处。感谢 @dgggh-56。[Issue #143](https://github.com/sobranie2406/modureader/issues/143)
- **全书图片** 阅读菜单的「更多」和顶部工具栏可直接打开 EPUB、MOBI、AZW3、FB2 的全书图片，按需加载，无需先找到插图。感谢 @dgggh-56。[Issue #143](https://github.com/sobranie2406/modureader/issues/143)
- **日漫翻页方向** PDF 和扫描书单页阅读可按书设置从右向左翻页，点击、滑动和翻页动画方向保持一致。感谢 @dgggh-56。[Issue #143](https://github.com/sobranie2406/modureader/issues/143)

#### Fix · 修复

- **WebDAV 同步** 连接 Koofr 等服务时，若同步前的检查因网络中断而失败，会自动重试。感谢 @dgggh-56。[Issue #141](https://github.com/sobranie2406/modureader/issues/141)
- **云端书籍下载** 区分空文件、误返回的网页和校验不一致，提示相应处理方法。感谢 @dgggh-56。[Issue #141](https://github.com/sobranie2406/modureader/issues/141)
- **EPUB 目录跳转** 保留没有链接的分组标题及子目录，修复外文章节漏识别和同一文件内多个章节的定位问题。
- **OLED 夜间背景** 未自定义夜间背景时恢复纯黑，已设置的颜色保持不变。感谢 @115MicroRGB。[Issue #144](https://github.com/sobranie2406/modureader/issues/144)

#### CI · 构建与发布

- **墨水屏专版** 支持按书修正 EPUB 目录、点击分组跳到首个子章节、编辑和搜索书签与笔记，以及设置左侧点按翻下一页。WebDAV 下载中断时可重试，并提示空记录或网页响应。保留黑白显示和无动画翻页。
- **双架构发布** 每次正式发布均构建并校验 32 位和 64 位墨水屏专版，普通版更新清单与专版安装包分开。

### English

#### Feat · Features

- **EPUB chapter detection** Modu checks the book’s language or samples its text on import. If the built-in contents are missing, it recognizes English number words, Roman numerals and Chinese headings in either script.
- **Per-book contents** In book details, choose automatic detection, the original contents only, or a rebuild from Chinese or English headings. Reopen the book to apply.
- **Bookmark notes and colors** Long-press a PDF or EPUB bookmark to add or edit a note. Organize and filter bookmarks using 11 colors. Thanks to @dgggh-56. [Issue #142](https://github.com/sobranie2406/modureader/issues/142)
- **Bookmark search** Search bookmarked text, notes and chapters within a book, or filter global results to bookmarks. Thanks to @dgggh-56. [Issue #142](https://github.com/sobranie2406/modureader/issues/142)
- **Night colors** Set or reset night text and background colors independently. Per-book styles and scheduled switching preserve the daytime background image. Thanks to @115MicroRGB. [Issue #144](https://github.com/sobranie2406/modureader/issues/144)
- **Locate an image in the text** Long-press or right-click an image in the viewer to jump to the selected occurrence, even if the book uses it several times. Thanks to @dgggh-56. [Issue #143](https://github.com/sobranie2406/modureader/issues/143)
- **Book image gallery** Open the gallery from More or the reading toolbar in EPUB, MOBI, AZW3 and FB2 books. Images load on demand. Thanks to @dgggh-56. [Issue #143](https://github.com/sobranie2406/modureader/issues/143)
- **Right-to-left page turns** Choose right-to-left reading per book for single-page PDFs and scans. Taps, swipes and slide animations follow the same direction. Thanks to @dgggh-56. [Issue #143](https://github.com/sobranie2406/modureader/issues/143)

#### Fix · Fixes

- **WebDAV sync** Interrupted preflight checks now retry automatically on services such as Koofr. Thanks to @dgggh-56. [Issue #141](https://github.com/sobranie2406/modureader/issues/141)
- **Cloud downloads** Separate messages explain how to handle empty files, unexpected web pages and checksum mismatches. Thanks to @dgggh-56. [Issue #141](https://github.com/sobranie2406/modureader/issues/141)
- **EPUB navigation** Preserve unlinked group headings and their children. Fix missing foreign-language headings and navigation to chapters within the same file.
- **OLED night background** Restore the pure black default while keeping custom night colors. Thanks to @115MicroRGB. [Issue #144](https://github.com/sobranie2406/modureader/issues/144)

#### CI · Build and Release

- **E-Ink edition** Override EPUB contents per book, open the first chapter in a group, edit and search bookmark notes, and set left taps to advance. Interrupted WebDAV reads can retry, with clearer errors for empty records or web pages. Turns remain monochrome and animation-free.
- **Both E-Ink builds** Every stable release builds and verifies both 32-bit and 64-bit E-Ink APKs. Standard app updates exclude both packages.

## 1.3.17

### 简体中文

#### Feat · 新功能

- **Bangumi 收藏与进度** 新增「我的 Bangumi 收藏」。可编辑收藏状态、评分、短评和隐私设置，逐章或按当前页批量标记阅读状态。默读可根据本地阅读百分比估算已读话数或册数，确认后再提交。感谢 @RuizeSun。[PR #129](https://github.com/sobranie2406/modureader/pull/129)
- **Bangumi 书籍详情** 可阅读长评，查看关联条目、作者和角色，按评分筛选短评。已配置授权服务的版本还支持在浏览器中登录 Bangumi。感谢 @RuizeSun。[PR #129](https://github.com/sobranie2406/modureader/pull/129)
- **大型词典导入** MDX 正文上限提高到 1 GiB，单个 MDD 资源文件和 ZIP 压缩包上限均为 4 GiB，ZIP 解压后词典文件合计上限为 8 GiB。单部词典最多支持 400 万条索引（含同义词）。导入期间仍可查询已安装的词典。
- **书架拖拽与多选** 长按拖动时，封面跟随手指或鼠标的按下位置，取消时平滑归位。书架和文件夹进入或退出多选时，标题和工具栏依次淡出、淡入，减少文字重叠和布局跳动。感谢 @RuizeSun。[PR #130](https://github.com/sobranie2406/modureader/pull/130)
- **首页 AI 历史** 阅读对话、划选提问和 AI 知识记录在历史列表中优先显示。无需打开原书即可查看和追问。追问只使用可见对话，不读取原书或调用阅读工具。重新打开历史列表时会刷新其他窗口已保存的对话。感谢 @1Cookie2gavh。[PR #131](https://github.com/sobranie2406/modureader/pull/131)
- **同步范围** 可按服务选择同步内容。跨设备续读时，可仅同步阅读进度，减少流量消耗。感谢 @115MicroRGB。[Issue #134](https://github.com/sobranie2406/modureader/issues/134)
- **章节字数** 目录可显示每章字数。感谢 @115MicroRGB。[Issue #135](https://github.com/sobranie2406/modureader/issues/135)
- **DeepSeek 朗读** 新增独立语音接口和单句重读，减少加速播放时句尾、段尾漏读。感谢 @LightBulb0。[Issue #136](https://github.com/sobranie2406/modureader/issues/136)
- **OCR 连续朗读** 从选中文字或识别结果开始朗读，读完当前页后自动翻页续读。
- **多角色朗读** 可为旁白和对话分别设置系统音色与语速，支持按书设置和可选的 AI 预处理。感谢 @1Cookie2gavh。[PR #138](https://github.com/sobranie2406/modureader/pull/138)
- **墨水屏模式** 脚注改为不透明白底黑字。支持的设备可手动全刷，也可按翻页次数自动全刷。
- **AI 用量与预算** 按用途查看本地用量和费用估算，支持自定价格、插件计价规则、月度提醒及到限暂停。仅已计价且币种相符的请求计入预算，实际费用以服务商账单为准。感谢 @RuizeSun。[PR #140](https://github.com/sobranie2406/modureader/pull/140)

#### Fix · 修复

- **书籍标签** 修复书籍详情页加载标签时占位内容显示异常的问题。感谢 @RuizeSun。[PR #129](https://github.com/sobranie2406/modureader/pull/129)
- **Bangumi 状态更新** 章节列表支持翻页，批量标记前会显示本页将修改的章节数。若提交已成功但刷新失败，会提示重新刷新，避免重复提交。感谢 @RuizeSun。[PR #129](https://github.com/sobranie2406/modureader/pull/129)
- **OCR 模型下载** 遇到临时网络中断时，自动重试受影响的文件或分片一次。若仍然失败，提示中会列出出错的文件名，已通过校验的文件会保留。
- **连续滚动** 减少 EPUB 滚动经过整页封面或多张图片集中加载时的卡顿、回跳和留白。
- **鸿蒙 PDF** 打开本地 PDF 时分段读取并校验数据，减少大文件因单次读取受限而打开失败的情况。感谢 @Jasper486-Yuk1 的反馈。[Issue #124](https://github.com/sobranie2406/modureader/issues/124)
- **Android 图片保存** 按图片实际格式保存 EPUB 插图，修复部分图片可以正常查看却无法保存到相册的问题。
- **Windows 系统朗读** 支持 **0.1～4 倍速**，修复部分语音高速朗读失败、超过 2 倍后不再加速和低速降速不足的问题。实际语速取决于系统语音引擎。感谢 @1Cookie2gavh。[PR #131](https://github.com/sobranie2406/modureader/pull/131)
- **移动端划选** 修复 iOS 和 Android 长按选词后拖不动选区手柄、松手后选区缩回原词的问题。拖到页边空白处时保留最后一次有效选区，已取消的选区不会重新出现。感谢 @1Cookie2gavh。[PR #131](https://github.com/sobranie2406/modureader/pull/131)
- **EPUB 重新导入** 修复删除旧书和云端副本后，重新导入修改过的 EPUB 仍显示旧内容的问题。感谢 @115MicroRGB。[Issue #132](https://github.com/sobranie2406/modureader/issues/132)
- **iOS 音量键** 修复开启音量键翻页后按键无响应的问题。感谢 @115MicroRGB。[Issue #133](https://github.com/sobranie2406/modureader/issues/133)
- **Android 仿真翻页** 修复页面错位和双页模式下书脊位置异常的问题。感谢 @RuizeSun。[Issue #137](https://github.com/sobranie2406/modureader/issues/137)
- **词典资源** 按索引读取大型 MDD 文件并显示导入进度。
- **译文朗读** 修复 EPUB 翻页或跨章后画面显示译文、朗读却跳回原文的问题。
- **Apple 系统朗读** 修复朗读语言恢复问题，减少重复加载语音列表。
- **AI 工具调用** 修复部分 OpenAI 模型查询阅读记录时因推理参数冲突而报错的问题。
- **Linux 阅读显示** 修复部分显卡下打开 EPUB 和 PDF 时阅读区黑屏的问题，图像传输失败时自动切换渲染方式。感谢 @go1em。[Issue #139](https://github.com/sobranie2406/modureader/issues/139)

#### CI · 构建与发布

- **GitHub Actions** 将构建、测试和发布工作流中的相关操作升级到 Node.js 24 运行时，项目构建继续使用 Node.js 22。
- **Android 墨水屏专版** 提供 32 位（`armeabi-v7a`）和 64 位（`arm64-v8a`）独立安装包，可与普通版共存。支持黑白阅读、左右点按翻页、系统朗读和 OCR。需 Android 7.0 及 WebView 70 或更高版本。

### English

#### Feat · Features

- **Bangumi collections and progress** Edit status, ratings, short reviews and privacy. Mark chapters individually or in batches. Confirm chapter or volume estimates from local progress before submitting. Thanks to @RuizeSun. [PR #129](https://github.com/sobranie2406/modureader/pull/129)
- **Bangumi book details** Read long reviews, browse related entries, authors and characters, and filter short reviews by rating. Builds with the authorization service configured also support browser sign-in. Thanks to @RuizeSun. [PR #129](https://github.com/sobranie2406/modureader/pull/129)
- **Large dictionaries** Import up to 1 GiB per MDX, 4 GiB per MDD or ZIP, 8 GiB extracted and 4 million index entries including aliases. Existing dictionaries remain searchable.
- **Bookshelf drag and selection** Covers follow the grab point and slide back on cancel. Titles and toolbars fade in sequence to avoid overlap when selecting books. Thanks to @RuizeSun. [PR #130](https://github.com/sobranie2406/modureader/pull/130)
- **AI history on the home page** View and continue reading, selection and AI Knowledge chats without opening a book. Follow-ups use only visible messages. Reopening history refreshes chats from other windows. Thanks to @1Cookie2gavh. [PR #131](https://github.com/sobranie2406/modureader/pull/131)
- **Sync scope** Choose what to sync for each service. Sync just reading progress to save bandwidth when switching devices. Thanks to @115MicroRGB. [Issue #134](https://github.com/sobranie2406/modureader/issues/134)
- **Chapter lengths** Show chapter word counts in the table of contents. Thanks to @115MicroRGB. [Issue #135](https://github.com/sobranie2406/modureader/issues/135)
- **DeepSeek narration** Use a dedicated speech service and replay individual sentences. Improved handling of sentence and paragraph endings at faster speeds. Thanks to @LightBulb0. [Issue #136](https://github.com/sobranie2406/modureader/issues/136)
- **Continuous OCR narration** Start from a selection or OCR preview and continue automatically onto the next page.
- **Multiple voices** Set separate system voices and speeds for narration and dialogue, with per-book settings and optional AI preprocessing. Thanks to @1Cookie2gavh. [PR #138](https://github.com/sobranie2406/modureader/pull/138)
- **E-ink mode** Footnotes use opaque white backgrounds and black text. Supported devices can refresh the screen manually or at a chosen page interval.
- **AI usage and budgets** Track usage and estimated costs by feature. Set custom or plugin rates and monthly alerts or pauses. Budgets count only priced requests in the chosen currency. Provider bills are final. Thanks to @RuizeSun. [PR #140](https://github.com/sobranie2406/modureader/pull/140)

#### Fix · Fixes

- **Book tags** Restore the loading placeholder for tags on the book details page. Thanks to @RuizeSun. [PR #129](https://github.com/sobranie2406/modureader/pull/129)
- **Bangumi updates** Review the number of chapters to update on each page. If refreshing fails after a successful save, retry without resubmitting. Thanks to @RuizeSun. [PR #129](https://github.com/sobranie2406/modureader/pull/129)
- **OCR model downloads** Retry interrupted files or chunks once. Show the failed file name and keep verified files.
- **Continuous scrolling** Reduce stutter, scroll jumps and blank space when passing full-page EPUB covers or loading several images at once.
- **HarmonyOS PDFs** Read and validate local PDFs in chunks to reduce failures when large files exceed the size limit for a single read. Thanks to @Jasper486-Yuk1 for reporting this. [Issue #124](https://github.com/sobranie2406/modureader/issues/124)
- **Saving images on Android** Detect the actual format of EPUB illustrations so images that display correctly can also be saved to the gallery.
- **Windows system speech** Supports **0.1×–4×**. Fixes playback failures, speeds stuck at 2× and insufficient slowdown. Actual speed depends on the voice engine. Thanks to @1Cookie2gavh. [PR #131](https://github.com/sobranie2406/modureader/pull/131)
- **Mobile text selection** On iOS and Android, drag selection handles without snapping back to one word, losing the selection in a margin or restoring a cleared selection. Thanks to @1Cookie2gavh. [PR #131](https://github.com/sobranie2406/modureader/pull/131)
- **EPUB reimport** Show updated content after deleting a book and its cloud copy and importing the revised EPUB. Thanks to @115MicroRGB. [Issue #132](https://github.com/sobranie2406/modureader/issues/132)
- **iOS volume buttons** Restore page turning when volume-button navigation is enabled. Thanks to @115MicroRGB. [Issue #133](https://github.com/sobranie2406/modureader/issues/133)
- **Android page curl** Correct page alignment and the spine position in two-page mode. Thanks to @RuizeSun. [Issue #137](https://github.com/sobranie2406/modureader/issues/137)
- **Dictionary resources** Read large MDD files by indexed offsets and show import progress.
- **Translated narration** Keep reading the displayed translation across EPUB pages and chapters.
- **Apple system speech** Restore the narration language and avoid repeatedly loading the voice list.
- **AI tool calls** Resolve conflicting reasoning settings when some OpenAI models query reading history.
- **Linux rendering** Fix black EPUB and PDF pages on some graphics cards and fall back to pixel upload if image transfer fails. Thanks to @go1em. [Issue #139](https://github.com/sobranie2406/modureader/issues/139)

#### CI · Build and Release

- **GitHub Actions** Upgrade actions used for builds, tests and releases to the Node.js 24 runtime. Project builds continue to use Node.js 22.
- **Android E-Ink edition** Available for 32-bit (`armeabi-v7a`) and 64-bit (`arm64-v8a`) devices. Installs alongside standard Modu. Includes monochrome reading, tap-to-turn pages, system speech and OCR. Requires Android 7.0+ and WebView 70+.

## 1.3.17-beta.5

### 简体中文

#### Fix · 修复

- **Linux 阅读黑屏** 修复部分设备开启硬件渲染后，打开 EPUB 或 PDF 时阅读区全黑的问题。硬件图像传输失败时自动改用像素传输。感谢 [@go1em](https://github.com/go1em) 的反馈。 [Issue #139](https://github.com/sobranie2406/modureader/issues/139)

### English

#### Fix · Fixes

- **Black pages on Linux** Fixed a black reading area when opening EPUBs or PDFs with hardware rendering on some devices. If DMA-BUF import or binding fails, the reader falls back to pixel upload. Thanks to [@go1em](https://github.com/go1em) for reporting this. [Issue #139](https://github.com/sobranie2406/modureader/issues/139)

## 1.3.16

### 简体中文

#### Feat · 新功能

- **Bangumi 书籍详情** 书籍详情可关联 Bangumi 条目，确认版本后查看评分、短评和个人收藏状态。访问令牌仅保存在本机。 感谢 [@RuizeSun](https://github.com/RuizeSun)。 [PR #127](https://github.com/sobranie2406/modureader/pull/127)
- **波浪线标注** 标注新增波浪线样式。可开启双击快速删除标注，默认关闭。 感谢 [@wuwansan319](https://github.com/wuwansan319) 的建议。 [Issue #125](https://github.com/sobranie2406/modureader/issues/125)
- **划选快捷键** 可为高亮、下划线和波浪线分别绑定快捷键，选中文字后按键即可标注。
- **阅读提醒** 阅读插件可按书设置提醒。安装「随读测验」插件后，可按阅读字数或章节出题，回顾错题。 感谢 [@wuwansan319](https://github.com/wuwansan319) 的建议。 [Issue #126](https://github.com/sobranie2406/modureader/issues/126)
- **书架筛选** 新增「搁置」和「弃读」，可与「未开始」「正在读」「已读完」组合筛选。标记只保存在本机，继续阅读时自动恢复为跟随进度。 感谢 [@1Cookie2gavh](https://github.com/1Cookie2gavh)。 [PR #128](https://github.com/sobranie2406/modureader/pull/128)

#### Fix · 修复

- **应用图标** 去除 Android、iOS 和 macOS 应用图标多余的内框或底板。
- **阅读插件** 修复部分阅读插件在 Android 和鸿蒙上无法启动的问题。
- **PDF 配色** 修复连续切换 PDF 配色时页面不刷新的问题，配色面板可直接选择默读主题色。 感谢 [@gewuagewua](https://github.com/gewuagewua) 的建议。 [Issue #123](https://github.com/sobranie2406/modureader/issues/123)
- **PDF 页码** PDF 默认显示文件实际页码，保留每本书已选的页码方式，并修正分栏阅读时的进度显示。
- **安卓最近任务** 修复从桌面图标启动后，最近任务中可能多出一张空白卡片的问题。
- **TXT 导入** 导入 TXT 时优先识别文件开头的编码标记，修复部分 UTF-16 中文书籍显示乱码的问题。
- **鸿蒙 PDF** 鸿蒙打开本地 PDF 时，若分段读取失败，会改用完整文件重试一次。 感谢 [@Jasper486-Yuk1](https://github.com/Jasper486-Yuk1) 的反馈。 [Issue #124](https://github.com/sobranie2406/modureader/issues/124)
- **图片浏览** 打开大图时保留当前图片，减少加载全书图片列表时的黑闪。
- **脚注弹窗** 脚注弹窗在排版完成后显示，避免打开时先放大再缩小。

#### CI · 构建与发布

- **Linux AppImage** 构建时复用上一正式版中通过校验的 WebKit，减少重复编译。

### English

#### Feat · Features

- **Bangumi** Link a book to a Bangumi entry after confirming the edition. View ratings, short reviews and your collection status. Access tokens stay on this device. Thanks to [@RuizeSun](https://github.com/RuizeSun). [PR #127](https://github.com/sobranie2406/modureader/pull/127)
- **Wavy underlines** Use wavy underlines for annotations. Double-tap deletion is available as an opt-in setting. Thanks to [@wuwansan319](https://github.com/wuwansan319). [Issue #125](https://github.com/sobranie2406/modureader/issues/125)
- **Selection shortcuts** Assign separate shortcuts to highlight, underline or add a wavy underline to selected text.
- **Reading reminders** Reading plugins can schedule reminders per book. Install the optional Reading Quiz plugin to take quizzes by character count or chapter and review mistakes. Thanks to [@wuwansan319](https://github.com/wuwansan319). [Issue #126](https://github.com/sobranie2406/modureader/issues/126)
- **Bookshelf filters** Mark books as shelved or abandoned and combine either filter with Not started, Reading or Finished. Marks stay on this device and clear when you resume reading. Thanks to [@1Cookie2gavh](https://github.com/1Cookie2gavh). [PR #128](https://github.com/sobranie2406/modureader/pull/128)

#### Fix · Fixes

- **App icons** Remove extra borders and backplates from app icons on Android, iOS and macOS.
- **Reading plugins** Fix startup failures affecting some reading plugins on Android and HarmonyOS.
- **PDF colors** Refresh PDF pages after consecutive color changes and offer Modu theme colors directly in the palette. Thanks to [@gewuagewua](https://github.com/gewuagewua). [Issue #123](https://github.com/sobranie2406/modureader/issues/123)
- **PDF numbering** Show physical PDF page numbers by default, preserve each book’s numbering preference and correct progress in column view.
- **Android Recents** Prevent an extra blank card from appearing in Recents after launching from the home screen.
- **TXT import** Honor the byte order mark when importing TXT files so Chinese text in UTF-16 books displays correctly.
- **HarmonyOS PDF** Retry with the full local PDF once if a range request fails on HarmonyOS. Thanks to [@Jasper486-Yuk1](https://github.com/Jasper486-Yuk1). [Issue #124](https://github.com/sobranie2406/modureader/issues/124)
- **Image viewer** Keep the current image visible while the gallery loads to reduce flicker.
- **Footnotes** Display footnotes after layout so the popup opens at its final size.

#### CI · Build and release

- **Linux AppImage** Reuse the verified WebKit build from the previous stable release to reduce compilation time.

## 1.3.15

### 简体中文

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

### English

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

## 1.3.14

### 简体中文

#### Feat · 新功能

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

#### Fix · 修复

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

#### CI · 构建与发布

- 安卓正式发布同时校验 32 位和 64 位 APK 的架构、签名及完整性。GitHub 和 Gitee 的发布附件只包含安装包，SHA-256 校验保留在构建流程和更新清单中。

### English

#### Feat · Features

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

#### Fix · Fixes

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

#### CI · Build and release

- Verify the architecture, signatures and integrity of both Android APKs in the release workflow. GitHub and Gitee attach installers only. SHA-256 verification remains in the build and update manifest.

## 1.3.13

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

## 1.3.12

### English

- Feat(bookshelf): Create collections from first-level subfolders when importing or linking a local folder, or importing a remote folder. Existing books keep their collections. ([Issue #99](https://github.com/sobranie2406/modureader/issues/99)) Thanks [@guo1505208031-design](https://github.com/guo1505208031-design).
- Feat(remote-library): Browse and download books from read-only FTP sources. FTP and WebDAV keep separate settings.
- Feat(tts): Add DeepSeek narration with Stella and Tide voices. ([PR #98](https://github.com/sobranie2406/modureader/pull/98)) Thanks [@RuizeSun](https://github.com/RuizeSun).
- Feat(linux): Use the same x64 AppImage on Ubuntu 24.04, Ubuntu 26.04 and Arch Linux.
- Fix(weread): Support WeRead API 1.0.6 and keep displaying lookup results when the service prompts for an upgrade.
- Fix(ocr): Distinguish image decoding, model loading and inference failures in Windows OCR logs. ([Issue #85](https://github.com/sobranie2406/modureader/issues/85))

### 简体中文

- Feat(bookshelf): 本地文件夹导入、原位添加和远程文件夹导入可按一级子文件夹创建合集，重复书保留原合集。([Issue #99](https://github.com/sobranie2406/modureader/issues/99)) 感谢 [@guo1505208031-design](https://github.com/guo1505208031-design)。
- Feat(remote-library): 远程书库支持通过只读 FTP 浏览和下载书籍，FTP 和 WebDAV 分别保存配置。
- Feat(tts): 新增 DeepSeek 朗读，可选海星和暗潮两种音色。([PR #98](https://github.com/sobranie2406/modureader/pull/98)) 感谢 [@RuizeSun](https://github.com/RuizeSun)。
- Feat(linux): Ubuntu 24.04、Ubuntu 26.04 和 Arch Linux 共用一个 x64 AppImage。
- Fix(weread): 适配微信读书 API 1.0.6，收到接口升级提示时照常显示查询结果。
- Fix(ocr): Windows OCR 日志可区分图片解码、模型加载和推理失败。([Issue #85](https://github.com/sobranie2406/modureader/issues/85))

## 1.3.12-beta.1

### English

- Add DeepSeek as a narration engine with Stella and Tide voices. ([PR #98](https://github.com/sobranie2406/modureader/pull/98)) Thanks [@RuizeSun](https://github.com/RuizeSun).
- Browse and download books from a read-only FTP source in Remote Library.
- Use one x64 AppImage on Ubuntu 24.04, Ubuntu 26.04 and Arch Linux.

### 简体中文

- 朗读新增 DeepSeek，可选海星和暗潮两种音色。([PR #98](https://github.com/sobranie2406/modureader/pull/98)) 感谢 [@RuizeSun](https://github.com/RuizeSun)。
- 远程书库可通过只读 FTP 浏览和下载书籍。
- Ubuntu 24.04、Ubuntu 26.04 和 Arch Linux 共用一个 x64 AppImage。

## 1.3.11

### English

- Feat(pdf): View two PDF pages side by side, with separate cropping for each page. Image enhancement carries over when switching to continuous scroll.
- Feat(translation): Pretranslate the next 1–5 pages in reader translation and Classical Chinese translation. Continue into the next chapter when needed.
- Feat(reader): Assign “Open table of contents” to a custom tap zone. ([Issue #92](https://github.com/sobranie2406/modureader/issues/92)) Thanks [@chchoo](https://github.com/chchoo).
- Feat(plugins): Review permissions in plugin settings or grant them when prompted. Plugins can use their own data storage and request access to books, notes and search. ([PR #94](https://github.com/sobranie2406/modureader/pull/94)) Thanks [@RuizeSun](https://github.com/RuizeSun).
- Feat(linux): Add an AppImage for Arch Linux x64 alongside the Debian 13 packages. ([Issue #96](https://github.com/sobranie2406/modureader/issues/96)) Thanks [@boreascn](https://github.com/boreascn).
- Fix(pdf): Keep mouse-wheel panning within a zoomed PDF page from turning it accidentally. ([Issue #93](https://github.com/sobranie2406/modureader/issues/93)) Thanks [@peterblack111](https://github.com/peterblack111).
- Fix(translation): Restore skipped paragraphs at page breaks and keep page turns responsive while translations arrive.
- Fix(reader): Keep line spacing consistent on the page before an illustration.
- Fix(macos): Dismiss reader menus and lookup popups by clicking outside them.
- Fix(ios): Fix blank PDF pages on iPad and improve importing books from Files.
- Fix(harmony): Fix book imports from folders on HarmonyOS. ([Issue #95](https://github.com/sobranie2406/modureader/issues/95)) Thanks [@Keenwind](https://github.com/Keenwind).
- Fix(windows): Fix crashes when closing reader views or releasing audio on shutdown.

### 简体中文

- Feat(pdf): PDF 支持双页并排，两页可分别裁边，切换至连续卷轴后保留图像增强设置。
- Feat(translation): 阅读翻译和文言文翻译可预译后续 1～5 页，本章页数不足时接着译下一章。
- Feat(reader): 自定义翻页区域可设为「打开目录」。 ([Issue #92](https://github.com/sobranie2406/modureader/issues/92)) 感谢 [@chchoo](https://github.com/chchoo)。
- Feat(plugins): 可在插件设置里管理权限，也可在使用时按提示授权。插件有独立存储，可申请访问书籍、笔记和搜索。 ([PR #94](https://github.com/sobranie2406/modureader/pull/94)) 感谢 [@RuizeSun](https://github.com/RuizeSun)。
- Feat(linux): 新增面向 Arch Linux x64 的 AppImage，继续提供 Debian 13 安装包。 ([Issue #96](https://github.com/sobranie2406/modureader/issues/96)) 感谢 [@boreascn](https://github.com/boreascn)。
- Fix(pdf): 修复放大 PDF 后用鼠标滚轮移动页面时误触发翻页的问题。 ([Issue #93](https://github.com/sobranie2406/modureader/issues/93)) 感谢 [@peterblack111](https://github.com/peterblack111)。
- Fix(translation): 修复页末漏译和译文更新期间点击翻页失灵的问题。
- Fix(reader): 修复插画前一页行距过大的问题。
- Fix(macos): 点击阅读菜单或查询弹窗外侧即可关闭。
- Fix(ios): 修复 iPad 上打开 PDF 空白的问题，改善从「文件」导入书籍。
- Fix(harmony): 修复鸿蒙从文件夹导入书籍失败的问题。 ([Issue #95](https://github.com/sobranie2406/modureader/issues/95)) 感谢 [@Keenwind](https://github.com/Keenwind)。
- Fix(windows): 修复关闭阅读页面或退出时释放音频导致的崩溃。

## 1.3.10

### English

- Feat(reader): Add auto-scroll to standard reading and PDF/OCR reflow, with adjustable speed, e-ink scroll steps, a draggable control bar, and a stop timer up to 120 minutes. The screen stays awake while scrolling. Tap the page to recall the scroll or narration bar after it hides. ([Issue #84](https://github.com/sobranie2406/modureader/issues/84)) Thanks [@zhangxiaochang](https://github.com/zhangxiaochang).
- Fix(reader): Pause auto-scroll during a drag and resume from the new position when you let go. Improve cross-chapter scrolling and keep the current passage in view when reflow layout changes. ([Issue #88](https://github.com/sobranie2406/modureader/issues/88)) Thanks [@zhangxiaochang](https://github.com/zhangxiaochang).
- Feat(reader): Add swipe-to-highlight quick marking on mobile reflow pages. Connected marks can merge.
- Feat(plugins): Add a catalog of reviewed plugins with GitHub and Gitee sources. Install and update compatible plugins from settings, with an on-device mode for testing your own plugins. The optional Private Books plugin can hide or restore books and lock them with a passcode. Private books, their notes, and reading progress stay on the device.
- Feat(plugins): Save an article from a URL, preview its text as Markdown, then export it or add it to the bookshelf with the optional Web Read Later plugin.
- Feat(dictionary): Let the optional lookup plugin try English word forms, French elisions, and custom patterns after an exact lookup misses. ([Issue #83](https://github.com/sobranie2406/modureader/issues/83)) Thanks [@zhuhui-in](https://github.com/zhuhui-in).
- Feat(sync): Explain the counts and conflict options in the sync preview, add upload-only sync, and ask for confirmation again if the list of books to remove has changed. ([PR #86](https://github.com/sobranie2406/modureader/pull/86), [PR #87](https://github.com/sobranie2406/modureader/pull/87)) Thanks [@1Cookie2gavh](https://github.com/1Cookie2gavh).
- Fix(sync): Follow WebDAV redirects that add a trailing slash to WeRead and OCR metadata directories.
- Fix(reader): Preserve the paragraph's text size when a book displays a rare character as an inline image.
- Feat(search): Use downloaded local models for semantic search on all platforms, including HarmonyOS.
- Fix(ocr): Restore PDF text extraction, page and region rendering, and local OCR in HarmonyOS PDF reflow. ([Issue #85 discussion](https://github.com/sobranie2406/modureader/issues/85#issuecomment-6947843346)) Thanks [@gexiaoqing2009](https://github.com/gexiaoqing2009) and [@Keenwind](https://github.com/Keenwind).

### 简体中文

- Feat(reader): 普通阅读和 PDF／OCR 重排的滚动模式支持自动滚动，可调速度，适配电纸书分步滚动。浮动条可拖动，支持 0～120 分钟定时停止，滚动期间屏幕常亮。滚动和朗读浮动条闲置后收起，轻点页面可唤回。 ([Issue #84](https://github.com/sobranie2406/modureader/issues/84)) 感谢 [@zhangxiaochang](https://github.com/zhangxiaochang)。
- Fix(reader): 拖动页面时暂缓自动滚动，松手后从当前位置继续。改善跨章滚动衔接，并在重排布局变化后保留当前阅读位置。 ([Issue #88](https://github.com/sobranie2406/modureader/issues/88)) 感谢 [@zhangxiaochang](https://github.com/zhangxiaochang)。
- Feat(reader): 移动端重排页支持快速标记，划过文字即可高亮，相连的划线可合并。
- Feat(plugins): 设置里的插件页可从 GitHub 或 Gitee 安装和更新审核上架的插件，也提供本机开发调试入口。安装「私密书籍」插件后可隐藏、恢复书籍并设置密码，私密书籍、笔记和进度均留在本机。
- Feat(plugins): 「网页稍后阅读」插件可以提取网页正文，预览 Markdown，再导出或加入书架。
- Feat(dictionary): 安装「查词预处理」插件后，原词查不到时可尝试英语词形、法语省音形式和自定义规则。 ([Issue #83](https://github.com/sobranie2406/modureader/issues/83)) 感谢 [@zhuhui-in](https://github.com/zhuhui-in)。
- Feat(sync): 同步预览说明各项数量和冲突处理选项，新增「仅上传」模式。待移除书籍名单发生变化时，重新确认后才继续。 ([PR #86](https://github.com/sobranie2406/modureader/pull/86), [PR #87](https://github.com/sobranie2406/modureader/pull/87)) 感谢 [@1Cookie2gavh](https://github.com/1Cookie2gavh)。
- Fix(sync): 修复 WebDAV 给微信读书和 OCR 资料目录补上末尾斜杠时的同步错误。
- Fix(reader): 修复书内用行内图片显示生僻字时，所在段落字号异常的问题。
- Feat(search): 各平台的语义搜索使用下载到本机的模型，鸿蒙也支持本地推理。
- Fix(ocr): 修复鸿蒙 PDF 重排的文本提取、整页与局部取图，以及扫描页本地 OCR。 ([Issue #85 讨论](https://github.com/sobranie2406/modureader/issues/85#issuecomment-6947843346)) 感谢 [@gexiaoqing2009](https://github.com/gexiaoqing2009) 和 [@Keenwind](https://github.com/Keenwind)。

## 1.3.10-beta.4

### English

- Feat(reader): Add adjustable auto scroll for standard text and reflow reading in scroll mode, with draggable controls and device-local speed settings. ([#84](https://github.com/sobranie2406/modureader/issues/84)) Thanks [@zhangxiaochang](https://github.com/zhangxiaochang).
- Feat(tts): Hide floating narration and auto-scroll controls after five idle seconds; tap the page to reveal them.
- Feat(reader): Keep the screen awake during auto scroll and add a timer button with a 0–120 minute stop timer.
- Feat(reader): Add quick marking to mobile PDF/OCR reflow: swipe to highlight, merge connected marks, and use the existing menu-after-marking setting.
- Fix(reader): Improve low-speed auto scrolling on compatible WebViews and keep reflow text in place after font, rotation or split-size changes.
- Fix(reader): Improve cross-chapter scrolling and retain a line of context during aligned scroll paging.
- Feat(reader): Use timed scroll steps in e-ink mode at the selected reading speed.
- Feat(plugins): Enable reviewed JavaScript actions and add an optional private-books plugin with local locking, book visibility and a six-digit passcode. The plugin page offers GitHub/Gitee sources and independent compatible plugin updates.
- Feat(dictionary): Add optional lookup preprocessing for English word forms, French elisions and custom regex candidates, keeping exact matches first. ([#83](https://github.com/sobranie2406/modureader/issues/83)) Thanks [@zhuhui-in](https://github.com/zhuhui-in).
- Feat(plugins): Add a web read-later plugin to extract article text, preview Markdown, then export it or add it to the bookshelf.

- Fix(sync): Recognize WeRead and OCR metadata directories when a WebDAV server redirects to their trailing-slash URLs.

### 简体中文

- Feat(reader): 普通阅读和重排页在滚动翻页模式下支持自动滚动，提供可拖动浮动条与倍速调节，速度仅本机保存。 ([#84](https://github.com/sobranie2406/modureader/issues/84)) 感谢 [@zhangxiaochang](https://github.com/zhangxiaochang)。
- Feat(tts): 朗读与自动滚动浮动条闲置 5 秒后隐藏，轻点页面重新显示。
- Feat(reader): 自动滚动期间保持屏幕常亮，浮动条新增计时按钮，可设置 0～120 分钟定时停止。
- Feat(reader): 移动端重排页支持快速标记，划过文字即可高亮，连续划线自动合并，并沿用标记后弹出菜单的设置。
- Fix(reader): 改善低速自动滚动的平滑度，重排页调整字体、旋转或改变分屏比例后保持阅读位置。
- Fix(reader): 改善跨章滚动衔接，开启自动对齐时翻屏保留一行上下文。
- Feat(reader): 电纸书模式按当前阅读速度间隔滚动，减少连续刷新。
- Feat(plugins): 支持审核通过的脚本动作，新增可选私密书籍插件，提供本机锁定、书架显示范围和六位密码；插件页面可选 GitHub／Gitee 来源，兼容的插件可独立更新。
- Feat(dictionary): 新增可选「查词预处理」插件，原词未命中后尝试英语常见词形、法语省音前缀和自定义正则候选。 ([#83](https://github.com/sobranie2406/modureader/issues/83)) 感谢 [@zhuhui-in](https://github.com/zhuhui-in)。
- Feat(plugins): 新增「网页稍后阅读」插件，提取网页正文并预览 Markdown，可导出或加入书架。

- Fix(sync): 修复 WebDAV 为微信读书和 OCR 资料目录补全末尾斜杠时导致的同步失败。

## 1.3.9

### English

- Feat(books): Read original files and folders in place, with read-only access, source badges, relinking and conversion to internal copies. Keep notes and reading progress when switching sources. Reading data continues to sync while linked originals stay on the device.

- Feat(search): Choose Books, Notes or both from bookshelf search. Keep current-book note searches within that book, and place the history layout editor beside the date. ([PR #82](https://github.com/sobranie2406/modureader/pull/82)) Thanks [@1Cookie2gavh](https://github.com/1Cookie2gavh).

- Feat(pdf): Zoom PDF pages with Ctrl + mouse wheel on Windows/Linux or Command + mouse wheel on macOS. In comparison mode, this zooms the original PDF while keeping the comparison text size. ([Issue #81](https://github.com/sobranie2406/modureader/issues/81)) Thanks [@gexiaoqing2009](https://github.com/gexiaoqing2009).

- Fix(reader): Use compact AI dialogs and speech-bubble pointers on adjustable windows, with rounded corners and a fixed source anchor while dragging. Keep the text beneath menus and dialogs undimmed.

- Fix(reader): Apply reading brightness consistently to dictionary, query and AI content dialogs, including embedded webpages, without applying the dimming twice.

- Fix(reader): Fix line-spacing adjustments and overlapping footnote text.

- Feat(sync): With automatic sync on and sync preview confirmation off, sync once when the app enters the background and once when it returns, including after unlocking. Save the current reading and narration positions before syncing.

- Fix(sync): Support dufs servers that offer Basic and Digest authentication together, fixing WebDAV connection tests and synchronization failures. ([Issue #80](https://github.com/sobranie2406/modureader/issues/80)) Thanks [@91zgaoge](https://github.com/91zgaoge).

- Fix(sync): Handle S3 directory names and prefixes containing spaces or percent signs, improving RustFS compatibility. ([Issue #78](https://github.com/sobranie2406/modureader/issues/78)) Thanks [@daxiguadev](https://github.com/daxiguadev).

- Fix(settings): Use normal input types for WebDAV addresses and usernames.

- Feat(settings): Add an automatic update-check switch in Advanced, enabled by default, and use a standard settings page for About Modu. Show release notes only once per installed version.

### 简体中文

- Feat(books): 新增文件与文件夹原位读取，原文件只读，支持来源标签、重新关联和转为内部副本，切换来源保留笔记与进度。阅读资料继续同步，原位原书保留在本设备。

- Feat(search): 书架搜索可选择书籍、笔记或两者一起搜索，本书笔记搜索限定在当前书籍；历史布局编辑按钮移到日期旁。 ([PR #82](https://github.com/sobranie2406/modureader/pull/82)) 感谢 [@1Cookie2gavh](https://github.com/1Cookie2gavh)。

- Feat(pdf): Windows／Linux 支持 Ctrl＋鼠标滚轮缩放 PDF，macOS 使用 Command＋鼠标滚轮；对照阅读仅缩放 PDF 原文，对照文字字号保持原样。 ([Issue #81](https://github.com/sobranie2406/modureader/issues/81)) 感谢 [@gexiaoqing2009](https://github.com/gexiaoqing2009)。

- Fix(reader): AI 弹窗改为紧凑布局，可移动弹窗使用四周圆角和气泡小尖角，拖动时保留原文锚点；菜单和弹窗下方的文字保持原有明暗。

- Fix(reader): 字典、查询、AI 等内容弹窗及内嵌网页统一跟随阅读亮度，修复部分内容过亮或重复变暗。

- Fix(reader): 修复行距调节不生效及注释文字重叠，改善正文和注释排版。

- Feat(sync): 开启自动同步并关闭同步前预览确认后，切入后台、返回前台各同步一次，解锁返回也会触发；同步前保存当前页面和朗读位置。

- Fix(sync): 兼容 dufs 同时提供 Basic 和 Digest 认证，修复 WebDAV 连接测试及同步报错。 ([Issue #80](https://github.com/sobranie2406/modureader/issues/80)) 感谢 [@91zgaoge](https://github.com/91zgaoge)。

- Fix(sync): 修复 S3 目录名称及前缀含空格、百分号时的读取错误，改善 RustFS 同步兼容。 ([Issue #78](https://github.com/sobranie2406/modureader/issues/78)) 感谢 [@daxiguadev](https://github.com/daxiguadev)。

- Fix(settings): WebDAV 地址和用户名改用普通输入类型，避免触发密码键盘。

- Feat(settings): 高级设置新增「自动检查更新」开关，默认开启；「关于默读」改为常规设置页，更新说明每个安装版本只显示一次。

## 1.3.8

### English

- Fix(reader): Improve older WebView compatibility for chapter loading, page turns, highlights and footnotes.

- Fix(tts): Apply local speed control to OpenAI-compatible speech; support independent pitch on Android and macOS.

- Feat(notes): Search excerpts, comments and chapter names across all notes or within the current book.

- Feat(reader): Place adjustable AI windows and footnotes near their source text when popup movement and resizing is enabled. ([Issue #75](https://github.com/sobranie2406/modureader/issues/75)) Thanks [@gexiaoqing2009](https://github.com/gexiaoqing2009).

- Fix(bookshelf): Keep folder cover density consistent across phone layouts.

- Feat(ocr): Add PP-OCRv6 Small as the default and Medium as a higher-accuracy option, retain v5, and provide Gitee model mirrors.

- Feat(dictionary): Add a copy button beneath each dictionary result.

- Fix(reader): Limit brightness adjustments to book content and content dialogs; keep menus and non-reading pages at system brightness in both themes.

- Feat(reader): Set header and footer fonts, colours and opacity independently, with reset controls.

- Feat(plugins): Preview plugin packages before installation and preserve registered dictionary, toolbar and reading actions. ([PR #72](https://github.com/sobranie2406/modureader/pull/72)) Thanks [@1Cookie2gavh](https://github.com/1Cookie2gavh).

- Fix(appearance): Refresh linked reading colours after palette, system brightness and scheduled theme changes; fix the fine-tune dialog layout. ([PR #76](https://github.com/sobranie2406/modureader/pull/76)) Thanks [@1Cookie2gavh](https://github.com/1Cookie2gavh).

- Docs(ui): Shorten guidance and move detailed instructions into question-mark popovers.

### 简体中文

- Fix(reader): 完善旧版 WebView 的章节加载、翻页、高亮和注释兼容。

- Fix(tts): OpenAI 兼容朗读支持本地语速调节，安卓和 macOS 支持独立音调调节。

- Feat(notes): 支持在全部笔记或当前书籍中搜索摘录、批注和章节名称。

- Feat(reader): 开启弹窗移动与缩放后，AI 小窗和注释框贴近原文显示。 ([Issue #75](https://github.com/sobranie2406/modureader/issues/75)) 感谢 [@gexiaoqing2009](https://github.com/gexiaoqing2009).

- Fix(bookshelf): 统一手机文件夹内的封面布局密度。

- Feat(ocr): 新增 PP-OCRv6 Small 默认模型及 Medium 高精度选项，保留 v5，提供 Gitee 模型镜像。

- Feat(dictionary): 每条字典释义下方新增复制按钮。

- Fix(reader): 深浅色模式均仅调整书籍及内容对话框亮度，菜单和非阅读界面保持系统亮度。

- Feat(reader): 页眉页脚支持独立设置字体、颜色和深浅，并可恢复默认。

- Feat(plugins): 插件安装前可预览内容，完善字典、划词工具栏和阅读动作的注册与恢复。 ([PR #72](https://github.com/sobranie2406/modureader/pull/72)) 感谢 [@1Cookie2gavh](https://github.com/1Cookie2gavh).

- Fix(appearance): 配色微调、系统明暗和定时主题变化后刷新联动的书页配色，修复微调窗口布局。 ([PR #76](https://github.com/sobranie2406/modureader/pull/76)) 感谢 [@1Cookie2gavh](https://github.com/1Cookie2gavh).

- Docs(ui): 精简界面说明，将详细操作指导收进问号弹层。

## 1.3.8-beta.3

### English

- Feat(appearance): Explain what each palette colour paints from the Colour style header and the fine-tune dialog, and keep a linked reading page in step when colours are fine-tuned, light/dark is switched or OLED black turns on.
- Fix(appearance): Stop the fine-tune colour dialog from failing its intrinsic layout on small screens.
- Fix(reader): Fall back to scroll animation when an older WebView lacks the animation completion promise, preventing page-turn failures while retaining compositor animation on supported WebViews.
- Feat(notes): Add keyword search from the notes home page and current-book notes. Match excerpts, comments and chapter names, with results linking back to the original passage.

### 简体中文

- Feat(appearance): 主题颜色页的「色彩风格」标题与「微调颜色」窗口新增说明气泡，逐一解释六种颜色用在哪里；开启「同时应用到阅读页」后，微调配色、切换明暗或开启纯黑都会立刻刷新书页配色。
- Fix(appearance): 修复「微调颜色」窗口在小屏幕上因列表测量失败而报错的问题。
- Fix(reader): 旧版 WebView 缺少动画完成回调时使用滚动动画，修复翻页报错；支持该能力的高版本继续保留原有动画优化。
- Feat(notes): 笔记首页增加全部笔记搜索，阅读界面及单本书笔记页增加本书搜索；匹配摘录、批注和章节名称，点击结果可返回原文。

## 1.3.8-beta.2

### English

- Fix(reader): Complete old-WebView compatibility for vertical column rules, quick marking and PDF annotations; verify generated scripts contain no unsupported replaceChildren calls.
- Fix(tts): Use local speed control for OpenAI and compatible services like MiMo; support independent local pitch on Android and macOS, preserving cached audio and pause state.

### 简体中文

- Fix(reader): 补齐竖排栏线、快速划线及 PDF 批注的旧版 WebView 兼容修复，并检查生成脚本，解决 Beta 1 中仍然出现的章节加载失败。
- Fix(tts): OpenAI 及兼容服务参照小米 TTS 使用本地变速；安卓和 Mac 支持独立本地音调调节，保留音频缓存及暂停状态。

## 1.3.8-beta.1

### English

- Fix(reader): Avoid unsupported DOM calls on older Android WebViews when drawing overlays, search/selection highlights and footnotes, preventing chapter-loading failures caused by `replaceChildren`.

### 简体中文

- Fix(reader): 阅读覆盖层、搜索／划词高亮及注释弹窗兼容旧版安卓 WebView，修复因不支持 `replaceChildren` 而出现的章节加载失败。

## 1.3.7

### English

- Feat(tts): Add optional narration/dialogue voices and independent speed multipliers, with per-book voice overrides and consistent buffered playback. ([PR #69](https://github.com/sobranie2406/modureader/pull/69) / [#74](https://github.com/sobranie2406/modureader/pull/74)) Thanks [@1Cookie2gavh](https://github.com/1Cookie2gavh).

- Feat(appearance): Add theme presets, custom palettes and optional reading-page colours. ([PR #70](https://github.com/sobranie2406/modureader/pull/70)) Thanks [@1Cookie2gavh](https://github.com/1Cookie2gavh).

- Feat(sync): Add optional manual-sync preview and conflict confirmation; preserve cancellation, deletion safeguards and cross-device convergence. ([PR #71](https://github.com/sobranie2406/modureader/pull/71) / [#73](https://github.com/sobranie2406/modureader/pull/73)) Thanks [@1Cookie2gavh](https://github.com/1Cookie2gavh).

- Feat(appearance): Restore scheduled day/night switching with custom hours, off by default.

- Feat(reader): Consolidate font management with multiple-file/folder import and previews in the installed list and reader selectors.

- Feat(pdf): Resize original/reflow comparison panes by dragging the divider; the temporary ratio is neither saved nor synced.

- Fix(reader): Hide More when all enabled toolbar actions fit, and show setting/PDF explanations through anchored question-mark popovers.

- Fix(dictionary): Import loose dictionary resources correctly when the Android picker caches files in separate folders.

- Fix(pdf): Use the PDF filename for newly imported titles instead of unreliable embedded metadata. ([Issue #68](https://github.com/sobranie2406/modureader/issues/68)) Thanks [@h9413](https://github.com/h9413).

- Feat(ocr): Use PP-OCRv5 Mobile as the default for new model selections while retaining existing choices.

### 简体中文

- Feat(tts): 新增可选的旁白／对话音色及独立语速倍率，支持按书覆盖音色，并保持缓存播放与暂停继续的速度一致。 ([PR #69](https://github.com/sobranie2406/modureader/pull/69) / [#74](https://github.com/sobranie2406/modureader/pull/74)) 感谢 [@1Cookie2gavh](https://github.com/1Cookie2gavh).

- Feat(appearance): 新增主题预设、自定义配色及可选的阅读页配色联动。 ([PR #70](https://github.com/sobranie2406/modureader/pull/70)) 感谢 [@1Cookie2gavh](https://github.com/1Cookie2gavh).

- Feat(sync): 新增可选的手动同步预览和冲突确认，保留取消、删除保护及跨设备一致性。 ([PR #71](https://github.com/sobranie2406/modureader/pull/71) / [#73](https://github.com/sobranie2406/modureader/pull/73)) 感谢 [@1Cookie2gavh](https://github.com/1Cookie2gavh).

- Feat(appearance): 恢复定时日夜切换，支持自定义时段，默认关闭。

- Feat(reader): 整合字体管理，支持多文件／整文件夹导入，已安装列表和阅读选择器按字体样式预览。

- Feat(pdf): 原文对照重排支持拖动分隔条调整比例，比例不记忆、不同步。

- Fix(reader): 顶部按钮全部显示时隐藏“更多”，设置及 PDF 菜单说明改为问号周边弹层。

- Fix(dictionary): 修复安卓文件选择器将文件缓存到不同目录时，字典附属资源导入失败。

- Fix(pdf): 新导入 PDF 使用文件名作为标题，避免内嵌元数据导致标题乱码。 ([Issue #68](https://github.com/sobranie2406/modureader/issues/68)) 感谢 [@h9413](https://github.com/h9413).

- Feat(ocr): 新模型选择默认使用 PP-OCRv5 移动版，保留已有模型选择。

## 1.3.7-beta.2

### English

- Feat(pdf): Drag the divider to resize the original and reflow panes in comparison mode. The ratio is temporary, is not synced and resets to equal panes when comparison is reopened.

- Fix(sync): Keep cancelled previews from publishing pending records, make confirmed choices converge across devices without undoing deletion safeguards, back up forced merges and refresh previews when the strategy changes. Preserve the original sync flow while preview is off ([#71](https://github.com/sobranie2406/modureader/pull/71)).

### 简体中文

- Feat(pdf): 原文对照重排支持拖动分隔条调节两侧比例；比例仅当前对照界面有效，不保存、不同步，重新打开恢复各占一半。

- Fix(sync): 取消预览时不再补传待同步记录；确认的冲突选择可跨设备保持一致并保留原有删除保护；强制合并前备份，切换策略时更新预览；关闭预览时保留原同步流程（[#71](https://github.com/sobranie2406/modureader/pull/71)）。

## 1.3.7-beta.1

### English

- Feat(sync): Preview a manual cloud sync before it writes: local and cloud timestamps, book gains and removals, reading-progress and note changes, plus an explicit choice for records changed on both devices.

- Feat(themes): Restore scheduled theme switching, keep the colour presets and consolidate reader appearance settings.

- Feat(fonts): Manage installed fonts with batch import and previews, and compact setting help into anchored popovers.

- Fix(ocr): Default new OCR selections to PP-OCRv5 Mobile, repair loose dictionary resources and keep imported PDF titles.

### 简体中文

- Feat(sync): 手动云端同步前显示预览：两端时间戳、书籍增删、阅读进度与笔记变化，并可对两端都改过的记录选择以本机或云端为准。

- Feat(themes): 恢复定时切换主题，保留配色预设并整合阅读外观设置。

- Feat(fonts): 支持字体批量导入、预览与管理，设置说明改为锚定式帮助弹层。

- Fix(ocr): 新建 OCR 选择默认 PP-OCRv5 Mobile，修复词典资源散落与 PDF 导入标题。

## 1.3.6

### English

- Fix(reader): Recover verified self-referencing EPUB note links so popups show the actual annotation instead of the source paragraph, preserving text layout and reading positions.

- Feat(reader): Swipe through other images in the book from the enlarged image viewer, retaining zoom and sharing.

- Feat(reader): Add text-filter profiles alongside CSS presets: hide matching text or its whole paragraph and skip filtered content during narration.

- Feat(reader): Apply supported font, spacing, color and alignment CSS settings to PDF/OCR reflow, and turn reflow pages using the configured tap regions.

- Fix(pdf): Restore single-finger swipe paging in unzoomed single-page reading while preserving enlarged-page panning, pinch zoom and text selection.

- Fix(sync): Keep success notices silent in every reader; retry failed sync three times before one notice with the reason, and silently defer offline or Wi-Fi-restricted attempts. Other screens retain their notices.

- Fix(dictionary): Allow MDD resource packages up to 2 GiB while retaining the 256 MiB MDX text limit and import validation.

- Fix(bookshelf): Restore scrolling to the last row of HarmonyOS book folders ([#65](https://github.com/sobranie2406/modureader/issues/65)). Thanks [@zggnice](https://github.com/zggnice) for the report.

- Fix(appearance): Accept integer-valued cover widths after restart and recover invalid values, preventing blank bookshelf and appearance pages ([#67](https://github.com/sobranie2406/modureader/issues/67)). Thanks [@zggnice](https://github.com/zggnice).

- Fix(history): Keep wide-screen reading-history content aligned to the top.

- Feat(update): Show all intervening stable-version changes when upgrading across multiple versions.

- Chore(settings): Remove the ANX-backup import entry from Advanced settings.

### 简体中文

- Fix(reader): 兼容部分 EPUB 注释链接错误指向自身的情况，核实配对后显示真正的注释，保留正文排版与阅读定位。

- Feat(reader): 放大书中图片后可左右滑动浏览其他图片，保留缩放与分享。

- Feat(reader): CSS 方案中新增文字过滤模板，可隐藏匹配文字或所在整段，朗读同步跳过过滤内容。

- Feat(reader): PDF／OCR 重排支持适用的字号、间距、配色与对齐 CSS 设置，并可按已配置的点击区域翻页。

- Fix(pdf): 恢复 PDF 单页未放大时的单指滑动翻页，保留放大平移、双指缩放及划词选择。

- Fix(sync): 所有阅读界面隐藏同步成功提示；失败后再重试 3 次，仍失败仅提醒一次并附原因；断网或不满足仅 Wi-Fi 条件时静默跳过，其他界面提示照旧。

- Fix(dictionary): MDD 资源包导入上限提高至 2 GiB，保留 MDX 正文 256 MiB 上限及导入校验。

- Fix(bookshelf): 修复鸿蒙书架分组无法滚动到末行（[#65](https://github.com/sobranie2406/modureader/issues/65)）。感谢 [@zggnice](https://github.com/zggnice) 反馈。

- Fix(appearance): 兼容重启后以整数读取的封面宽度，并为异常值提供兜底，避免书架和外观页面空白（[#67](https://github.com/sobranie2406/modureader/issues/67)）。感谢 [@zggnice](https://github.com/zggnice)。

- Fix(history): 阅读历史在宽屏下保持顶部对齐。

- Feat(update): 跨版本升级后汇总展示原版本至当前版本之间的正式版更新说明。

- Chore(settings): 移除高级设置中的 ANX 备份导入入口。

## 1.3.5

### English

- Feat(reader): Add device-local popup height limits (40–80%, default 80%) and reading popup opacity (20–100%, default 100%); E-Ink mode keeps popups opaque.

- Fix(reader): Prevent clipping in narration controls and nested reading menus; keep narration and zoom floating bars at their original opacity.

- Fix(sync): Refresh retained readers after unlocking and apply newer synchronized page and paused narration positions.

- Fix(sync): Save the visible page anchor when leaving ordinary reading; preserve resumable narration anchors and highlights without starting playback or initializing an unconfigured engine.

- Feat(tts): Continue PDF reflow narration onto the next original page, preferring cached and corrected text and waiting for extraction or OCR when needed; PDF narration remains session-only.

- Fix(tts): Restore playback from paused vivo/iQOO media notifications.

- Fix(windows): Remove the permission plugin’s unnecessary startup location subscription.

- Chore(android): Remove the obsolete all-files access request and block its inclusion by transitive dependencies; retain system document-picker exports.

- Fix(appearance): Use fixed 50% opacity for transient messages, independently of reading popup settings.

### 简体中文

- Feat(reader): 新增本机阅读弹窗高度上限（40～80%，默认 80%）和阅读弹出界面不透明度（20～100%，默认 100%）；电子墨水模式保持完全不透明。

- Fix(reader): 修复朗读调节控件与下级阅读菜单遮挡、裁切，朗读浮动条和缩放浮动条保留原有不透明度。

- Fix(sync): 锁屏恢复到未退出的阅读界面后触发同步，跳转到较新的页面及暂停朗读位置。

- Fix(sync): 普通阅读退出时保存当前页位置，有朗读记录时保留朗读起点与高亮；恢复同步状态不自动播放，也不初始化未配置的朗读引擎。

- Feat(tts): PDF 重排朗读到页末自动翻到下一原始页继续，优先使用缓存及校对文字，缺失时等待提取或 OCR；PDF 不保存跨会话朗读断点。

- Fix(tts): 修复 vivo／iQOO 通知栏暂停后点击三角播放按钮无法继续的问题。

- Fix(windows): 移除 Windows 权限插件在启动时自动订阅位置变化的多余行为。

- Chore(android): 删除遗留的所有文件访问权限申请并阻止依赖引入该权限，保留系统文件选择器导出。

- Fix(appearance): 短时提示统一使用固定 50% 不透明度，不随阅读弹窗设置变化。

## 1.3.4

### English

- Feat(tts): Use compact minus/value/plus controls for pitch (0.5–2.0×) and speed (0.1–4.0×), with direct input and 0.1 steps. Give each half the row, centering labels above their controls on narrow screens and beside them when space allows.

- Fix(tts): Apply Xiaomi MiMo pitch through Android playback so individual levels affect buffered speech without resynthesis; retain pitch and speed across pause, resume and segment changes. Other platforms send distinct pitch instructions where supported.

- Perf(reader): Batch adjacent generated text-run measurements, remove duplicate position refreshes after layout and skip unchanged continuous-reading styles; preserve text, selection and navigation behavior.

- Perf(memory): Reuse crop-analysis buffers and encoded TTS audio, group scroll-line measurements, reuse identical pending PDF renders and unchanged detail images, and release the final PDF bitmap after clearing caches.

- Perf(reader): Coalesce Android and HarmonyOS continuous-scroll position measurements while keeping chapter preloading responsive and flushing the final position.

- Fix(sync): Restore newer synchronized reading and narration positions when resuming a paused reader; preserve active narration and retry deferred background jumps.

- Feat(bookshelf): Support opening supported books from system file associations and import dropped books without repeated confirmation dialogs, preserving originals and isolating per-file failures.

- Fix(ocr): Remember forced OCR per book and replace embedded-text cache results when OCR is requested, preserving saved revisions and note anchors.

- Fix(pdf): Improve continuous-reading backing-image clarity while bounding decoded pixels and retaining visible or selected pages; allow enhancement throughout the supported 8 MP backing-image budget.

- Feat(reader): Add an optional move-and-resize switch for selection-tool popups, visible only in popup display mode and off by default. Drag the top to move, or the sides, bottom and corners to resize; every opening restores the default position and size.

- Feat(translation): Add Baidu Translation API and Microsoft Translator to ordinary language translation, sharing service credentials with Classical Chinese translation. Translate visible paragraphs progressively and support cancellation while keeping each translation mode’s language and appearance preferences independent.

- Feat(translation): Show separate character-use estimates and editable reference-allowance progress for Baidu and Microsoft only. Aggregate updated devices through encrypted settings sync without double-counting repeated syncs; AI and Google usage are excluded. Estimates count successful Modu requests in UTC calendar months and are not official balances; Microsoft Key 1 and Key 2 are counted separately.

- Fix(bookshelf): Size folder dialogs around the configured cover width and available screen space, avoiding oversized covers in partially filled rows.

- Fix(sync): Refresh shelf and open-folder ordering after reading-position synchronization when sorting by last read, using the synchronized reading timestamp and preserving pinning.

- Fix(translation): Fix translation startup failing when an expired chapter document remains in the reader, including the macOS “Translation is not available for this book” error. Discard detached paragraph work and prevent late results from changing removed documents.

- Fix(sync): Synchronize translation service configuration and credentials through the existing encrypted settings channel while keeping language, translation direction and output appearance local, including when importing older snapshots.

- Ci(tests): Align folder-menu fixtures with synchronized group membership so full regression covers folder selection and reader-return transitions.

### 简体中文

- Feat(tts): 音调与语速改为紧凑的减号／数值／加号控件，分别支持 0.5～2.0 和 0.1～4.0 倍、每次 0.1 及手动输入；两组各占一半，窄屏时名称居中置于对应控件上方，宽屏时名称与控件同行。

- Fix(tts): 安卓端通过本地播放调整小米 MiMo 音调，使不同档位作用于已缓冲语音，无需重新合成；暂停、继续与切段保留音调和语速。其他平台在服务支持时发送不同档位的音高指令。

- Perf(reader): 合并相邻生成文字片段的测量，减少排版后的重复位置刷新，跳过连续阅读中未变化的样式；保留正文、选择及导航功能。

- Perf(memory): 复用裁边分析缓冲区和 TTS 音频数据，合并滚动行测量，复用相同的待处理 PDF 渲染及未变化的清晰图层，清空缓存后释放最后一张 PDF 图片。

- Perf(reader): 合并安卓与鸿蒙连续滚动中的位置测量，保持章节预加载响应并及时保存最终位置。

- Fix(sync): 暂停的阅读器返回前台时恢复较新的同步阅读及朗读位置；保留正在播放的朗读，重试后台延迟的跳转。

- Feat(bookshelf): 支持从系统文件关联打开可导入的书籍，拖入书籍时减少重复确认，保留原文件并隔离单文件导入失败。

- Fix(ocr): 按书保存强制 OCR 设置，要求 OCR 时替换原文字层缓存，同时保留历史修订及笔记锚点。

- Fix(pdf): 提高连续阅读底图清晰度，同时限制解码总像素，保留可见或已选中的页面；允许在支持的 8 MP 底图范围内应用图像增强。

- Feat(reader): 划词功能弹窗新增可选的移动与缩放开关，仅在选择弹出显示时出现，默认关闭；拖动顶部移动，拖动两侧、底边或四角调整大小，每次打开恢复预设位置和大小。

- Feat(translation): 语种翻译接入百度翻译 API 和 Microsoft Translator，与文言文翻译共用服务凭据；仅翻译可见段落、逐段呈现并可随时停止，两类翻译的语言和外观设置仍各自独立。

- Feat(translation): 仅为百度和微软分别显示字符用量估算与可调整的参考额度进度，通过加密设置同步汇总已更新设备，重复同步不重复累计，AI 和 Google 不计入。按 UTC 自然月统计 Modu 成功请求，不代表官方剩余额度；微软 Key 1 与 Key 2 分别计数。

- Fix(bookshelf): 文件夹弹窗根据封面宽度设置和屏幕空间确定布局，避免未填满一行时封面被过度放大。

- Fix(sync): 按最后阅读排序时，阅读进度同步后使用同步的阅读时间刷新书架及已打开文件夹的顺序，保留置顶规则。

- Fix(translation): 修复阅读器残留已失效章节文档导致翻译无法启动的问题，包括 macOS 提示“此书无法翻译”；清理失效段落任务，避免迟到结果写入已移除页面。

- Fix(sync): 翻译服务配置及凭据通过现有加密设置通道同步，语言、翻译方向和译文外观保留本机设置，旧快照导入也不覆盖这些选项。

- Ci(tests): 统一文件夹菜单测试中的分组数据，使完整回归覆盖同步后的文件夹选择和阅读返回动画。

## 1.3.4-beta.1

### English

- Feat(reader): Add an optional move-and-resize switch for selection-tool popups, visible only in popup display mode and off by default. Drag the top to move, or the sides, bottom and corners to resize; every opening restores the default position and size.

- Feat(translation): Add Baidu Translation API and Microsoft Translator to ordinary language translation, sharing service credentials with Classical Chinese translation. Translate visible paragraphs progressively and support cancellation while keeping each translation mode’s language and appearance preferences independent.

- Feat(translation): Show separate character-use estimates and editable reference-allowance progress for Baidu and Microsoft only. Aggregate updated devices through encrypted settings sync without double-counting repeated syncs; AI and Google usage are excluded. Estimates count successful Modu requests in UTC calendar months and are not official balances; Microsoft Key 1 and Key 2 are counted separately.

- Fix(bookshelf): Size folder dialogs around the configured cover width and available screen space, avoiding oversized covers in partially filled rows.

- Fix(sync): Refresh shelf and open-folder ordering after reading-position synchronization when sorting by last read, using the synchronized reading timestamp and preserving pinning.

- Fix(translation): Fix translation startup failing when an expired chapter document remains in the reader, including the macOS “Translation is not available for this book” error. Discard detached paragraph work and prevent late results from changing removed documents.

- Fix(sync): Synchronize translation service configuration and credentials through the existing encrypted settings channel while keeping language, translation direction and output appearance local, including when importing older snapshots.

- Ci(tests): Align folder-menu fixtures with synchronized group membership so full regression covers folder selection and reader-return transitions.

### 简体中文

- Feat(reader): 划词功能弹窗新增可选的移动与缩放开关，仅在选择弹出显示时出现，默认关闭；拖动顶部移动，拖动两侧、底边或四角调整大小，每次打开恢复预设位置和大小。

- Feat(translation): 语种翻译接入百度翻译 API 和 Microsoft Translator，与文言文翻译共用服务凭据；仅翻译可见段落、逐段呈现并可随时停止，两类翻译的语言和外观设置仍各自独立。

- Feat(translation): 仅为百度和微软分别显示字符用量估算与可调整的参考额度进度，通过加密设置同步汇总已更新设备，重复同步不重复累计，AI 和 Google 不计入。按 UTC 自然月统计 Modu 成功请求，不代表官方剩余额度；微软 Key 1 与 Key 2 分别计数。

- Fix(bookshelf): 文件夹弹窗根据封面宽度设置和屏幕空间确定布局，避免未填满一行时封面被过度放大。

- Fix(sync): 按最后阅读排序时，阅读进度同步后使用同步的阅读时间刷新书架及已打开文件夹的顺序，保留置顶规则。

- Fix(translation): 修复阅读器残留已失效章节文档导致翻译无法启动的问题，包括 macOS 提示“此书无法翻译”；清理失效段落任务，避免迟到结果写入已移除页面。

- Fix(sync): 翻译服务配置及凭据通过现有加密设置通道同步，语言、翻译方向和译文外观保留本机设置，旧快照导入也不覆盖这些选项。

- Ci(tests): 统一文件夹菜单测试中的分组数据，使完整回归覆盖同步后的文件夹选择和阅读返回动画。

## 1.3.3

### English

- Feat(plugins): Add reviewed prompt packs and selection actions under Experimental features. Plugins are off by default, require confirmation on each device, and accept only integrity-checked packages from the project catalog. Thanks [@RuizeSun](https://github.com/RuizeSun) for [#62](https://github.com/sobranie2406/modureader/pull/62).

- Feat(logs): Include device model, OS, installed Modu version/build and Android WebView provider/version in startup and exported logs, without device identifiers.

- Feat(fonts): Add Manage installed fonts below Download fonts in Reading settings. Remove downloaded/imported app copies after confirmation and reset only affected font selections; preserve system fonts, bundled fonts and original import files.

- Feat(translation): Add independent output colours for language and Classical Chinese translation, with presets, a custom picker and confirmed reset. Both reader translation panels use consistent settings rows and expose output-appearance controls; source text keeps its existing Style settings.

- Feat(translation): Match the body-size slider with a 0.5–3.0 scale in 0.1 steps for translations and allow restoring the original size. Preview the same Analects passage in the selected target language; keep the two translation appearance settings independent.

- Fix(plugins): Preserve edited contributions during upgrades and retain the installed package on failure. Serialize lifecycle operations, bound decompression output, and prevent settings restore from granting plugin consent.

- Fix(selection): Fix page-edge dwell not turning pages on touch devices, backward selection expanding after a turn, and landing-page handles becoming unavailable to drag. Preserve one turn per drag and require release and a fresh handle drag before extending again.

- Fix(webview): Make the reader bootstrap parseable by older WebViews, transpile the legacy PDF scripts and load required polyfills. Report unsupported WebViews and script failures promptly; recognize both ModuUA and legacy AnxUA logs.

- Fix(selection): Restrict selection-menu pointer interception to visible controls so transparent menu space no longer blocks cross-page selection handles.

- Fix(harmony): Keep the reading toolbar clear of notches and camera cutouts with system bars hidden, including rotation, without adding duplicate safe-area spacing or changing pagination.

- Fix(reader): Recover an invalid saved EPUB text position at the same chapter’s start so shelf entry can finish loading the TOC and annotations. Preserve valid note-entry positions and annotation anchors.

- Fix(windows): Reject unsupported /S silent-install arguments before opening the installer wizard and report the supported Inno Setup command, preventing unattended installations from waiting indefinitely.

- Ci(release): Include the legacy bootstrap regression in clean-checkout checks and verify rejection of unsupported Windows installer arguments alongside the supported install/uninstall path.

### 简体中文

- Feat(plugins): 实验性功能新增提示词包与划词动作插件，默认关闭，警示并确认后仅在本设备开启；仅接受项目审核清单内且通过完整性校验的插件。感谢 [@RuizeSun](https://github.com/RuizeSun) 贡献 [#62](https://github.com/sobranie2406/modureader/pull/62)。

- Feat(logs): 启动及导出日志增加设备型号、系统版本、Modu 版本与构建号、Android WebView 提供程序和版本，不采集设备唯一标识。

- Feat(fonts): 在“设置 → 阅读 → 下载字体”下方新增“管理已安装字体”，确认后可移除下载或导入的应用内字体，仅回退相关字体选择，保留系统字体、内置字体及原始导入文件。

- Feat(translation): 语种翻译与文言文翻译分别支持独立译文颜色，提供预设、自定义取色及确认恢复默认；阅读中的两个翻译面板统一设置行样式并提供译文外观入口，原文继续使用原有“样式”设置。

- Feat(translation): 译文字号按正文规则使用 0.5–3.0 的滑动条，每次 0.1，并可恢复跟随原文；语种翻译预览按目标语言展示“学而时习之，不亦乐乎？”的译文，两类翻译外观仍独立保存。

- Fix(plugins): 插件升级保留已编辑的贡献项，失败时保留旧包；串行化生命周期操作、限制实际解压量，设置恢复不能绕过插件开启确认。

- Fix(selection): 修复触摸选区在页边停留不翻页、向前翻页后多选以及新页面手柄无法继续拖动的问题；保持每次拖动只翻一页，松手并重新拖动后才继续扩选。

- Fix(webview): 阅读入口脚本兼容旧 WebView 解析，旧版 PDF 脚本一并转译并补齐运行时支持；不支持的 WebView 或脚本失败及时提示，识别 ModuUA 与旧 AnxUA 日志。

- Fix(selection): 划词菜单仅在可见控件区域拦截触摸，透明布局不再挡住跨页选区手柄。

- Fix(harmony): 修复鸿蒙隐藏状态栏后阅读工具栏被刘海或挖孔遮挡，适配旋转并避免重复安全区留白，不改变正文分页。

- Fix(reader): 修复从书架打开 EPUB 时，上次文字位置失效导致反复加载失败、目录空白及批注未显示的问题；失效落点回退至同章开头，有效笔记跳转及批注锚点保持不变。

- Fix(windows): Windows 安装器遇到不支持的 /S 静默参数时提前退出并提示正确的 Inno Setup 命令，避免无人值守安装停在向导中。

- Ci(release): 将旧 WebView 入口脚本回归加入干净环境检查，并在 Windows 安装／卸载验证中检查错误静默参数的退出行为。

## 1.3.2

### English

- Feat(appearance): Add Auto / Wide / Narrow interface layout choices, preserving the existing automatic width threshold and reader column settings.

- Feat(selection): Extend selections within an ebook chapter by dwelling at the page edge. Freeze the endpoint at the next/previous page boundary until release and a fresh handle drag; in scrolling mode, extend with capped, edge-sensitive auto-scroll that stops on release. Keep the opposite endpoint fixed and publish the selection toolbar after dragging; fixed-layout PDF selection remains unchanged.

- Feat(reader): Add an Auto-align scrolling switch, enabled by default. Preserve the existing directional alignment when enabled; when disabled, stop freely without forced line snapping. Apply changes immediately and include the preference in settings backup.

- Feat(bookshelf): Long-press and drag books to create a named folder, move into an existing folder, or drop outside an open folder to return to the shelf. Dragging a checked book carries all checked books with a count badge. Preserve normal taps, batch menus and book data; failed moves retain the selection.

- Feat(reader): Customize top-toolbar visibility and order in Reading settings. Fit enabled actions and More within 40% of the reading area's usable width, adapting to rotation and window resizing without shrinking touch targets; place remaining actions in More, with Back separate. Add Classical Chinese ↔ Modern Chinese translation using AI, Baidu's official API or Microsoft Translator, configured under Translation. Ordinary and PDF/OCR reflow reading support translation-only/bilingual output, visible-paragraph loading and immediate cancellation; reflow translations never overwrite OCR edits or notes.

- Feat(translation): Split Translation settings into Language translation and Classical Chinese translation entries using the shared settings-card style. Add independent Classical Chinese output font (including imported fonts), size, bold and italic controls with a preview and settings backup support. Update existing and future output in ordinary and PDF/OCR reflow reading without changing source styling or making another translation request.

- Feat(translation): Add separate font, size, bold, italic and preview controls for ordinary language translation. Keep language and Classical Chinese appearance preferences independent, applying them only to their own output in ordinary and PDF/OCR reflow reading; preserve original text and update cached output without another translation request.

- Fix(harmony): Raise the native loopback HTTP response limit from 5 MiB to 100 MiB for local book loading; keep remote requests and other platforms unchanged.

- Fix(harmony): Connect file sharing to the HarmonyOS system share sheet, retaining temporary file snapshots for receiving apps instead of using the unsupported plugin path.

- Fix(harmony): Keep database reads and writes on the same native transaction so saved reading progress does not return a stale revision and pull the reader back after a page turn. Preserve conflict protection and other platforms.

- Fix(sync): Record file replacements received through sync and clean up verified, unreferenced local old versions only after the current book is available and checksum-valid. Preserve failed downloads, trash references, active reading files and unknown files; reuse verified replacement history for older leftovers ([#61](https://github.com/sobranie2406/modureader/issues/61)). Thanks [@ndd200](https://github.com/ndd200) for the report.

- Fix(reader): Keep the home screen's safe-area geometry stable while the reader hides system bars and during return, avoiding the late bookshelf jump when bars reappear. Preserve cover transitions, reader fullscreen behavior, keyboard insets and window resizing.

- Fix(ai): Keep the chat composer's rounded border inside the screen safe area, with outer side and bottom spacing even in fullscreen reading. Preserve keyboard avoidance and input controls.

- Fix(translation): Keep Classical Chinese and language translation controls and running indicators separate, including reflow reading. Accept integral numeric session IDs from Apple's web bridge instead of silently dropping paragraph requests; preserve cancellation and reject malformed IDs. Keep cached translations when AI keys rotate and retain the active display mode when reopening translation settings.

- Fix(translation): Reflow text when paragraph translations appear, switch display mode or stop. Clear stale page-alignment offsets and keep translated pages in natural flow so original and translated lines do not overlap; preserve alignment on untranslated pages.

- Fix(selection): Use one pair of touch-selection handles on Android and iOS. Keep cross-page endpoints re-grabbable outside system edge gestures, preserve the opposite anchor and leave desktop mouse selection and fixed-layout PDF interaction unchanged.

- Perf(reader): Scope page-progress and bookmark refreshes to reader controls, reuse the reader during menu updates, skip duplicate menu visibility rebuilds, cache reading themes with edit/restore invalidation, and share battery polling across metadata slots with background suspension. Preserve navigation animations, pagination, narration and progress persistence.

- Ci(tooling): Include the vendored analyzer's required generated visitor in clean checkouts so lint checks do not depend on local build leftovers.

- Ci(harmony): Apply the pinned Harmony Flutter reorder compatibility adapter to the reader toolbar settings, preserving downward-move indexes and checking coverage for every reorder control.

### 简体中文

- Feat(appearance): 外观新增「自动／宽屏版／窄屏版」界面布局选项，保留原有自动适配阈值，不改变阅读正文的单双列设置。

- Feat(selection): 普通电子书同章节内拖动选区至页边停留可向前／向后翻页，翻页后端点停在新页交界处，松手并重新拖动手柄后继续扩选；滚动模式按靠近边缘的程度限速滚动，松手即停。固定另一端点，拖动结束后显示划词工具栏；PDF 原页选词保持不变。

- Feat(reader): 新增「滚动翻页自动对齐」开关，默认开启并保留原有方向对齐逻辑；关闭后可自由停留，不再强制对齐文字行。修改即时生效，并随设置备份保存。

- Feat(bookshelf): 长按拖动书籍可合并新建命名文件夹、移入已有文件夹，或从打开的文件夹拖到框外移回书架；拖动已勾选书籍时携带全部勾选书籍并显示数量。保留普通点击、批量菜单与书籍数据，移动失败保留勾选状态。

- Feat(reader): 阅读设置新增顶部按钮显隐与排序，功能区（含「更多」）最多占阅读区域可用宽度的 40%，随旋转及窗口大小变化自动调整数量，不缩小点击区域；其余功能放入「更多」，返回按钮独立保留。翻译设置新增文言文与现代汉语双向互译，支持 AI、百度官方接口及微软 Translator；普通书籍和 PDF/OCR 重排均支持仅译文／原文对照、可见段落逐段加载及实时停止，重排译文不覆盖 OCR 编辑稿和笔记。

- Feat(translation): 翻译设置拆分为「语种翻译」「文言文翻译」两个入口，统一设置行与圆角阴影卡片样式；文言文译文支持独立字体（含已导入字体）、字号、粗体与斜体，提供预览并纳入设置备份。普通阅读和 PDF/OCR 重排中的已有及后续译文均应用样式，不改动原文样式，不重新请求翻译。

- Feat(translation): 语种翻译增加独立字体、字号、粗体、斜体及预览，与文言文译文外观分别保存、互不联动；覆盖普通阅读及 PDF/OCR 重排，只调整对应译文，保留原文，已有译文更新样式无需重新请求。

- Fix(harmony): 鸿蒙本机书籍加载请求的响应上限由 5 MiB 调整为 100 MiB，远程请求及其他平台保持不变。

- Fix(harmony): 文件分享接入鸿蒙系统分享面板，保留供接收应用读取的临时文件副本，不再调用缺少鸿蒙实现的插件路径。

- Fix(harmony): 数据库读写统一使用同一个原生事务，修复保存阅读进度时读回旧版本、导致翻页后被拉回上一页的问题；保留同步冲突保护，其他平台不变。

- Fix(sync): 记录同步接收的书籍文件替换，仅在当前版本已下载且校验通过后，清理校验一致、无任何引用的本地旧版本；保留下载失败、回收站引用、正在阅读及来源不明的文件，并复用已验证的替换历史处理旧残留（[#61](https://github.com/sobranie2406/modureader/issues/61)）。感谢 [@ndd200](https://github.com/ndd200) 报告问题。

- Fix(reader): 阅读隐藏系统栏期间及返回时保持首页安全区布局稳定，避免状态栏稍后恢复导致书架整体抖动；保留封面过渡、阅读全屏、键盘避让和窗口尺寸适配。

- Fix(ai): AI 对话输入框的安全区留白移至圆角框外侧，全屏阅读时也保留两侧与底部间距，避免边框被屏幕边缘裁切；保留键盘避让及输入操作。

- Fix(translation): 分开文言文翻译与语种翻译的操作入口及运行状态，覆盖重排阅读；兼容 Apple 网页桥接返回的小数形式整数会话编号，避免逐段翻译请求被静默丢弃，同时保留取消机制并拒绝异常编号。AI 密钥轮换不再清空译文缓存，重新打开翻译设置时保持当前显示方式。

- Fix(translation): 逐段译文插入、显示方式切换及停止时重新排版，清除旧的页内对齐偏移；含译文的页面保持正常行流，避免原文与译文重叠，未翻译页面保留原有对齐。

- Fix(selection): Android 与 iOS 统一为一套触摸选区手柄，跨页后手柄避开系统边缘手势区，可松手重新拖动；保留另一端起点，桌面鼠标选择和 PDF 原页交互保持不变。

- Perf(reader): 翻页进度与书签改为局部刷新，菜单更新时复用阅读组件、跳过重复显隐刷新；阅读主题缓存随编辑和数据库恢复失效，页眉页脚共享电量查询并在后台暂停。保留原有过渡动画、排版、朗读和进度保存逻辑。

- Ci(tooling): 补齐内置分析器必需的生成访问器文件，确保干净检出可执行 lint 检查，不依赖本机构建残留。

- Ci(harmony): 阅读顶部按钮排序纳入鸿蒙固定版 Flutter 的兼容适配，保留向下移动的索引语义，并检查所有排序控件是否完整覆盖。

## 1.3.1

### English

- Feat(appearance): Make the Remote library navigation tab optional and reorder navigation visibility switches. Thanks [@1Cookie2gavh](https://github.com/1Cookie2gavh) for [#57](https://github.com/sobranie2406/modureader/pull/57).

- Feat(settings): Move CSS settings into Reading and rename Model settings to Offline local model settings; make built-in CSS template labels follow the app language without changing user-created names or CSS.

- Feat(history): Add a book-tap preference while editing History: open book details or read directly. Hide the option after editing, preserve save/discard behavior and restore the blurred long-press preview for details mode.

- Fix(ocr): Accept finite, integral text offsets returned as doubles by Apple's web bridge, restoring PDF text-layer reflow, split-view loading and prefetch while retaining geometry validation and saved corrections.

- Fix(storage): Include downloaded OCR models in storage usage and model cleanup. Thanks [@RuizeSun](https://github.com/RuizeSun) for [#56](https://github.com/sobranie2406/modureader/pull/56).

- Fix(windows): Synchronize embedded WebView2 visibility with window hiding, minimization and restoration, including retained readers and background-created views; preserve explicit page suspension. Thanks [@ndd200](https://github.com/ndd200) for reporting [#54](https://github.com/sobranie2406/modureader/issues/54).

- Fix(tts): Exclude invisible chapter notes from visible-page calculations so narration can turn from the first page within the current paragraph instead of waiting for the next highlight.

- Fix(reader): Align chapter-opening prose to the normal bottom margin while preserving heading styling and spacing; keep natural spacing on short endings, title-only pages and complex layouts.

- Fix(history): Keep short history lists stable during elastic overscroll instead of jumping back to the top. Thanks [@ndd200](https://github.com/ndd200) for reporting [#58](https://github.com/sobranie2406/modureader/issues/58).

- Fix(ai): Reduce repeated passage scans for long retrieval prompts, bound local query preprocessing and limit optional reader retrieval to eight seconds before continuing with existing context. Preserve full chat prompts and existing indexes.

- Fix(ai): Copy only the AI answer, excluding reasoning and tool output; disable copying while generating or when no answer is available, without changing saved conversations.

- Fix(bookshelf): Keep search-entry press feedback inside its rounded surface, removing the rectangular grey overlay while preserving the soft outer shadow.

- Ci(release): Accept verified release-branch QQ notifications; refresh regression checks for bounded retrieval and the localized homepage gallery.

### 简体中文

- Feat(appearance): 远程书库导航标签支持独立隐藏，并调整导航显示开关的排列顺序。感谢 [@1Cookie2gavh](https://github.com/1Cookie2gavh) 贡献 [#57](https://github.com/sobranie2406/modureader/pull/57)。

- Feat(settings): CSS 设置并入阅读，模型设置更名为离线本地模型设置；内置 CSS 模板名称随应用语言切换，保留用户自定义名称与 CSS 内容。

- Feat(history): 历史页编辑模式新增书籍点击行为选择：进入书籍详情或直接阅读；退出编辑后隐藏选项，保留保存／放弃修改，并在详情模式恢复长按虚化预览。

- Fix(ocr): 兼容 Apple 网页桥接返回的小数类型整数字符位置，恢复 PDF 文字层重排、分屏加载与预缓存；继续校验几何位置并保留已保存的校对稿。

- Fix(storage): 存储统计与模型清理纳入已下载的 OCR 模型。感谢 [@RuizeSun](https://github.com/RuizeSun) 贡献 [#56](https://github.com/sobranie2406/modureader/pull/56)。

- Fix(windows): 内嵌 WebView2 随窗口隐藏、最小化与恢复同步显示状态，覆盖保留的阅读页及后台创建的页面，保留页面主动暂停状态。感谢 [@ndd200](https://github.com/ndd200) 报告 [#54](https://github.com/sobranie2406/modureader/issues/54)。

- Fix(tts): 分页可见范围不再计入隐藏的章末脚注，修复章节首页朗读跨页时必须等到下一段高亮才翻页的问题。

- Fix(reader): 章节首页正文对齐正常下边距，保留标题样式及标题下方间距；短尾页、纯标题页和复杂图文页保持自然留白。

- Fix(history): 修复历史页短列表触底后继续弹性滑动突然回到顶部的问题。感谢 [@ndd200](https://github.com/ndd200) 报告 [#58](https://github.com/sobranie2406/modureader/issues/58)。

- Fix(ai): 优化长提示词检索的重复原文扫描与本地查询预处理；可选检索等待超过八秒后使用已有上下文继续，保留完整 AI 提示词和现有索引文件。

- Fix(ai): 复制仅包含 AI 正文，不附带思考和工具输出；生成中或没有正文时禁用复制，不改变已保存的对话。

- Fix(bookshelf): 搜索入口点击反馈限制在圆角内部，消除矩形灰影，保留外部柔和阴影。

- Ci(release): 支持已验证发布分支的 QQ 通知，同步更新限时检索及中英文首页图片的回归检查。

## 1.3.0

### English

- Feat(settings): Consolidate selection search and custom dictionaries into Selection toolbar, AI reading skills into AI settings, vector/OCR models into Model settings, global settings backup into Sync and backup, storage into Advanced, and feedback into About.

- Feat(translation): Translate only the current original page in text/OCR reflow, preferring saved corrections over recognized text. Support translation-only and bilingual display with the shared selection toolbar, lookup, copying, AI and page-local selected-text speech.

- Feat(weread): Add an optional official WeRead API connection under Appearance. Search by title/author and confirm the edition before linking; show WeRead ratings, reviews, popular highlights, cover, description and publication information separately from personal ratings/reviews.

- Feat(sync): Sync WeRead links and loaded public metadata alongside downloaded books. Include its API Key only in explicitly enabled credential exports or encrypted sensitive-settings sync; keep the query switch device-local and never upload book contents to WeRead.

- Feat(weread): Load reviews and highlights when expanded, cache results with source/update information, and retain Open in WeRead. Replacing a local cover or description requires individual confirmation; external highlights are not mapped to local page positions.

- Feat(ocr): Export saved book text as TXT or Markdown in original page order, preferring corrected text.

- Feat(appearance): Unify menus and settings with softly shadowed rounded groups; brighten the light theme with paper-white backgrounds and jade accents. Preserve the dark palette and E-Ink's monochrome, unfilled, shadow-free styling, with distinct book-format and indexing-status colours.

- Feat(appearance): Add confirmation before restoring the default app accent, reader text colour or reader background colour. Label and outline both reader colour controls so they remain visible against matching backgrounds.

- Fix(reader): Apply top-margin changes immediately. Thanks [@RuizeSun](https://github.com/RuizeSun) for [#51](https://github.com/sobranie2406/modureader/pull/51).

- Fix(tts): Preserve playback speed across synthesized sentences and restore selected-text narration in reflow without turning pages. Thanks [@1Cookie2gavh](https://github.com/1Cookie2gavh) for the playback-rate fix in [#52](https://github.com/sobranie2406/modureader/pull/52).

- Fix(appearance): Refresh home navigation tabs immediately when settings change. Thanks [@RuizeSun](https://github.com/RuizeSun) for [#53](https://github.com/sobranie2406/modureader/pull/53).

- Fix(reader): Match ebook, PDF/scanned and reflow menus, including submenus, to the grouped layout; preserve heading fonts and existing controls, clip backgrounds to rounded corners and remove doubled shadow rims.

- Fix(reader): Make the brightness panel's moon button switch both reader night mode and the app theme across ebooks, PDF/scanned books and reflow; keep E-Ink behavior unchanged.

- Fix(fonts): Replace the broken Atkinson preview with real Latin/digit glyphs, keep previews compact and preserve download controls and font licenses.

- Fix(settings): Align group widths while sizing heights to content; standardize headings and spacing, left-align QQ information, shorten slider handles and use tags for CSS choices. Fresh installations open the bookshelf without welcome/setup screens.

- Fix(macos): Avoid Flutter 3.47 settings-transition flicker and rendering corruption with the tested Skia backend, retaining navigation animations. Android and iOS renderer settings are unchanged.

- Ci(test): Await real Linux diagnostics I/O in settings-navigation tests before checking that loading has finished; retain navigation and layout assertions without changing app behavior.

### 简体中文

- Feat(settings): 选词搜索、自定义字典并入划词工具栏，AI 阅读技能并入 AI 设置，向量／OCR 合并到模型设置，全局设置备份并入同步与备份，存储并入高级，反馈并入关于默读。

- Feat(translation): 文字／OCR 重排仅翻译当前原书页，优先使用已校对文字，其次使用识别结果；支持仅译文与原译对照，复用划词工具栏的查询、复制、AI 及本页选词朗读。

- Feat(weread): 外观中新增可选的微信读书官方 API 关联，按书名／作者搜索并核对版本后确认绑定；独立展示微信读书评分、书评、热门划线、封面、简介及出版资料，不覆盖个人评分／书评。

- Feat(sync): 微信读书关联及已加载公开资料随已下载原书同步；API Key 仅纳入明确开启的凭据导出或加密敏感设置同步，查询开关按设备保留，不向微信读书上传书籍正文。

- Feat(weread): 展开书评／热门划线即自动加载，缓存结果并显示来源与更新时间，保留“在微信读书打开”；替换本地封面和简介分别确认，外部划线不映射到本地页码。

- Feat(ocr): 已保存书籍文字支持导出 TXT 或 Markdown，按原页码排列并优先采用校对稿。

- Feat(appearance): 菜单及设置统一柔和阴影圆角分组，浅色采用更明亮的清纸白底与青玉绿强调色；保持深色和 E-Ink 黑白、无填色、无阴影样式，保留书籍格式与索引状态的区分色。

- Feat(appearance): 软件主题色、阅读文字色和背景色均可经二次确认恢复默认；两个阅读颜色入口增加边框和标签，避免与页面同色时无法辨认。

- Fix(reader): 阅读上边距调整即时生效。感谢 [@RuizeSun](https://github.com/RuizeSun) 贡献 [#51](https://github.com/sobranie2406/modureader/pull/51)。

- Fix(tts): 修复合成语句切换后语速重置，恢复重排划词朗读且不触发翻页。感谢 [@1Cookie2gavh](https://github.com/1Cookie2gavh) 在 [#52](https://github.com/sobranie2406/modureader/pull/52) 中贡献语速修复。

- Fix(appearance): 首页导航标签随设置修改即时刷新。感谢 [@RuizeSun](https://github.com/RuizeSun) 贡献 [#53](https://github.com/sobranie2406/modureader/pull/53)。

- Fix(reader): 普通书籍、PDF／扫描书与重排菜单及子菜单统一分组布局，保留原有标题字体和功能；修正圆角外露出直角背景及阴影重叠轮廓。

- Fix(reader): 普通书籍、PDF／扫描书及重排页的月亮按钮同时切换阅读夜间模式与软件主题，E-Ink 行为不变。

- Fix(fonts): Atkinson 预览改用真实英文字母／数字字形，去除缺字方框；预览区域保持紧凑，保留下载操作与字体许可。

- Fix(settings): 分组框统一宽度、高度随内容变化，统一标题和间距，QQ群信息左对齐，缩短滑块竖条，CSS 选项改用标签；新安装直接进入书架，不再显示欢迎及设置引导。

- Fix(macos): 使用对照复测通过的 Skia 后端修正 Flutter 3.47 设置转场频闪和画面异常，保留过渡动画，不改安卓及 iOS 渲染配置。

- Ci(test): 设置导航测试等待 Linux 真实诊断 I/O 完成后再检查加载结束，保留导航及布局断言，不修改程序功能。

## 1.2.12

### English

- Feat(reading): Add multiple reading rounds with per-round statistics, atomic round changes and undo; synchronize rounds and their reading time across devices with sync protocol v9. Thanks [@1Cookie2gavh](https://github.com/1Cookie2gavh) for [#46](https://github.com/sobranie2406/modureader/pull/46) and [#47](https://github.com/sobranie2406/modureader/pull/47).

- Feat(review): Add Markdown book reviews and independent cross-device synchronization, including edits and clearing. Thanks [@1Cookie2gavh](https://github.com/1Cookie2gavh) for [#48](https://github.com/sobranie2406/modureader/pull/48). All syncing devices must upgrade to 1.2.12 for protocol v9 compatibility.

- Feat(statistics): Add a daily check-in goal, defaulting to 10 minutes across all books; 0 minutes keeps the previous recorded-reading rule. Show today's progress and total qualified days, and recalculate history without changing reading records. Include the goal in settings backups and refresh after sync/settings changes. Thanks [@1Cookie2gavh](https://github.com/1Cookie2gavh) for [#49](https://github.com/sobranie2406/modureader/pull/49).

- Feat(tts): Highlight the current spoken sentence in text/OCR reflow using the ebook speech colour. Keep the highlight while paused and clear it on stop, page end or page change without changing selection, saved notes or page boundaries.

- Fix(tts): Enable the Android 13+ vivo/iQOO notification stop-button fallback in regular builds, retaining the media-session action and removing the card when stopped. Leave other vendors, older Android versions and existing play/pause routing unchanged.

- Fix(ocr): Accept validated integral page numbers returned as doubles by macOS WebView in shared text/OCR loading, restoring prefetch without replacing saved corrections. Add privacy-safe prefetch failure diagnostics.

- Feat(tts): Add page-local narration to text/OCR reflow, reusing speech providers, voice/rate settings, playback controls and the floating toolbar. Read only the displayed original page's saved/corrected reflow text; stop at its end and when switching pages or leaving reflow. Reflow speech state stays in this session and is never saved or synced; original PDF/scanned pages have no narration, and ordinary ebook narration and reading-progress sync are unchanged.

- Fix(reader): Route comparison keyboard controls to the active pane, restore focus to reflow after closing menus, and preserve text-selection and editor shortcuts without disabling original-page mouse gestures.

- Fix(reader): Prevent dragging original PDF/scanned pages from turning pages; enlarged-page arrow keys pan within the current page. Preserve per-page zoom/position through resize, fix rotated rectangle zoom and keep rectangle mode active until dismissed. Raise reading zoom to 8× and remove the duplicate zoom slider from Page settings. Ordinary ebook/reflow controls are unchanged.

- Feat(reader): Compare original PDF/scanned pages with reflow text above/below in portrait or side by side in landscape. Add comparison switches to Text/OCR tools, preserve each reader's controls, and follow original page numbers while reusing saved text and corrections.

- Fix(settings): Constrain and center font-download cards on wide screens, bound preview image height without cropping, and wrap links/download actions on narrow screens.

- Fix(reader): Reuse the existing reader menu heading component for the Text/Page tabs and match document submenu title fonts to it. Preserve existing sizes, weights, spacing, option fonts and reading fonts.

- Fix(statistics): Limit reading-history deletion and undo to the selected book and day/week/month/year, preserving records outside that interval when leaving statistics.

### 简体中文

- Feat(reading): 新增多轮阅读及分轮统计，支持原子切换轮次和撤销；通过 v9 同步协议跨设备同步轮次与阅读时长。感谢 [@1Cookie2gavh](https://github.com/1Cookie2gavh) 贡献 [#46](https://github.com/sobranie2406/modureader/pull/46)、[#47](https://github.com/sobranie2406/modureader/pull/47)。

- Feat(review): 新增 Markdown 书评及独立跨设备同步，支持修改与清空。感谢 [@1Cookie2gavh](https://github.com/1Cookie2gavh) 贡献 [#48](https://github.com/sobranie2406/modureader/pull/48)。参与同步的设备均需升级至 1.2.12，以兼容 v9 协议。

- Feat(statistics): 新增每日打卡目标，默认跨书累计阅读 10 分钟，设为 0 分钟可沿用有记录即打卡的规则；显示今日进度和累计达标天数，按当前目标重算历史但不修改原始记录。目标纳入设置备份，同步及设置变化后刷新统计。感谢 [@1Cookie2gavh](https://github.com/1Cookie2gavh) 贡献 [#49](https://github.com/sobranie2406/modureader/pull/49)。

- Feat(tts): 文字／OCR 重排朗读增加当前句高亮，沿用普通电子书朗读颜色；暂停保留，停止、读完或换页时清除，不改变文字选区、已有笔记及本页朗读边界。

- Fix(tts): 正式构建启用 Android 13 及以上 vivo／iQOO 通知退出键兼容处理，保留媒体会话停止操作，停止朗读后移除通知卡片；其他品牌、旧版 Android 及现有播放／暂停路径不变。

- Fix(ocr): 共用文字／OCR 加载兼容 macOS 网页返回的整数形式小数页码，严格校验后转换，修复预缓存失败；保留已有校对结果，并补充不含私人内容的预缓存失败诊断日志。

- Feat(tts): 文字／OCR 重排恢复本页朗读，复用语音服务、音色语速、播放控制与浮动栏；只朗读当前原书页对应的已保存／校对文字，读完停止，换页或退出重排时停止旧页朗读。朗读状态仅在当前会话有效，不保存、不参与跨设备同步；原版 PDF／扫描书不提供朗读，不改变普通电子书朗读及原有阅读进度同步。

- Fix(reader): 分屏对照键盘操作仅作用于当前面板；关闭菜单后恢复重排侧焦点，保留文字选择和编辑快捷键，不影响原页鼠标拖动。

- Fix(reader): PDF、自动识别及手动标记的扫描书原页拖动不再触发翻页；放大后方向键仅移动当前页画面。修正窗口变化打断每页缩放与位置保存、旋转后框选放大比例错误及框选模式提前退出；阅读缩放上限改为 8 倍，移除页面设置中的重复缩放条。普通电子书和重排阅读交互不变。

- Feat(reader): PDF／扫描书原页与重排文字支持分屏对照，竖屏上下、横屏左右；文字与 OCR 工具提供开关，两侧保留各自阅读功能，按原书页码联动并复用已保存文字和校对稿。

- Fix(settings): 下载字体页在宽屏居中限宽，预览图限制高度且完整显示，窄屏链接及下载操作自动换行。

- Fix(reader): “文字／页面”标签页复用旧阅读菜单标题组件，文档二级菜单标题统一沿用其衬线字体；保留各层原有字号、字重、间距、选项字体和阅读正文字体。

- Fix(statistics): 阅读记录删除与撤销限定为所选书籍及当天／周／月／年，离开统计页面时不再误删其他日期的历史记录。

## 1.2.11

### English

- Feat(settings): Use direct choices for crop scope, vector/OCR model download sources and the update source. Expose TXT export directly in the document Text menu; keep page editing in reflow/extraction tools, preserving cached corrections and existing source behavior.

- Fix(ocr): Keep source-page prefetch running in text/OCR reflow, update its window only when the original page changes, and reuse in-flight recognition before starting foreground work. Show cache progress in reflow tools without cancelling background rendering when leaving cached text.

- Feat(ocr): Sync saved page text, corrections and immutable annotation revisions with downloaded original books over the configured book-sync service. Remote-only books do not fetch OCR caches; downloading the original also retrieves its cache. Match by source-file checksum rather than local book ID or title, merge page results, retain conflicting revisions, and verify uploads before compacting older snapshots.

- Feat(ocr): Use a 1–5 page minus/plus cache control and count saved OCR and corrections as processed pages in cache progress.

- Fix(ocr): Scan saved OCR/corrections before scheduling and process missing pages only. Let an in-flight page finish across touches, scrolling and page turns instead of repeatedly cancelling it; keep foreground OCR, backgrounding and exit cancellation. Shorten the idle scheduling delay and display current-page recognition progress.

- Fix(pdf): Keep the crop preview pinned above independently scrolling options, with illustrated grid choices instead of a dropdown. Start OCR prefetch for original-page reading without crop metadata; bound the queue at the last page, retry transient failures and show cached-page counts or missing-model errors.

- Feat(ios): Add opt-in volume-change paging through the existing reader key bridge, with route, dialog and foreground guards. Keep system volume and TTS audio-session ownership unchanged. This compatibility listener cannot distinguish physical keys from other volume changes or detect repeated presses at volume limits; real-device verification is pending.

- Feat(pdf): Add opt-in, serial background text/OCR prefetch for the current page and up to four following pages, preserving saved corrections. Merge automatic text/OCR reflow and restore ebook reflow controls. Move extraction tools below the preview and crop-reading controls into the crop editor; simplify page options. Make the 80%-transparent zoom bar draggable with a five-second idle timeout, and allow taps on enlarged pages without treating them as drags.

- Feat(pdf): Group the reader menu into Contents, Notes, Text, Page and the existing Brightness panel. Retain region extraction, continuous OCR, cached edits and TXT export; group crop, fit, rotation, page turning and image enhancement under Page. Add 1–4× pinch zoom, desktop rectangle zoom, panning and per-page viewport memory using bounded image rendering. Screen rotation updates the reader viewport and fit width together.

- Fix(harmony): Use the native database backup API on the existing OHOS database worker before merging sync data, instead of unsupported VACUUM/checkpoint SQL. Abort the merge on failed or incomplete snapshots; other platforms keep their existing backup path. ([#41](https://github.com/sobranie2406/modureader/issues/41)). Thanks [@xuezeyang123-hub](https://github.com/xuezeyang123-hub) for reporting and testing.

- Feat(feedback): Include current-session sanitized diagnostic fields from Advanced Logs by default, including recognized failure causes, HTTP/database codes and code frames. Preview before sharing; export long logs as TXT for manual GitHub attachment. Reset the bounded diagnostic buffer on restart without changing sync behavior.

### 简体中文

- Feat(settings): 裁边应用范围、向量／OCR 模型下载源及更新源改为直接点选；文字一级菜单直接提供已保存文字 TXT 导出，本页文字编辑保留在重排／提取工具中，保留缓存校对稿及原有来源逻辑。

- Fix(ocr): 文字／OCR 重排界面继续按原书页码后台缓存，重排内滚动不改变窗口，切换原书页时才更新；前台需要识别时先等在途页面完成并复用结果，重排工具面板显示缓存进度，离开已缓存文字不误取消后台渲染。

- Feat(ocr): 已保存的页面文字、校对稿和笔记引用版本随已下载原书通过现有书籍同步服务同步；未下载原书不拉取缓存，下载原书时一并获取缓存。按原文件校验值关联，不依赖本机编号或书名；逐页合并、保留冲突版本，上传校验成功后再合并清理旧快照。

- Feat(ocr): 缓存页数改用 1–5 页的减号／数字／加号控件；缓存进度将已有识别结果和校对稿计入已处理页数。

- Fix(ocr): 预缓存先检查已有识别与校对稿，只处理缺失页；触摸、滚动和翻页不再反复取消正在处理的页面，手动识别、切后台和退出仍可取消让出资源。缩短空闲调度等待，显示当前页识别进度。

- Fix(pdf): 裁边预览固定在顶部，下面的选项独立滚动，分格改为可点击示意图。修复原页模式无裁边信息时不启动预缓存的问题，缓存范围不越过末页；增加有限重试及已缓存页数、缺少模型等状态提示。

- Feat(ios): 通过现有翻页通道接入可选音量变化监听，仅在前台阅读且无菜单／弹窗遮挡时翻页，不接管系统音量和朗读音频会话。兼容监听无法区分实体键与其他音量变化，音量极值处重复按键可能无效，尚待实机验证。

- Feat(pdf): 新增可选后台文字／OCR 预缓存，按当前页起共 1–5 页串行处理，保留已保存的校对稿。合并自动文字／OCR 重排并恢复电子书重排菜单；提取工具移至预览下方，裁边阅读开关移入裁边编辑器，精简页面选项。缩放条支持拖动、80% 透明和闲置 5 秒隐藏，修复放大后普通点击被误判为拖动。

- Feat(pdf): PDF／扫描书底栏整合为目录、笔记、文字、页面和原有亮度；保留框选提取、连续识别、缓存编辑与 TXT 导出，页面中归拢裁边、适配、旋屏、翻页和图像增强。新增 1–4 倍双指缩放、桌面框选放大、拖动及逐页视口记忆，沿用有上限的图片渲染；旋屏同步调整阅读窗口与适应屏宽。

- Fix(harmony): 鸿蒙同步合并前在现有数据库工作线程调用原生备份接口，不再执行不兼容的 VACUUM／checkpoint SQL；备份失败或不完整时仍停止合并，其他平台备份逻辑不变。（[#41](https://github.com/sobranie2406/modureader/issues/41)）。感谢 [@xuezeyang123-hub](https://github.com/xuezeyang123-hub) 反馈与测试。

- Feat(feedback): 问题反馈默认附带本次启动的高级日志脱敏诊断字段，包含已识别的错误原因、HTTP／数据库错误码及代码堆栈；提交前可预览，长日志可导出 TXT 后手动附加到 GitHub。诊断缓存限量保存并在重启后清空，不改变同步逻辑。

## 1.2.11-beta.3

### English

- Feat(reader): Share ebook layout settings with OCR reflow, disable inapplicable settings, and apply horizontal text alignment with symmetric reading margins. Refine PDF style controls and nested reading panels; clarify header top and footer bottom margins.
- Fix(selection): Cache paragraph word boundaries for initial long-press selection, including direct presses on characters. Keep round draggable handles without re-expanding manually adjusted ranges; suppress the competing Android selection toolbar and exclude line spacing from highlight geometry.
- Style(tts): Match the circled-square stop icon to the other narration toolbar controls, without a separate background.
- Feat(ocr): Save recognition and corrected text in one book file indexed by original page; reuse saved pages across reflow modes and model changes, recognize missing pages automatically, and export saved pages as paginated TXT. Confirm page re-recognition before replacing recognition and edits; preserve historical notes and source positions. ([#42](https://github.com/sobranie2406/modureader/issues/42)). Thanks [@seightday](https://github.com/seightday) for the suggestion.

### 简体中文

- Feat(reader): OCR 重排复用普通电子书排版设置，不适用项置灰；修正左右对齐及阅读边距，整理 PDF 样式和多级阅读菜单，页眉、页脚边距明确标为上边距、下边距。
- Fix(selection): 提前缓存段落词边界，长按文字直接选中完整词；保留圆点拖动手柄，手动调整不再自动扩词，抑制安卓重复原生浮窗，选区高亮不再包含行间距。
- Style(tts): 朗读停止按钮使用与其他按钮一致的圆圈方块图标，不再单独添加背景。
- Feat(ocr): 按原始页码将识别结果及校对稿保存到每本书一个文件；重排模式或模型改变时仍优先读取已有结果，无缓存时自动识别，支持按页导出 TXT。重新识别前确认替换本页识别及编辑结果，保留旧笔记和原图位置。（[#42](https://github.com/sobranie2406/modureader/issues/42)）。感谢 [@seightday](https://github.com/seightday) 提出建议。

## 1.2.11-beta.1

### English

- Feat(tts): Use icon-only narration controls with a larger circled-square stop button. Make the floating background 80% transparent and draggable within the screen, without changing the reading viewport or playback actions. Keep opaque icons, tooltips and accessibility labels.

- Perf(reader): Measure horizontal chapter extent in the existing geometry pass before alignment writes, avoiding a second immediate full-chapter layout. Keep fresh measurements for later image/resize updates and transformed content. Twelve synthetic browser comparisons preserve geometry and CFIs; E-Ink timing is pending.
- Fix(selection): Theme native handles only inside reader WebViews as blue circles from creation, keeping native selection, smart expansion and later custom handle takeover. Device verification of the green-handle transition is pending.

- Perf(reader): Reuse a styled template for page-alignment runs, skip unchanged offsets and redundant generated-node style reads, and split layout diagnostics into content-free substage timings. E-Ink device latency verification is pending.

- Fix(selection): Keep reader handle takeover after Android stylus drag-selection and native scroll-to-selection while preserving the exact manually selected range; finger scrolling and mouse/keyboard selection retain their behavior. Native handles still reproduced on test3; device verification of the follow-up is pending.

- Fix(reader): Handle Android WebView renderer loss in the reader, background import/search, dictionary and web popups; discard dead views and offer explicit reload instead of reusing them. Skip unchanged layout attributes and batch geometry updates into one pagination pass. Record anonymous chapter resource, document, preparation, font and layout timings for device diagnosis. Manual crash recovery was verified remotely; the underlying renderer crash and E-Ink navigation delays remain under investigation.

- Fix(harmony): Preserve reader URL parameters in the HarmonyOS loopback WebView fallback, preventing a missing book address from causing HTTP 500 and import timeouts. Related to the investigation of [#33](https://github.com/sobranie2406/modureader/issues/33); thanks [@xuezeyang123-hub](https://github.com/xuezeyang123-hub) for reporting the HarmonyOS bookshelf/reader failures. API 26 emulator import and shelf checks pass; the original device-only blank shelf is not yet reproduced.

- Feat(sync): Start the existing manual two-way sync directly from the bookshelf sync button, without opening the sync status sheet; retain sync policies and result feedback.

- Fix(settings): Standardize the system theme value as `system`, accepting legacy `auto` preferences and backups so global settings file/link export no longer fails validation.

- Feat(tts): Add a stop button at the trailing end of the floating narration toolbar, retaining the compact layout on narrow screens.

- Fix(settings): Adjust settings sliders only by dragging the thumb; ignore track taps and track-started drags to prevent accidental changes while scrolling. Keep reading progress tap-to-seek ([#40](https://github.com/sobranie2406/modureader/issues/40)). Thanks [@ndd200](https://github.com/ndd200) for the suggestion.

### 简体中文

- Feat(tts): 朗读浮动栏改用纯图标及更大的圆圈方块停止按钮；背景80%透明，可在屏幕内拖动，不改变正文视口和播放操作。图标保持清晰，保留长按提示及无障碍标签。

- Perf(reader): 普通横排在对齐偏移写入前复用本次几何测量获取章节宽度，避免立即再次计算整章布局；后续图片／尺寸变化和旋转内容仍重新测量。12组合成章节浏览器对比的坐标与CFI一致，墨水屏耗时待验证。
- Fix(selection): 仅阅读器 WebView 从创建时使用蓝色圆点原生手柄，保留原生选择、自动扩词及后续自定义手柄接管；绿色手柄过渡的实机验证待完成。

- Perf(reader): 页面对齐节点复用样式模板，跳过未变化的偏移写入和生成节点的重复样式读取；细分排版耗时诊断，不记录正文。墨水屏实机耗时改善待验证。

- Fix(selection): Android 触控笔滑动选字及系统滚动到选区后保留阅读器自定义手柄接管，保持手动选择的准确范围，不再次扩词；手指滚动与鼠标／键盘选区行为不变。test3 实机仍复现原生手柄，追加修复待实机验证。

- Fix(reader): 阅读器、后台导入／检索、词典和网页弹窗接管 Android WebView 渲染进程退出，移除失效视图并提供手动重载，不再复用崩溃视图。跳过未变化的排版参数，多项布局参数合并为一次分页；记录不含书籍内容的资源、文档、准备、字体与排版分阶段耗时。远端已验证手动重载恢复；底层渲染崩溃及墨水屏跳转延迟仍在排查。

- Fix(harmony): 鸿蒙 WebView 本地页面降级加载保留阅读器网址参数，避免书籍地址丢失导致 HTTP 500 和导入超时。本次排查关联 [#33](https://github.com/sobranie2406/modureader/issues/33)，感谢 [@xuezeyang123-hub](https://github.com/xuezeyang123-hub) 反馈鸿蒙书架及打开书籍异常。API 26 模拟器导入和书架检查通过；原反馈设备的首页空白尚未复现。

- Feat(sync): 点击书架同步按钮直接启动原有手动双向同步，不再弹出同步面板；同步策略和结果提示保持不变。

- Fix(settings): “跟随系统”主题值统一为 `system`，兼容旧版 `auto` 设置及备份，修复全局设置文件／链接导出校验失败。

- Feat(tts): 在朗读浮动栏最右侧增加停止按钮，窄屏保留自适应紧凑布局。

- Fix(settings): 设置滑块仅允许拖动滑块调节，点击轨道或从轨道开始拖动不改值，减少滚动设置页面时的误触；阅读进度条保留点击跳转（[#40](https://github.com/sobranie2406/modureader/issues/40)）。感谢 [@ndd200](https://github.com/ndd200) 提出建议。

## 1.2.10

### English

- Fix(reflow): Remove narration from PDF/OCR reflow menus, selection actions and playback shortcuts; prevent speech from falling through to the hidden original page. Ordinary ebook narration remains available.

- Fix(ocr): Reduce excessive reflow paragraph breaks by measuring printed line spacing per column and requiring clear paragraph gaps, first-line indents or trailing whitespace. Join ordinary sentence wraps and nearby same-row OCR fragments; upgrade cached layouts without rerunning OCR while preserving historical note revisions and source coordinates.

- Fix(eink): Lock E-Ink to pure white backgrounds and pure black text across the app, ebook reader and OCR reflow, regardless of dark/night mode. Preserve saved reading palettes and background images when E-Ink is disabled.

- Fix(reflow): Reuse the actual ebook quick-style component for OCR/reflow font size, thickness, line/paragraph spacing, fonts, palettes and backgrounds. Keep typography book-local and additional reflow settings behind the gear button.

- Fix(reflow): Use the ordinary ebook menu host and button order for PDF/OCR reflow. Keep the original-page/mode header and PDF page arrows; both compact and menu arrows automatically reflow the adjacent source page and reuse cached recognition. Preserve PDF preprocessing budgets and caches.

- Fix(tts): Update Edge Read Aloud authentication to the v2 token protocol, resolving synthesis rejection caused by the obsolete token. Preserve clock correction, bounded retries, audio caching and narration positions ([#39](https://github.com/sobranie2406/modureader/issues/39)). Thanks [@115MicroRGB](https://github.com/115MicroRGB) for the iOS report.

- Feat(reflow): Infer paragraphs and first-line indents from source line geometry while retaining uncertain headers, footers and short lines. Reuse ebook color/background editors, imported fonts and spacing controls; add reflow-aware page navigation, search, copy, query/translation, AI drafts and bookmarks. Keep historical text-layout revisions intact for existing annotations.

- Fix(reader): Switch ordinary ebook night colors without repagination or waiting for fonts; apply reader colors to nested publisher text and headings when original-book styles are disabled. Keep OCR reflow and original-page toolbars mutually exclusive, with immediate opaque night colors on reflow text and no hidden source-page repaint.

- Feat(notes): Preserve original page numbers and uncropped image line/text-block coordinates with new PDF/OCR reflow notes. “View original” shows the saved source regions without rerunning OCR; re-recognition never rewrites existing notes or their text revisions. Older notes remain available without guessed image positions or forced text matching.

- Feat(feedback): Remove contact links from feedback; include independently optional crash and safe current-session runtime diagnostics by default in bug reports, with full preview before confirmation. Record content-free reader, narration, sync, lifecycle, timing and memory events; runtime history clears on every restart while crash diagnostics remain separate.
- Feat(reader): Add an immediately saved option to scroll one chapter at a time instead of joining adjacent chapters; continuous scrolling remains the default ([#36](https://github.com/sobranie2406/modureader/issues/36)). Thanks [@Wisso2278](https://github.com/Wisso2278) for the suggestion.
- Fix(reader): Preserve numbered headings and decorated publisher blocks during automatic page alignment and line-spacing fitting; leave affected columns at native spacing while ordinary prose pages still align ([#34](https://github.com/sobranie2406/modureader/issues/34)). Thanks [@Claire9518](https://github.com/Claire9518) for the report and sample EPUB.
- Fix(backup): Resolve library and cache paths before starting the ZIP worker, avoiding uninitialized Windows preferences during database export.
- Fix(storage): Schedule Windows storage relocation before database startup, verify copied files and retain the original library; only switch paths after successful copying.
- Fix(android): Stage settings exports in app-owned cache before opening the system save dialog; distinguish file, system-service and settings-format failures instead of reporting all failures as permissions.

### 简体中文

- Fix(reflow): 移除 PDF／OCR 重排的朗读菜单、划词朗读和播放快捷键入口，避免误读隐藏原页；普通电子书朗读保持不变。

- Fix(ocr): 减少重排过度断段，按栏测算实际行距，仅在明确段距、首行缩进或段尾留白时分段；合并普通句内换行及同一行 OCR 碎片。旧缓存无需重新识别即可更新排版，历史笔记版本和原图坐标保持不变。

- Fix(eink): E-Ink 强制锁定浅色，应用界面、电子书与 OCR 重排统一为纯白底纯黑字，不随深色／夜间模式切换；关闭后恢复保存的阅读配色和背景图。

- Fix(reflow): OCR／重排样式面板直接复用普通电子书组件，统一字号、粗细、行距／段距、字体、配色与背景布局；排版仅保存到当前书籍，重排附加参数收进齿轮设置。

- Fix(reflow): PDF／OCR 重排直接共用普通电子书菜单及按钮排列，保留顶部原页／重排模式和底部 PDF 页码箭头；底部与菜单翻页均自动重排相邻原页并复用识别缓存，保留 PDF 预处理提前量和缓存逻辑。

- Fix(tts): 适配 Edge 朗读新版 v2 鉴权，修复旧版令牌导致的语音生成被拒绝；保留时钟校正、有限重试、音频缓存和朗读位置（[#39](https://github.com/sobranie2406/modureader/issues/39)）。感谢 [@115MicroRGB](https://github.com/115MicroRGB) 提供 iOS 问题反馈。

- Feat(reflow): 根据原页行坐标恢复分段和首行缩进，保留无法确认的页眉、页脚及短行；复用电子书配色、背景图、导入字体与间距设置，补充适配重排文字的跳页、查找、复制、查询／翻译、AI 草稿及书签。保留历史文字排版版本，避免旧划线与笔记错位。

- Fix(reader): 普通电子书切换夜间配色不再重新分页或等待字体；关闭原书样式时，内嵌文字与标题一并跟随阅读配色，避免夜间仍显示黑字。OCR 重排与原页工具栏互斥，避免两套菜单叠加，识别／重排文字立即切换不透明夜间配色，不再同时重绘隐藏原页。

- Feat(notes): 新增 PDF／OCR 重排笔记保留原始页码及未裁切原图的行／文字块坐标；“查看原图”按保存时位置框选核对，不依赖重新 OCR。重新识别不改写既有笔记及文字版本；旧笔记保留，不猜测坐标、不强行匹配。

- Feat(feedback): 问题与反馈页面移除联系方式；Bug 报告默认附带可分别取消的崩溃日志和安全运行日志，提交前预览完整内容并确认。补充不含私人内容的阅读、朗读、同步、生命周期、耗时与内存记录；运行记录每次重启清空，崩溃诊断独立保留。
- Feat(reader): 新增“跨章节连续滚动”开关，关闭后每章独立滚动，章末通过翻页或目录进入下一章；即时保存，默认保留连续滚动（[#36](https://github.com/sobranie2406/modureader/issues/36)）。感谢 [@Wisso2278](https://github.com/Wisso2278) 提出建议。
- Fix(reader): 自动上下对齐和行距微调时保护带编号、边框等特殊排版的小标题，避免编号、竖线与标题文字错位；相关页面保留原排版，纯正文页继续对齐（[#34](https://github.com/sobranie2406/modureader/issues/34)）。感谢 [@Claire9518](https://github.com/Claire9518) 提供反馈和复现书籍。
- Fix(backup): 在主线程确定书库和缓存路径，再启动 ZIP 压缩，修复 Windows 数据库导出时设置未初始化的问题。
- Fix(storage): Windows 存储迁移改在重启后、数据库打开前执行，逐文件校验并保留原书库，复制成功后才切换路径。
- Fix(android): 设置导出先写入应用缓存，再调用系统保存窗口；区分文件读写、系统服务和设置格式错误，不再统一提示权限问题。

## 1.2.10-beta.1

### English

- Feat(reader): Give PDF reflow and OCR results an ebook-style reading surface and compact bottom menus for text style, brightness and narration. Preserve source-page navigation, selection/annotations, region/full-page/batch recognition and AI drafts; opening menus does not resize the text viewport.
- Feat(feedback): Remove contact links from feedback; include independently optional crash and safe current-session runtime diagnostics by default in bug reports, with full preview before confirmation. Record content-free reader, narration, sync, lifecycle, timing and memory events; runtime history clears on every restart while crash diagnostics remain separate.
- Feat(reader): Add an immediately saved option to scroll one chapter at a time instead of joining adjacent chapters; continuous scrolling remains the default ([#36](https://github.com/sobranie2406/modureader/issues/36)). Thanks [@Wisso2278](https://github.com/Wisso2278) for the suggestion.
- Fix(reader): Preserve numbered headings and decorated publisher blocks during automatic page alignment and line-spacing fitting; leave affected columns at native spacing while ordinary prose pages still align ([#34](https://github.com/sobranie2406/modureader/issues/34)). Thanks [@Claire9518](https://github.com/Claire9518) for the report and sample EPUB.
- Fix(backup): Resolve library and cache paths before starting the ZIP worker, avoiding uninitialized Windows preferences during database export.
- Fix(storage): Schedule Windows storage relocation before database startup, verify copied files and retain the original library; only switch paths after successful copying.
- Fix(android): Stage settings exports in app-owned cache before opening the system save dialog; distinguish file, system-service and settings-format failures instead of reporting all failures as permissions.

### 简体中文

- Feat(reader): PDF 重排和 OCR 结果统一为电子书式阅读界面，使用自适应底部样式、亮度和朗读菜单；保留原页导航、划词标注、区域／整页／连续识别及 AI 草稿功能，展开菜单不改变正文视口。
- Feat(feedback): 问题与反馈页面移除联系方式；Bug 报告默认附带可分别取消的崩溃日志和安全运行日志，提交前预览完整内容并确认。补充不含私人内容的阅读、朗读、同步、生命周期、耗时与内存记录；运行记录每次重启清空，崩溃诊断独立保留。
- Feat(reader): 新增“跨章节连续滚动”开关，关闭后每章独立滚动，章末通过翻页或目录进入下一章；即时保存，默认保留连续滚动（[#36](https://github.com/sobranie2406/modureader/issues/36)）。感谢 [@Wisso2278](https://github.com/Wisso2278) 提出建议。
- Fix(reader): 自动上下对齐和行距微调时保护带编号、边框等特殊排版的小标题，避免编号、竖线与标题文字错位；相关页面保留原排版，纯正文页继续对齐（[#34](https://github.com/sobranie2406/modureader/issues/34)）。感谢 [@Claire9518](https://github.com/Claire9518) 提供反馈和复现书籍。
- Fix(backup): 在主线程确定书库和缓存路径，再启动 ZIP 压缩，修复 Windows 数据库导出时设置未初始化的问题。
- Fix(storage): Windows 存储迁移改在重启后、数据库打开前执行，逐文件校验并保留原书库，复制成功后才切换路径。
- Fix(android): 设置导出先写入应用缓存，再调用系统保存窗口；区分文件读写、系统服务和设置格式错误，不再统一提示权限问题。

## 1.2.9

### English

- Fix(reader): Keep viewport-based page alignment out of footnote popups, preventing repeated height adjustments; normalize unnumbered footnote list margins and padding without changing ordinary numbered lists.
- Fix(selection): Fit Android touch-selection highlights to the actual text bounds on aligned pages, preserving the selected text, automatic word selection and draggable handles.
- Fix(tts): Preserve active narration and its live position when sync refreshes the reader, instead of reinitializing playback or restoring a paused remote position. Reopening a book still restores its highlight paused.
- Fix(sync): Distinguish successful uploads with newer local progress pending from real sync failures. Persist and retry the remaining changes without stopping narration; retain network/conflict errors, data-merge protections and Jianguoyun rate limits.

### 简体中文

- Fix(reader): 注释弹窗不再应用按屏幕高度调整行距的正文对齐逻辑，避免反复改变高度；统一无编号注释列表的左右留白，保留普通编号列表样式。
- Fix(selection): 修正 Android 分页对齐后的蓝色划词高亮过高问题，按实际文字范围绘制，保留选中文本、自动选词与拖动手柄。
- Fix(tts): 同步刷新阅读界面时保留当前朗读及实时位置，不再重新初始化播放或强制恢复为暂停的远端位置；重新打开书籍仍恢复高亮并保持暂停。
- Fix(sync): 区分“已上传但又产生新进度”和真正的同步失败，持续朗读时不再误报失败；新增进度持久化排队、自动补传，不中断朗读，保留网络／冲突错误、数据合并保护及坚果云限频。

## 1.2.8

### English

- Perf(pdf): Prepare adjacent cropped/enhanced PDF pages before they enter the scroll viewport, reuse bounded full-panel backing images and refine zoomed details separately. Adapt one/two-panel lookahead to measured processing time and available device hints; cancel obsolete work, recycle bitmap URLs and preserve text/annotation coordinates.
- Fix(windows): Do not refocus the Flutter child window on deactivation or minimized activation messages; retain focus restoration on normal activation. Defensive correction for the reported selection-menu/Show Desktop scenario; the native crash is not yet reproduced or confirmed fixed.
- Fix(sync): Start automatic sync promptly on startup, foreground/unlock, network restoration and book exit after reading/narration writes finish. Persist unfinished requests for retry, preserve Jianguoyun interval/budget/cooldown and Wi-Fi-only rules, and do not acknowledge newer requests with an older upload.

- Feat(models): Add offline file import to embedding and OCR model settings. Accept only the existing catalogue's pinned size and SHA-256, validate the complete set before installation, and preserve model selection and books.
- Feat(tts): Remember and sync each book's exact narration range and playback state. Reopening restores its highlight in a paused state, without automatic speech. Older clients continue to sync reading positions but cannot restore narration state.
- Fix(tts): Follow long passages across page boundaries using system word offsets or an online audio-duration estimate. Retain the existing audio cache and page layout; same-page progress does not repeatedly scroll the reader.
- Fix(tts): Allow configured playback shortcuts in the narration panel and handle Xiaomi hardware keyboards reporting a visible, zero-height IME. Preserve text-editor guards and suppress held-key repeats for play/pause.
- Fix(reader): Follow Legado's pre-display page-finalization approach for horizontal prose: distribute spare height across actual lines, including two/three-line pages, while preserving chapter endings and explicit page breaks. Apply the new viewport width/height before measuring after rotation or resizing; page turns reuse the completed layout without post-display repositioning.
- Fix(harmony): Add a native reader keep-screen-on bridge and contain plugin failures; align export snapshot validation with path_provider's application cache instead of the ability cache, preserving original logs and path restrictions. Investigation of the bookshelf blank screen and chapter-load failure remains open ([#33](https://github.com/sobranie2406/modureader/issues/33)). Thanks [@xuezeyang123-hub](https://github.com/xuezeyang123-hub) for the report.
- Feat(ios): Add opt-in file/folder reading in place for EPUB, PDF, MOBI, AZW3 and FB2, retaining device-local access bookmarks without copying or automatically uploading originals. Keep ordinary import for formats requiring conversion; bookshelf deletion/replacement preserves originals ([#35](https://github.com/sobranie2406/modureader/issues/35)). Thanks [@wangxxisme](https://github.com/wangxxisme) for the suggestion.
- Fix(reader): Include reclaimed leading paragraph space when fitting full pages, and keep DIV paragraph spacing rules active after preparing page-alignment runs. Extend browser checks to production reader CSS and the slider's actual 3em/5em paragraph settings.
- Fix(reader): Keep individual scroll-line boundaries at small line spacing and zero paragraph spacing. Measure loaded font geometry and the available viewport before display, adjust scroll spacing without changing saved settings, and scale paginated edge alignment with text size. Page turns reuse prepared layout.
- Fix(settings): Restore Keyboard shortcuts under Settings → Reading, between page-turning controls and scroll settings. Keep the reader popup compact and preserve existing bindings, immediate saving and reset defaults.

### 简体中文

- Perf(pdf): PDF 相邻页提前完成裁边与图像增强，进入滚动区域即可显示，复用有尺寸上限的整页／分格底图，放大后再补充局部高清细节。结合实际处理耗时及设备信息自动调整提前一至两个阅读区域，取消失效任务并回收图片缓存，保留文字层和批注坐标。
- Fix(windows): 窗口失去激活或处于最小化状态时，不再主动把焦点设回 Flutter 子窗口；正常激活时保留焦点恢复。针对划词菜单打开后“显示桌面”场景进行防护修正，原生崩溃尚未复现或确认修复。
- Fix(sync): 启动、回到前台／解锁、恢复网络及退出书籍时尽快自动同步；退出先等待阅读与朗读位置写入完成，未完成请求持久化后自动补同步，保留坚果云间隔／预算／冷却及仅 Wi-Fi 限制，旧上传完成不清除新请求。

- Feat(models): 向量模型和 OCR 模型设置增加离线文件导入，仅接受现有型号及固定版本，完整文件组通过大小与 SHA-256 校验后才安装，保留当前模型选择与书籍数据。
- Feat(tts): 按书籍独立记忆并同步精确朗读位置、高亮范围和播放状态，重新打开时恢复高亮并保持暂停，不自动出声。旧客户端仍可同步阅读进度，但不能恢复朗读状态。
- Fix(tts): 长段落跨页时按系统字词进度或在线音频时长比例估算跟随翻页，保留已有缓存和页面排版，页内播放进度不反复滚动页面。
- Fix(tts): 朗读面板内支持已配置的播放快捷键，修复小米外接键盘将零高度输入法报告为可见、导致空格键被拦截的问题；保留文本输入保护，长按播放／暂停键不重复切换。
- Fix(reader): 参考 Legado 在显示前完成分页对齐的思路，左右翻页按实际行位置分配剩余高度，补齐两三行正文页的对齐，保留章节末页及显式分页留白；旋转屏幕或改变窗口时先应用新的可用宽高再测量，翻页复用已完成的排版，不在显示后补调位置。
- Fix(harmony): 补齐鸿蒙阅读常亮原生通道并处理插件失败；导出文件快照按 path_provider 使用的应用级缓存目录校验，避免与 Ability 级缓存目录不一致，保留原日志与路径安全限制。书架空白及章节加载失败仍在排查（[#33](https://github.com/sobranie2406/modureader/issues/33)）。感谢 [@xuezeyang123-hub](https://github.com/xuezeyang123-hub) 反馈。
- Feat(ios): 新增文件／文件夹“原位添加”，EPUB、PDF、MOBI、AZW3、FB2 可不复制原书直接阅读，并保存本机访问授权；原书不自动上传或纳入备份，需转换格式的书籍仍用普通导入，书架删除／替换保留外部原书（[#35](https://github.com/sobranie2406/modureader/issues/35)）。感谢 [@wangxxisme](https://github.com/wangxxisme) 提出建议。
- Fix(reader): 顶底对齐计算纳入页首段距释放的空间，避免大行距、大段距正文页被误判跳过；修复 DIV 正文加入排版节点后丢失段落样式的问题，补测实际阅读 CSS 及段距滑块对应的 3em／5em 设置。
- Fix(reader): 修复小行距、零段间距时只能在部分段尾停靠的问题。显示前根据已加载字体和实际可用阅读区域计算滚动行距，保留保存的设置；左右翻页的顶底对齐按实际字号调整，翻页时复用已完成的排版。
- Fix(settings): 恢复“设置 → 阅读”中的自定义按键入口，位于翻页方式下方、滚动设置上方；阅读弹窗保持精简，保留已有按键配置、即时保存和恢复默认。

## 1.2.7

### English

- Fix(ai): Restore selection context across inline page-alignment runs and styled text. AI Knowledge receives nearby paragraph text when context is enabled; keep the existing 120-character window on each side and 600-character limit, without enabling local book search.
- Feat(history): Add an edit-only Reset button to restore the default reading-history cards and their order, saving immediately without deleting reading records ([#32](https://github.com/sobranie2406/modureader/issues/32)). Thanks [@ndd200](https://github.com/ndd200) for the suggestion.
- Fix(pdf): Fix next/previous source-page navigation in text/OCR reflow: pass the page number through the reader navigation API so successful extraction is not incorrectly reported as a reflow failure.
- Feat(pdf): Add multi-page text extraction with printer-style page ranges, sequential local OCR, completed-page reuse and cancellable retry. Navigate directly between extracted-page previews without returning to the image view; keep extraction into AI as a draft.
- Fix(reader): Align ordinary horizontal text pages to the configured top and bottom margins before display, with bounded spacing adjustments and natural chapter endings. Scroll steps and settled gestures prefer complete lines: prioritize the bottom edge going down and the top edge going up when both cannot fit. Do not hide edge text or reflow after page turns. Verified on an Android test device; other native platforms remain unverified.
- Perf(reader): Prepare and cache scroll-line geometry during layout instead of scanning chapter text on every scroll step. Invalidate it after layout/content changes and reuse document-local positions across adjacent chapters. Find only the visible boundary nodes when updating reading position, avoiding per-glyph measurements across the whole page.
- Perf(reader): Animate horizontal pages using a compositor transform, committing the scroll position once at completion. Retain immediate E-Ink/disabled-motion behaviour and the existing fallback for unsupported engines and vertical/continuous reading.
- Fix(harmony): Repair the log export menu and use the native document-save picker for file exports. Report success only after writing completes, handle cancellation and errors, and preserve original files. Native HAP/device verification is pending.
- Fix(harmony): Use the current MODU artwork for the launcher and start window. Stage sync archives in the database directory required by the OHOS SQLite adapter, with unique names and disposable copies; retain integrity checks and merge protections. Add sanitized database failure diagnostics. Physical-device sync verification is pending.
- Fix(reader): Fit quick style panels to their content with an 80% height limit, keeping long settings scrollable and the bottom toolbar reachable. Hide the top toolbar while an expanded bottom tool panel is open.
- Feat(ui): Shorten the Chinese home navigation labels for Remote Library and Reading History to two characters, preserving typography, full page titles and other language labels.
- Feat(settings): Save lookup switches/order, dictionary selections, existing selection-tool options, AI model parameters and skill toggles, per-book indexing models, CSS edits and PDF/OCR text styles without a separate Save step. Keep validation, retry feedback and explicit confirmation for connection drafts, new templates and destructive actions.
- Feat(ui): Add translucent, draggable scrollbars across lists, settings, Lookup and scrollable dialogs; show during scrolling and hide after 1.2 seconds idle. Isolate nested and side-by-side scroll positions, reserve a drag lane beside controls, and leave horizontal scrolling without a scrollbar. Web panels and continuous reading also gain transient scrollbars; pagination stays unchanged and E-Ink skips fading.
- Feat(reader): Match reading-style and PDF settings panel sizes to Lookup; move CSS to its own tab between Style and Other, and remove duplicate selection-toolbar, automatic-summary and keyboard-shortcut entries from the reader panel.
- Chore(dev): Clean up static analysis and migrate legacy custom_lint to an isolated Riverpod native plugin compatible with the current Flutter/Dart toolchain, preserving Riverpod 2 runtime behavior and context-safety checks.
- Fix(pdf): Keep original-page navigation available after text/OCR reflow fails. Left/right arrows start reflow for the adjacent source page instead of repeatedly requesting the same failed page; retry and mode switching target the attempted page while reading progress changes only on success.
- Feat(appearance): Control book-format and indexed labels independently in Appearance; both default to on. Match indexed-label typography and padding to format labels without hiding indexing progress or failure notices.
- Feat(bookshelf): Switch between thumbnails and a cover-free list from the bookshelf toolbar; remember the layout and retain book metadata, folder counts, long-press selection and batch actions.
- Feat(lookup): Customize the overview order of Dictionary, Encyclopedia, Translation and AI Knowledge by dragging in Lookup settings. Remember the order locally, retain positions for disabled sources, and keep optional query-text ordering.
- Feat(appearance): Add an E-Ink-only "Disable all animations" switch, disabled outside E-Ink mode. Keep animation suppression enabled by default; turning it off restores saved animation preferences without changing the monochrome palette or hardware refresh settings.

### 简体中文

- Fix(ai): 修复分页对齐及行内样式拆分文字节点后划词上下文缩短的问题；开启结合上下文时，AI 知识正确收到所在段落的前后文。保留前后各 120 字符、总计最多 600 字符的范围，不启用本地书籍搜索。
- Feat(history): 阅读历史卡片编辑状态新增“恢复默认”按钮，还原默认卡片组合与排列顺序并立即保存，不删除阅读记录（[#32](https://github.com/sobranie2406/modureader/issues/32)）。感谢 [@ndd200](https://github.com/ndd200) 提出建议。
- Fix(pdf): 修复文字／OCR 重排结果切换上一页、下一页失败；按阅读器导航接口传递原版页码，避免提取成功后因原页定位失败而误报重排失败。
- Feat(pdf): 提取文字新增「连续识别」，支持打印机式页码范围、逐页本地 OCR、已完成结果复用和停止后重试；文字预览可直接切换上一页／下一页，无需返回原图。提取至 AI 仍沿用填入草稿的行为。
- Fix(reader): 普通横排正文在显示前小幅调整间距，对齐设置的上下边距，章节末页保留自然留白；滚动翻屏及手势停稳时优先停在完整行，两端无法兼顾时向下以下端为主、向上以上端为主。不隐藏边缘文字，也不在翻页后重排正文。已在安卓测试机验证，其他原生平台仍待实测。
- Perf(reader): 排版时提前计算并缓存滚动行位置，避免每次翻屏扫描整章；排版或正文变化时使缓存失效，相邻章节移动时复用章内坐标。更新阅读位置只查找可见首尾节点，避免逐字测量整页。
- Perf(reader): 左右翻页使用合成层平移动画，结束时一次性提交滚动位置；保留 E-Ink／禁用动画时立即翻页，以及旧引擎、竖排和连续滚动的原有处理。
- Fix(harmony): 修正日志导出菜单，文件导出改用鸿蒙原生保存窗口；写入完成后才提示成功，处理取消和失败并保留原文件。仍待 HAP 构建及鸿蒙实机验证。
- Fix(harmony): 鸿蒙桌面与启动窗口使用现有 MODU 图标；同步数据库改在鸿蒙 SQLite 插件要求的数据库目录内通过独立副本读写，使用唯一文件名，保留完整性校验与合并保护，并补充脱敏数据库错误诊断。同步仍待鸿蒙实机复测。
- Fix(reader): 阅读快捷样式面板按内容收缩，最高占屏幕 80%，长内容可滚动且底部工具栏保持可操作；展开下方工具面板时隐藏上方工具栏。
- Feat(ui): 首页中文导航将“远程书库”和“阅读历史”缩短为“远程”和“历史”，保留原字体字号、页面完整标题及其他语言名称。
- Feat(settings): 综合查询开关与排序、词典选择、已有划词工具选项、AI 模型参数与技能开关、单书索引模型、CSS 编辑及 PDF/OCR 文字样式无需另点保存；保留校验、失败重试以及连接草稿、新建模板和破坏性操作的确认。
- Feat(ui): 列表、设置、综合查询和可滚动弹窗统一增加半透明、可拖动滚动条，滚动时显示，停止操作 1.2 秒后隐藏；嵌套及并排列表独立控制，控件旁预留拖动区域，横向滑动不显示滚动条。内嵌网页与正文连续滚动模式同样支持，分页保持不变，E-Ink 下不播放淡入淡出动画。
- Feat(reader): 阅读样式与 PDF 设置面板尺寸对齐综合查询；CSS 独立为“样式”和“其他”之间的标签，移除阅读面板中的划词工具栏、自动总结前文及键盘快捷翻页入口。
- Chore(dev): 清理静态分析提示，将旧 custom_lint 迁移为兼容当前 Flutter/Dart 的隔离式 Riverpod 原生分析插件，保留 Riverpod 2 运行逻辑及上下文安全检查。
- Fix(pdf): 修复文字／OCR 重排失败后无法继续翻页的问题；左右箭头按原版页码启动相邻页重排，不再反复卡在同一失败页。重试和切换重排模式针对待处理页，仅成功后更新阅读进度。
- Feat(appearance): 外观设置支持独立开关书籍格式与已索引标签，均默认开启；已索引标签的字号和内边距与格式标签一致，不隐藏索引进度或失败提示。
- Feat(bookshelf): 书架首页新增缩略图／无封面列表切换，记忆布局选择，保留书籍信息、文件夹数量、长按多选和批量操作。
- Feat(lookup): 综合查询设置支持拖动调整字典、百科、翻译、AI 知识的汇总顺序，本机记忆设置；关闭来源仍保留位置，保留可选的查询文本智能排序。
- Feat(appearance): 在 E-Ink 模式下增加「关闭所有动画」总开关，未开启 E-Ink 时置灰。默认仍关闭动画；关闭此开关后恢复原有动画设置，不改变黑白显示与硬件刷新设置。

## 1.2.6

### English

- Fix(reader): Handle unavailable chapter documents before accessing their DOM; discard failed chapter resources so retry reloads them. Preserve the outgoing page and reading position, keep slow loads cancellable, and log chapter failure reasons without book text or resource URLs.
- Fix(ai): Remember edit-before-send independently for each AI screen and selection action on this device; exclude these preferences from sync and settings transfer.
- Fix(ai): Keep AI Knowledge on model/web knowledge for follow-ups, history restore and retries; never use local book tools. Keep Book AI follow-ups grounded in their original book or skill source.
- Feat(ai): Add independent settings, new-chat, history and display menus to AI Knowledge, AI translation, Classical Chinese translation and other AI panels. Separate history by built-in/custom skill and home task; clearing one history does not remove another. Retain legacy conversations.
- Fix(reader): Use the same blue touch handles for Android reader selections, including already-expanded words and unexpanded text; replace native drag handles to avoid their magnifier. Preserve manual range edits, copy and annotation actions.
- Ci(lint): Update custom_lint to 0.7.6 to fix its startup failure on the current Dart SDK; keep custom checks enabled.
- Fix(pdf): Restore highlight, underline and annotation actions for PDF/OCR selections; align marks with cropped, zoomed and rotated pages.
- Fix(appearance): Use the full 0–100 manual brightness range instead of a 20% floor; preserve follow-system mode and keep software dimming controls accessible.
- Feat(appearance): Add a default-enabled book-format badge switch in Appearance; keep scanned-book and indexed indicators independent.
- Fix(bookshelf): Hide cover overflow buttons until selection mode is entered by long press or desktop right-click, in both the shelf and folders; keep batch actions and lower-right menu placement.
- Fix(android): Refresh release plugin registration through the shared APK build entry, preventing stale integration-test plugin references after tests.
- Ci(android): Update Gradle, Android Gradle Plugin and Kotlin to 9.2.1, 9.0.1 and 2.3.20; migrate the app and 14 plugins to built-in Kotlin, enable JVM target validation, align library compile SDKs and migrate native-library packaging. Keep the Android 8.0 minimum.
- Ci(android): Pin the SDK command-line parser used by builds and emulator tests, migrate deprecated Gradle property assignments and disable unused Jetifier. Update the Android database plugin to 2.4.2+2 for Android 16 API guards, with sqflite_common pinned to 2.5.6 to preserve transaction semantics. Retain Flutter's required old-DSL compatibility warning.
- Fix(pdf): Restore touch-scroll momentum in PDF continuous-scroll mode, respecting disabled-animation and E-Ink settings ([#31](https://github.com/sobranie2406/modureader/issues/31)). Thanks [@RuizeSun](https://github.com/RuizeSun)
- Feat(pdf): Use the existing brightness-panel moon button to invert PDF pages and darken the surrounding background in night mode. Keep OCR text selection and annotation colours unchanged; turn it off to restore original page colours. Images within PDF pages are also inverted.

### 简体中文

- Fix(reader): 修复切章时空文档导致的加载失败，清理失败章节资源，使重试重新加载；保留原页与阅读位置，慢加载仍可取消，并记录不含正文或资源地址的章节失败原因。
- Fix(ai): 各 AI 界面与划词 AI 入口独立记忆「编辑后发送」开关，仅保存在本机，不参与同步和设置导入导出。
- Fix(ai): AI 知识的追问、历史恢复和重试始终使用大模型／联网知识，不调用本地或本书检索工具；本书 AI 继续围绕原书籍或原技能的原文范围回答。
- Feat(ai): 为 AI 知识、AI 翻译、文言文翻译等 AI 界面补齐独立的设置、新建对话、历史和显示菜单；内置技能、自定义技能与首页任务分别保存历史，清空互不影响，保留旧记录。
- Fix(reader): 安卓阅读选区统一使用蓝色触控手柄，覆盖原生已选中整词及不扩词的文字选区；替换原生拖动手柄，避免其放大浮框，保留拖动调整范围、复制与批注操作。
- Ci(lint): 将 custom_lint 更新至 0.7.6，修复当前 Dart SDK 下检查插件无法启动的问题，保留自定义检查。
- Fix(pdf): 恢复 PDF／OCR 选词的高亮、下划线与批注操作，使标记随裁边、缩放和旋转正确对齐。
- Fix(appearance): 手动亮度使用完整的 0–100 范围，取消原有 20% 下限；保留跟随系统模式，软件调暗时保持控件可见。
- Feat(appearance): 在界面外观中增加默认开启的书籍格式标签开关，不影响扫描版和已索引标记。
- Fix(bookshelf): 书架与文件夹内默认隐藏封面三个点，长按或桌面右键进入多选后再显示；保留批量操作及右下角菜单位置。
- Fix(android): 通过统一 APK 打包入口刷新生产插件注册表，避免测试后残留的 integration_test 引用导致编译失败。
- Ci(android): 将 Gradle、Android Gradle Plugin 和 Kotlin 分别升级到 9.2.1、9.0.1 和 2.3.20；将应用和 14 个插件迁移至内置 Kotlin，启用 JVM 目标版本校验，对齐插件编译 SDK 并迁移原生库打包配置。最低仍支持 Android 8.0。
- Ci(android): 固定构建与模拟器测试使用的 SDK 命令行解析器，迁移 Gradle 弃用属性赋值并关闭不再需要的 Jetifier。Android 数据库插件升级至 2.4.2+2，使用 Android 16 API 兼容分支；锁定 sqflite_common 2.5.6，保留原有事务语义。保留 Flutter 必需的旧 DSL 兼容警告。
- Fix(pdf): 修复 PDF「连续卷轴」触控滑动缺少惯性的问题，遵循关闭动画和 E-Ink 设置 ([#31](https://github.com/sobranie2406/modureader/issues/31)) 感谢 [@RuizeSun](https://github.com/RuizeSun)
- Feat(pdf): 复用亮度面板的月亮按钮，夜间模式下 PDF 页面反色、四周背景变黑，保留 OCR 选词与批注颜色；关闭后恢复原色。PDF 页面内的插图也会一同反色。

## 1.2.5

### English

- Feat(lookup): Add the default-enabled Lookup selection tool. Its overview queries dictionaries, encyclopedia, translation and AI Knowledge automatically, with independent source switches, adaptive cards and settings links. Book AI, Classical Chinese translation and Web search remain separate tabs; existing standalone tools remain available, disabled by default.
- Feat(dictionary): Query one or several local dictionaries, show sources and explicit no-entry results, and offer optional Chinese/English Wiktionary with attribution. Remove Free Dictionary API.
- Feat(dictionary): Display original MDX HTML, images, audio and script-generated entries inline using imported MDD/local resources. Originals run in an isolated local view without an app bridge or external network access; audio requires user interaction. Older text-only imports need reimporting for original resources. MDX 3 remains unsupported.
- Perf(lookup): Tighten dictionary typography and spacing, size cards to their contents and avoid duplicating original and plain-text results. Very long originals scroll within a capped view.
- Feat(ai): Prefill Book AI with selected text, retain context choices, edit-before-send and follow-up questions, and hide reading-skill controls in Classical Chinese translation.
- Feat(keyboard): Add customizable reader shortcuts for desktop and Android hardware keyboards, with multiple bindings, conflict checks, settings backup and restore defaults. Play/pause uses one key, P by default; previous/next paragraph controls are also supported.
- Fix(bookshelf): Long-press enters multi-selection instead of a sticky action menu. Keep three-dot menus and add shared batch create-folder, move and delete actions in the shelf and opened folders.
- Fix(reader): Use the shared cover-opening transition when opening books from folders or Reading History, respecting disabled-animation and E-Ink preferences; improve long chapter-title layout.
- Feat(notifications): Use temporary rounded pill notifications for downloads and other status messages across platforms.
- Fix(tts): Add previous/next paragraph arrows and preserve playing or paused state during navigation. Shorten the Chinese labels for return-to-narration and start-from-page controls.
- Fix(tts): Recognize additional publisher footnote markers so their numbers are not narrated, without stripping ordinary numeric links.
- Fix(tts): Classify synthesis failures across online engines, validate MiMo audio responses, retry transient failures with bounded backoff and server cooldown handling, and improve privacy-safe diagnostics. Stop or configuration changes cancel pending retries; configuration and permanent HTTP failures are not repeatedly retried.
- Ci(harmony): Update the isolated HarmonyOS reorder-callback adapter for the revised selection-tool settings.
- Docs(features): Refresh the bilingual settings, feature and privacy guides, Chinese-default homepage and fictional bookshelf badge showcase.

### 简体中文

- Feat(lookup): 新增默认开启的划词「综合」入口，汇总页自动查询字典、百科、翻译和 AI 知识，支持独立来源开关、内容自适应卡片及设置入口。本书 AI、文言文翻译、联网搜索使用独立标签；原有单独工具保留，默认关闭。
- Feat(dictionary): 本地词典可单选或多选查询，显示来源及明确的「词典名 · 无条目」结果；可选用带来源标注的中英文维基词典，移除 Free Dictionary API。
- Feat(dictionary): 导入 MDX 及配套 MDD／本地资源后，直接内嵌显示原版 HTML、图片、音频与脚本生成词条。原版视图与应用桥接和外部网络隔离，音频需主动操作；旧的纯文字导入需重新导入才能补齐原版资源，暂不支持 MDX 3。
- Perf(lookup): 缩小字典字号与留白，结果卡片随内容适配，避免原版与纯文字重复展示；过长原版内容在限高视图内滚动。
- Feat(ai): 本书 AI 自动填入选中文字，保留上下文选择、先编辑再发送和继续提问；文言文翻译隐藏阅读技能控件。
- Feat(keyboard): 桌面与安卓实体键盘新增自定义阅读按键，支持多个绑定、冲突检查、设置备份及恢复默认。播放／暂停使用同一个按键，默认 P；支持上一段／下一段。
- Fix(bookshelf): 长按封面改为多选，不再打开难以关闭的操作菜单。保留三个点菜单，书架与文件夹内统一支持批量建立文件夹、移入和删除。
- Fix(reader): 从书架文件夹和阅读历史开书时沿用统一封面过渡，遵循关闭动画与 E-Ink 设置；改善长章节标题的排版。
- Feat(notifications): 下载完成等状态提示统一使用短暂显示、自动消失的圆角椭圆提示框，适用于各平台。
- Fix(tts): 朗读浮动栏增加上一段／下一段箭头，跳转时保留播放或暂停状态；定位按钮文案改为「回朗读页」「此页开始」。
- Fix(tts): 补齐出版物注释标记识别，避免朗读注释序号，同时保留普通数字链接的正文。
- Fix(tts): 在线语音引擎统一分类合成失败，校验 MiMo 音频响应，对临时错误进行有限退避重试并遵循服务端冷却；增强不包含正文和密钥的诊断日志。停止朗读或修改配置会取消重试，不反复重试配置及永久 HTTP 错误。
- Ci(harmony): 更新独立鸿蒙构建中的排序回调适配，兼容新版划词工具设置。
- Docs(features): 更新中英设置、功能与隐私说明，首页默认中文，并使用虚构书库展示索引及格式标签。

## 1.2.4

### English

- Feat(import): Import text UMD books with chapters, metadata and supported covers, converting them to EPUB for reading and synchronization. Image/comic UMD is not supported.
- Fix(bookshelf): Show TXT, MD and UMD source-format badges and book details after conversion; retain stored EPUB paths and content checksums used by synchronization.
- Feat(reader): Apply the expanding, outward-opening cover transition across platforms, with the reader mounted at its final size; preserve iOS edge-swipe return and E-Ink/disabled-animation preferences.
- Fix(ios): Refresh the selection menu after dragging native selection handles, so copying and marking use the updated range rather than the initially selected word.
- Fix(remote-library): Read large WebDAV directory listings in a background worker, increase the listing limit to 32 MiB, skip individual malformed encoded entries and show directory-specific errors.
- Feat(remote-library): Import the current remote folder or a folder from its menu, including subfolders; select compatible books before sequential downloads, with duplicate checks, progress and cancellation.
- Perf(remote-library): Throttle download progress updates and reuse sorted/filtered lists during folder imports to reduce repeated UI work.
- Fix(reader): Restore MOBI note popups only when legacy note lists and superscript icons match; recognize AZW3 note types and explicit embedded note text, hiding duplicate inline notes while retaining ambiguous content.
- Docs(features): Update the bilingual feature and settings guides for UMD, original-format badges, remote folder imports, shared cover transitions and note compatibility.

### 简体中文

- Feat(import): 支持文字版 UMD 导入，保留章节、元数据和支持的封面，转换为 EPUB 后沿用阅读及同步流程；暂不支持图片／漫画 UMD。
- Fix(bookshelf): TXT、MD、UMD 转换后仍显示原始格式标签及书籍详情，同步继续使用实际存储的 EPUB 路径和内容校验值。
- Feat(reader): 各平台统一采用封面放大、向外翻开的开书过渡，正文在最终尺寸下初始化；保留 iOS 侧滑返回及 E-Ink／关闭动画设置。
- Fix(ios): 拖动系统选区手柄后及时更新选词菜单，复制和标注使用调整后的范围，不再停留在首次选中的词语。
- Fix(remote-library): 大型 WebDAV 目录在后台解析，目录响应上限提高至 32 MiB，跳过单条编码异常记录，并显示针对目录的错误信息。
- Feat(remote-library): 支持从当前远程目录或文件夹菜单批量导入，包含子文件夹；下载前勾选兼容书籍，依次下载，提供重复检查、进度及取消操作。
- Perf(remote-library): 限制下载进度刷新频率，复用排序和筛选结果，减少远程文件夹导入时的重复界面计算。
- Fix(reader): 仅在旧式注释列表与上标图标匹配时恢复 MOBI 注释弹窗；补齐 AZW3 注释类型及明确内嵌注释文字的识别，隐藏重复显示的注释，保留无法可靠判定的内容。
- Docs(features): 更新中英文功能与设置指南，补充 UMD、原格式标签、远程文件夹导入、全平台封面过渡和注释兼容说明。

## 1.2.3

### English

- Fix(sync): Recognize S3 directory placeholder objects as existing directories without treating them as child files, preventing false missing-directory results during synchronization.
- Fix(sync): Request literal listing names from RainYun ROS to preserve spaces, plus signs and Unicode object keys; keep other S3 providers' URL-encoded listings and WebDAV behavior unchanged.
- Feat(history): Rename Statistics to Reading History with a history icon; open available books by tapping their title or cover and show a clear notice for deleted books without removing reading records.
- Feat(history): Add rearrangeable Recently read, This week, Daily reading average and Most annotated cards, with reading-date, progress, activity and annotation labels.
- Fix(l10n): Translate the bookshelf's indexed badge according to the interface language instead of always displaying Chinese.
- Feat(reader): Add Original / Simplified / Traditional Chinese conversion beside the Chinese font selector, using the existing reading conversion preference without rewriting book files.
- Feat(android): Expand the shelf thumbnail and turn the cover outward around its left spine when opening a book; reverse the sequence on return. Keep the native reader outside the animated cover and initialize it immediately. E-Ink and disabled-animation settings still bypass motion.
- Perf(android): Reduce reader platform-view and AI stream/layout contention; preserve drafts and focus, apply keyboard avoidance once, and retain manual scrolling during long responses. Device results vary; sustained smoothness is not guaranteed.
- Fix(tts): Release stalled system-TTS waits on native errors or pre-start timeout, preserve the current sentence for retry, and keep long utterances unrestricted once speech has started.
- Fix(tts): Report delayed or failed reader/backend/audio-focus startup without logging book text or credentials; handle narration-panel startup errors and disposed readers safely. The reported iQOO Wi-Fi-specific failure remains unconfirmed on the original device.
- Feat(tts): Add online lookahead, synthesis-size and concurrency controls, paragraph pauses, audio-cache retention and cache clearing. Defaults are 3 extra passages, 240 characters, 2 concurrent requests, no extra pause and 10-minute retention; system TTS keeps its own engine-managed behavior.
- Fix(tts): Bound reusable audio cache to 32 MiB, expire idle entries, clear on stop when retention is 0, and prevent late requests from undoing cache clearing. Retry timed-out shared synthesis with a fresh request.
- Feat(settings): Include online speech buffering preferences in existing settings export/import and optional provider-settings sync; accept old exports with safe defaults.

### 简体中文

- Fix(sync): 正确识别 S3 目录占位对象，不将其作为子文件，修复同步时将有内容的目录误判为不存在的问题。
- Fix(sync): 雨云 ROS 改为请求原始列举名称，正确保留空格、加号及 Unicode 对象名；其他 S3 服务仍使用原 URL 编码流程，WebDAV 行为不变。
- Feat(history): “统计”改为“阅读历史”并更换图标，点击书名或封面可打开仍在书库中的书籍；已删除书籍给出明确提示，保留阅读记录。
- Feat(history): 增加可自由排列的“最近阅读”“本周阅读回顾”“阅读日均时长”“笔记最多的书”卡片，显示阅读日期、进度、活跃天数及笔记数量等标签。
- Fix(l10n): 书架“已索引”标签随界面语言显示，不再在英文界面固定显示中文。
- Feat(reader): 中文字体旁增加“原文／简体／繁体”快捷切换，沿用已有阅读转换设置，不改写书籍源文件。
- Feat(android): 开书时由书架缩略图放大，再沿左侧书脊向外翻开，返回时反向收起；正文视图不参与封面变形并立即初始化。E-Ink 和关闭动画时仍无过渡动画。
- Perf(android): 减少阅读视图与 AI 流式输出、布局之间的重复负担，保留输入草稿与焦点，避免键盘重复避让，长回答中保留手动滚动。不同设备效果有差异，不承诺始终无掉帧。
- Fix(tts): 系统 TTS 原生报错或启动超时时及时结束等待，保留当前句供重试；已经开始的长段朗读不受启动超时限制。
- Fix(tts): 增加正文获取、引擎及音频焦点启动延迟和失败诊断，不记录书籍正文或凭据；安全处理朗读面板启动失败及阅读器关闭。反馈中的 iQOO 特定 Wi-Fi 故障尚未在原设备确认根因。
- Feat(tts): 增加在线朗读缓冲量、合成字数、并发数、段落停顿、缓存保留时间及清理功能。默认额外缓冲 3 段、单次最多 240 字、并发 2、无额外停顿、保留 10 分钟；系统 TTS 仍由设备引擎管理。
- Fix(tts): 可复用音频缓存限制为 32 MiB，支持空闲过期、保留时间为 0 时停止清理，清理前发出的请求不会回填旧缓存；共享合成请求超时后可重新发起请求。
- Feat(settings): 在线朗读缓冲参数纳入已有设置导入导出及可选的服务配置同步，兼容缺少新字段的旧配置。

## 1.2.2

### English

- Import multiple books and folders, including desktop folder drag-and-drop; preserve source files.
- Improve OCR/reflow word expansion and selection menus; retain manual selection handles.
- Disable visual animations in E-Ink mode; add format/scanned badges and translucent navigation with bottom clearance.
- Add independent WebDAV and S3-compatible object-storage settings, retaining existing WebDAV configuration.
- Fix footnotes inside highlights/underlines and make folder overflow buttons consistent with book covers.
- Reduce Android opening/AI keyboard layout contention; actual frame-rate gains await device measurement.
- Include an unsigned native HarmonyOS ARM64 HAP requiring local signing; not yet device-validated.
- Add Telegram channel/discussion links and a copyable QQ group number without a QR code.

### 简体中文

- 支持多书籍、文件夹导入和桌面文件夹拖入，保留原始文件。
- 改善 OCR／重排阅读的按词扩选及划词菜单，保留手动调整手柄。
- E-Ink 模式关闭视觉动画；增加格式／扫描版标签及底部避让的半透明导航。
- 增加独立的 WebDAV 与 S3 兼容对象存储设置，保留已有 WebDAV 配置。
- 修复高亮、划线内脚注打不开的问题，统一文件夹与书籍更多按钮样式。
- 减少安卓开书及 AI 键盘布局的重复负担，实际帧率提升待实机测量。
- 提供原生鸿蒙 ARM64 未签名 HAP，需本地签名安装，尚未实机验证。
- 增加 Telegram 频道／群组，QQ群仅显示可复制群号，不再显示二维码。

## 1.2.1

### English

- Repair converted TXT / Markdown checksums without changing book identities; improve new-device WebDAV synchronization and legacy database compatibility.
- Recognize Jianguoyun, coalesce automatic sync, persist rolling request budgets and server cooldowns, and reduce duplicate listing/authentication/maintenance requests while retaining conflict and integrity checks.
- Improve PDF/scanned-page rendering, tap-to-turn and paper whitening; default selection AI to context with a selected-text-only option.
- Add the QQ community number and original invitation code to About and feedback.

### 简体中文

- 修复 TXT／Markdown 转换后校验不一致，保留书籍身份；改善新设备 WebDAV 同步及旧数据库兼容。
- 自动识别坚果云，合并自动同步，持久化访问预算及冷却，减少重复扫描、认证和维护请求，保留防冲突及完整性校验。
- 优化 PDF／扫描版渲染、点击翻页和纸张增白；划词 AI 默认结合上下文，保留仅选中文字选项。
- 关于及反馈界面增加 QQ 群号和原始入群二维码。

## 1.2.0

### English

- Read PDFs and scanned image books with dedicated crop, panel order, zoom, rotation and continuous-scroll controls, while ordinary text books retain their reading menus.
- Detect image books during import across EPUB, MOBI, AZW3 and FB2; fix fixed-size comic pages and legacy MOBI image record references, with a manual bookshelf override.
- Apply per-page automatic content cropping and image enhancements, including conservative scanned watermark fading; fit original and cropped pages to the window.
- Download lightweight OCR models on demand, with V4 recommended, selectable sources and local deletion; reflow page text directly in the reader or extract a selected region into AI chat.
- Add E-Ink-only refresh controls, improve battery alignment and simulated-bold controls, and add a Classical Chinese translation selection template.
- Search online from an AI Knowledge answer, stop queued vector indexing, and improve narration continuity and web translation/search popup layout and zoom.
- Simplify macOS installers to the app and Applications shortcut; publish eight platform packages without Android x64.

### 简体中文

- PDF 与扫描图片书使用专用裁边、分格、缩放、旋转及卷轴阅读菜单，普通文字书保留原阅读界面。
- EPUB、MOBI、AZW3、FB2 在导入时识别图片书，修复固定尺寸漫画和旧式 MOBI 图片编号漏识别，并支持书架手动切换。
- 按页自动识别内容边界裁边，提供图像增强与扫描水印减淡，原图和裁图随窗口与设置自动适配。
- 轻量 OCR 模型按需下载，推荐 V4，支持来源选择与本地删除；整页文字直接接入阅读区重排，区域提取结果可填入 AI 对话。
- 增加仅在 E-Ink 模式显示的刷新工具，改善页眉电量对齐和模拟加粗按钮，新增文言文翻译划词模板。
- AI 知识回答支持按钮联网补查，支持停止队列向量化，改善朗读连续性及网页翻译、搜索弹窗排版与缩放。
- Mac 安装盘仅展示应用与 Applications 快捷入口，全平台提供八个安装包，不再发布安卓 x64。

## 1.1.12-preview.4

- Add original-page reading for PDFs and image-based EPUBs, with crop, panel order, zoom, rotation and continuous scrolling.
- Add automatic edge cropping and image enhancements; save reading layout and view position per book.
- Classify EPUBs during import only; ordinary books retain their Preview 3 reading menus and settings.
- Add a Search online action before Regenerate and Copy in AI Knowledge replies, continuing the same conversation without clearing an unsent draft.

- 新增 PDF 和图片 EPUB 原版阅读，支持裁边、分格顺序、缩放、旋转和连续卷轴阅读。
- 新增自动裁边和图像增强，按书保存版式与视口位置。
- EPUB 类型仅在导入时判别，普通书籍保持 Preview 3 阅读菜单与设置。
- AI 知识回答末尾增加联网搜索按钮，位于重新生成和复制之前，沿用当前对话并保留未发送草稿。

## 1.1.11

- Automatically expand only the initial Android long-press selection; show draggable handles immediately and preserve subsequent manual range adjustments.
- Fix missing final AI answer text and blank answers when reopening conversation history.
- Continue current and restored reader conversations when manually sending follow-up questions; keep new skill and selection tasks independent.
- Move history to a clock icon beside the options menu and prevent narrow-screen history entries from overflowing.

- 安卓仅在首次长按时自动扩展词语或段落，直接显示拖动手柄，后续手动框选不再强制匹配。
- 修复 AI 回答末尾丢字、历史记录重新打开后回答空白的问题。
- 阅读 AI 的当前对话和历史对话支持手动连续追问，新的技能及划词任务仍保持独立对话。
- 历史入口改为更多选项左侧的时钟图标，修复窄屏历史条目布局溢出。

## 1.1.10

- Add a compact narration toolbar and online speech rates up to 4x, with 3x and 4x steps after 2x.
- Show reading skills by default, with built-in/custom toggles and mixed ordering; optionally fill a template into the input before sending.
- Simplify selection AI templates with selected-text/context scope and optional web search; keep AI Knowledge in the selection toolbar only.
- Fix mobile long-press word selection, including native pointer takeover and older Android WebViews; optionally select a whole paragraph without overriding manual adjustments.
- Fix a persistent blank reader when opening the contents drawer by safely handling removed widgets' focus contexts.
- Move font thickness to a 0.5–2.0 slider in 0.1 steps between font size and line spacing; fix font-weight adjustments for nested text and publisher inline styles, preserving headings, emphasis and custom CSS.
- Add an optional simulated-bold button beside font thickness; text strokes allow fixed-weight fonts to be thickened from 1.1 to 2.0, without changing the text or reading anchors.
- Preserve unchanged book vectors across upgrades and file migrations; verify and recover legacy indexes locally instead of embedding them again.
- Switch translation providers inside the translation popup, without reopening it.
- Simplify global settings migration to files/modu links, retaining credential switches and user prompt edits; clarify database ZIP backup contents and saved locations, and improve bug/feature feedback forms.

- 新增小型朗读快捷栏，在线朗读最高支持 4 倍速，2 倍后提供 3 倍与 4 倍档位。
- AI 阅读技能默认显示，内置与自定义技能均可开关、混合排序；可先填入模板，再编辑并手动发送。
- 划词 AI 提示词精简，支持仅选中文字或结合上下文，可独立勾选联网搜索；AI 知识仅保留在划词工具栏。
- 修复手机长按自动选词，兼容系统接管触摸和旧版 Android WebView；可选择整段，不覆盖用户手动调整的选区。
- 修复点击目录时因焦点回调读取已销毁控件而出现持续白屏的问题。
- 将字体粗细调节移至字体大小与行间距之间，以 0.5–2.0 显示，按 0.1 步进；修复字重被正文嵌套标签和书籍内联样式覆盖的问题，保留标题、强调文字及自定义 CSS。
- 在字体粗细旁新增“模拟加粗”按钮，默认关闭；通过描边让固定字重字体在 1.1–2.0 范围内逐档加粗，不改动文字与阅读定位。
- 修复升级或文件迁移后未变更书籍被误判为需要重新向量化的问题；旧索引经本地校验后复用，修复索引状态而不重新生成向量。
- 翻译弹窗内直接切换翻译服务提供方，无需关闭重开。
- 全局设置仅保留文件和 modu 链接迁移，保留账号接口独立开关，仅备份用户提示词改动；明确数据库 ZIP 备份内容与保存位置，完善 Bug 和功能建议提交表单。
