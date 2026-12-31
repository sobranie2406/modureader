# Building, releasing and installing Modu

Single-edition guide in English. Prepared for stable **1.3.10+10182**, 2026-11-18.

Modu is an independently modified derivative of Anx Reader (MIT) and ReadAny (GPL-3.0-or-later). Packages retain licenses; each release links its corresponding source, NOTICE and attribution. No separate notices ZIP is distributed.

See [Development and release checks](development/build-and-release.md) for the current build graph, SDK verification and retry rules.

## Build toolchain

Use the SDK pinned in [.github/flutter-version](../.github/flutter-version): Flutter 3.47.2 for 1.3.10. Run flutter pub get, flutter gen-l10n and build_runner before building. CI uses native platform runners. Windows ARM64 applies scripts/release/windows-arm64-sdk.mjs to accommodate host identification in the CI SDK, then verifies output PE architecture.

Current Android builds use Gradle 9.2.1 (checksum-pinned), AGP 9.0.1 and Kotlin 2.3.20 with `android.builtInKotlin=true`. Gradle 9.2.x's embedded Kotlin 2.2.20 matches the pinned Flutter 3.47.2 build plugin; see the [Gradle compatibility matrix](https://docs.gradle.org/current/userguide/compatibility.html). Keep `android.newDsl=false` while Flutter still uses legacy Android extension APIs ([AGP opt-out](https://developer.android.com/build/releases/agp-9-0-0-release-notes)). The minimum Android version remains API 26.

Library modules with an older compile SDK are raised to API 36 at DSL finalization, without changing their minimum or target SDK. AGP 9 validates library-to-library AAR requirements too; for example, `audio_service`'s old API 33 setting cannot consume its API 34+ dependencies.

`android/modu_builtin_kotlin.gradle` migrates the 14 pinned legacy plugin build scripts into build-only overlays under `build/plugin-gradle/`, following the [Flutter plugin migration](https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-plugin-authors). It removes explicit KGP application/classpath and uses `kotlin.compilerOptions`, preserving each plugin's Java/Kotlin target, runtime sources, dependencies and resources. Neither Pub cache nor other platforms' builds are edited. The normalized source SHA-256 pins in `android/modu_builtin_kotlin.json` fail closed on upstream build-script changes: review the migration when upgrading a plugin, then update/remove its pin. Java/Kotlin target validation is enabled, not suppressed.

The same overlay also migrates deprecated Groovy property assignment syntax, with additional non-Kotlin build scripts pinned in `android/modu_gradle_syntax.json`. Jetifier is disabled: the current dependency graph passes AAR metadata checks without it. `sqflite_android` 2.4.2+2 provides Android 16 Locale/thread API guards; `sqflite_common` is pinned to 2.5.6, before later transaction behavior changes. Database schemas and sync protocols are unchanged.

CI pins command-line tools 16.0 (12266719) and points `cmdline-tools/latest` to the selected installation, preserving the runner's previous directory. The emulator action prepends this path and would otherwise use its outdated XML parser despite a newer tool on PATH.

Validation (2026-10-11): the ARM64 preview.2 APK passed release-signature, native JNI retention and 16 KB ELF/ZIP alignment checks. Full Flutter regression passed 2528 tests with 13 skipped; 60 focused JavaScript tests also passed. Gradle configuration, database-plugin Java compilation and AAR metadata checks pass without the reported Java/Groovy deprecations. Flutter still requires `android.newDsl=false`; its AGP deprecation warning remains visible. SDK parser selection has regression tests; full stable packages must pass the cloud release gates before publishing. These checks do not replace device acceptance.

Build 10107 adds isolated AI menus/history and prevents AI Knowledge follow-ups from invoking book tools. Local regression passed 2,538 Flutter tests (13 skipped), 487 JavaScript tests, and 186 Python checks (15 skipped); the latest focused AI/history/storage checks also passed. Cloud package gates and device acceptance remain separate checks.

