# Modu 1.3.18

正式版 · Build **10214**

## 简体中文

### Feat · 新功能

- **EPUB 目录识别** 导入时根据书籍语言信息或正文判断中英文。优先使用书内目录，缺失时按章节标题生成，支持英文数字词、罗马数字和简繁中文。
- **按书修正目录** 在「书籍详情 → 目录识别」选择自动识别、仅用书内目录或按中文、英文章节重建。重新打开本书后生效。
- **书签备注与颜色** 长按 PDF 或 EPUB 书签可添加、修改备注，支持用 11 种颜色分类和筛选。感谢 @dgggh-56。[Issue #142](https://github.com/sobranie2406/modureader/issues/142)
- **搜索书签** 在本书中搜索书签文字、备注和章节。全局搜索也可单独查看书签。感谢 @dgggh-56。[Issue #142](https://github.com/sobranie2406/modureader/issues/142)
- **独立夜间配色** 夜间背景和文字颜色可单独设置或恢复默认，支持本书独立样式和定时切换，保留白天的背景图片。感谢 @115MicroRGB。[Issue #144](https://github.com/sobranie2406/modureader/issues/144)
- **从图片回到正文** 在大图中长按或右键选择「在正文中定位」。同一张图多次出现时，可回到所选的那一处。感谢 @dgggh-56。[Issue #143](https://github.com/sobranie2406/modureader/issues/143)
- **全书图片** 阅读菜单的「更多」和顶部工具栏可直接打开 EPUB、MOBI、AZW3、FB2 的全书图片，按需加载，无需先找到插图。感谢 @dgggh-56。[Issue #143](https://github.com/sobranie2406/modureader/issues/143)
- **日漫翻页方向** PDF 和扫描书单页阅读可按书设置从右向左翻页，点击、滑动和翻页动画方向保持一致。感谢 @dgggh-56。[Issue #143](https://github.com/sobranie2406/modureader/issues/143)

### Fix · 修复

- **WebDAV 同步** 连接 Koofr 等服务时，若同步前的检查因网络中断而失败，会自动重试。感谢 @dgggh-56。[Issue #141](https://github.com/sobranie2406/modureader/issues/141)
- **云端书籍下载** 区分空文件、误返回的网页和校验不一致，提示相应处理方法。感谢 @dgggh-56。[Issue #141](https://github.com/sobranie2406/modureader/issues/141)
- **EPUB 目录跳转** 保留没有链接的分组标题及子目录，修复外文章节漏识别和同一文件内多个章节的定位问题。
- **OLED 夜间背景** 未自定义夜间背景时恢复纯黑，已设置的颜色保持不变。感谢 @115MicroRGB。[Issue #144](https://github.com/sobranie2406/modureader/issues/144)

### CI · 构建与发布

- **墨水屏专版** 支持按书修正 EPUB 目录、点击分组跳到首个子章节、编辑和搜索书签与笔记，以及设置左侧点按翻下一页。WebDAV 下载中断时可重试，并提示空记录或网页响应。保留黑白显示和无动画翻页。
- **双架构发布** 每次正式发布均构建并校验 32 位和 64 位墨水屏专版，普通版更新清单与专版安装包分开。

## English

### Feat · Features

- **EPUB chapter detection** Modu checks the book’s language or samples its text on import. If the built-in contents are missing, it recognizes English number words, Roman numerals and Chinese headings in either script.
- **Per-book contents** In book details, choose automatic detection, the original contents only, or a rebuild from Chinese or English headings. Reopen the book to apply.
- **Bookmark notes and colors** Long-press a PDF or EPUB bookmark to add or edit a note. Organize and filter bookmarks using 11 colors. Thanks to @dgggh-56. [Issue #142](https://github.com/sobranie2406/modureader/issues/142)
- **Bookmark search** Search bookmarked text, notes and chapters within a book, or filter global results to bookmarks. Thanks to @dgggh-56. [Issue #142](https://github.com/sobranie2406/modureader/issues/142)
- **Night colors** Set or reset night text and background colors independently. Per-book styles and scheduled switching preserve the daytime background image. Thanks to @115MicroRGB. [Issue #144](https://github.com/sobranie2406/modureader/issues/144)
- **Locate an image in the text** Long-press or right-click an image in the viewer to jump to the selected occurrence, even if the book uses it several times. Thanks to @dgggh-56. [Issue #143](https://github.com/sobranie2406/modureader/issues/143)
- **Book image gallery** Open the gallery from More or the reading toolbar in EPUB, MOBI, AZW3 and FB2 books. Images load on demand. Thanks to @dgggh-56. [Issue #143](https://github.com/sobranie2406/modureader/issues/143)
- **Right-to-left page turns** Choose right-to-left reading per book for single-page PDFs and scans. Taps, swipes and slide animations follow the same direction. Thanks to @dgggh-56. [Issue #143](https://github.com/sobranie2406/modureader/issues/143)

### Fix · Fixes

- **WebDAV sync** Interrupted preflight checks now retry automatically on services such as Koofr. Thanks to @dgggh-56. [Issue #141](https://github.com/sobranie2406/modureader/issues/141)
- **Cloud downloads** Separate messages explain how to handle empty files, unexpected web pages and checksum mismatches. Thanks to @dgggh-56. [Issue #141](https://github.com/sobranie2406/modureader/issues/141)
- **EPUB navigation** Preserve unlinked group headings and their children. Fix missing foreign-language headings and navigation to chapters within the same file.
- **OLED night background** Restore the pure black default while keeping custom night colors. Thanks to @115MicroRGB. [Issue #144](https://github.com/sobranie2406/modureader/issues/144)

### CI · Build and Release

- **E-Ink edition** Override EPUB contents per book, open the first chapter in a group, edit and search bookmark notes, and set left taps to advance. Interrupted WebDAV reads can retry, with clearer errors for empty records or web pages. Turns remain monochrome and animation-free.
- **Both E-Ink builds** Every stable release builds and verifies both 32-bit and 64-bit E-Ink APKs. Standard app updates exclude both packages.
