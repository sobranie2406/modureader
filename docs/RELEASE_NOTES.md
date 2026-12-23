# Modu 1.3.17

正式版 · Build **10213**

## 简体中文

### Feat · 新功能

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

### Fix · 修复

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

### CI · 构建与发布

- **GitHub Actions** 将构建、测试和发布工作流中的相关操作升级到 Node.js 24 运行时，项目构建继续使用 Node.js 22。
- **Android 墨水屏专版** 提供 32 位（`armeabi-v7a`）和 64 位（`arm64-v8a`）独立安装包，可与普通版共存。支持黑白阅读、左右点按翻页、系统朗读和 OCR。需 Android 7.0 及 WebView 70 或更高版本。

## English

### Feat · Features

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

### Fix · Fixes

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

### CI · Build and Release

- **GitHub Actions** Upgrade actions used for builds, tests and releases to the Node.js 24 runtime. Project builds continue to use Node.js 22.
- **Android E-Ink edition** Available for 32-bit (`armeabi-v7a`) and 64-bit (`arm64-v8a`) devices. Installs alongside standard Modu. Includes monochrome reading, tap-to-turn pages, system speech and OCR. Requires Android 7.0+ and WebView 70+.
