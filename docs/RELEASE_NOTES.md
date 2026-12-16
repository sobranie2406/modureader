# Modu 1.3.16

正式版 · Build **10207**

## 简体中文

### Feat · 新功能

- **Bangumi 书籍详情** 书籍详情可关联 Bangumi 条目，确认版本后查看评分、短评和个人收藏状态。访问令牌仅保存在本机。 感谢 [@RuizeSun](https://github.com/RuizeSun)。 [PR #127](https://github.com/sobranie2406/modureader/pull/127)
- **波浪线标注** 标注新增波浪线样式。可开启双击快速删除标注，默认关闭。 感谢 [@wuwansan319](https://github.com/wuwansan319) 的建议。 [Issue #125](https://github.com/sobranie2406/modureader/issues/125)
- **划选快捷键** 可为高亮、下划线和波浪线分别绑定快捷键，选中文字后按键即可标注。
- **阅读提醒** 阅读插件可按书设置提醒。安装「随读测验」插件后，可按阅读字数或章节出题，回顾错题。 感谢 [@wuwansan319](https://github.com/wuwansan319) 的建议。 [Issue #126](https://github.com/sobranie2406/modureader/issues/126)
- **书架筛选** 新增「搁置」和「弃读」，可与「未开始」「正在读」「已读完」组合筛选。标记只保存在本机，继续阅读时自动恢复为跟随进度。 感谢 [@1Cookie2gavh](https://github.com/1Cookie2gavh)。 [PR #128](https://github.com/sobranie2406/modureader/pull/128)

### Fix · 修复

- **应用图标** 去除 Android、iOS 和 macOS 应用图标多余的内框或底板。
- **阅读插件** 修复部分阅读插件在 Android 和鸿蒙上无法启动的问题。
- **PDF 配色** 修复连续切换 PDF 配色时页面不刷新的问题，配色面板可直接选择默读主题色。 感谢 [@gewuagewua](https://github.com/gewuagewua) 的建议。 [Issue #123](https://github.com/sobranie2406/modureader/issues/123)
- **PDF 页码** PDF 默认显示文件实际页码，保留每本书已选的页码方式，并修正分栏阅读时的进度显示。
- **安卓最近任务** 修复从桌面图标启动后，最近任务中可能多出一张空白卡片的问题。
- **TXT 导入** 导入 TXT 时优先识别文件开头的编码标记，修复部分 UTF-16 中文书籍显示乱码的问题。
- **鸿蒙 PDF** 鸿蒙打开本地 PDF 时，若分段读取失败，会改用完整文件重试一次。 感谢 [@Jasper486-Yuk1](https://github.com/Jasper486-Yuk1) 的反馈。 [Issue #124](https://github.com/sobranie2406/modureader/issues/124)
- **图片浏览** 打开大图时保留当前图片，减少加载全书图片列表时的黑闪。
- **脚注弹窗** 脚注弹窗在排版完成后显示，避免打开时先放大再缩小。

### CI · 构建与发布

- **Linux AppImage** 构建时复用上一正式版中通过校验的 WebKit，减少重复编译。

## English

### Feat · Features

- **Bangumi** Link a book to a Bangumi entry after confirming the edition. View ratings, short reviews and your collection status. Access tokens stay on this device. Thanks to [@RuizeSun](https://github.com/RuizeSun). [PR #127](https://github.com/sobranie2406/modureader/pull/127)
- **Wavy underlines** Use wavy underlines for annotations. Double-tap deletion is available as an opt-in setting. Thanks to [@wuwansan319](https://github.com/wuwansan319). [Issue #125](https://github.com/sobranie2406/modureader/issues/125)
- **Selection shortcuts** Assign separate shortcuts to highlight, underline or add a wavy underline to selected text.
- **Reading reminders** Reading plugins can schedule reminders per book. Install the optional Reading Quiz plugin to take quizzes by character count or chapter and review mistakes. Thanks to [@wuwansan319](https://github.com/wuwansan319). [Issue #126](https://github.com/sobranie2406/modureader/issues/126)
- **Bookshelf filters** Mark books as shelved or abandoned and combine either filter with Not started, Reading or Finished. Marks stay on this device and clear when you resume reading. Thanks to [@1Cookie2gavh](https://github.com/1Cookie2gavh). [PR #128](https://github.com/sobranie2406/modureader/pull/128)

### Fix · Fixes

- **App icons** Remove extra borders and backplates from app icons on Android, iOS and macOS.
- **Reading plugins** Fix startup failures affecting some reading plugins on Android and HarmonyOS.
- **PDF colors** Refresh PDF pages after consecutive color changes and offer Modu theme colors directly in the palette. Thanks to [@gewuagewua](https://github.com/gewuagewua). [Issue #123](https://github.com/sobranie2406/modureader/issues/123)
- **PDF numbering** Show physical PDF page numbers by default, preserve each book’s numbering preference and correct progress in column view.
- **Android Recents** Prevent an extra blank card from appearing in Recents after launching from the home screen.
- **TXT import** Honor the byte order mark when importing TXT files so Chinese text in UTF-16 books displays correctly.
- **HarmonyOS PDF** Retry with the full local PDF once if a range request fails on HarmonyOS. Thanks to [@Jasper486-Yuk1](https://github.com/Jasper486-Yuk1). [Issue #124](https://github.com/sobranie2406/modureader/issues/124)
- **Image viewer** Keep the current image visible while the gallery loads to reduce flicker.
- **Footnotes** Display footnotes after layout so the popup opens at its final size.

### CI · Build and release

- **Linux AppImage** Reuse the verified WebKit build from the previous stable release to reduce compilation time.

[源码 / Source](https://github.com/sobranie2406/modureader/tree/v1.3.16) · [许可 / License](https://github.com/sobranie2406/modureader/blob/v1.3.16/LICENSE) · [致谢 / Notice](https://github.com/sobranie2406/modureader/blob/v1.3.16/NOTICE)
