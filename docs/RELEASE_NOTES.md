# Modu 1.3.16

正式版 · Build **10207**

## 简体中文

### Feat · 新功能

- **Bangumi 书籍详情** 书籍详情可关联 Bangumi 条目，确认版本后查看评分、短评和个人收藏状态。访问令牌仅保存在本机。 感谢 [@RuizeSun](https://github.com/RuizeSun)。 [PR #127](https://github.com/sobranie2406/modureader/pull/127)
- **波浪线标注** 标注新增波浪线样式。可开启双击快速删除标注，默认关闭。
- **划选快捷键** 可为高亮、下划线和波浪线分别绑定快捷键，选中文字后按键即可标注。
- **阅读提醒** 阅读插件可按书设置提醒。安装「随读测验」试用插件后，可按阅读字数或章节出题，回顾错题。
- **书架筛选** 新增「搁置」和「弃读」，可与「未开始」「正在读」「已读完」组合筛选。标记只保存在本机，继续阅读时自动恢复为跟随进度。 感谢 [@1Cookie2gavh](https://github.com/1Cookie2gavh)。 [PR #128](https://github.com/sobranie2406/modureader/pull/128)

### Fix · 修复

- **应用图标** 去除 Android、iOS 和 macOS 应用图标多余的内框或底板。
- **阅读插件** 修复部分阅读插件在 Android 和鸿蒙上无法启动的问题。
- **PDF 配色** 修复连续切换 PDF 配色时页面不刷新的问题，配色面板可直接选择默读主题色。
- **PDF 页码** PDF 默认显示文件实际页码，保留每本书已选的页码方式，并修正分栏阅读时的进度显示。
- **安卓最近任务** 修复从桌面图标启动后，最近任务中可能多出一张空白卡片的问题。
- **TXT 导入** 导入 TXT 时优先识别文件开头的编码标记，修复部分 UTF-16 中文书籍显示乱码的问题。
- **鸿蒙 PDF** 鸿蒙打开本地 PDF 时，若分段读取失败，会改用完整文件重试一次。
- **图片浏览** 打开大图时保留当前图片，减少加载全书图片列表时的黑闪。
- **脚注弹窗** 脚注弹窗在排版完成后显示，避免打开时先放大再缩小。

### CI · 构建与发布

- **安卓安装包** 64 位 APK 文件名改用 arm64-v8a，32 位沿用 armeabi-v7a。1.3.14 和 1.3.15 均可识别新文件名。

### 下载

| 安卓设备 | ABI | 安装包 |
| --- | --- | --- |
| 常用 64 位 ARM | `arm64-v8a` | `Modu-1.3.16-android-arm64-v8a.apk` |
| 32 位 ARM | `armeabi-v7a` | `Modu-1.3.16-android-armeabi-v7a.apk` |

其他平台提供 iOS ARM64、macOS ARM64 / x64、Windows ARM64 / x64、Debian 13 DEB ARM64 / x64、Linux x64 AppImage 和鸿蒙 ARM64。

iOS IPA 与鸿蒙 HAP 需自行签名。macOS 使用临时签名。Windows 需要 WebView2。AppImage 的依赖和 Ubuntu 24.04 配置见安装说明。

## English

### Feat · Features

- **Bangumi** Link a book to a Bangumi entry after confirming the edition. View ratings, short reviews and your collection status. Access tokens stay on this device. Thanks to [@RuizeSun](https://github.com/RuizeSun). [PR #127](https://github.com/sobranie2406/modureader/pull/127)
- **Wavy underlines** Use wavy underlines for annotations. Double-tap deletion is available as an opt-in setting.
- **Selection shortcuts** Assign separate shortcuts to highlight, underline or add a wavy underline to selected text.
- **Reading reminders** Reading plugins can schedule reminders per book. Install the optional Reading Quiz preview to take quizzes by character count or chapter and review mistakes.
- **Bookshelf filters** Mark books as shelved or abandoned and combine either filter with Not started, Reading or Finished. Marks stay on this device and clear when you resume reading. Thanks to [@1Cookie2gavh](https://github.com/1Cookie2gavh). [PR #128](https://github.com/sobranie2406/modureader/pull/128)

### Fix · Fixes

- **App icons** Remove extra borders and backplates from app icons on Android, iOS and macOS.
- **Reading plugins** Fix startup failures affecting some reading plugins on Android and HarmonyOS.
- **PDF colors** Refresh PDF pages after consecutive color changes and offer Modu theme colors directly in the palette.
- **PDF numbering** Show physical PDF page numbers by default, preserve each book’s numbering preference and correct progress in column view.
- **Android Recents** Prevent an extra blank card from appearing in Recents after launching from the home screen.
- **TXT import** Honor the byte order mark when importing TXT files so Chinese text in UTF-16 books displays correctly.
- **HarmonyOS PDF** Retry with the full local PDF once if a range request fails on HarmonyOS.
- **Image viewer** Keep the current image visible while the gallery loads to reduce flicker.
- **Footnotes** Display footnotes after layout so the popup opens at its final size.

### CI · Build and release

- **Android installers** The 64-bit APK now uses arm64-v8a in its filename. The 32-bit APK keeps armeabi-v7a. Versions 1.3.14 and 1.3.15 recognize the new name.

### Downloads

| Android device | ABI | Installer |
| --- | --- | --- |
| Standard 64-bit ARM | `arm64-v8a` | `Modu-1.3.16-android-arm64-v8a.apk` |
| 32-bit ARM | `armeabi-v7a` | `Modu-1.3.16-android-armeabi-v7a.apk` |

Also available for iOS ARM64, macOS ARM64 / x64, Windows ARM64 / x64, Debian 13 DEB ARM64 / x64, Linux x64 AppImage, and HarmonyOS ARM64.

Sign the iOS IPA and HarmonyOS HAP before installing. macOS packages use ad-hoc signing. Windows requires WebView2. See the installation guide for AppImage dependencies and Ubuntu 24.04 setup.

[源码 / Source](https://github.com/sobranie2406/modureader/tree/v1.3.16) · [安装说明 / Installation](https://github.com/sobranie2406/modureader/blob/v1.3.16/docs/RELEASING.md) · [许可 / License](https://github.com/sobranie2406/modureader/blob/v1.3.16/LICENSE) · [致谢 / Notice](https://github.com/sobranie2406/modureader/blob/v1.3.16/NOTICE)
