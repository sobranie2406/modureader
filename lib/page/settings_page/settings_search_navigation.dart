import 'package:flutter/material.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/page/settings_page/ai_provider_list_page.dart';
import 'package:modu_reader/page/settings_page/ai_reading_skills.dart';
import 'package:modu_reader/page/settings_page/bug_report.dart';
import 'package:modu_reader/page/settings_page/css_settings.dart';
import 'package:modu_reader/page/settings_page/developer/developer_options_page.dart';
import 'package:modu_reader/page/settings_page/dictionaries.dart';
import 'package:modu_reader/page/settings_page/global_settings.dart';
import 'package:modu_reader/page/settings_page/ocr_model.dart';
import 'package:modu_reader/page/settings_page/reader_shortcuts.dart';
import 'package:modu_reader/page/settings_page/remote_library.dart';
import 'package:modu_reader/page/settings_page/selection_search.dart';
import 'package:modu_reader/page/settings_page/settings_page.dart';
import 'package:modu_reader/page/settings_page/storege.dart';
import 'package:modu_reader/page/settings_page/subpage/chapter_split_rules_page.dart';
import 'package:modu_reader/page/settings_page/subpage/font_management.dart';
import 'package:modu_reader/page/settings_page/subpage/log_page.dart';
import 'package:modu_reader/page/settings_page/theme_colors.dart';
import 'package:modu_reader/page/settings_page/translate.dart';
import 'package:modu_reader/page/settings_page/vector_model.dart';
import 'package:modu_reader/page/settings_page/weread_settings.dart';
import 'package:modu_reader/page/settings_page/bangumi_settings.dart';
import 'package:modu_reader/service/remote_library/ftp_connection.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'package:modu_reader/utils/settings_search/settings_jump_scroller.dart';
import 'package:modu_reader/utils/settings_search/settings_search_index.dart';
import 'package:modu_reader/widgets/settings/about.dart';

/// Open a known route and highlight the control without invoking its action.
void openSettingsSearchResult(BuildContext context, SettingsSearchEntry target,
    List<Map<String, dynamic>> settings,
    {required bool isMobile, required void Function(Widget, int) setDetail}) {
  if (!target.available(developer: Prefs().developerOptionsEnabled)) return;

  void open(Widget page) {
    Navigator.of(context).push(MotionCupertinoPageRoute(builder: (_) => page));
  }

  Widget reveal(Widget child) => target.tileKey == null
      ? child
      : SettingsJumpScroller(
          key: UniqueKey(),
          tileKey: target.tileKey!,
          fallbackKey: target.id == 'plugin-developer-open' &&
                  !Prefs().experimentalPluginsEnabled
              ? 'experimental-plugins-switch'
              : target.fallbackKey,
          child: child);

  if (target.categoryId == 'developer') {
    open(reveal(const DeveloperOptionsPage()));
    return;
  }
  final about = target.categoryId == 'about';
  final index = about
      ? settings.length
      : settings.indexWhere((item) => item['categoryId'] == target.categoryId);
  if (index < 0) return;
  final subpage = target.subpage;
  if (!isMobile || subpage == null) {
    final category = about ? null : settings[index];
    final Widget sections = target.id == 'remote-library-s3'
        ? const RemoteLibrarySettings(initialSource: RemoteLibrarySource.s3)
        : target.id == 'remote-library-directory'
            ? const RemoteLibrarySettings(
                initialSource: RemoteLibrarySource.ftp)
            : category?['sections'] ?? const AboutSettings();
    final detail = SettingsPageBody(
      title: category?['title'] ?? L10n.of(context).appAbout,
      titleBuilder:
          about ? (c) => L10n.of(c).appAbout : category!['titleBuilder'],
      isMobile: isMobile,
      sections: subpage == null ? reveal(sections) : sections,
    );
    if (isMobile) {
      open(detail);
    } else {
      setDetail(detail, index);
    }
  }
  if (subpage == null) return;
  // A destination is always a page. Never simulate a tap on a setting:
  // some tiles clear data, toggle switches or start a network request.
  Widget page(Widget sections) => SettingsPageBody(
        title: target.parent!
            .label(Localizations.localeOf(context), L10n.of(context)),
        isMobile: true,
        sections: reveal(sections),
      );
  final destination = switch (subpage) {
    SettingsSubpage.theme => reveal(const ThemeColorsPage()),
    SettingsSubpage.weread => reveal(const WereadSettingsPage()),
    SettingsSubpage.bangumi => reveal(const BangumiSettingsPage()),
    SettingsSubpage.fonts => reveal(const FontManagementPage()),
    SettingsSubpage.shortcuts => reveal(const ReaderShortcutsSettings()),
    SettingsSubpage.providers => reveal(const AiProviderListPage()),
    SettingsSubpage.feedback => page(const BugReportSettings()),
    SettingsSubpage.chapters => reveal(const ChapterSplitRulesPage()),
    SettingsSubpage.ruleEditor => reveal(const ChapterSplitRuleEditorPage()),
    SettingsSubpage.log => reveal(const LogPage()),
    SettingsSubpage.css => page(const CssSettings()),
    SettingsSubpage.engines => page(const Material(
        type: MaterialType.transparency, child: SelectionSearchSettings())),
    SettingsSubpage.dictionaries => page(const Material(
        type: MaterialType.transparency, child: DictionarySettings())),
    SettingsSubpage.skills => page(const AiReadingSkillsSettings()),
    SettingsSubpage.vector => page(const VectorModelSettings()),
    SettingsSubpage.ocr => page(const OcrModelSettings()),
    SettingsSubpage.backup => page(const GlobalSettingsPage()),
    SettingsSubpage.language => page(const LanguageTranslateSetting()),
    SettingsSubpage.classical => page(const ClassicalTranslateSetting()),
    SettingsSubpage.storage => page(const StorageSettings()),
  };
  if (subpage == SettingsSubpage.ruleEditor) {
    ChapterSplitRulesPage.addRule(context, editor: destination);
  } else {
    open(destination);
  }
}
