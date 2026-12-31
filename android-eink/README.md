# 默读墨水屏 · Android

独立安装包 `com.modu.reader.ink`，可与普通版共存，书架和设置分开保存。最低 Android 7.0（API 24），需 Android System WebView 70 或更高版本，建议使用设备可用的最新版。只生成 `armeabi-v7a` 和 `arm64-v8a` 两个包，同一台设备只需安装其中一个。

- 从书架导入 EPUB、PDF、TXT、FB2、MOBI 或 AZW3。TXT 最大 32 MiB，其他非 PDF 文件最大 256 MiB。
- 点左侧 40% 上一页，右侧 40% 下一页，中间 20% 或页脚打开菜单。脚注使用不透明白底和黑色下划线。
- EPUB 默认优先使用书内目录。缺少目录时自动识别中英文章节。阅读菜单的「目录识别」可以单独修正本书，点击分组标题会打开首个可跳转的子章节。
- 文字书可在「排版 → 简繁转换」选择原文、简体或繁体。按书保存，离线转换正文、目录和脚注，保留原文件。
- 右翻书可在阅读菜单开启「本书左侧点按翻下一页」。该设置只对当前书的左右点按生效。书签与笔记支持编辑备注和本书搜索。
- 系统朗读需要设备安装可用语音引擎和语音包。OCR 可在设置下载或离线导入 PP-OCRv4 检测和识别模型，模型不随 APK 分发。
- 支持硬件刷新的设备可手动全刷或设置间隔。无硬件接口时使用设备系统刷新。
- WebDAV 仅手动传输同一本书的专版阅读进度和标注，需已有的 HTTPS 目录。下载会在确认后替换本地数据。书籍文件请另外导入。

## 构建与检查

使用 JDK 17、Gradle 9.2.1 和 Android SDK 36。从仓库根目录执行以下命令。

```sh
gradle -p android-eink assembleDebug lintDebug
node --test test/reader_eink_edition.test.mjs
gradle -p android-eink assembleRelease
```

版本名与构建号自动读取根目录的 `pubspec.yaml`。每次正式发布都检查两个架构，按[发布规范](../docs/RELEASING.md)逐项选用适合墨水屏的功能和修复。构建复用仓库中的 Foliate 编译产物和 Android 硬件刷新代码。修改共享阅读引擎源码后，先在 `assets/foliate-js` 重新运行 webpack。输出位于 `android-eink/build/outputs/apk/`。Release 构建通过环境变量 `MODU_ANDROID_KEYSTORE`、`MODU_ANDROID_KEY_ALIAS`、`MODU_ANDROID_KEY_PASSWORD` 读取签名配置，未配置时生成未签名包。