Build 10108 adds chapter-document validation and failed-resource invalidation for retry, preserving the outgoing page and reading position. All 585 JavaScript tests pass, including controlled null-document recovery and shared-resource retention. The reader bundle compiles with three existing top-level-await/legacy-target warnings. Xiaomi device revalidation remains pending; these local checks do not replace the full cloud release gates.

Development analysis now uses a vendored Riverpod native analyzer plugin in an isolated tool dependency graph compatible with the pinned Flutter/Dart SDK. The app retains Riverpod 2 runtime dependencies; do not run the removed custom_lint entry. Use `flutter analyze --no-pub` / `dart analyze` and see [local toolchain](development/local-toolchain.md). CI retains analyzer and test gates. Historical build counts above describe 1.2.6, not current release acceptance.

Native library extraction remains enabled through `packagingOptions.jniLibs.useLegacyPackaging=true`. Do not restore the old explicit `android:extractNativeLibs` manifest attribute: AGP 9 rejects that configuration at packaging time. Native JNI and 16 KB alignment verification still apply.

Use `node scripts/build_android.mjs` for local and CI APK builds. It defaults to release ARM64. Use `--target-platform=android-arm` for the 32-bit APK or `--target-platform=android-arm,android-arm64` for both. It accepts Flutter options such as `--build-name=1.2.6-preview.1 --build-number=10103`. It uses existing `android/key.properties`, signing environment variables, or the local ignored `.release-secrets` identity, without printing credentials. It never generates a new signing key.

Do not use `--no-pub` for this build entry. Flutter tests can leave dev plugins in `GeneratedPluginRegistrant.java`; a release build must regenerate the registry with release dependencies. The wrapper rejects `--no-pub` rather than removing `integration_test` from development dependencies, editing generated Java, or suppressing compiler errors. Direct Gradle instrumentation tasks must follow a successful Flutter release build as in CI.

The tokenizer retains its original Rust implementation in third_party/hf_tokenizers. Mobile targets cross-compile with the corresponding Rust target and Flutter NDK / Apple SDK; do not substitute a fake tokenizer.

Android Rust links with 16 KB maximum/common page alignment. Packaging checks native ELF class, architecture, LOAD segments and APK ZIP alignment. ARM64 requires 16 KB alignment. ARMv7 requires 4 KB alignment. macOS/iOS builds append --build-name using the output of scripts/release/verify_mobile.py --apple-build-name, converting a prerelease marketing version such as 0.1.0-beta.1 to a valid 0.1.0. The build number still comes from pubspec's + suffix; packaging verifies it. Filenames/releases retain preview identifiers. These packaging corrections originally entered build 6326; old build 6325 caches do not contain them.

Windows packaging copies architecture-matched app-local VC++ CRT DLLs from the current Visual Studio Redist directory, verifies architecture and records versions/hashes in WINDOWS-RUNTIME.txt. Do not download DLLs from unofficial sites or install them into system directories. Missing redistributables fail packaging. Microsoft's redistribution terms apply separately from the app's GPL source.

Embedding and OCR weights are **not bundled**. Packages contain pinned metadata and SHA-256 manifests; users download models on demand. Existing verified local models can be reused. CI obtains isolated inference fixtures with scripts/release/bundle_models.py, without --install-assets. Production package checks reject bundled embedding weights. Android fixtures belong only in test APKs; desktop tests download from a local test server before offline inference. See [model mirrors](MODEL_MIRROR.md), [UPSTREAM](../UPSTREAM.md) and LICENSES for source and license details.

Linux DEB packages target Debian 13 (trixie). The x64 AppImage is built on Ubuntu 24.04 with a bundled WPE WebKit runtime and uses the system GTK3 and graphics drivers. Windows needs Microsoft Edge WebView2 Runtime.

### Apple library sync in iCloud

