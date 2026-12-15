import 'package:flutter/widgets.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/l10n/generated/L10n_en.dart' show L10nEn;
import 'package:modu_reader/l10n/generated/L10n_zh.dart' show L10nZh, L10nZhTw;
import 'package:modu_reader/l10n/modu_catalogs.g.dart' show moduSourceKeys;
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/models/reader_shortcuts.dart';
import 'package:modu_reader/models/theme_preset.dart' show builtInThemePresets;
import 'package:modu_reader/service/ai/ai_services.dart'
    show buildDefaultAiServices;
import 'package:modu_reader/service/ai/readany_skills.dart' show readAnySkills;
import 'package:modu_reader/service/ai/tools/ai_tool_registry.dart'
    show AiToolRegistry;
import 'package:modu_reader/service/knowledge/local_embedding_models.dart'
    show LocalEmbeddingModels;
import 'package:modu_reader/service/knowledge/onnx_embedding_provider.dart'
    show LocalOnnxEmbeddingProvider;
import 'package:modu_reader/service/app_icons.dart';
import 'package:modu_reader/service/ocr/ocr_models.dart' show OcrModels;
import 'package:modu_reader/service/plugins/plugin_host.dart';
import 'package:modu_reader/utils/env_var.dart';
import 'package:modu_reader/utils/platform_utils.dart';

part 'settings_search_entries.dart';

/// The same entry provides the search breadcrumb and the actual destination.
enum SettingsSubpage {
  theme('appearance-theme'),
  weread('weread-connection'),
  bangumi('bangumi-connection'),
  fonts('font-management'),
  css('reading-css-settings'),
  shortcuts('reader-shortcuts'),
  engines('selection-search-settings'),
  dictionaries('selection-dictionary-settings'),
  providers('ai-provider-center'),
  skills('ai-reading-skills-settings'),
  vector('model-settings-vector'),
  ocr('model-settings-ocr'),
  backup('global-settings-backup'),
  language('translation-settings-language'),
  classical('translation-settings-classical'),
  storage('advanced-storage'),
  chapters('advanced-chapter-splitting'),
  ruleEditor('chapter-split-add-rule'),
  feedback('about-feedback'),
  log('advanced-log');

  const SettingsSubpage(this.parentId);
  final String parentId;
}

class SettingsSearchEntry {
  const SettingsSearchEntry(
      this.categoryId, this.id, this.labelZh, this.labelEn,
      {this.keywords = const [],
      String? tileKey,
      this.subpage,
      this.fallbackKey,
      this.localized})
      : _tileKey = tileKey;

  final String categoryId;
  final String id;
  final String labelZh;
  final String labelEn;
  final List<String> keywords;
  final String? _tileKey;
  final SettingsSubpage? subpage;
  final String? fallbackKey;
  final String Function(L10n)? localized;

  bool get isCategory => id.startsWith('cat-');
  String? get tileKey => isCategory ? null : _tileKey ?? id;

  bool available({required bool developer}) {
    if (categoryId == 'developer') return developer;
    if (categoryId == 'plugins') return PluginHost.isEnabled;
    if (categoryId == 'ai' || id == 'bottom-nav-ai') {
      return EnvVar.enableAIFeature;
    }
    return switch (id) {
      'app-icon' => AppIcons.instance.supported,
      'narrate-notifications' => AnxPlatform.isAndroid,
      'narrate-allow-mixing' => AnxPlatform.isIOS,
      'volume-key-turn-page' => AnxPlatform.isAndroid || AnxPlatform.isIOS,
      'tap-only-page-turn' => AnxPlatform.isMobile,
      'vector-model-download-source' ||
      'vector-models' =>
        LocalOnnxEmbeddingProvider.isSupported,
      'storage-android' => AnxPlatform.isAndroid,
      'storage-location' => AnxPlatform.isWindows,
      'about-app-updates' => EnvVar.enableCheckUpdate,
      _ => true,
    };
  }

  String label(Locale locale, L10n? l10n) {
    if (l10n != null && localized != null) return localized!(l10n);
    final key = moduSourceKeys[labelZh];
    final fallback = locale.languageCode == 'zh' ? labelZh : labelEn;
    return key == null ? fallback : ModuStrings.value(locale, key, fallback);
  }

  SettingsSearchEntry? get parent => _byId[subpage?.parentId];

  String path(Locale locale, L10n? l10n) => [
        _categories[categoryId]!.label(locale, l10n),
        if (parent?.parent case final page?) page.label(locale, l10n),
        if (parent case final page?) page.label(locale, l10n),
      ].join(' › ');
}

final _zh = L10nZh();
final _en = L10nEn();
final _tw = L10nZhTw();
final _byId = {for (final entry in settingsSearchIndex) entry.id: entry};
final _categories = {
  for (final entry in settingsSearchIndex)
    if (entry.isCategory) entry.categoryId: entry
};

/// Hand off the selected entry to the settings tab exactly once.
final settingsJumpNotifier = ValueNotifier<SettingsSearchEntry?>(null);

final _spaces = RegExp(r'\s+');
String _normalize(String text) => text.toLowerCase().replaceAll(_spaces, '');

/// Search only public labels and aliases, never the values stored in preferences.
List<SettingsSearchEntry> searchSettings(String query,
    {Locale locale = const Locale('zh'), L10n? l10n, bool developer = false}) {
  final q = _normalize(query);
  if (q.isEmpty) return const [];
  final exact = <SettingsSearchEntry>[];
  final labels = <SettingsSearchEntry>[];
  final aliases = <SettingsSearchEntry>[];
  final related = <SettingsSearchEntry>[];
  bool matches(String value) => _normalize(value).contains(q);
  for (final entry in settingsSearchIndex) {
    if (!entry.available(developer: developer)) continue;
    final names = [
      entry.labelZh,
      entry.labelEn,
      entry.label(locale, l10n),
      if (entry.localized case final localize?) ...[
        localize(_zh),
        localize(_en),
        localize(_tw)
      ],
    ];
    if (names.any((name) => _normalize(name) == q)) {
      exact.add(entry);
    } else if (names.any(matches)) {
      labels.add(entry);
    } else if (entry.keywords.any(matches)) {
      aliases.add(entry);
    } else {
      final category = _categories[entry.categoryId]!;
      final parent = entry.parent;
      if ([
        category,
        if (parent != null) parent,
        if (parent?.parent case final page?) page
      ].any((ancestor) =>
          matches(ancestor.labelZh) ||
          matches(ancestor.labelEn) ||
          matches(ancestor.label(locale, l10n)))) {
        related.add(entry);
      }
    }
  }
  return [...exact, ...labels, ...aliases, ...related];
}
