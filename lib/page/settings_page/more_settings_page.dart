import 'package:modu_reader/utils/app_motion.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/page/settings_page/ai.dart';
import 'package:modu_reader/page/settings_page/advanced.dart';
import 'package:modu_reader/page/settings_page/appearance.dart';
import 'package:modu_reader/page/settings_page/developer/developer_options_page.dart';
import 'package:modu_reader/page/settings_page/narrate.dart';
import 'package:modu_reader/page/settings_page/experimental.dart';
import 'package:modu_reader/page/settings_page/reading.dart';
import 'package:modu_reader/page/settings_page/settings_page.dart';
import 'package:modu_reader/page/settings_page/sync.dart';
import 'package:modu_reader/page/settings_page/remote_library.dart';
import 'package:modu_reader/page/settings_page/translate.dart';
import 'package:modu_reader/page/settings_page/selection_toolbar.dart';
import 'package:modu_reader/page/settings_page/models.dart';
import 'package:modu_reader/service/plugins/plugin_host.dart';
import 'package:modu_reader/utils/env_var.dart';
import 'package:modu_reader/utils/settings_search/settings_jump_scroller.dart';
import 'package:modu_reader/utils/settings_search/settings_search_index.dart';
import 'package:modu_reader/widgets/settings/about.dart';
import 'package:modu_reader/widgets/common/container/filled_container.dart';
import 'package:flutter/material.dart';
import 'package:icons_plus/icons_plus.dart';

class MoreSettings extends StatelessWidget {
  const MoreSettings({super.key});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.settings_outlined),
      title: Text(L10n.of(context).settingsMoreSettings),
      trailing: const Icon(Icons.chevron_right),
      onTap: () {
        Navigator.push(
          context,
          MotionCupertinoPageRoute(
              fullscreenDialog: false,
              builder: (context) => const SubMoreSettings()),
        );
      },
    );
  }
}

class SubMoreSettings extends StatefulWidget {
  const SubMoreSettings({
    super.key,
    this.embedded = false,
    this.controller,
    this.bottomContentInset = 0,
  });

  /// When embedded in the home navigation, Settings is already the top-level
  /// destination and must not show a redundant back button.
  final bool embedded;
  final ScrollController? controller;

  /// Trailing scroll clearance when embedded beneath floating controls.
  final double bottomContentInset;

  @override
  State<SubMoreSettings> createState() => _SubMoreSettingsState();
}

class _SubMoreSettingsState extends State<SubMoreSettings> {
  int selectedIndex = 0;
  Widget? settingsDetail;

  /// Set when a settings search hit asked us to open a category and then
  /// scroll to a specific tile. Consumed once the category page is mounted.
  SettingsJumpTarget? _pendingJump;
  bool _jumpScheduled = false;

  @override
  void initState() {
    super.initState();
    settingsJumpNotifier.addListener(_onSettingsJump);
    final pending = settingsJumpNotifier.value;
    if (pending != null) {
      _pendingJump = pending;
    }
  }

  @override
  void dispose() {
    settingsJumpNotifier.removeListener(_onSettingsJump);
    super.dispose();
  }

  void _onSettingsJump() {
    final target = settingsJumpNotifier.value;
    if (target == null || !mounted) return;
    setState(() {
      _pendingJump = target;
      _jumpScheduled = false;
    });
  }