For App Store or TestFlight builds, select the same Apple Developer team for the iOS and macOS Runner targets. In Certificates, Identifiers & Profiles, associate both app identifiers with the CloudKit container `iCloud.com.modu.reader` and regenerate their provisioning profiles. Xcode selects the CloudKit entitlements when a development team is set. Builds without a team keep their existing signing entitlements. Set `MODU_ICLOUD=NO` to explicitly build without CloudKit.

In the private database, the custom `ModuLibrary` zone uses record type `ModuLibraryItem`. Its fields are `filePath` (String), `directory` and `byteCount` (Int64), and `parts` (List of Asset). The client lists metadata using zone change tokens. Keep the earlier `ModuReadingHistory.history` Asset for migration. Deploy the schema to Production before testing with TestFlight. On two devices using the same iCloud account, sync a book with notes and reading time, then download and open it on the second device. Verify the cover, notes and progress. Test a large PDF and concurrent progress edits. With **Reading data sync** selected under **Sync scope**, import identical files under different names on the two devices and verify the progress and notes match. A different file with the same title must keep its own history. Check a mix of enabled and disabled devices. Across iCloud, WebDAV and S3, reading-only devices publish content-addressed reading records under `modu/reading-v1/<md5>/`. This works without conditional writes. Full-sync devices continue using their regular checkpoint or record log. With **Lightweight sync** selected on both devices, verify that only progress and bookmarks sync under `modu/progress-v1/<md5>/`. Check that switching services restores each saved scope. Verify the independent WebDAV remote library can still browse and download while iCloud is selected. [Apple CloudKit setup](https://developer.apple.com/documentation/cloudkit/enabling-cloudkit-in-your-app)

## Installation

| Platform | Installation and requirements |
| --- | --- |
| macOS | Open the processor-matched DMG and drag Modu.app to Applications. ARM64 is Apple Silicon; x64 is Intel. |
| Windows | Run the matching -setup.exe. Installation defaults to the current user with an optional desktop shortcut; uninstall through installed apps. VC++ CRT is included; WebView2 is required and not automatically downloaded. |
| Linux | On Debian 13, run sudo apt install ./Modu-VERSION-linux-ARCH.deb. Start from the app menu or modureader command. sudo apt remove modureader does not actively clear the personal library. x64 corresponds to amd64; ARM64 to arm64. |
| Android | Install the APK for your device. Choose ARMv7 (`armeabi-v7a`) for 32-bit ARM or ARM64 (`arm64-v8a`) for 64-bit ARM. Both require Android 8.0 or later and use the same project signing key. |
| iOS | The ARM64 IPA requires iOS 16+ and your own valid signing for the app and Share Extension. It cannot be installed directly without signing. |
| HarmonyOS | Native ARM64 HAP, unsigned. Sign locally with a valid HarmonyOS certificate/profile and install using the official tools. Android signing is not interchangeable. |

<a id="arch-linux-x64-appimage"></a>
<a id="linux-x64-appimage"></a>

### Linux x64 AppImage

Ubuntu 24.04, Ubuntu 26.04, and Arch Linux use the same x64 AppImage starting with 1.3.12.

#### Ubuntu 24.04 and 26.04

```sh
sudo apt update
sudo apt install bubblewrap xdg-dbus-proxy libgtk-3-0t64 libepoxy0 libsecret-1-0 \
  libsqlite3-0 libasound2t64 libpulse0 libwayland-server0 libgles2 libsoup-3.0-0 \
  libavif16 libenchant-2-2 libwoff1 libharfbuzz-icu0 libgcrypt20 \
  libtasn1-6 libjpeg-turbo8 libpng16-16t64 liblcms2-2 libwebp7 libwebpdemux2 \
  libopenjp2-7 libseccomp2 libgstreamer-plugins-bad1.0-0 \
  gstreamer1.0-plugins-base gstreamer1.0-plugins-good
```

#### Ubuntu 24.04 only · 启用官方 Bubblewrap 配置

在第一次打开默读前执行一次。配置保存在 `/etc/apparmor.d`，重启后仍会加载。已有同名配置会保留。 [Ubuntu 软件包](https://packages.ubuntu.com/noble-updates/all/apparmor-profiles/filelist) · [AppArmor 文档](https://ubuntu.com/server/docs/how-to/security/apparmor/)

Run these commands once before opening Modu. The profile stays in `/etc/apparmor.d` and loads at boot. An existing file with the same name is preserved.

```sh
sudo apt install apparmor-profiles
sudo cp -n /usr/share/apparmor/extra-profiles/bwrap-userns-restrict \
  /etc/apparmor.d/bwrap-userns-restrict
sudo apparmor_parser --skip-read-cache --replace /etc/apparmor.d/bwrap-userns-restrict
```

#### Arch Linux

```sh
sudo pacman -Syu --needed bubblewrap xdg-dbus-proxy gtk3 libatomic libepoxy libsecret sqlite \
  libsoup3 libavif enchant woff2 harfbuzz-icu libgcrypt libtasn1 \
  libjpeg-turbo libpng lcms2 libwebp openjpeg2 libseccomp gst-plugins-bad-libs \
  gstreamer gst-plugins-base gst-plugins-good libpulse alsa-lib libglvnd
```

The 1.3.12 AppImage also requires `libmanette-0.2-0` on Ubuntu or `libmanette` on Arch Linux.

#### Start Modu

```sh
chmod +x Modu-VERSION-linux-x64.AppImage
./Modu-VERSION-linux-x64.AppImage
```

On systems without FUSE, run `APPIMAGE_EXTRACT_AND_RUN=1 ./Modu-VERSION-linux-x64.AppImage`. When updating, quit Modu and replace the previous AppImage with the new one. The app retains its library in the user's data directory.

Mac disk images expose **only Modu.app and the Applications shortcut**. Attribution and licenses remain inside Contents/Resources/Distribution; packaging re-signs and verifies the app afterward. Other installers likewise keep necessary documents inside app resources/install directories rather than placing separate documentation packages in the release.

Check and download share one update-source selector, initially GitHub. A check falling back to Gitee switches the whole workflow. Check again after manual changes; do not switch sources during downloading. macOS downloads go to the default browser, not the app's sandbox cache; the app cannot report browser completion or hash verification. Other platforms retain in-app downloads and verification.

If an older in-app macOS update reports that Modu cannot open and system logs indicate creation without user consent, download the official DMG again through a browser and replace the app. Do not reuse the old in-app cache, clear the library, disable system protection or strip quarantine in update code. This workaround is not Developer ID signing or notarization.

## Package layout and signatures

### Windows unattended installation and capture troubleshooting

Modu release installers use Inno Setup, not NSIS. Use `/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-`, not `/S`. The current release generator rejects the exact `/S` or `/s` option during initialization (exit code 1) and writes the correct command to the setup log. This change does not apply retroactively to downloaded older installers or installers from the retired standalone packaging path. Older installers can fall back to a wizard and wait for input. Unknown options other than `/S` retain Inno Setup's behavior.

In PowerShell, replace `VERSION` and choose the correct architecture, then wait for the installer and check both its exit status and output:

```powershell
$installer = (Resolve-Path '.\Modu-VERSION-windows-x64-setup.exe').Path
$installDir = Join-Path $env:LOCALAPPDATA 'Programs\Modu'
$setupLog = Join-Path $env:TEMP 'modu-install.log'
$arguments = @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/SP-',
    ('/DIR="{0}"' -f $installDir), ('/LOG="{0}"' -f $setupLog))
$process = Start-Process -FilePath $installer -ArgumentList $arguments -Wait -PassThru
if ($process.ExitCode -ne 0) { throw "Installation failed ($($process.ExitCode)); see $setupLog" }
if (!(Test-Path (Join-Path $installDir 'modu.exe'))) { throw "Missing installed executable; see $setupLog" }
```

Inspect the installed application's version as well when updating an existing installation; an old executable's presence alone does not prove an update succeeded. Setup logs are also enabled by default under `%TEMP%` with a `Setup Log ...` filename. For Git Bash, prefix the command with `MSYSNOPATHCONV=1` so MSYS does not rewrite the slash-prefixed options. See the official [command-line options](https://jrsoftware.org/ishelp/topic_setupcmdline.htm) and [exit codes](https://jrsoftware.org/ishelp/topic_setupexitcodes.htm).

A white/black image returned by `PrintWindow` or `BitBlt` is not sufficient evidence that the visible app failed to render. First inspect the on-screen window; try Windows Snipping Tool (`Win+Shift+S`) or a capture tool using Windows.Graphics.Capture. If the visible Modu window itself is blank, record the Modu, Windows and WebView2 versions and export logs for investigation. Do not disable system protection or change rendering backends solely to accommodate a capture API. The existing Windows CI launch/close check verifies that a window becomes visible; it does not validate its pixels or reading behavior.

### Packaging details

Native installers are generated by scripts/release/native_installers.py. Windows uses pinned, SHA-256-verified Inno Setup 6.7.3; the installer engine architecture and packaged app architecture are distinct. Linux uses dpkg-deb and desktop-file-validate. macOS uses hdiutil and read-only mounts to verify signatures, architecture and layout.

From 1.3.17, full releases contain **thirteen installers**. Starting with 1.3.18, every Android release job builds both standalone E-Ink APKs (`armeabi-v7a` and `arm64-v8a`) with the same version, build number and signing certificate as the standard app. Verify both APKs and mirror them, keeping the separate package ID out of standard updates.

For each release, review the changes since the previous tag against the actual E-Ink reader and its shared engine. Port only applicable features and fixes. Check black-on-white rendering, tap-only turns, system narration, OCR and Android 7 compatibility. Leave out themes, plugins, transparency and animations. Run the reader regression tests and Android lint. Describe the selected changes in the bilingual CI section of the release notes.

The eleven standard packages have been included since 1.3.14. They include Android ARMv7 and ARM64, iOS ARM64, ARM64/x64 for macOS, Windows and Linux DEB, Linux x64 AppImage, and the unsigned HarmonyOS ARM64 HAP. The 32-bit APK ends in `-android-armeabi-v7a.apk`. From 1.3.16 the 64-bit APK ends in `-android-arm64-v8a.apk`. Versions 1.3.14 and 1.3.15 already recognize this name as well as the older `-android-arm64.apk`. Android x64 is an internal emulator target only. Starting with 1.3.12, attach installers only to GitHub and Gitee releases. CI still verifies each installer against its SHA-256 file, and the update manifest uses GitHub’s installer digest.

Linux x64 uses separate Debian and Ubuntu build environments. The Ubuntu 24.04 build creates one AppImage with a pinned WPE WebKit bundle, `mksquashfs`, and the hash-pinned AppImage Type 2 runtime. The release gate opens an EPUB and a PDF using the same verified AppImage on Ubuntu 24.04, Ubuntu 26.04, and Arch. Ubuntu 24.04 uses Canonical’s packaged Bubblewrap profile. Both Ubuntu tests keep AppArmor and its global user namespace restrictions enabled.

- Android uses a dedicated project key, never committed to Git. CI secrets are ANDROID_KEYSTORE_BASE64, ANDROID_KEYSTORE_PASSWORD and ANDROID_KEY_ALIAS. Gradle's local key.properties supports storeFile/storePassword/keyAlias/keyPassword. Rebuilds and updates retain the same key.
- macOS packages use ad-hoc signing, without Apple Developer ID notarization. Do not disable system-wide security; inspect source and build/sign locally if preferred.
- Windows installers/apps have no commercial Authenticode signature. Verify the source and SHA-256.
- iOS releases have no distribution signature and no App Store/TestFlight distribution. Sign the app and Share Extension with your own valid account/profiles. There is no x64 iPhone package.

Linux builds use ONNX Runtime 1.22.0 from Microsoft's official NuGet package, with pinned package and architecture-specific library hashes. CMake installs the real shared library and relative SONAME links; packaging verifies and reuses that payload without another download. patchelf keeps library lookup relative to installation paths, with provenance in LINUX-RUNTIME.txt and licenses retained. Historical repackaging can restore the same library from a hash-checked upstream archive or PhotoPrism mirror; it does not rebuild app code.

## Documentation conventions

- README.md is the default Chinese homepage; README_EN.md is the complete English homepage. README_zh.md retains a compatibility link to the Chinese homepage. Describe current features, entry points, screenshots and installation without accumulating per-preview change sections.
- SETTINGS, PRIVACY, CONTRIBUTING and SECURITY have English defaults and separate _zh editions, with reciprocal language links. Other current guides use English when maintained as a single edition.
- [Documentation index](README.md) distinguishes current guides from historical releases/test evidence. Historical versions, test counts and limits remain historical; third-party originals and licenses are preserved.
- Update both homepages and paired user documents when functionality changes. User guide screenshots show actual layout; pair phone settings with Mac results and separate English/Chinese content.
- docs/RELEASE_NOTES.md prepares the current release description. Published changes must also update the corresponding release, not overwrite an older release with a new version's text.
- Public release notes do not list pending physical-device validation. Keep detailed test coverage in dated testing reports, and retain known compatibility limits and installation requirements without claiming unverified fixes.
- Starting with **1.3.14**, put **Simplified Chinese first and English second** in separate sections for stable and preview releases on GitHub and Gitee and in the bundled changelog. Preserve the original order for published versions, along with installation warnings, checksums and source links.
- For newly written release notes and changelog entries, use one concise change per Markdown bullet in the form `- Type(scope): Description`, following the supplied ANX-style example. Use `Feat` for features, `Fix` for fixes, `Perf` for performance, `Ci` for build/release automation, `Docs` for documentation and `Chore` for maintenance. Omit `(scope)` only for genuinely project-wide changes. Use stable module names such as `reader`, `tts`, `sync`, `bookshelf`, `ai`, `appearance`, `android` and `l10n`.
- Keep the same item order, type and scope in the English and Chinese sections. Describe actual Modu changes in the release's source range; do not copy another project's feature claims, issue numbers or credits. Add linked Issue/PR references and contributor thanks only when verified and relevant. Keep limitations and validation status accurate; installation/signing requirements and source links remain separate from the change bullets. Do not rewrite published historical releases merely to apply this style.

Example of the change-list format (not a published release):

```markdown
## 简体中文

- Feat(tts): 新增在线朗读缓冲量、合成字数、并发数、段落停顿、缓存保留及清理设置，系统 TTS 保持原逻辑。
- Fix(tts): 修复共享缓存请求超时后无法重新发起语音合成的问题。

## English

- Feat(tts): Add configurable online speech lookahead, synthesis size and concurrency, paragraph pauses, cache retention and cache clearing; keep system TTS unchanged.
- Fix(tts): Allow a fresh synthesis request after a shared cached request times out.
```

## Development branches

After a stable release, keep `main` at the released source and put subsequent changes on `release/<next-version>` (for example, `release/1.3.10` after 1.3.9). Create that branch from the published commit, or continue its existing history. Push completed, checked changes there. Merge into `main` only when the user requests the next stable release. Never force-overwrite either branch.

Internal Dart package renames are maintenance details and must not appear in public release notes or changelogs.

## Release procedure

A stable-release request includes **GitHub and Gitee publication by default**. Gitee is not an optional follow-up and must not be silently skipped. If access, permissions, capacity or verification prevent completion, report the remaining mirror work explicitly; GitHub publication alone is not full release completion.

1. Update pubspec.yaml and release notes; run relevant security checks and regression tests. Distinguish builds, automated checks and device validation.
2. Run Modu Packages with selected targets and the intended release tag, or push an authorized version tag. CI builds platform assets in parallel; create the source tag/release only after verification. Never retarget an existing tag to different source.
3. Failed targets must not produce apparently successful assets. Fix and rebuild them; a release asset proves production, not full device acceptance.
4. Retain LICENSE/NOTICE inside packages and SOURCE.txt inside desktop installations. Publish the exact tagged source and the verified installers. Prerelease tags create prereleases. A full stable release must verify all thirteen packages. Scoped previews publish the requested targets. The Harmony reusable workflow builds the same commit and checks native assets and build identity.
5. Do not run upstream store publishing or signing-service workflows. Modu uses its own Telegram release notifier described below.
6. Mirror the identical original packages following [UPDATE_MIRROR.md](UPDATE_MIRROR.md). On Gitee, confirm deletion authority and that GitHub retains the old release, then delete only the old app release/assets before uploading the new release. Verify every hash before updating the manifest. Retain local packages for retries; do not publish an unverified manifest. Do not delete model mirrors, source, tags or branches. GitHub retains release history from 1.1.0 onward.

For slow runs, follow [Release timing and optimization](development/build-and-release.md#release-timing-and-optimization). Measure the time to publication and retain all platform checks when changing job dependencies.

### Completion checklist

- [ ] GitHub has the exact source tag, bilingual notes with Simplified Chinese first, and all thirteen verified installers.
- [ ] Gitee has the same version, notes and byte-identical installers. Verify public downloads, sizes and hashes following [UPDATE_MIRROR.md](UPDATE_MIRROR.md).
- [ ] After asset verification, the Gitee `master` branch's `updates/latest.json` lists the new version and ten in-app update packages. HarmonyOS remains a manual download.
- [ ] Telegram and QQ jobs are checked separately. Failed or uncertain sends are investigated before retrying; build success is not delivery confirmation. See [QQ release announcements](../scripts/community/README.md).
- [ ] The handoff reports GitHub, Gitee/manifest and both notification results, including any blockers. Do not describe a GitHub-only publication as the completed two-site release.

## Telegram release announcements

The dedicated ModuReader bot posts to channel `-1004343451406`. Give it only the channel permission to post messages, and store its BotFather token as the repository Actions secret `TELEGRAM_BOT_TOKEN`. Never commit the token or put it in release notes.

`.github/workflows/telegram-release.yml` announces published stable and prerelease versions. It preserves the complete bilingual release body in its published order and includes the exact Release/download link. Long notes are split into numbered messages without dropping content. Drafts are rejected. The workflow has read-only repository permissions and uses only Python's standard library plus the official Telegram Bot API.

`Modu Packages` calls this reusable workflow after the release job succeeds: releases created by `GITHUB_TOKEN` do not trigger another `release` workflow. Releases published manually trigger it through `release: published`. Failed builds, ordinary commits and unpublished drafts send nothing. The notification is a separate job; it cannot prevent an already published release from existing.

For the initial announcement or recovery, run **Modu Telegram Release** with a published `release_tag` (or `latest` for the latest stable version). Manual runs and reruns send a new announcement, so check the channel before retrying a timeout or rerunning an already successful job. Automatic retries occur only after an explicit Telegram rate-limit rejection. Editing release notes alone does not send a second post.

Current automation is .github/workflows/build.yaml, pr-check.yml and scripts/release/. Retired Fastlane/store templates and standalone packaging scripts were removed from the active tree on 2026-10-28; Git history retains them.

The historical Native desktop installers workflow can repackage existing assets after verifying their hashes and tag identity, without recompiling the app or moving tags. INSTALLER-SOURCE.txt records packaging-script source and original hashes. This requires old assets to remain available; new releases use the normal build workflow.

[Source repository](https://github.com/sobranie2406/modureader) · [Settings](SETTINGS.md) · [Privacy](../PRIVACY.md) · [Upstream](../UPSTREAM.md)