  /// Schedules the pending jump after the current frame, when it is safe to
  /// push a route (narrow layout) or update [settingsDetail] (wide layout).
  void _scheduleJump(List<Map<String, dynamic>> settings, bool isMobile) {
    final target = _pendingJump;
    if (target == null || _jumpScheduled) return;
    _jumpScheduled = true;
    // Developer and About render as special entries outside the main settings
    // list, so they carry no categoryId there. Handle those jumps explicitly.
    if (target.categoryId == 'developer' || target.categoryId == 'about') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _pendingJump == null) return;
        if (target.categoryId == 'developer') {
          Navigator.push(
            context,
            MotionCupertinoPageRoute(
              builder: (_) => const DeveloperOptionsPage(),
            ),
          );
        } else {
          final detail = SettingsPageBody(
            title: L10n.of(context).appAbout,
            titleBuilder: (c) => L10n.of(c).appAbout,
            isMobile: isMobile,
            sections: const AboutSettings(),
          );
          if (isMobile) {
            Navigator.push(
              context,
              MotionCupertinoPageRoute(builder: (_) => detail),
            );
          } else {
            setState(() {
              settingsDetail = detail;
              selectedIndex = settings.length;
            });
          }
        }
        _pendingJump = null;
        settingsJumpNotifier.value = null;
      });
      return;
    }
    final index = settings.indexWhere(
        (entry) => entry['categoryId'] == target.categoryId);
    // Clear a jump whose category is currently hidden (e.g. AI disabled) so a
    // stale request is never applied on a later visit.
    if (index == -1) {
      _pendingJump = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        settingsJumpNotifier.value = null;
      });
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pendingJump == null) return;
      final detail = SettingsJumpScroller(
        tileKey: target.tileKey,
        navPath: target.navPath,
        child: SettingsPageBody(
          isMobile: isMobile,
          title: settings[index]['title'],
          titleBuilder: settings[index]['titleBuilder'],
          sections: settings[index]['sections'],
        ),
      );
      if (isMobile) {
        // Narrow layouts open a category on its own pushed route.
        Navigator.push(
          context,
          MotionCupertinoPageRoute(builder: (_) => detail),
        );
      } else {
        setState(() {
          settingsDetail = detail;
          selectedIndex = index;
        });
      }
      _pendingJump = null;
      // Clear the shared hand-off so revisiting Settings later does not
      // re-apply the same jump. Nulling notifies listeners, but both ignore a
      // null target.
      settingsJumpNotifier.value = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Prefs(),
      builder: (context, _) {
        final showDeveloperEntry = Prefs().developerOptionsEnabled;
        return Scaffold(
          appBar: AppBar(
            automaticallyImplyLeading: !widget.embedded,
            leading: widget.embedded
                ? null
                : IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () {
                      Navigator.pop(context);
                    },
                  ),
            title: Text(
              widget.embedded
                  ? L10n.of(context).navBarSettings
                  : L10n.of(context).settingsMoreSettings,
            ),
          ),
          body: LayoutBuilder(builder: (context, constraints) {
            List<Map<String, dynamic>> settings = [
              {
                "title": L10n.of(context).settingsAppearance,
                "titleBuilder": (BuildContext context) =>
                    L10n.of(context).settingsAppearance,
                "icon": Icons.color_lens_outlined,
                "categoryId": 'appearance',
                "sections": const AppearanceSetting(),
                "subtitles": [
                  L10n.of(context).settingsAppearanceTheme,
                  L10n.of(context).settingsAppearanceDisplay,
                  L10n.of(context).settingsBookshelfCover,
                ],
              },
              {
                "title": L10n.of(context).settingsReading,
                "icon": Icons.book_rounded,
                "categoryId": 'reading',
                "sections": const ReadingSettings(),
                "subtitles": [
                  L10n.of(context).readingPageReading,
                  L10n.of(context).downloadFonts,
                  L10n.of(context).readingPageStyle,
                  ModuStrings.text(context, 'CSS 设置', 'CSS settings'),
                  L10n.of(context).readingPageOther,
                ],
              },
              {
                "title":
                    ModuStrings.text(context, '划词工具栏', 'Selection toolbar'),
                "icon": Icons.touch_app_outlined,
                "categoryId": 'selectionToolbar',
                "sections": const SelectionToolbarSettings(),
                "subtitles": [
                  ModuStrings.text(
                      context,
                      '按钮开关 · 排序 · 选词搜索 · 自定义字典 · AI 划词模板',
                      'Actions · Order · Selection search · Dictionaries · AI templates')
                ],
              },
              if (EnvVar.enableAIFeature)
                {
                  "title": L10n.of(context).settingsAi,
                  "icon": Icons.auto_awesome,
                  "categoryId": 'ai',
                  "sections": const AISettings(),
                  "subtitles": [
                    L10n.of(context).settingsAiServices,
                    ModuStrings.text(
                        context, '模型参数、显示与工具', 'Models, display and tools'),
                    ModuStrings.text(context, 'AI 阅读技能', 'AI Reading Skills'),
                  ],
                },
              {
                "title": ModuStrings.text(
                    context, '离线本地模型设置', 'Offline local model settings'),
                "icon": Icons.hub_outlined,
                "categoryId": 'models',
                "sections": const ModelSettings(),
                "subtitles": [
                  ModuStrings.text(context, '向量模型 · OCR 模型 · 下载来源',
                      'Vector models · OCR models · Download sources'),
                ],
              },
              {
                "title": L10n.of(context).settingsNarrate,
                "icon": EvaIcons.headphones,
                "categoryId": 'narrate',
                "sections": const NarrateSettings(),
                "subtitles": [
                  L10n.of(context).settingsNarrateVoice,
                  L10n.of(context).settingsNarrateVoiceModel,
                ],
              },
              {
                "title": ModuStrings.text(context, '同步与备份', 'Sync and backup'),
                "icon": Icons.sync_outlined,
                "categoryId": 'sync',
                "sections": const SyncSetting(),
                "subtitles": [
                  L10n.of(context).settingsSyncWebdav,
                  ModuStrings.text(context, '数据库备份', 'Database backup'),
                  ModuStrings.text(context, '全局设置备份', 'Global settings backup'),
                ],
              },
              {
                "title": ModuStrings.text(
                    context, '远程书库设置', 'Remote library settings'),
                "icon": Icons.folder_shared_outlined,
                "categoryId": 'remoteLibrary',
                "sections": const RemoteLibrarySettings(),
                "subtitles": [
                  ModuStrings.text(
                      context, '远程文件浏览与书籍下载', 'Browse and download books')
                ],
              },
              {
                "title": L10n.of(context).settingsTranslate,
                "icon": Icons.translate_outlined,
                "categoryId": 'translate',
                "sections": const TranslateSetting(),
                "subtitles": [
                  ModuStrings.text(
                      context, '翻译引擎、目标语言', 'Engine and target language'),
                ],
              },
              if (PluginHost.isEnabled)
                {
                  "title": ModuStrings.text(context, '插件', 'Plugins'),
                  "icon": Icons.extension_outlined,
                  "categoryId": 'plugins',
                  "sections": const ExperimentalSettings(),
                  "subtitles": [
                    ModuStrings.text(context, '插件管理 · 本机调试',
                        'Plugin management · Local debugging'),
                  ],
                },
              {
                "title": L10n.of(context).settingsAdvanced,
                "icon": Icons.shield_outlined,
                "categoryId": 'advanced',
                "sections": const AdvancedSetting(),
                "subtitles": [
                  L10n.of(context).storage,
                  L10n.of(context).chapterSplitting,
                  L10n.of(context).settingsAdvancedLog,
                  L10n.of(context).duplicateFile,
                  L10n.of(context).settingsAdvancedJavascript,
                  L10n.of(context).settingsAdvancedNetwork,
                ],
              },
            ];

            settingsDetail ??= SettingsPageBody(
              isMobile: false,
              title: settings[0]["title"],
              sections: settings[0]["sections"],
            );

            void setDetail(Widget detail, int id) {
              setState(() {
                settingsDetail = detail;
                selectedIndex = id;
              });
            }

            Widget settingsList(bool isMobile, bool showDeveloper) {
              final children = <Widget>[
                for (int index = 0; index < settings.length; index++)
                  SettingsPageBuilder(
                    isMobile: isMobile,
                    id: index,
                    selectedIndex: selectedIndex,
                    setDetail: setDetail,
                    icon: Icon(
                      settings[index]["icon"],
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    title: settings[index]["title"],
                    titleBuilder: settings[index]["titleBuilder"],
                    sections: settings[index]["sections"],
                    subTitles: settings[index]["subtitles"],
                  ),
                if (showDeveloper)
                  FilledContainer(
                    margin:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    child: ListTile(
                      leading: Icon(Icons.developer_mode,
                          color: Theme.of(context).colorScheme.primary),
                      title: const Text('Developer Options'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        Navigator.push(
                          context,
                          MotionCupertinoPageRoute(
                            builder: (context) => const DeveloperOptionsPage(),
                          ),
                        );
                      },
                    ),
                  ),
                FilledContainer(
                  margin:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: About(
                    leadingColor: true,
                    selected: !isMobile && selectedIndex == settings.length,
                    onTap: isMobile
                        ? null
                        : () => setDetail(
                              SettingsPageBody(
                                title: L10n.of(context).appAbout,
                                titleBuilder: (context) =>
                                    L10n.of(context).appAbout,
                                isMobile: false,
                                sections: const AboutSettings(),
                              ),
                              settings.length,
                            ),
                  ),
                ),
              ];

              return ListView(
                controller: widget.controller,
                padding: EdgeInsets.only(
                    bottom: widget.bottomContentInset > 0
                        ? widget.bottomContentInset
                        : MediaQuery.paddingOf(context).bottom),
                children: children,
              );
            }

            final isWide =
                Prefs().appLayoutMode.usesWideLayout(constraints.maxWidth);
            // Apply any pending settings-search jump now that the category list
            // is built and it is safe to push a route or swap the detail pane.
            _scheduleJump(settings, !isWide);
            if (isWide) {
              return Row(
                children: [
                  Expanded(
                    flex: 1,
                    child: settingsList(false, showDeveloperEntry),
                  ),
                  const VerticalDivider(thickness: 1, width: 1),
                  Expanded(
                    flex: 2,
                    child: settingsDetail!,
                  ),
                ],
              );
            } else {
              return settingsList(true, showDeveloperEntry);
            }
          }),
        );
      },
    );
  }
}
