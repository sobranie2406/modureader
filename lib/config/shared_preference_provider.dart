import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;
import 'package:modu_reader/utils/theme_schedule.dart';
import 'dart:convert';
import 'package:modu_reader/service/translate/classical_translation.dart';
import 'package:modu_reader/enums/app_layout_mode.dart';
import 'package:modu_reader/enums/book_detail_reading_data_alignment.dart';
import 'package:modu_reader/models/reader_shortcuts.dart';
import 'package:modu_reader/models/tts_buffer_settings.dart';
import 'package:modu_reader/models/theme_preset.dart';
import 'package:modu_reader/models/tts_role_config.dart';
import 'dart:core';
import 'package:modu_reader/service/ocr/ocr_models.dart';
import 'package:modu_reader/service/bangumi/bangumi_secure_store.dart';
import 'package:modu_reader/service/remote_library/ftp_connection.dart';
import 'package:modu_reader/service/sync/reading_sync_scheduler.dart';

import 'package:modu_reader/enums/ai_prompts.dart';
import 'package:modu_reader/l10n/app_language.dart';
import 'package:modu_reader/enums/bgimg_alignment.dart';
import 'package:modu_reader/enums/bgimg_type.dart';
import 'package:modu_reader/enums/bookshelf_folder_style.dart';
import 'package:modu_reader/enums/convert_chinese_mode.dart';
import 'package:modu_reader/enums/excerpt_share_template.dart';
import 'package:modu_reader/enums/hint_key.dart';
import 'package:modu_reader/enums/lang_list.dart';
import 'package:modu_reader/enums/reading_info.dart';
import 'package:modu_reader/enums/sort_field.dart';
import 'package:modu_reader/enums/sort_order.dart';
import 'package:modu_reader/enums/sync_protocol.dart';
import 'package:modu_reader/enums/translation_mode.dart';
import 'package:modu_reader/enums/writing_mode.dart';
import 'package:modu_reader/enums/text_alignment.dart';
import 'package:modu_reader/enums/ai_panel_position.dart';
import 'package:modu_reader/enums/ai_chat_display_mode.dart';
import 'package:modu_reader/enums/bgimg_fit.dart';
import 'package:modu_reader/enums/code_highlight_theme.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/main.dart';
import 'package:modu_reader/models/bgimg.dart';
import 'package:modu_reader/models/book_style.dart';
import 'package:modu_reader/models/custom_css_profile.dart';
import 'package:modu_reader/models/selection_search.dart';
import 'package:modu_reader/models/selection_toolbar.dart';
import 'package:modu_reader/models/chapter_split_presets.dart';
import 'package:modu_reader/models/chapter_split_rule.dart';
import 'package:modu_reader/models/font_model.dart';
import 'package:modu_reader/models/book_notes_state.dart';
import 'package:modu_reader/models/read_theme.dart';
import 'package:modu_reader/models/reading_info.dart';
import 'package:modu_reader/models/reading_rules.dart';
import 'package:modu_reader/models/user_prompt.dart';
import 'package:modu_reader/models/plugin_state.dart';
import 'package:modu_reader/service/plugins/plugin_host.dart';
import 'package:modu_reader/service/plugins/plugin_permissions.dart';
import 'package:modu_reader/service/plugins/plugin_contributions.dart';
import 'package:modu_reader/widgets/statistic/dashboard_tiles/dashboard_tile_registry.dart';
import 'package:modu_reader/models/window_info.dart';
import 'package:modu_reader/service/ai/tools/ai_tool_registry.dart';
import 'package:modu_reader/service/ai/reading_prompt_overrides.dart';
import 'package:modu_reader/service/translate/index.dart';
import 'package:modu_reader/service/tts/tts_service.dart';
import 'package:modu_reader/utils/get_current_language_code.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'package:modu_reader/widgets/reading_page/style_widget.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Launcher choices are device-specific and may trigger a system alert.
const appIconChoiceKey = 'appIconChoice';
const String prefsBackupVersionKey = '__prefsBackupVersion';
const int prefsBackupSchemaVersion = 1;
const String _prefsBackupEntryTypeKey = 'type';
const String _prefsBackupEntryValueKey = 'value';

const retiredEmbeddingPreferenceKeys = {'vectorModelMode', 'vectorModelConfig'};

const Set<String> _prefsImportSkipKeys = {
  'newYear2027Versions',
  ...retiredEmbeddingPreferenceKeys,
  appIconChoiceKey,
  FtpConnectionStore.key,
  'privateLibrary_v1',
  'iCloudReadingSync',
  'iCloudLibrarySelected',
  'iCloudLibraryAccount',
  'bookFiles.icloud',
  'bookFiles.webdav',
  'bookFiles.s3',
  'progressOnly.icloud',
  'progressOnly.webdav',
  'progressOnly.s3',
  'lastAppVersion',
  'translationUsageDevice',
  'translationUsageCounters',
  'experimentalPluginsEnabled',
  PluginPermissions.prefsKey,
  PluginPermissions.seededKey,
  'inPlaceImportEnabled',
  'autoScrollEnabled',
  'autoScrollSpeed',
  'wereadEnabled',
  'pendingStorageMigration',
  'storageMigrationSucceeded',
  'pendingAutoSyncRequested',
  'pendingAutoSyncCompleted',
  'aiSkillTemplateDraft',
  'aiDraftByScreen',
  'aiChatAppearanceByScreen',
  'unifiedQueryPreferences',
  'dictionaryLookupSources',
  'documentDetectedTypes',
  'documentReadingModes',
  'pdfReadingStates',
  'documentTypeOverrides',
  'documentPageLayouts',
  'bookshelfPins',
  'ttsNotificationPermissionAsked',
  'bookCustomCssSelections',
  // Brightness is a device-local preference, not transferable configuration.
  'appBrightnessLevel',
  'appBrightnessFollowSystem',
  'readerPopupMaxHeightPercent',
  'readerPopupOutputStyle',
  'readerMenuOpacityPercent',
  'iapPurchaseStatus',
  'iapLastCheckTime',
  // Optional native metadata source is device-local; never restore from backup.
  'bangumiEnabled',
  // Personal access token: never imported, exported or synced.
  'bangumiAccessToken',
  // OAuth application settings and tokens are device-local as well.
  'bangumiOAuthClientId',
  'bangumiOAuthClientSecret',
  'bangumiOAuthRedirect',
  'bangumiOAuthAccessToken',
  'bangumiOAuthRefreshToken',
  'bangumiOAuthExpiresAt',
  'bangumiOAuthUser',
  'bangumiOAuthPendingState',
  // User-supplied relay endpoints stay device-local; importing them could
  // silently route credentials to a server this device never confirmed.
  'bangumiApiBase',
  'bangumiNextBase',
  'bangumiCoverBase',
  // Enabling sensitive sync requires an explicit risk confirmation on each
  // device. Never restore this switch or its local-only password silently.
  'syncAiSettingsToWebdav',
  'syncAiSettingsEncryptionPassword',
  // Retired feature: importing an old backup must never re-enable index sync.
  'syncKnowledgeIndexes',
};

const Set<String> _prefsExportSkipKeys = {
  'newYear2027Versions',
  ...retiredEmbeddingPreferenceKeys,
  appIconChoiceKey,
  FtpConnectionStore.key,
  'privateLibrary_v1',
  'iCloudReadingSync',
  'iCloudLibrarySelected',
  'iCloudLibraryAccount',
  'bookFiles.icloud',
  'bookFiles.webdav',
  'bookFiles.s3',
  'progressOnly.icloud',
  'progressOnly.webdav',
  'progressOnly.s3',
  'lastAppVersion',
  'translationUsageDevice',
  'translationUsageCounters',
  'experimentalPluginsEnabled',
  PluginPermissions.prefsKey,
  PluginPermissions.seededKey,
  'inPlaceImportEnabled',
  'autoScrollEnabled',
  'autoScrollSpeed',
  'wereadEnabled',
  'pendingStorageMigration',
  'storageMigrationSucceeded',
  'pendingAutoSyncRequested',
  'pendingAutoSyncCompleted',
  'aiSkillTemplateDraft',
  'aiDraftByScreen',
  'aiChatAppearanceByScreen',
  'unifiedQueryPreferences',
  'dictionaryLookupSources',
  'documentDetectedTypes',
  'documentReadingModes',
  'pdfReadingStates',
  'documentTypeOverrides',
  'documentPageLayouts',
  'bookshelfPins',
  'ttsNotificationPermissionAsked',
  'bookCustomCssSelections',
  'appBrightnessLevel',
  'appBrightnessFollowSystem',
  'readerPopupMaxHeightPercent',
  'readerPopupOutputStyle',
  'readerMenuOpacityPercent',
  'bangumiEnabled',
  'bangumiAccessToken',
  'bangumiOAuthClientId',
  'bangumiOAuthClientSecret',
  'bangumiOAuthRedirect',
  'bangumiOAuthAccessToken',
  'bangumiOAuthRefreshToken',
  'bangumiOAuthExpiresAt',
  'bangumiOAuthUser',
  'bangumiOAuthPendingState',
  'bangumiApiBase',
  'bangumiNextBase',
  'bangumiCoverBase',
  // The encryption password must remain local and must not be copied into an
  // app backup or uploaded alongside the encrypted payload.
  'syncAiSettingsEncryptionPassword',
  'syncKnowledgeIndexes',
};

class Prefs extends ChangeNotifier {
  bool get wereadEnabled => prefs.getBool('wereadEnabled') ?? false;
  String get wereadApiKey => prefs.getString('wereadApiKey') ?? '';

  /// Device-local switch for the optional native Bangumi source. Public
  /// metadata needs no account or credential; ordinary book sync ignores it.
  bool get bangumiEnabled => prefs.getBool('bangumiEnabled') ?? false;

  Future<void> saveBangumiEnabled(bool enabled) async {
    if (!await prefs.setBool('bangumiEnabled', enabled)) {
      throw StateError('Could not save Bangumi settings');
    }
    notifyListeners();
  }

  /// Optional personal access token for reading the user's own Bangumi
  /// collection. Empty means not configured. Never sent to sidecar sync.
  /// The token is kept in the platform secure store when available and only
  /// falls back to local app preferences where the secure store is missing.
  static const bangumiAccessTokenKey = 'bangumiAccessToken';
  String _bangumiAccessToken = '';
  String get bangumiAccessToken => _bangumiAccessToken;

  Future<void> _saveBangumiSecret(String key, String value) async {
    final secure = BangumiSecureStore.enabled;
    if (secure) await BangumiSecureStore.save(key, value);
    final saved = secure || value.isEmpty
        ? await prefs.remove(key)
        : await prefs.setString(key, value);
    if (!saved) throw StateError('Could not update the Bangumi credential');
  }

  Future<void> saveBangumiAccessToken(String? token) async {
    final value = (token ?? '').trim();
    await _saveBangumiSecret(bangumiAccessTokenKey, value);
    _bangumiAccessToken = value;
    notifyListeners();
  }

  /// Optional user-owned relay bases (advanced). Empty means official host.
  String get bangumiApiBase => (prefs.getString('bangumiApiBase') ?? '').trim();
  String get bangumiNextBase =>
      (prefs.getString('bangumiNextBase') ?? '').trim();
  String get bangumiCoverBase =>
      (prefs.getString('bangumiCoverBase') ?? '').trim();

  Future<void> saveBangumiEndpoints(
      {String? apiBase, String? nextBase, String? coverBase}) async {
    final entries = {
      'bangumiApiBase': (apiBase ?? '').trim(),
      'bangumiNextBase': (nextBase ?? '').trim(),
      'bangumiCoverBase': (coverBase ?? '').trim(),
    };
    for (final entry in entries.entries) {
      final saved = entry.value.isEmpty
          ? await prefs.remove(entry.key)
          : await prefs.setString(entry.key, entry.value);
      if (!saved) throw StateError('Could not save Bangumi endpoints');
    }
    notifyListeners();
  }

  /// Device-local OAuth application settings for Bangumi. The client secret
  /// is stored in the platform secure store when available; nothing here is
  /// exported, imported or synced.
  static const bangumiOAuthClientIdKey = 'bangumiOAuthClientId';
  static const bangumiOAuthClientSecretKey = 'bangumiOAuthClientSecret';
  static const bangumiOAuthRedirectKey = 'bangumiOAuthRedirect';
  static const bangumiOAuthAccessKey = 'bangumiOAuthAccessToken';
  static const bangumiOAuthRefreshKey = 'bangumiOAuthRefreshToken';
  static const bangumiOAuthExpiresKey = 'bangumiOAuthExpiresAt';
  static const bangumiOAuthUserKey = 'bangumiOAuthUser';
  static const bangumiOAuthPendingStateKey = 'bangumiOAuthPendingState';
  String _bangumiOAuthSecret = '';
  String _bangumiOAuthAccess = '';
  String _bangumiOAuthRefresh = '';
  String get bangumiOAuthClientId =>
      (prefs.getString(bangumiOAuthClientIdKey) ?? '').trim();
  String get bangumiOAuthClientSecret => _bangumiOAuthSecret;
  String get bangumiOAuthRedirect =>
      (prefs.getString(bangumiOAuthRedirectKey) ?? '').trim();
  String get bangumiOAuthAccessToken => _bangumiOAuthAccess;
  String get bangumiOAuthRefreshToken => _bangumiOAuthRefresh;
  int get bangumiOAuthExpiresAt => prefs.getInt(bangumiOAuthExpiresKey) ?? 0;
  String get bangumiOAuthUser =>
      (prefs.getString(bangumiOAuthUserKey) ?? '').trim();

  /// The state of an in-flight authorization. It is kept across restarts so a
  /// cold-started mobile deep link can still be verified against it.
  String get bangumiOAuthPendingState {
    final stored = prefs.getString(bangumiOAuthPendingStateKey) ?? '';
    final split = stored.indexOf(':');
    if (split <= 0) return '';
    final expires = int.tryParse(stored.substring(0, split)) ?? 0;
    if (DateTime.now().millisecondsSinceEpoch >= expires) return '';
    return stored.substring(split + 1);
  }

  Future<void> saveBangumiOAuthPendingState(String state) async {
    final value = state.trim();
    final expires = DateTime.now().add(const Duration(minutes: 5));
    final ok = value.isEmpty
        ? await prefs.remove(bangumiOAuthPendingStateKey)
        : await prefs.setString(bangumiOAuthPendingStateKey,
            '${expires.millisecondsSinceEpoch}:$value');
    if (!ok) throw StateError('Could not save the pending OAuth state');
    notifyListeners();
  }

  Future<void> saveBangumiOAuthConfig(
      {String? clientId, String? clientSecret, String? redirect}) async {
    final id = (clientId ?? '').trim();
    final secret = (clientSecret ?? '').trim();
    final uri = (redirect ?? '').trim();
    final okId = id.isEmpty
        ? await prefs.remove(bangumiOAuthClientIdKey)
        : await prefs.setString(bangumiOAuthClientIdKey, id);
    final okUri = uri.isEmpty
        ? await prefs.remove(bangumiOAuthRedirectKey)
        : await prefs.setString(bangumiOAuthRedirectKey, uri);
    await _saveBangumiSecret(bangumiOAuthClientSecretKey, secret);
    if (!okId || !okUri) {
      throw StateError('Could not save Bangumi OAuth settings');
    }
    _bangumiOAuthSecret = secret;
    notifyListeners();
  }

  Future<void> saveBangumiOAuthTokens(
      {required String accessToken,
      String? refreshToken,
      required int expiresAt,
      required String user}) async {
    final access = accessToken.trim();
    final refresh = (refreshToken ?? '').trim();
    await _saveBangumiSecret(bangumiOAuthAccessKey, access);
    await _saveBangumiSecret(bangumiOAuthRefreshKey, refresh);
    final okExpires = expiresAt > 0
        ? await prefs.setInt(bangumiOAuthExpiresKey, expiresAt)
        : await prefs.remove(bangumiOAuthExpiresKey);
    final okUser = user.trim().isEmpty
        ? await prefs.remove(bangumiOAuthUserKey)
        : await prefs.setString(bangumiOAuthUserKey, user.trim());
    if (!okExpires || !okUser) {
      throw StateError('Could not save Bangumi OAuth tokens');
    }
    _bangumiOAuthAccess = access;
    _bangumiOAuthRefresh = refresh;
    notifyListeners();
  }

  /// The active write credential: OAuth access token when signed in, else PAT.
  String get bangumiWriteToken => bangumiOAuthAccessToken.isNotEmpty
      ? bangumiOAuthAccessToken
      : bangumiAccessToken;
  bool get bangumiSignedIn => bangumiOAuthAccessToken.isNotEmpty;

  Future<void> saveWereadSettings({bool? enabled, String? apiKey}) async {
    if (apiKey != null &&
        !await prefs.setString('wereadApiKey', apiKey.trim())) {
      throw StateError('Could not save WeRead settings');
    }
    if (enabled != null && !await prefs.setBool('wereadEnabled', enabled)) {
      throw StateError('Could not save WeRead settings');
    }
    notifyListeners();
  }

  SelectionToolbarConfig get selectionToolbar {
    final raw = prefs.get('selectionToolbar');
    try {
      if (raw is String) return SelectionToolbarConfig.decode(raw);
    } catch (_) {/* A damaged preference must not disable selection tools. */}
    return const SelectionToolbarConfig();
  }

  Future<void> saveSelectionToolbar(SelectionToolbarConfig config) async {
    if (!await prefs.setString('selectionToolbar', config.encode())) {
      throw StateError('Could not save selection toolbar');
    }
    notifyListeners();
  }

  int get selectionSearchZoomPercent {
    final value = prefs.get('selectionSearchZoomPercent');
    return value is int ? value.clamp(50, 200) : 100;
  }

  int get webTranslationZoomPercent {
    final value = prefs.get('webTranslationZoomPercent');
    return value is int ? value.clamp(50, 200) : 100;
  }

  Future<void> saveWebTranslationZoomPercent(int value) async {
    if (!await prefs.setInt(
        'webTranslationZoomPercent', value.clamp(50, 200))) {
      throw StateError('Could not save translation zoom');
    }
    notifyListeners();
  }

  Future<void> saveSelectionSearchZoomPercent(int value) async {
    if (!await prefs.setInt(
        'selectionSearchZoomPercent', value.clamp(50, 200))) {
      throw StateError('Could not save search zoom');
    }
    notifyListeners();
  }

  SelectionSearchConfig get selectionSearchSettings {
    final raw = prefs.getString('selectionSearchSettings');
    try {
      if (raw != null) return SelectionSearchConfig.decode(raw);
    } catch (_) {/* Keep search usable after a malformed local preference. */}
    return const SelectionSearchConfig();
  }

  Future<void> saveSelectionSearchSettings(SelectionSearchConfig config) async {
    if (!await prefs.setString('selectionSearchSettings', config.encode())) {
      throw StateError('Could not save search settings');
    }
    notifyListeners();
  }

  bool get quickMarkShowMenu => prefs.getBool('quickMarkShowMenu') ?? false;
  set quickMarkShowMenu(bool value) {
    prefs.setBool('quickMarkShowMenu', value);
    notifyListeners();
  }

  late SharedPreferences prefs;
  bool _initialized = false;
  bool get isInitialized => _initialized;
  static bool _readyForReads = false;
  static bool get isReady => _readyForReads;
  static final Prefs _instance = Prefs._internal();

  /// Notifies settings consumers after a validated external restore.
  void notifyExternalChange() => notifyListeners();

  factory Prefs() {
    return _instance;
  }

  static const bookReadingStylePrefix = 'bookReadingStyle:';
  static const _readerOptionKeys = {
    'readingRules',
    'readingInfo',
    'autoScrollEnabled',
    'autoScrollSpeed',
    'awakeTime',
    'hideStatusBar',
    'readerFullscreen',
    'volumeKeyTurnPage',
    'pageTurningType',
    'pageTurnMode',
    'customPageTurnConfig',
    'swapPageTurnArea',
    'keyboardShortcutTurnPage',
    'readerShortcuts',
    'showMenuOnHover',
    'longPressSelectParagraph',
    'tapOnlyPageTurn',
    'autoTranslateSelection',
    'autoMarkSelection',
    'doubleClickDeleteMark',
    'showReadingIntervals',
  };
  static const _styleKeys = {
    ..._readerOptionKeys,
    'readStyle',
    'font',
    'englishFont',
    'useBookStyles',
    'textAlignment',
    'writingMode',
    'verticalRedFrame',
    'ignoreBlankParagraphs',
    'codeHighlightTheme',
    'pageTurnStyle',
    'pageCurl',
    'readTheme',
    'nightReadTheme',
    'autoAdjustReadingTheme',
    'bgimg',
    'bgimgFit',
    'continuousScroll',
    'scrollAutoAlign',
    'scrollPagePercent',
  };

  final String? _bookStyleKey;
  static Prefs? _lastReadingPrefs;
  String? _cachedStyleJson;
  Map<String, dynamic>? _cachedStyle;

  /// Keeps the reading panel's settings in the book profile when enabled.
  factory Prefs.forReading(String? bookKey) {
    if (bookKey == null || bookKey.isEmpty) return _instance;
    final key = bookReadingStylePrefix + bookKey;
    final previous = _lastReadingPrefs;
    if (previous != null &&
        previous._bookStyleKey == key &&
        identical(previous.prefs, _instance.prefs)) {
      return previous;
    }
    return _lastReadingPrefs = Prefs._reading(key, _instance.prefs);
  }

  Prefs._reading(this._bookStyleKey, this.prefs);

  Map<String, dynamic>? get _bookStyleProfile {
    final key = _bookStyleKey;
    if (key == null) return null;
    final stored = prefs.get(key);
    final raw = stored is String ? stored : null;
    if (raw != _cachedStyleJson) {
      _cachedStyleJson = raw;
      _cachedStyle = null;
      if (raw != null) {
        try {
          final decoded = jsonDecode(raw);
          if (decoded is Map<String, dynamic>) _cachedStyle = decoded;
        } on FormatException {
          // A damaged local profile falls back to the shared style.
        }
      }
    }
    return _cachedStyle;
  }

  bool get usesBookReadingStyle => _bookStyleProfile?['enabled'] == true;

  Future<void> setUseBookReadingStyle(bool value) async {
    final key = _bookStyleKey;
    if (key == null || value == usesBookReadingStyle) return;
    final profile = _bookStyleProfile ??
        {
          for (final field in _styleKeys)
            if (prefs.containsKey(field)) field: prefs.get(field),
        };
    final bookKey = key.substring(bookReadingStylePrefix.length);
    if (_decodeBookCssSelection(_bookCustomCssSelections[bookKey]) == null) {
      await saveCustomCssSelection(customCssSelection(), bookKey: bookKey);
    }
    if (!await _saveBookStyleProfile(
        {...profile, 'enabled': value, 'readerOptionsScoped': true})) {
      throw StateError('Could not save book reading style');
    }
    _instance.notifyListeners();
  }

  Future<bool> _saveBookStyleProfile(Map<String, dynamic> profile) async {
    final key = _bookStyleKey!;
    final previous = prefs.getString(key);
    final next = jsonEncode(profile);
    var saved = false;
    try {
      saved = await prefs.setString(key, next);
      return saved;
    } finally {
      // SharedPreferences updates its in-memory cache before writing to disk.
      if (!saved && prefs.getString(key) == next) {
        if (previous == null) {
          await prefs.remove(key);
        } else {
          await prefs.setString(key, previous);
        }
      }
    }
  }

  T? _styleValue<T>(String key) {
    final profile = _bookStyleProfile;
    final value = profile?['enabled'] == true ? profile![key] : prefs.get(key);
    return value is T ? value : null;
  }

  Future<bool> _writeStyleValue(String key, Object? value) {
    final profile = _bookStyleProfile;
    if (profile?['enabled'] == true) {
      return _saveBookStyleProfile({...profile!, key: value});
    }
    if (value == null) return prefs.remove(key);
    if (value is bool) return prefs.setBool(key, value);
    if (value is int) return prefs.setInt(key, value);
    if (value is double) return prefs.setDouble(key, value);
    return prefs.setString(key, value as String);
  }

  String? get readerFontJson => _styleValue<String>('font');

  Future<bool> saveImportedReaderFont(FontModel font,
      {required bool english}) async {
    final saved =
        await _writeStyleValue(english ? 'englishFont' : 'font', font.toJson());
    if (saved) _instance.notifyListeners();
    return saved;
  }

  Prefs._internal() : _bookStyleKey = null {
    initPrefs();
  }

  static const String _chapterSplitSelectedRuleKey =
      'chapterSplitSelectedRuleId';
  static const String _chapterSplitCustomRulesKey = 'chapterSplitCustomRules';
  static const String _statisticsDashboardTilesKey = 'statisticsDashboardTiles';
  static const String _enabledAiToolsKey = 'enabledAiTools';
  static const String _aiToolsReadingRoundsDefaultedKey =
      'aiToolsReadingRoundsDefaulted';
  static const String _readingRoundsToolId = 'reading_rounds';
  static const String _userPromptsKey = 'userPrompts';
  static const String _pluginStateKey = 'pluginState';
  static const String _pluginConfigPrefix = 'pluginConfig_';
  static const String _readAnySkillStatesKey = 'readAnySkillStates';
  static const String _readAnySkillPromptsKey = 'readAnySkillPrompts';
  Future<void> initPrefs() async {
    prefs = await SharedPreferences.getInstance();
    // Load the Bangumi credential from the secure store first; values stored
    // by older builds in plain preferences are still honored as a fallback.
    final secureToken = await BangumiSecureStore.read(bangumiAccessTokenKey);
    _bangumiAccessToken = (secureToken ?? '').trim().isNotEmpty
        ? secureToken!.trim()
        : (prefs.getString('bangumiAccessToken') ?? '').trim();
    final secureSecret =
        await BangumiSecureStore.read(bangumiOAuthClientSecretKey);
    _bangumiOAuthSecret = (secureSecret ?? '').trim().isNotEmpty
        ? secureSecret!.trim()
        : (prefs.getString(bangumiOAuthClientSecretKey) ?? '').trim();
    final secureOAuthAccess =
        await BangumiSecureStore.read(bangumiOAuthAccessKey);
    _bangumiOAuthAccess = (secureOAuthAccess ?? '').trim().isNotEmpty
        ? secureOAuthAccess!.trim()
        : (prefs.getString(bangumiOAuthAccessKey) ?? '').trim();
    final secureOAuthRefresh =
        await BangumiSecureStore.read(bangumiOAuthRefreshKey);
    _bangumiOAuthRefresh = (secureOAuthRefresh ?? '').trim().isNotEmpty
        ? secureOAuthRefresh!.trim()
        : (prefs.getString(bangumiOAuthRefreshKey) ?? '').trim();
    _readyForReads = true;
    _initialized = true;
    for (final key in prefs
        .getKeys()
        .where((key) => key.startsWith(bookReadingStylePrefix))) {
      final bookKey = key.substring(bookReadingStylePrefix.length);
      final scoped = Prefs._reading(key, prefs);
      final profile = scoped._bookStyleProfile;
      if (profile == null || profile['readerOptionsScoped'] == true) continue;
      try {
        if (_decodeBookCssSelection(_bookCustomCssSelections[bookKey]) ==
            null) {
          await saveCustomCssSelection(customCssSelection(), bookKey: bookKey);
        }
        if (!await scoped._saveBookStyleProfile({
          for (final field in _readerOptionKeys)
            if (prefs.containsKey(field)) field: prefs.get(field),
          ...profile,
          'readerOptionsScoped': true,
        })) {
          AnxLog.warning('Could not migrate book reading settings');
        }
      } catch (error) {
        AnxLog.warning('Book reading settings migration: ${error.runtimeType}');
      }
    }
    if (supportsICloud &&
        !prefs.containsKey('iCloudLibrarySelected') &&
        prefs.getBool('iCloudReadingSync') == true &&
        (syncProtocol ?? 'webdav') == 'webdav') {
      // A reading-history opt-in did not grant automatic upload of book files.
      await prefs.setBool('webdavStatus', false);
      await prefs.setBool('iCloudLibrarySelected', true);
    }
    // Remove only the retired toggle, never local indexes or remote files.
    if (prefs.containsKey('syncKnowledgeIndexes')) {
      await prefs.remove('syncKnowledgeIndexes');
    }
    for (final key in retiredEmbeddingPreferenceKeys) {
      if (prefs.containsKey(key)) await prefs.remove(key);
    }
    saveBeginDate();
    notifyListeners();
  }

  Future<Map<String, dynamic>> buildPrefsBackupMap() async {
    Map<String, Object?>? encodePrefsBackupEntry(Object? value) {
      if (value is bool) {
        return <String, Object?>{
          _prefsBackupEntryTypeKey: 'bool',
          _prefsBackupEntryValueKey: value,
        };
      }
      if (value is int) {
        return <String, Object?>{
          _prefsBackupEntryTypeKey: 'int',
          _prefsBackupEntryValueKey: value,
        };
      }
      if (value is double) {
        return <String, Object?>{
          _prefsBackupEntryTypeKey: 'double',
          _prefsBackupEntryValueKey: value,
        };
      }
      if (value is String) {
        return <String, Object?>{
          _prefsBackupEntryTypeKey: 'string',
          _prefsBackupEntryValueKey: value,
        };
      }
      if (value is List) {
        final bool allStrings =
            value.every((dynamic element) => element is String);
        if (allStrings) {
          return <String, Object?>{
            _prefsBackupEntryTypeKey: 'stringList',
            _prefsBackupEntryValueKey:
                List<String>.from(value, growable: false),
          };
        }
      }
      return null;
    }

    final Map<String, dynamic> backup = <String, dynamic>{
      prefsBackupVersionKey: prefsBackupSchemaVersion,
    };
    for (final String key in prefs.getKeys()) {
      if (_prefsExportSkipKeys.contains(key) ||
          key.startsWith('pdfReadingStates.') ||
          key.startsWith('pluginSecret_') ||
          key.startsWith(bookReadingStylePrefix) ||
          key.startsWith('pluginDeviceConfig_')) {
        continue;
      }
      final Object? value = readingPromptOverride(key, prefs.get(key));
      final Map<String, Object?>? encoded = encodePrefsBackupEntry(value);
      if (encoded != null) {
        backup[key] = encoded;
      }
    }
    return backup;
  }

  Future<void> applyPrefsBackupMap(Map<String, dynamic> backup) async {
    final refreshPlugins = backup.containsKey(_pluginStateKey) ||
        (pluginState.plugins.isNotEmpty &&
            (backup.containsKey(_userPromptsKey) ||
                backup.containsKey('selectionToolbar')));
    if (backup.containsKey(_pluginStateKey)) {
      await PluginContributions.standard().remove([
        for (final record in pluginState.plugins) ...record.applied,
      ]);
    }
    for (final MapEntry<String, dynamic> entry in backup.entries) {
      final String key = entry.key;
      if (key == prefsBackupVersionKey ||
          _prefsImportSkipKeys.contains(key) ||
          key.startsWith('pdfReadingStates.') ||
          key.startsWith('pluginSecret_') ||
          key.startsWith(bookReadingStylePrefix) ||
          key.startsWith('pluginDeviceConfig_')) {
        continue;
      }
      final dynamic entryValue = entry.value;
      if (entryValue is! Map) continue;
      final dynamic type = entryValue[_prefsBackupEntryTypeKey];
      final dynamic value = entryValue[_prefsBackupEntryValueKey];
      if (type is! String) continue;
      switch (type) {
        case 'bool':
          if (value is bool) await prefs.setBool(key, value);
          break;
        case 'int':
          if (value is int) await prefs.setInt(key, value);
          break;
        case 'double':
          if (value is num) await prefs.setDouble(key, value.toDouble());
          break;
        case 'string':
          if (value is String) await prefs.setString(key, value);
          break;
        case 'stringList':
          if (value is List) {
            final List<String> list =
                value.map((dynamic v) => v as String).toList();
            await prefs.setStringList(key, list);
          }
          break;
        default:
          continue;
      }
    }
    if (refreshPlugins) await PluginHost.instance.initialize();
    notifyListeners();
  }

  Color get themeColor {
    int colorValue = prefs.getInt('themeColor') ?? defaultThemeSeed;
    return Color(colorValue);
  }

  Future<void> saveThemeToPrefs(int colorValue) async {
    await prefs.setInt('themeColor', colorValue);
    // A raw colour is not a preset; drop the stale selection marker.
    await prefs.remove(_themePresetIdKey);
    notifyListeners();
  }

  Future<void> resetThemeColor() async {
    await prefs.remove('themeColor');
    await prefs.remove(_themePresetIdKey);
    refreshLinkedReadTheme();
    notifyListeners();
  }

  // ============ Theme colour presets ============

  static const _themePresetIdKey = 'themePresetId';
  static const _customThemePresetsKey = 'customThemePresets';

  /// Built-in selection id. Empty when the colour came from a raw picker or an
  /// older version that only stored an integer.
  String get themePresetId => prefs.getString(_themePresetIdKey) ?? '';

  /// Preset shown as selected: explicit id, else the palette entry matching the
  /// stored colour, else a custom preset with that colour.
  ThemePreset? get activeThemePreset {
    final id = themePresetId;
    if (id.isNotEmpty) {
      for (final preset in [...builtInThemePresets, ...customThemePresets]) {
        if (preset.id == id) return preset;
      }
    }
    final colorValue = themeColor.toARGB32();
    final builtIn = builtInThemePresetForColor(colorValue);
    if (builtIn != null) return builtIn;
    for (final preset in customThemePresets) {
      if (preset.colorValue == colorValue) return preset;
    }
    return null;
  }

  List<ThemePreset> get customThemePresets {
    final raw = prefs.getString(_customThemePresetsKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final presets = <ThemePreset>[];
      for (final entry in decoded) {
        final preset = ThemePreset.fromMap(entry);
        if (preset != null) presets.add(preset);
      }
      return List.unmodifiable(presets);
    } catch (_) {
      return const [];
    }
  }

  /// Apply [preset] and remember which entry is selected.
  Future<void> selectThemePreset(ThemePreset preset) async {
    await prefs.setInt('themeColor', preset.colorValue);
    await prefs.setString(_themePresetIdKey, preset.id);
    refreshLinkedReadTheme();
    notifyListeners();
  }

  static const _themeAppliesToReaderKey = 'themeAppliesToReader';

  /// When on, switching presets also repaints the reader page background.
  bool get themeAppliesToReader =>
      prefs.getBool(_themeAppliesToReaderKey) ?? false;

  Future<void> setThemeAppliesToReader(bool value) async {
    await prefs.setBool(_themeAppliesToReaderKey, value);
    if (value) _applyReadThemeFromActivePreset();
    notifyListeners();
  }

  /// Repaint a linked reader page after any input that shapes its palette.
  void refreshLinkedReadTheme() {
    if (!themeAppliesToReader) return;
    _applyReadThemeFromActivePreset();
  }

  /// Temporary reading modes must leave the saved day palette intact.
  void _applyReadThemeFromActivePreset() {
    if (eInkMode || readingNightMode) return;
    final preset = activeThemePreset;
    if (preset == null) return;
    final brightness = _effectiveBrightness;
    var canvas = canvasForPreset(preset, brightness);
    if (brightness == Brightness.dark && trueDarkMode) {
      canvas = canvas.copyWith(background: Colors.black);
    }
    final current = readTheme;
    final background = _hexColor(canvas.background);
    final text = _hexColor(canvas.text);
    if (current.backgroundColor == background && current.textColor == text) {
      return;
    }
    saveReadThemeToPrefs(ReadTheme(
      id: null,
      backgroundColor: background,
      textColor: text,
      backgroundImagePath: current.backgroundImagePath,
    ));
  }

  // ============ Per-preset colour edits ============

  static const _themePresetOverridesKey = 'themePresetOverrides';

  Map<String, dynamic> _presetOverrides() {
    final raw = prefs.getString(_themePresetOverridesKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : {};
    } catch (_) {
      return {};
    }
  }

  bool presetHasOverride(String presetId) =>
      _presetOverrides().containsKey(presetId);

  /// Canvas for [preset] in [brightness] with the user's edits applied.
  ThemeCanvas canvasForPreset(ThemePreset preset, Brightness brightness) {
    final entry = _presetOverrides()[preset.id];
    if (entry is Map) {
      final canvas = ThemeCanvas.fromMap(
          entry[brightness == Brightness.dark ? 'dark' : 'light']);
      if (canvas != null) return canvas;
    }
    return preset.canvasFor(brightness);
  }

  Future<void> savePresetCanvasOverride(
      ThemePreset preset, Brightness brightness, ThemeCanvas canvas) async {
    final data = _presetOverrides();
    final previous = data[preset.id];
    final entry = previous is Map
        ? Map<String, dynamic>.from(previous)
        : <String, dynamic>{};
    entry[brightness == Brightness.dark ? 'dark' : 'light'] = canvas.toMap();
    data[preset.id] = entry;
    await prefs.setString(_themePresetOverridesKey, jsonEncode(data));
    if (activeThemePreset?.id == preset.id) refreshLinkedReadTheme();
    notifyListeners();
  }

  Future<void> resetPresetCanvasOverride(String presetId) async {
    final data = _presetOverrides();
    if (data.remove(presetId) == null) return;
    await _writePresetOverrides(data);
    if (activeThemePreset?.id == presetId) refreshLinkedReadTheme();
    notifyListeners();
  }

  Future<void> resetAllPresetOverrides() async {
    await prefs.remove(_themePresetOverridesKey);
    refreshLinkedReadTheme();
    notifyListeners();
  }

  Future<void> _writePresetOverrides(Map<String, dynamic> data) async {
    if (data.isEmpty) {
      await prefs.remove(_themePresetOverridesKey);
    } else {
      await prefs.setString(_themePresetOverridesKey, jsonEncode(data));
    }
  }

  Brightness get _effectiveBrightness => switch (themeMode) {
        ThemeMode.dark => Brightness.dark,
        ThemeMode.light => Brightness.light,
        ThemeMode.system =>
          WidgetsBinding.instance.platformDispatcher.platformBrightness,
      };

  static String _hexColor(Color color) =>
      color.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase();

  /// Insert or update a custom preset and select it.
  Future<void> saveCustomThemePreset(ThemePreset preset) async {
    final presets = [...customThemePresets];
    final index = presets.indexWhere((entry) => entry.id == preset.id);
    if (index >= 0) {
      presets[index] = preset;
    } else {
      presets.add(preset);
    }
    await _writeCustomThemePresets(presets);
    await selectThemePreset(preset);
  }

  Future<void> deleteCustomThemePreset(String id) async {
    final presets = [...customThemePresets];
    final removed = presets.where((preset) => preset.id != id).toList();
    if (removed.length == presets.length) return;
    await _writeCustomThemePresets(removed);
    if (themePresetId == id) await prefs.remove(_themePresetIdKey);
    notifyListeners();
  }

  Future<void> _writeCustomThemePresets(List<ThemePreset> presets) async {
    if (presets.isEmpty) {
      await prefs.remove(_customThemePresetsKey);
      return;
    }
    await prefs.setString(_customThemePresetsKey,
        jsonEncode([for (final preset in presets) preset.toMap()]));
  }

  Locale? get locale {
    return parseAppLocale(prefs.getString('locale'));
  }

  Locale get effectiveLocale => currentAppLocale(locale);

  Future<void> saveLocaleToPrefs(String localeCode) async {
    await prefs.setString('locale', localeCode);
    notifyListeners();
  }

  bool get scheduledTheme => prefs.getBool('scheduledTheme') ?? false;
  int get nightStartMinute =>
      (prefs.getInt('nightStartMinute') ?? 1320).clamp(0, 1439);
  int get nightEndMinute =>
      (prefs.getInt('nightEndMinute') ?? 420).clamp(0, 1439);
  bool get scheduledNight =>
      isScheduledNight(DateTime.now(), nightStartMinute, nightEndMinute);

  Future<void> saveThemeSchedule({bool? enabled, int? start, int? end}) async {
    if (start != null) {
      await prefs.setInt('nightStartMinute', start.clamp(0, 1439));
    }
    if (end != null) await prefs.setInt('nightEndMinute', end.clamp(0, 1439));
    if (enabled != null) await prefs.setBool('scheduledTheme', enabled);
    refreshLinkedReadTheme();
    notifyListeners();
  }

  ThemeMode get themeMode {
    if (scheduledTheme && !eInkMode) {
      return scheduledNight ? ThemeMode.dark : ThemeMode.light;
    }
    String themeMode = prefs.getString('themeMode') ?? 'system';
    switch (themeMode) {
      case 'dark':
        return ThemeMode.dark;
      case 'light':
        return ThemeMode.light;
      default:
        return ThemeMode.system;
    }
  }

  Future<void> saveThemeModeToPrefs(String themeMode) async {
    await prefs.setBool('scheduledTheme', false);
    await prefs.setString(
        'themeMode', themeMode == 'auto' ? 'system' : themeMode);
    refreshLinkedReadTheme();
    notifyListeners();
  }

  Future<void> saveBookStyleToPrefs(BookStyle bookStyle) async {
    await _writeStyleValue('readStyle', bookStyle.toJson());
    _instance.notifyListeners();
  }

  BookStyle get bookStyle {
    String? bookStyleJson = _styleValue<String>('readStyle');
    if (bookStyleJson == null) return BookStyle();
    return BookStyle.fromJson(bookStyleJson);
  }

  void removeBookStyle() {
    _writeStyleValue('readStyle', null);
    _instance.notifyListeners();
  }

  ReadTheme? get nightReadTheme {
    final raw = _styleValue<String>('nightReadTheme');
    if (raw == null) return null;
    return ReadTheme.fromJson(raw);
  }

  set nightReadTheme(ReadTheme? theme) {
    // Night colours are independent of the shared palette table and day image.
    final colors = theme == null
        ? null
        : ReadTheme(
            backgroundColor: theme.backgroundColor,
            textColor: theme.textColor,
            backgroundImagePath: '');
    _writeStyleValue('nightReadTheme', colors?.toJson());
    _instance.notifyListeners();
  }

  void saveReadThemeToPrefs(ReadTheme readTheme) {
    _writeStyleValue('readTheme', readTheme.toJson());
    _instance.notifyListeners();
  }

  ReadTheme get readTheme {
    String? readThemeJson = _styleValue<String>('readTheme');
    if (readThemeJson == null) {
      return ReadTheme(
          backgroundColor: ReadTheme.defaultBackgroundColor,
          textColor: ReadTheme.defaultTextColor,
          backgroundImagePath: '');
    }
    return ReadTheme.fromJson(readThemeJson);
  }

  void saveBeginDate() {
    String? beginDate = prefs.getString('beginDate');
    if (beginDate == null) {
      prefs.setString('beginDate', DateTime.now().toIso8601String());
    }
  }

  DateTime? get beginDate {
    String? beginDateStr = prefs.getString('beginDate');
    if (beginDateStr == null) return null;
    return DateTime.parse(beginDateStr);
  }

  // void saveWebdavInfo(Map webdavInfo) {
  //   prefs.setString('webdavInfo', jsonEncode(webdavInfo));
  //   notifyListeners();
  // }

  // Map get webdavInfo {
  //   String? webdavInfoJson = prefs.getString('webdavInfo');
  //   if (webdavInfoJson == null) {
  //     return {};
  //   }
  //   return jsonDecode(webdavInfoJson);
  // }

  // Sync protocol selection
  static bool get supportsICloud =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  bool get iCloudLibrarySelected =>
      supportsICloud && prefs.getBool('iCloudLibrarySelected') == true;

  String get _syncBackend =>
      iCloudLibrarySelected ? 'icloud' : syncProtocol ?? 'webdav';
  String get _bookFilesKey => 'bookFiles.$_syncBackend';
  bool get progressOnly => prefs.getBool('progressOnly.$_syncBackend') ?? false;
  Future<void> setProgressOnly(bool enabled) =>
      prefs.setBool('progressOnly.$_syncBackend', enabled);
  bool get syncBookFilesEnabled =>
      !progressOnly && (prefs.getBool(_bookFilesKey) ?? true);
  Future<void> setSyncBookFiles(bool enabled) =>
      prefs.setBool(_bookFilesKey, enabled);
  SyncScope get syncScope => progressOnly
      ? SyncScope.lightweight
      : syncBookFilesEnabled
          ? SyncScope.full
          : SyncScope.reading;

  // Retain each service's existing keys so upgrades need no migration.
  Future<void> setSyncScope(SyncScope scope) async {
    await Future.wait([
      if (scope != SyncScope.lightweight)
        setSyncBookFiles(scope == SyncScope.full),
      setProgressOnly(scope == SyncScope.lightweight),
    ]);
  }

  bool get readingDataOnly => !syncBookFilesEnabled;
  bool get syncsBookFiles => webdavStatus && syncBookFilesEnabled;

  String? get syncProtocol {
    return prefs.getString('syncProtocol');
  }

  set syncProtocol(String? protocol) {
    if (protocol != null) {
      prefs.setString('syncProtocol', protocol);
    } else {
      prefs.remove('syncProtocol');
    }
    notifyListeners();
  }

  Map<String, dynamic> getSyncInfo(SyncProtocol protocol) {
    String? syncInfoJson = prefs.getString('${protocol.name}Info');
    if (syncInfoJson == null) return {};
    return Map<String, dynamic>.from(jsonDecode(syncInfoJson));
  }

  setSyncInfo(SyncProtocol protocol, Map<String, dynamic>? info) {
    if (info != null) {
      prefs.setString('${protocol.name}Info', jsonEncode(info));
    } else {
      prefs.remove('${protocol.name}Info');
    }
    notifyListeners();
  }

  void saveWebdavStatus(bool status) {
    prefs.setBool('webdavStatus', status);
    notifyListeners();
  }

  bool get webdavStatus {
    return prefs.getBool('webdavStatus') ?? false;
  }

  void saveClearLogWhenStart(bool status) {
    prefs.setBool('clearLogWhenStart', status);
    notifyListeners();
  }

  bool get developerOptionsEnabled {
    return prefs.getBool("developerOptionsEnabled") ?? false;
  }

  set developerOptionsEnabled(bool value) {
    prefs.setBool("developerOptionsEnabled", value);
    notifyListeners();
  }

  List<StatisticsDashboardTileType> get statisticsDashboardTiles {
    final stored = prefs.getStringList(_statisticsDashboardTilesKey);
    if (stored == null || stored.isEmpty) {
      return List<StatisticsDashboardTileType>.from(
        defaultStatisticsDashboardTiles,
      );
    }
    final mapped = stored
        .map(_statisticsDashboardTileFromName)
        .whereType<StatisticsDashboardTileType>()
        .toList();
    if (mapped.isEmpty) {
      return List<StatisticsDashboardTileType>.from(
        defaultStatisticsDashboardTiles,
      );
    }
    return mapped;
  }

  bool get historyOpenBookDirectly =>
      prefs.getBool('historyOpenBookDirectly') ?? false;

  set historyOpenBookDirectly(bool value) {
    prefs.setBool('historyOpenBookDirectly', value);
    notifyListeners();
  }

  set statisticsDashboardTiles(List<StatisticsDashboardTileType> tiles) {
    prefs.setStringList(
      _statisticsDashboardTilesKey,
      tiles.map((e) => e.name).toList(),
    );
    notifyListeners();
  }

  StatisticsDashboardTileType? _statisticsDashboardTileFromName(String name) {
    try {
      return StatisticsDashboardTileType.values
          .firstWhere((element) => element.name == name);
    } catch (_) {
      return null;
    }
  }

  bool get clearLogWhenStart {
    return prefs.getBool('clearLogWhenStart') ?? true;
  }

  bool get logFormatEnabled => prefs.getBool('logFormatEnabled') ?? true;

  set logFormatEnabled(bool status) {
    prefs.setBool('logFormatEnabled', status);
    notifyListeners();
  }

  bool get useOriginalCoverRatio {
    return prefs.getBool('useOriginalCoverRatio') ?? false;
  }

  set useOriginalCoverRatio(bool value) {
    prefs.setBool('useOriginalCoverRatio', value);
    notifyListeners();
  }

  void saveHideStatusBar(bool status) {
    _writeStyleValue('hideStatusBar', status);
    _instance.notifyListeners();
  }

  bool get hideStatusBar {
    return _styleValue<bool>('hideStatusBar') ?? true;
  }

  bool get readerFullscreen => _styleValue<bool>('readerFullscreen') ?? false;
  Future<void> saveReaderFullscreen(bool value) async {
    await _writeStyleValue('readerFullscreen', value);
    _instance.notifyListeners();
  }

  AppLayoutMode get appLayoutMode => AppLayoutMode.values.firstWhere(
        (mode) => mode.name == prefs.getString('appLayoutMode'),
        orElse: () => AppLayoutMode.auto,
      );

  set appLayoutMode(AppLayoutMode mode) {
    prefs.setString('appLayoutMode', mode.name);
    notifyListeners();
  }

  set autoHideBottomBar(bool status) {
    prefs.setBool('autoHideBottomBar', status);
    notifyListeners();
  }

  bool get autoHideBottomBar {
    return prefs.getBool('autoHideBottomBar') ?? false;
  }

  set awakeTime(int minutes) {
    _writeStyleValue('awakeTime', minutes);
    _instance.notifyListeners();
  }

  int get awakeTime {
    return _styleValue<int>('awakeTime') ?? 5;
  }

  /// 每日打卡所需阅读时长（分钟）。
  ///
  /// - `0`：沿用旧口径，当天只要产生过阅读记录即算打卡
  /// - `>0`：当天（跨书累计）阅读时长达到该值才计入连续阅读
  ///
  /// 该值只影响「打卡/连击」的判定，不会修改任何原始阅读时长数据。
  set dailyCheckInMinutes(int minutes) {
    prefs.setInt('dailyCheckInMinutes', minutes.clamp(0, 120));
    notifyListeners();
  }

  int get dailyCheckInMinutes {
    return (prefs.getInt('dailyCheckInMinutes') ?? 10).clamp(0, 120);
  }

  set lastShowUpdate(DateTime time) {
    prefs.setString('lastShowUpdate', time.toIso8601String());
    notifyListeners();
  }

  DateTime get lastShowUpdate {
    String? lastShowUpdateStr = prefs.getString('lastShowUpdate');
    if (lastShowUpdateStr == null) return DateTime(1970, 1, 1);
    return DateTime.parse(lastShowUpdateStr);
  }

  set pageTurningType(int type) {
    _writeStyleValue('pageTurningType', type);
    _instance.notifyListeners();
  }

  int get pageTurningType {
    return _styleValue<int>('pageTurningType') ?? 0;
  }

  set annotationType(String style) {
    prefs.setString('annotationType', style);
    notifyListeners();
  }

  String get annotationType {
    return prefs.getString('annotationType') ?? 'highlight';
  }

  set annotationColor(String color) {
    prefs.setString('annotationColor', color);
    notifyListeners();
  }

  String get annotationColor {
    return prefs.getString('annotationColor') ?? '66CCFF';
  }

  set ttsVolume(double volume) {
    prefs.setDouble('ttsVolume', volume);
    notifyListeners();
  }

  double get ttsVolume {
    return prefs.getDouble('ttsVolume') ?? 1.0;
  }

  TtsBufferSettings get ttsBufferSettings {
    try {
      final raw = prefs.getString('ttsBufferSettings');
      if (raw != null) {
        return TtsBufferSettings.fromMap(
            Map<String, dynamic>.from(jsonDecode(raw) as Map));
      }
    } catch (_) {
      // Old/invalid synced preferences must not prevent speech startup.
    }
    return const TtsBufferSettings();
  }

  set ttsBufferSettings(TtsBufferSettings settings) {
    final valid = TtsBufferSettings.fromMap(settings.toMap());
    prefs.setString('ttsBufferSettings', jsonEncode(valid.toMap()));
    notifyListeners();
  }

  set ttsPitch(double pitch) {
    prefs.setDouble('ttsPitch', pitch);
    notifyListeners();
  }

  double get ttsPitch {
    return prefs.getDouble('ttsPitch') ?? 1.0;
  }

  set ttsRate(double rate) {
    prefs.setDouble('ttsRate', rate);
    notifyListeners();
  }

  double get ttsRate {
    final saved = prefs.getDouble('ttsRate');
    if (saved != null) return saved;
    if (!kIsWeb &&
        defaultTargetPlatform == TargetPlatform.iOS &&
        ttsService == 'system') {
      return 1.0;
    }
    return 0.6;
  }

  void setTtsVoiceModel(String serviceId, String shortName) {
    prefs.setString('ttsVoiceModel_$serviceId', shortName);
    notifyListeners();
  }

  void removeTtsVoiceModel(String serviceId) {
    prefs.remove('ttsVoiceModel_$serviceId');
    notifyListeners();
  }

  String getTtsVoiceModel(String serviceId) {
    return prefs.getString('ttsVoiceModel_$serviceId') ?? '';
  }

  // ============ Multi-speaker narration ============

  static const _ttsRoleConfigKey = 'ttsRoleConfig';
  static String _ttsRoleBookKey(int bookId) => 'ttsRoleBook_$bookId';

  Map<String, dynamic> _ttsRoleValues(String key) {
    try {
      final value = jsonDecode(prefs.getString(key) ?? '{}');
      return value is Map ? Map<String, dynamic>.from(value) : {};
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveTtsRoleValue(
      String key, Map<String, dynamic>? value) async {
    final services = _ttsRoleValues(key);
    if (value == null) {
      services.remove(ttsService);
    } else {
      services[ttsService] = value;
    }
    if (services.isEmpty) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, jsonEncode(services));
    }
    notifyListeners();
  }

  // Voice IDs belong to a service; never send one provider's IDs to another.
  TtsRoleConfig get ttsRoleConfig =>
      TtsRoleConfig.fromMap(_ttsRoleValues(_ttsRoleConfigKey)[ttsService]);

  Future<void> saveTtsRoleConfig(TtsRoleConfig config) => _saveTtsRoleValue(
      _ttsRoleConfigKey,
      config == TtsRoleConfig.disabled ? null : config.toMap());

  TtsRoleBookOverride ttsRoleBookOverride(int? bookId) => bookId == null
      ? const TtsRoleBookOverride()
      : TtsRoleBookOverride.fromMap(
          _ttsRoleValues(_ttsRoleBookKey(bookId))[ttsService]);

  Future<void> saveTtsRoleBookOverride(
      int? bookId, TtsRoleBookOverride override) async {
    if (bookId == null) return;
    await _saveTtsRoleValue(
        _ttsRoleBookKey(bookId), override.isEmpty ? null : override.toMap());
  }

  /// Effective configuration for [bookId]; also what narration consumes.
  TtsRoleConfig ttsRoleConfigForBook(int? bookId) =>
      ttsRoleBookOverride(bookId).resolve(ttsRoleConfig);

  set ttsService(String serviceId) {
    prefs.setString('ttsService', serviceId);
    notifyListeners();
  }

  /// The selected speech service id.
  ///
  /// Retired providers ('aliyun'/'azure') are registry aliases of 'system', so a
  /// value written by an older installation still resolves. The stored token is
  /// left alone: P2 reads old tokens and writes old tokens.
  String get ttsService {
    String? service = prefs.getString('ttsService');
    if (service != null) return _normalizeTtsService(service);

    // Migration/Fallback
    bool isSystem = prefs.getBool('isSystemTts') ??
        true; // Default to system if nothing set
    if (!isSystem) {
      // Check if there was an online service set
      String? online = prefs.getString('onlineTtsService');
      if (online != null) return _normalizeTtsService(online);
    }
    return 'system';
  }

  /// Maps a stored id onto a service this build can run.
  static String _normalizeTtsService(String id) =>
      TtsRegistry.current.resolveService(id)?.name ?? 'system';

  Map<String, dynamic> getOnlineTtsConfig(String serviceId) {
    String? json = prefs.getString('onlineTtsConfig_$serviceId');
    if (json == null) return {};
    try {
      return jsonDecode(json) as Map<String, dynamic>;
    } catch (e) {
      return {};
    }
  }

  Future<void> saveOnlineTtsConfig(
      String serviceId, Map<String, dynamic> config) async {
    await prefs.setString('onlineTtsConfig_$serviceId', jsonEncode(config));
    notifyListeners();
  }

  set pageTurnStyle(PageTurn style) {
    _writeStyleValue('pageTurnStyle', style.name);
    _instance.notifyListeners();
  }

  bool get pageCurl => _styleValue<bool>('pageCurl') ?? false;
  set pageCurl(bool value) {
    _writeStyleValue('pageCurl', value);
    _instance.notifyListeners();
  }

  bool get autoScrollEnabled => _styleValue<bool>('autoScrollEnabled') ?? false;
  set autoScrollEnabled(bool value) {
    _writeStyleValue('autoScrollEnabled', value);
    _instance.notifyListeners();
  }

  double get autoScrollSpeed {
    final value = _styleValue<num>('autoScrollSpeed');
    return value != null && value.isFinite
        ? (value.toDouble().clamp(.1, 4) * 10).round() / 10
        : 1;
  }

  set autoScrollSpeed(double value) {
    if (!value.isFinite) return;
    _writeStyleValue('autoScrollSpeed', (value.clamp(.1, 4) * 10).round() / 10);
    _instance.notifyListeners();
  }

  bool get tapOnlyPageTurn => _styleValue<bool>('tapOnlyPageTurn') ?? false;

  bool get continuousScroll => _styleValue<bool>('continuousScroll') ?? true;

  bool get scrollAutoAlign => _styleValue<bool>('scrollAutoAlign') ?? true;

  set scrollAutoAlign(bool value) {
    _writeStyleValue('scrollAutoAlign', value);
    _instance.notifyListeners();
  }

  set continuousScroll(bool value) {
    _writeStyleValue('continuousScroll', value);
    _instance.notifyListeners();
  }

  bool get longPressSelectParagraph =>
      _styleValue<bool>('longPressSelectParagraph') ?? false;

  set longPressSelectParagraph(bool value) {
    _writeStyleValue('longPressSelectParagraph', value);
    _instance.notifyListeners();
  }

  int get scrollPagePercent {
    final value = _styleValue<int>('scrollPagePercent');
    return value is int ? value.clamp(80, 100).toInt() : 80;
  }

  set scrollPagePercent(int value) {
    _writeStyleValue('scrollPagePercent', value.clamp(80, 100).toInt());
    _instance.notifyListeners();
  }

  set tapOnlyPageTurn(bool value) {
    _writeStyleValue('tapOnlyPageTurn', value);
    _instance.notifyListeners();
  }

  PageTurn get pageTurnStyle {
    String? style = _styleValue<String>('pageTurnStyle');
    if (style == null) return PageTurn.slide;
    return PageTurn.values.firstWhere((element) => element.name == style);
  }

  set font(FontModel font) {
    _writeStyleValue('font', font.toJson());
    _instance.notifyListeners();
  }

  FontModel get font {
    String? fontJson = _styleValue<String>('font');
    if (fontJson == null) {
      final context = navigatorKey.currentContext!;
      return FontModel(
          label: L10n.of(context).followBook, name: 'book', path: 'book');
    }
    return FontModel.fromJson(fontJson);
  }

  /// Null keeps the legacy single-font behavior. Font files remain local.
  FontModel? get englishFont {
    final raw = _styleValue<String>('englishFont');
    if (raw == null) return null;
    try {
      return FontModel.fromJson(raw);
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  set englishFont(FontModel? value) {
    if (value == null) {
      _writeStyleValue('englishFont', null);
    } else {
      _writeStyleValue('englishFont', value.toJson());
    }
    _instance.notifyListeners();
  }

  set trueDarkMode(bool status) {
    prefs.setBool('trueDarkMode', status);
    refreshLinkedReadTheme();
    notifyListeners();
  }

  bool get trueDarkMode {
    return prefs.getBool('trueDarkMode') ?? false;
  }

  int get eInkRefreshPages =>
      (prefs.getInt('eInkRefreshPages') ?? 10).clamp(0, 100);

  Future<void> setEInkRefreshPages(int value) async {
    if (!await prefs.setInt('eInkRefreshPages', value.clamp(0, 100))) {
      throw StateError('Could not save refresh interval');
    }
    notifyListeners();
  }

  set eInkMode(bool status) {
    prefs.setBool('eInkMode', status);
    refreshLinkedReadTheme();
    notifyListeners();
  }

  bool get eInkMode {
    return prefs.getBool('eInkMode') ?? false;
  }

  bool get eInkDisableAnimations =>
      prefs.getBool('eInkDisableAnimations') ?? true;

  set eInkDisableAnimations(bool value) {
    prefs.setBool('eInkDisableAnimations', value);
    notifyListeners();
  }

  bool get eInkMotionDisabled => eInkMode && eInkDisableAnimations;

  set translateService(TranslateService service) {
    prefs.setString('translateService', service.name);
    notifyListeners();
  }

  TranslateService get translateService {
    return getTranslateService(
        prefs.getString('translateService') ?? 'microsoftFree');
  }

  set translateFrom(LangListEnum from) {
    prefs.setString('translateFrom', from.code);
    notifyListeners();
  }

  LangListEnum get translateFrom {
    return getLang(prefs.getString('translateFrom') ?? 'auto');
  }

  set translateTo(LangListEnum to) {
    prefs.setString('translateTo', to.code);
    notifyListeners();
  }

  LangListEnum get translateTo {
    return getLang(prefs.getString('translateTo') ?? getCurrentLanguageCode());
  }

  set autoTranslateSelection(bool status) {
    _writeStyleValue('autoTranslateSelection', status);
    _instance.notifyListeners();
  }

  bool get autoTranslateSelection {
    return _styleValue<bool>('autoTranslateSelection') ?? false;
  }

  /// Keep the existing storage key for backups and saved preferences.
  set showLastReadingTime(bool status) {
    _writeStyleValue('showReadingIntervals', status);
    _instance.notifyListeners();
  }

  bool get showLastReadingTime {
    return _styleValue<bool>('showReadingIntervals') ?? true;
  }

  bool get doubleClickDeleteMark =>
      _styleValue<bool>('doubleClickDeleteMark') ?? false;

  set doubleClickDeleteMark(bool value) {
    _writeStyleValue('doubleClickDeleteMark', value);
    _instance.notifyListeners();
  }

  set autoMarkSelection(bool status) {
    _writeStyleValue('autoMarkSelection', status);
    _instance.notifyListeners();
  }

  bool get autoMarkSelection {
    return _styleValue<bool>('autoMarkSelection') ?? false;
  }

  set fullTextTranslateService(TranslateService service) {
    if (service.isWebView) {
      throw ArgumentError.value(service, 'service',
          'Web pages cannot provide automatic full-text translation');
    }
    prefs.setString('fullTextTranslateService', service.name);
    notifyListeners();
  }

  TranslateService get fullTextTranslateService {
    final serviceName =
        prefs.getString('fullTextTranslateService') ?? 'microsoftFree';
    if (serviceName == 'microsoft') {
      prefs.setString('fullTextTranslateService', 'microsoftApi');
      return TranslateService.microsoftApi;
    }
    final service = getTranslateService(serviceName);
    return service.isWebView ? TranslateService.microsoftFree : service;
  }

  set translationAiService(String identifier) {
    prefs.setString('translationAiService', identifier);
    notifyListeners();
  }

  String get readerToolbar => prefs.getString('readerToolbar') ?? '{}';
  set readerToolbar(String value) {
    prefs.setString('readerToolbar', value);
    notifyListeners();
  }

  String get languageTranslationTextStyle =>
      prefs.getString('languageTranslationTextStyle') ?? '{}';
  set languageTranslationTextStyle(String value) {
    prefs.setString('languageTranslationTextStyle', value);
    notifyListeners();
  }

  int get languageTranslationPrefetchPages => _translationPrefetchPages(false);
  set languageTranslationPrefetchPages(int value) =>
      _setTranslationPrefetchPages(false, value);

  String get classicalTranslationTextStyle =>
      prefs.getString('classicalTranslationTextStyle') ?? '{}';
  set classicalTranslationTextStyle(String value) {
    prefs.setString('classicalTranslationTextStyle', value);
    notifyListeners();
  }

  int get classicalTranslationPrefetchPages => _translationPrefetchPages(true);
  set classicalTranslationPrefetchPages(int value) =>
      _setTranslationPrefetchPages(true, value);

  static String _translationPrefetchPrefix(bool classical) => classical
      ? 'classicalTranslationPrefetch'
      : 'languageTranslationPrefetch';

  int _translationPrefetchPages(bool classical) =>
      (prefs.getInt('${_translationPrefetchPrefix(classical)}Pages') ?? 0)
          .clamp(0, 5);

  int translationPrefetchPageCount({required bool classical}) {
    final enabledPages = _translationPrefetchPages(classical);
    if (enabledPages > 0) return enabledPages;
    final remembered =
        prefs.get('${_translationPrefetchPrefix(classical)}RememberedPages');
    return remembered is int && remembered >= 1 && remembered <= 5
        ? remembered
        : 3;
  }

  Map<String, int> _translationPrefetchChanges(bool classical, int pages) {
    final prefix = _translationPrefetchPrefix(classical);
    final previous = _translationPrefetchPages(classical);
    return {
      if (pages == 0 && previous > 0) '${prefix}RememberedPages': previous,
      '${prefix}Pages': pages,
    };
  }

  void _setTranslationPrefetchPages(bool classical, int value) {
    _translationPrefetchChanges(classical, value.clamp(0, 5))
        .forEach(prefs.setInt);
    notifyListeners();
  }

  Future<void>? _translationPrefetchWrites;

  Future<void> saveTranslationPrefetch(
      {required bool classical, required int pages}) async {
    if (pages < 0 || pages > 5) throw ArgumentError.value(pages, 'pages');
    Future<void> save() async {
      final changes = _translationPrefetchChanges(classical, pages);
      final previous = {for (final key in changes.keys) key: prefs.getInt(key)};
      try {
        for (final entry in changes.entries) {
          if (!await prefs.setInt(entry.key, entry.value)) {
            throw StateError('Could not save translation prefetch');
          }
        }
      } catch (_) {
        for (final entry in previous.entries) {
          final value = entry.value;
          try {
            if (value == null) {
              await prefs.remove(entry.key);
            } else {
              await prefs.setInt(entry.key, value);
            }
          } catch (_) {
            // Restore each cached value even if storage is unavailable.
          }
        }
        rethrow;
      }
      notifyListeners();
    }

    final pending = _translationPrefetchWrites;
    final operation = pending == null ? save() : pending.then((_) => save());
    final tail =
        operation.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    _translationPrefetchWrites = tail;
    try {
      await operation;
    } finally {
      if (identical(_translationPrefetchWrites, tail)) {
        _translationPrefetchWrites = null;
      }
    }
  }

  ClassicalTranslationDirection get classicalTranslationDirection =>
      ClassicalTranslationDirection.values.firstWhere(
          (e) => e.name == prefs.getString('classicalTranslationDirection'),
          orElse: () => ClassicalTranslationDirection.toModern);
  set classicalTranslationDirection(ClassicalTranslationDirection value) {
    prefs.setString('classicalTranslationDirection', value.name);
    notifyListeners();
  }

  ClassicalTranslationEngine get classicalTranslationEngine =>
      ClassicalTranslationEngine.values.firstWhere(
          (e) => e.name == prefs.getString('classicalTranslationEngine'),
          orElse: () => ClassicalTranslationEngine.ai);
  set classicalTranslationEngine(ClassicalTranslationEngine value) {
    prefs.setString('classicalTranslationEngine', value.name);
    notifyListeners();
  }

  String get classicalTranslationAiService =>
      prefs.getString('classicalTranslationAiService') ?? translationAiService;
  set classicalTranslationAiService(String value) {
    prefs.setString('classicalTranslationAiService', value);
    notifyListeners();
  }

  Map<String, String> get classicalTranslationConfig {
    try {
      return Map<String, String>.from(jsonDecode(
          prefs.getString('translateServiceConfig_classical') ?? '{}') as Map);
    } catch (_) {
      return {};
    }
  }

  set classicalTranslationConfig(Map<String, String> value) {
    prefs.setString('translateServiceConfig_classical', jsonEncode(value));
    notifyListeners();
  }

  /// AI endpoint/model used only for translation, matching ReadAny's separate
  /// translation-model selector. Falls back to the default AI endpoint.
  String get translationAiService {
    final configured = prefs.getString('translationAiService');
    final providers = getAiProviders();
    if (providers.isEmpty) return selectedAiService;

    bool isUsable(dynamic item) {
      if (item is! Map) return false;
      final provider = Map<String, dynamic>.from(item);
      if (provider['enabled'] == false ||
          (provider['model']?.toString().trim().isEmpty ?? true)) {
        return false;
      }
      final keys = provider['apiKeys'];
      return keys is List &&
          keys.any((item) =>
              item is Map &&
              item['enabled'] != false &&
              (item['key']?.toString().trim().isNotEmpty ?? false));
    }

    final usable = providers.where(isUsable).toList(growable: false);
    if (usable.isEmpty) return selectedAiService;
    if (configured != null &&
        configured.isNotEmpty &&
        usable.any((item) => item is Map && item['id'] == configured)) {
      return configured;
    }
    final selected = selectedAiService;
    if (usable.any((item) => item is Map && item['id'] == selected)) {
      return selected;
    }
    return (usable.first as Map)['id']?.toString() ?? selected;
  }

  set fullTextTranslateFrom(LangListEnum from) {
    prefs.setString('fullTextTranslateFrom', from.code);
    notifyListeners();
  }

  LangListEnum get fullTextTranslateFrom {
    return getLang(prefs.getString('fullTextTranslateFrom') ?? 'auto');
  }

  set fullTextTranslateTo(LangListEnum to) {
    prefs.setString('fullTextTranslateTo', to.code);
    notifyListeners();
  }

  LangListEnum get fullTextTranslateTo {
    return getLang(
        prefs.getString('fullTextTranslateTo') ?? getCurrentLanguageCode());
  }

  set aiRpm(int rpm) {
    prefs.setInt('aiRpm', rpm < 0 ? 0 : rpm);
    notifyListeners();
  }

  /// Maximum AI requests per minute across all AI features. 0 means unlimited.
  int get aiRpm {
    // Migrate from old fullTextTranslateRpm key if present
    final legacy = prefs.getInt('fullTextTranslateRpm');
    if (legacy != null) {
      prefs.setInt('aiRpm', legacy);
      prefs.remove('fullTextTranslateRpm');
      return legacy;
    }
    return prefs.getInt('aiRpm') ?? 0;
  }

  // set convertChineseMode(ConvertChineseMode mode) {
  //   prefs.setString('convertChineseMode', mode.name);
  //   notifyListeners();
  // }

  // ConvertChineseMode get convertChineseMode {
  //   return getConvertChineseMode(
  //       prefs.getString('convertChineseMode') ?? 'none');
  // }

  set readingRules(ReadingRules rules) {
    _writeStyleValue('readingRules', rules.toJson().toString());
    _instance.notifyListeners();
  }

  ReadingRules get readingRules {
    String? rulesJson = _styleValue<String>('readingRules');
    if (rulesJson == null) {
      return ReadingRules(
        convertChineseMode: ConvertChineseMode.none,
        bionicReading: false,
      );
    }
    return ReadingRules.fromJson(rulesJson);
  }

  List<ChapterSplitRule> get chapterSplitCustomRules {
    final raw = prefs.getString(_chapterSplitCustomRulesKey);
    if (raw == null || raw.isEmpty) {
      return const [];
    }

    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded.map((entry) {
        if (entry is Map<String, dynamic>) {
          return ChapterSplitRule.fromMap(entry);
        }
        if (entry is Map) {
          return ChapterSplitRule.fromMap(Map<String, dynamic>.from(entry));
        }
        throw const FormatException('Invalid chapter split rule entry');
      }).toList();
    } catch (e) {
      AnxLog.warning('Prefs: Failed to decode custom chapter split rules. $e');

      return const [];
    }
  }

  set chapterSplitCustomRules(List<ChapterSplitRule> rules) {
    final encoded = jsonEncode(rules.map((rule) => rule.toMap()).toList());
    prefs.setString(_chapterSplitCustomRulesKey, encoded);
    notifyListeners();
  }

  List<ChapterSplitRule> get allChapterSplitRules {
    return [
      ...builtinChapterSplitRules,
      ...chapterSplitCustomRules,
    ];
  }

  String? get _storedChapterSplitRuleId {
    return prefs.getString(_chapterSplitSelectedRuleKey);
  }

  set _storedChapterSplitRuleId(String? id) {
    if (id == null) {
      prefs.remove(_chapterSplitSelectedRuleKey);
    } else {
      prefs.setString(_chapterSplitSelectedRuleKey, id);
    }
    notifyListeners();
  }

  ChapterSplitRule get activeChapterSplitRule {
    final selectedId = _storedChapterSplitRuleId;

    if (selectedId != null) {
      final builtin = findBuiltinChapterSplitRuleById(selectedId);
      if (builtin != null) {
        try {
          builtin.buildRegExp();
          return builtin;
        } catch (_) {}
      }

      final custom = chapterSplitCustomRules
          .where((rule) => rule.id == selectedId)
          .toList();
      if (custom.isNotEmpty) {
        final rule = custom.first;
        try {
          rule.buildRegExp();
          return rule;
        } catch (_) {}
      }
    }

    return getDefaultChapterSplitRule();
  }

  void selectChapterSplitRule(String id) {
    _storedChapterSplitRuleId = id;
  }

  String? get chapterSplitSelectedRuleId => _storedChapterSplitRuleId;

  void saveCustomChapterSplitRule(ChapterSplitRule rule) {
    if (rule.isBuiltin) {
      return;
    }

    final rules = List<ChapterSplitRule>.from(chapterSplitCustomRules);
    final index = rules.indexWhere((existing) => existing.id == rule.id);

    if (index >= 0) {
      rules[index] = rule;
    } else {
      rules.add(rule);
    }

    chapterSplitCustomRules = rules;
  }

  void deleteCustomChapterSplitRule(String id) {
    final rules = chapterSplitCustomRules
        .where((rule) => rule.id != id)
        .toList(growable: false);

    chapterSplitCustomRules = rules;

    if (_storedChapterSplitRuleId == id) {
      _storedChapterSplitRuleId = kDefaultChapterSplitRuleId;
    }
  }

  set windowInfo(WindowInfo info) {
    prefs.setString('windowInfo', jsonEncode(info.toJson()));
    notifyListeners();
  }

  WindowInfo get windowInfo {
    String? windowInfoJson = prefs.getString('windowInfo');
    if (windowInfoJson == null) {
      return const WindowInfo(x: 0, y: 0, width: 0, height: 0);
    }
    return WindowInfo.fromJson(jsonDecode(windowInfoJson));
  }

  /// Custom storage path for Windows/macOS
  String? get customStoragePath => prefs.getString('customStoragePath');

  set customStoragePath(String? value) {
    if (value == null) {
      prefs.remove('customStoragePath');
    } else {
      prefs.setString('customStoragePath', value);
    }
    notifyListeners();
  }

  void saveAiConfig(String identifier, Map<String, String> config) {
    prefs.setString('aiConfig_$identifier', jsonEncode(config));
    notifyListeners();
  }

  Map<String, String> getAiConfig(String identifier) {
    String? aiConfigJson = prefs.getString('aiConfig_$identifier');
    if (aiConfigJson == null) {
      return {};
    }
    Map<String, dynamic> decoded = jsonDecode(aiConfigJson);
    return decoded.map((key, value) => MapEntry(key, value.toString()));
  }

  set selectedAiService(String identifier) {
    saveSelectedAiService(identifier);
  }

  void saveSelectedAiService(String identifier, {bool notify = true}) {
    prefs.setString('selectedAiService', identifier);
    if (notify) notifyListeners();
  }

  String get selectedAiService {
    return prefs.getString('selectedAiService') ?? 'openai';
  }

  double get aiTemperature => prefs.getDouble('aiTemperature') ?? 0.7;

  set aiTemperature(double value) {
    prefs.setDouble('aiTemperature', value.clamp(0.0, 1.0));
    notifyListeners();
  }

  int get aiMaxTokens => prefs.getInt('aiMaxTokens') ?? 8192;

  set aiMaxTokens(int value) {
    prefs.setInt('aiMaxTokens', value.clamp(1024, 32768));
    notifyListeners();
  }

  int get aiContextTurns => prefs.getInt('aiContextTurns') ?? 8;

  set aiContextTurns(int value) {
    prefs.setInt('aiContextTurns', value.clamp(2, 30));
    notifyListeners();
  }

  bool get aiBudgetEnabled => prefs.getBool('aiBudgetEnabled') ?? false;

  set aiBudgetEnabled(bool value) {
    prefs.setBool('aiBudgetEnabled', value);
    notifyListeners();
  }

  String get aiBudgetCurrency =>
      (prefs.getString('aiBudgetCurrency') ?? 'CNY').toUpperCase();

  set aiBudgetCurrency(String value) {
    prefs.setString('aiBudgetCurrency', value.toUpperCase());
    notifyListeners();
  }

  double get aiBudgetAmount => prefs.getDouble('aiBudgetAmount') ?? 0;

  set aiBudgetAmount(double value) {
    prefs.setDouble('aiBudgetAmount', value.isFinite && value > 0 ? value : 0);
    notifyListeners();
  }

  int get aiBudgetWarnPercent => prefs.getInt('aiBudgetWarnPercent') ?? 80;

  set aiBudgetWarnPercent(int value) {
    prefs.setInt('aiBudgetWarnPercent', value.clamp(1, 100));
    notifyListeners();
  }

  bool get aiBudgetEnforce => prefs.getBool('aiBudgetEnforce') ?? true;

  set aiBudgetEnforce(bool value) {
    prefs.setBool('aiBudgetEnforce', value);
    notifyListeners();
  }

  /// What the live estimate shown while a reply streams contains: `tokens`
  /// (default) or `cost` (estimated spend including the request input).
  String get aiLiveEstimateMode {
    final value = prefs.getString('aiLiveEstimateMode');
    return value == 'cost' ? 'cost' : 'tokens';
  }

  set aiLiveEstimateMode(String value) {
    prefs.setString('aiLiveEstimateMode', value == 'cost' ? 'cost' : 'tokens');
    notifyListeners();
  }

  /// Where live estimates get their token counts: `builtin` (default, app
  /// heuristics plus learned calibration), `auto` (match a vocabulary from
  /// an installed ai:tokenizer plugin by provider/model) or a specific
  /// `<rule.id>` to force one vocabulary. The old value `tokenizer` is
  /// treated as `auto` for compatibility.
  String get aiEstimateSource {
    final value = prefs.getString('aiEstimateSource');
    if (value == null || value.isEmpty || value == 'builtin') return 'builtin';
    return value == 'tokenizer' ? 'auto' : value;
  }

  set aiEstimateSource(String value) {
    prefs.setString('aiEstimateSource', value.isEmpty ? 'builtin' : value);
    notifyListeners();
  }

  String get aiBudgetWarnedMonth =>
      prefs.getString('aiBudgetWarnedMonth') ?? '';

  set aiBudgetWarnedMonth(String value) {
    prefs.setString('aiBudgetWarnedMonth', value);
  }

  bool get vectorModelEnabled => prefs.getBool('vectorModelEnabled') ?? true;

  set vectorModelEnabled(bool value) {
    prefs.setBool('vectorModelEnabled', value);
    notifyListeners();
  }

  bool get autoVectorizeOnImport =>
      prefs.getBool('autoVectorizeOnImport') ?? false;

  set autoVectorizeOnImport(bool value) {
    prefs.setBool('autoVectorizeOnImport', value);
    notifyListeners();
  }

  String get vectorLocalModelId =>
      prefs.getString('vectorLocalModelId') ?? 'bge-small-zh-v1.5';

  String get ocrModelId =>
      OcrModels.byId(prefs.getString('ocrModelId') ?? '').id;
  bool get ocrVerticalEnabled => prefs.getBool('ocrVerticalEnabled') ?? false;
  Future<void> saveOcrVertical(bool enabled) async {
    if (!await prefs.setBool('ocrVerticalEnabled', enabled)) {
      throw StateError('Could not save OCR reading direction');
    }
    notifyListeners();
  }

  static const ocrPageTimeoutOptions = [15, 30, 60, 120];
  int get ocrPageTimeoutSeconds {
    final value = prefs.getInt('ocrPageTimeoutSeconds');
    return ocrPageTimeoutOptions.contains(value) ? value! : 30;
  }

  Duration get ocrPageTimeout => Duration(seconds: ocrPageTimeoutSeconds);

  Future<void> saveOcrPageTimeout(int seconds) async {
    if (!ocrPageTimeoutOptions.contains(seconds)) {
      throw ArgumentError.value(seconds);
    }
    if (!await prefs.setInt('ocrPageTimeoutSeconds', seconds)) {
      throw StateError('Could not save OCR page timeout');
    }
    notifyListeners();
  }

  bool get ocrPrecacheEnabled => prefs.getBool('ocrPrecacheEnabled') ?? false;
  int get ocrPrecachePages =>
      (prefs.getInt('ocrPrecachePages') ?? 3).clamp(1, 5);
  Future<void> saveOcrPrecache({bool? enabled, int? pages}) async {
    if (pages != null && (pages < 1 || pages > 5)) {
      throw ArgumentError.value(pages);
    }
    if (enabled != null &&
        !await prefs.setBool('ocrPrecacheEnabled', enabled)) {
      throw StateError('Could not save OCR prefetch');
    }
    if (pages != null && !await prefs.setInt('ocrPrecachePages', pages)) {
      throw StateError('Could not save OCR prefetch');
    }
    notifyListeners();
  }

  String get ocrModelDownloadSource =>
      prefs.getString('ocrModelDownloadSource') == 'gitee'
          ? 'gitee'
          : 'upstream';

  Future<void> saveOcrModelSettings(
      {required String model, required String source}) async {
    if (!OcrModels.all.any((m) => m.id == model) ||
        !['upstream', 'gitee'].contains(source)) {
      throw const FormatException('Unsupported OCR model or download source');
    }
    final previousModel = prefs.getString('ocrModelId');
    final previousSource = prefs.getString('ocrModelDownloadSource');
    try {
      if (!await prefs.setString('ocrModelId', model) ||
          !await prefs.setString('ocrModelDownloadSource', source)) {
        throw StateError('Could not save OCR model settings');
      }
    } catch (_) {
      for (final entry in {
        'ocrModelId': previousModel,
        'ocrModelDownloadSource': previousSource,
      }.entries) {
        if (entry.value == null) {
          await prefs.remove(entry.key);
        } else {
          await prefs.setString(entry.key, entry.value!);
        }
      }
      notifyListeners();
      rethrow;
    }
    notifyListeners();
  }

  String get vectorModelDownloadSource =>
      prefs.getString('vectorModelDownloadSource') == 'gitee'
          ? 'gitee'
          : 'huggingFace';

  set vectorModelDownloadSource(String value) {
    prefs.setString('vectorModelDownloadSource',
        value == 'gitee' ? 'gitee' : 'huggingFace');
    notifyListeners();
  }

  set vectorLocalModelId(String value) {
    prefs.setString('vectorLocalModelId', value);
    notifyListeners();
  }

  void deleteAiConfig(String identifier) {
    prefs.remove('aiConfig_$identifier');
    notifyListeners();
  }

  void saveAiProviders(List<dynamic> providers, {bool notify = true}) {
    final jsonList = providers.map((p) {
      // Handle both AiProvider objects and already-serialized maps
      if (p is Map<String, dynamic>) {
        return p;
      } else {
        return p.toJson();
      }
    }).toList();
    prefs.setString('aiProviders', jsonEncode(jsonList));
    if (notify) notifyListeners();
  }

  List<dynamic> getAiProviders() {
    String? jsonString = prefs.getString('aiProviders');
    if (jsonString == null) {
      return [];
    }
    try {
      final List<dynamic> decoded = jsonDecode(jsonString);
      // Import will be handled in ai_providers.dart to avoid circular dependency
      return decoded;
    } catch (e) {
      return [];
    }
  }

  void saveAiPrompt(AiPrompts identifier, String prompt) {
    final key = 'aiPrompt_${identifier.name}';
    if (readingPromptOverride(key, prompt) == null) {
      prefs.remove(key);
    } else {
      prefs.setString(key, prompt);
    }
    notifyListeners();
  }

  String getAiPrompt(AiPrompts identifier, {Locale? locale}) {
    String? aiPrompt = prefs.getString('aiPrompt_${identifier.name}');
    if (aiPrompt == null || identifier.isDefaultPrompt(aiPrompt)) {
      return identifier.localizedPrompt(locale ?? effectiveLocale);
    }
    return aiPrompt;
  }

  void deleteAiPrompt(AiPrompts identifier) {
    prefs.remove('aiPrompt_${identifier.name}');
    notifyListeners();
  }

  /// Tool ids the user enabled.
  ///
  /// Unknown ids are **kept** (P2): a tool this build does not ship may belong
  /// to a newer version, and dropping it here would lose the selection. Tools
  /// are filtered when they are built, not when they are read. An empty stored
  /// list therefore means "the user enabled nothing", which is distinct from a
  /// missing key ("never configured" → defaults).
  List<String> get enabledAiToolIds {
    final stored = prefs.getStringList(_enabledAiToolsKey);
    if (stored == null) {
      return AiToolRegistry.current.defaultEnabledToolIds();
    }
    if (stored.isEmpty) {
      _markReadingRoundsDefaulted();
      return const [];
    }
    final sanitized = AiToolRegistry.current.sanitizeIds(stored);
    if (prefs.getBool(_aiToolsReadingRoundsDefaultedKey) == true) {
      return sanitized;
    }
    // One-time upgrade for profiles saved before the reading-rounds tool was
    // added: keep every existing choice and add the new tool once. Once the
    // marker is stored, turning the tool off again stays off.
    final migrated = sanitized.contains(_readingRoundsToolId)
        ? sanitized
        : [...sanitized, _readingRoundsToolId];
    prefs.setStringList(_enabledAiToolsKey, migrated);
    _markReadingRoundsDefaulted();
    return migrated;
  }

  void _markReadingRoundsDefaulted() {
    if (prefs.getBool(_aiToolsReadingRoundsDefaultedKey) != true) {
      prefs.setBool(_aiToolsReadingRoundsDefaultedKey, true);
    }
  }

  set enabledAiToolIds(List<String> ids) {
    prefs.setStringList(
      _enabledAiToolsKey,
      AiToolRegistry.current.sanitizeIds(ids),
    );
    _markReadingRoundsDefaulted();
    notifyListeners();
  }

  bool isAiToolEnabled(String id) {
    return enabledAiToolIds.contains(id);
  }

  void resetEnabledAiTools() {
    prefs.remove(_enabledAiToolsKey);
    prefs.remove(_aiToolsReadingRoundsDefaultedKey);
    notifyListeners();
  }

  bool shouldShowHint(HintKey key) {
    return prefs.getBool('hint_${key.code}') ?? true;
  }

  void setShowHint(HintKey key, bool value) {
    prefs.setBool('hint_${key.code}', value);
    notifyListeners();
  }

  void resetHints() {
    for (final hint in HintKey.values) {
      prefs.remove('hint_${hint.code}');
    }
    notifyListeners();
  }

  set autoSummaryPreviousContent(bool status) {
    prefs.setBool('autoSummaryPreviousContent', status);
    notifyListeners();
  }

  bool get autoSummaryPreviousContent {
    return prefs.getBool('autoSummaryPreviousContent') ?? false;
  }

  set autoAdjustReadingTheme(bool status) {
    _writeStyleValue('autoAdjustReadingTheme', status);
    _instance.notifyListeners();
  }

  bool get autoAdjustReadingTheme {
    return _styleValue<bool>('autoAdjustReadingTheme') ?? false;
  }

  // A non-destructive reading-only override. Keep the saved day colours,
  // background image and automatic-theme preference intact for restoration.
  bool get readingNightMode => scheduledTheme && !eInkMode
      ? scheduledNight
      : prefs.getBool('readingNightMode') ?? false;

  set readingNightMode(bool value) {
    prefs.setBool('readingNightMode', value);
    notifyListeners();
  }

  // User prompts - simple read/write methods
  List<UserPrompt> get userPrompts {
    final jsonString = prefs.getString(_userPromptsKey);
    if (jsonString == null || jsonString.isEmpty) return [];

    try {
      final List<dynamic> jsonList = jsonDecode(jsonString);
      return jsonList
          .map((json) => UserPrompt.fromJson(json as Map<String, dynamic>))
          .toList();
    } catch (e) {
      AnxLog.severe('Error loading user prompts: $e');
      return [];
    }
  }

  set userPrompts(List<UserPrompt> prompts) {
    final jsonList = prompts.map((p) => p.toJson()).toList();
    prefs.setString(_userPromptsKey, jsonEncode(jsonList));
    notifyListeners();
  }

  // Installed plugin registry. Package files live under `<basePath>/plugins`;
  // this key only stores records so settings backups carry installation state.
  PluginState get pluginState {
    final jsonString = prefs.getString(_pluginStateKey);
    if (jsonString == null || jsonString.isEmpty) return PluginState.empty;
    try {
      return PluginState.fromJson(jsonDecode(jsonString));
    } catch (error) {
      AnxLog.warning('Error loading plugin state: $error');
      return PluginState.empty;
    }
  }

  bool get experimentalPluginsEnabled =>
      prefs.getBool('experimentalPluginsEnabled') ?? true;

  Future<void> saveExperimentalPluginsEnabled(bool value) async {
    if (!await prefs.setBool('experimentalPluginsEnabled', value)) {
      throw StateError('Could not save experimental plugin consent');
    }
    notifyListeners();
  }

  String get pluginCatalogSource =>
      prefs.getString('pluginCatalogSource') == 'gitee' ? 'gitee' : 'github';

  Future<void> savePluginCatalogSource(String value) async {
    if (value != 'github' && value != 'gitee') {
      throw ArgumentError.value(value, 'value');
    }
    if (!await prefs.setString('pluginCatalogSource', value)) {
      throw StateError('Could not save plugin source');
    }
    notifyListeners();
  }

  Future<void> savePluginState(PluginState state) async {
    await _writePluginPreference(
        _pluginStateKey,
        prefs.getString(_pluginStateKey),
        jsonEncode(state.toJson()),
        prefs.setString,
        'Could not save plugin state');
    notifyListeners();
  }

  Future<void> _writePluginPreference<T>(
    String key,
    T? previous,
    T value,
    Future<bool> Function(String, T) write,
    String message,
  ) async {
    try {
      if (!await write(key, value)) throw StateError(message);
    } catch (_) {
      // SharedPreferences updates its cache before platform writes complete.
      try {
        if (previous == null) {
          await prefs.remove(key);
        } else {
          await write(key, previous);
        }
      } catch (error) {
        AnxLog.warning('Could not restore plugin preference $key: $error');
      }
      rethrow;
    }
  }

  /// Removes a plugin from the registry and deletes its saved settings.
  Future<void> removePluginData(String id) async {
    // Remove the registry entry first: an orphaned settings object is harmless,
    // while a deleted config with a surviving entry would look like data loss.
    await savePluginState(pluginState.remove(id));
    final configKey = '$_pluginConfigPrefix$id';
    try {
      if (!prefs.containsKey(configKey) || await prefs.remove(configKey)) {
        return;
      }
      AnxLog.warning('Could not remove plugin settings for $id');
    } catch (error) {
      AnxLog.warning('Could not remove plugin settings for $id: $error');
    }
  }

  /// Per-plugin settings overrides keyed by the manifest `settings[].key`.
  /// Missing keys fall back to the manifest default, so only changed values are
  /// stored and exported.
  Map<String, dynamic> pluginConfig(String id) {
    final raw = prefs.getString('$_pluginConfigPrefix$id');
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (error) {
      AnxLog.warning('Error loading plugin settings for $id: $error');
    }
    return {};
  }

  Future<void> savePluginConfig(String id, Map<String, dynamic> values) async {
    if (!await prefs.setString('$_pluginConfigPrefix$id', jsonEncode(values))) {
      throw StateError('Could not save plugin settings');
    }
    notifyListeners();
  }

  /// Device-local runtime permission grants, keyed by plugin id.
  ///
  /// Never exported: consent belongs to the device, so restoring a backup on
  /// another phone cannot silently re-grant a plugin access to the model key,
  /// the clipboard or the book text.
  Map<String, Set<String>> get pluginPermissions {
    final raw = prefs.getString(PluginPermissions.prefsKey);
    if (raw == null || raw.isEmpty) return const {};
    try {
      return PluginPermissions.decode(jsonDecode(raw));
    } catch (error) {
      AnxLog.warning('Error loading plugin permissions: $error');
      return const {};
    }
  }

  Future<void> savePluginPermissions(Map<String, Set<String>> grants) async {
    await _writePluginPreference(
        PluginPermissions.prefsKey,
        prefs.getString(PluginPermissions.prefsKey),
        PluginPermissions.encode(grants),
        prefs.setString,
        'Could not save plugin permissions');
    notifyListeners();
  }

  /// Plugins whose permission grants have already been decided once.
  ///
  /// Grandfathering an upgraded plugin's capabilities must happen exactly once:
  /// without this marker, a user who revokes every grant would have them handed
  /// back on the next start, because "no grants stored" is indistinguishable
  /// from "never seeded".
  Set<String> get pluginPermissionSeeded =>
      (prefs.getStringList(PluginPermissions.seededKey) ?? const []).toSet();

  Future<void> markPluginPermissionSeeded(String id) async {
    final seeded = pluginPermissionSeeded..add(id);
    await _writePluginPreference(
        PluginPermissions.seededKey,
        prefs.getStringList(PluginPermissions.seededKey),
        seeded.toList()..sort(),
        prefs.setStringList,
        'Could not record plugin permission seeding');
  }

  Future<void> clearPluginPermissionSeeded(String id) async {
    final seeded = pluginPermissionSeeded..remove(id);
    await _writePluginPreference(
        PluginPermissions.seededKey,
        prefs.getStringList(PluginPermissions.seededKey),
        seeded.toList()..sort(),
        prefs.setStringList,
        'Could not record plugin permission seeding');
  }

  bool get aiReadingSkillsVisible =>
      prefs.getBool('aiReadingSkillsVisible') ?? true;

  set aiReadingSkillsVisible(bool value) {
    prefs.setBool('aiReadingSkillsVisible', value);
    notifyListeners();
  }

  // Legacy callers are the reading-skills settings, not a global switch.
  bool get aiSkillTemplateDraft => aiDraftFor('reader');

  set aiSkillTemplateDraft(bool value) {
    setAiDraftFor('reader', value);
  }

  Map<String, bool> _aiDraftScreens() {
    try {
      final raw = jsonDecode(prefs.getString('aiDraftByScreen') ?? '{}');
      if (raw is Map) {
        return {
          for (final entry in raw.entries)
            if (entry.key is String && entry.value is bool)
              entry.key as String: entry.value as bool
        };
      }
    } catch (_) {/* Invalid local preferences retain the prior default. */}
    return {};
  }

  bool aiDraftFor(String screen, {bool? legacyDefault}) =>
      _aiDraftScreens()[screen] ??
      legacyDefault ??
      (prefs.get('aiSkillTemplateDraft') == true);

  void setAiDraftFor(String screen, bool value) {
    final screens = _aiDraftScreens()..[screen] = value;
    prefs.setString('aiDraftByScreen', jsonEncode(screens));
    notifyListeners();
  }

  double aiChatFontSizeFor(String screen, {double? fallback}) {
    final value = _aiChatAppearance()[screen];
    return value is num && value.isFinite
        ? value.toDouble().clamp(10.0, 24.0)
        : fallback ?? aiChatFontSize;
  }

  Map<String, dynamic> _aiChatAppearance() {
    try {
      return Map<String, dynamic>.from(
          jsonDecode(prefs.getString('aiChatAppearanceByScreen') ?? '{}')
              as Map);
    } catch (_) {
      return {};
    }
  }

  void setAiChatFontSizeFor(String screen, double value) {
    if (!value.isFinite) return;
    final screens = _aiChatAppearance()..[screen] = value.clamp(10.0, 24.0);
    prefs.setString('aiChatAppearanceByScreen', jsonEncode(screens));
    notifyListeners();
  }

  List<String> get readAnySkillOrder {
    try {
      return prefs.getStringList('readAnySkillOrder') ?? const [];
    } catch (_) {
      return const [];
    }
  }

  set readAnySkillOrder(List<String> value) {
    prefs.setStringList('readAnySkillOrder', List<String>.from(value));
    notifyListeners();
  }

  Map<String, bool> get readAnySkillStates {
    final jsonString = prefs.getString(_readAnySkillStatesKey);
    if (jsonString == null || jsonString.isEmpty) return const {};
    try {
      final values = jsonDecode(jsonString) as Map<String, dynamic>;
      return values.map((key, value) => MapEntry(key, value == true));
    } catch (error) {
      AnxLog.warning('Error loading ReadAny skill states: $error');
      return const {};
    }
  }

  bool isReadAnySkillEnabled(String skillId) {
    return readAnySkillStates[skillId] ?? true;
  }

  void setReadAnySkillEnabled(String skillId, bool enabled) {
    final states = Map<String, bool>.from(readAnySkillStates);
    states[skillId] = enabled;
    prefs.setString(_readAnySkillStatesKey, jsonEncode(states));
    notifyListeners();
  }

  Map<String, String> get readAnySkillPrompts {
    final jsonString = prefs.getString(_readAnySkillPromptsKey);
    if (jsonString == null || jsonString.isEmpty) return const {};
    try {
      final values = jsonDecode(jsonString) as Map<String, dynamic>;
      return values.map((key, value) => MapEntry(key, value.toString()));
    } catch (error) {
      AnxLog.warning('Error loading AI reading skill prompts: $error');
      return const {};
    }
  }

  String getReadAnySkillPrompt(String skillId, String defaultPrompt) {
    final saved = readAnySkillPrompts[skillId]?.trim();
    return saved == null || saved.isEmpty ? defaultPrompt : saved;
  }

  void setReadAnySkillPrompt(String skillId, String prompt) {
    final prompts = Map<String, String>.from(readAnySkillPrompts);
    prompts[skillId] = prompt;
    final overrides =
        readingPromptOverride(_readAnySkillPromptsKey, jsonEncode(prompts));
    if (overrides == null) {
      prefs.remove(_readAnySkillPromptsKey);
    } else {
      prefs.setString(_readAnySkillPromptsKey, overrides as String);
    }
    notifyListeners();
  }

  void resetReadAnySkillPrompt(String skillId) {
    final prompts = Map<String, String>.from(readAnySkillPrompts)
      ..remove(skillId);
    prefs.setString(_readAnySkillPromptsKey, jsonEncode(prompts));
    notifyListeners();
  }

  set maxAiCacheCount(int count) {
    prefs.setInt('maxAiCacheCount', count);
    notifyListeners();
  }

  int get maxAiCacheCount {
    return prefs.getInt('maxAiCacheCount') ?? 300;
  }

  set aiChatFontSize(double size) {
    prefs.setDouble('aiChatFontSize',
        size.isFinite && size >= 10 && size <= 24 ? size : 14.0);
    notifyListeners();
  }

  double get aiChatFontSize {
    final value = prefs.get('aiChatFontSize');
    return value is num && value.isFinite && value >= 10 && value <= 24
        ? value.toDouble()
        : 14.0;
  }

  set volumeKeyTurnPage(bool status) {
    _writeStyleValue('volumeKeyTurnPage', status);
    _instance.notifyListeners();
  }

  bool get volumeKeyTurnPage {
    return _styleValue<bool>('volumeKeyTurnPage') ?? false;
  }

  set keyboardShortcutTurnPage(bool status) {
    _writeStyleValue('keyboardShortcutTurnPage', status);
    _instance.notifyListeners();
  }

  bool get keyboardShortcutTurnPage {
    return _styleValue<bool>('keyboardShortcutTurnPage') ?? false;
  }

  ReaderShortcuts get readerShortcuts =>
      ReaderShortcuts.decode(_styleValue<String>('readerShortcuts'));
  set readerShortcuts(ReaderShortcuts value) {
    _writeStyleValue('readerShortcuts', value.encode());
    _instance.notifyListeners();
  }

  set swapPageTurnArea(bool status) {
    _writeStyleValue('swapPageTurnArea', status);
    _instance.notifyListeners();
  }

  bool get swapPageTurnArea {
    return _styleValue<bool>('swapPageTurnArea') ?? false;
  }

  set showMenuOnHover(bool status) {
    _writeStyleValue('showMenuOnHover', status);
    _instance.notifyListeners();
  }

  bool get showMenuOnHover {
    return _styleValue<bool>('showMenuOnHover') ?? true;
  }

  set showActionLabels(bool status) {
    prefs.setBool('showActionLabels', status);
    notifyListeners();
  }

  bool get showActionLabels {
    return prefs.getBool('showActionLabels') ?? true;
  }

  set pageTurnMode(String mode) {
    _writeStyleValue('pageTurnMode', mode);
    _instance.notifyListeners();
  }

  String get pageTurnMode {
    return _styleValue<String>('pageTurnMode') ?? 'simple';
  }

  set customPageTurnConfig(List<int> config) {
    _writeStyleValue('customPageTurnConfig', config.join(','));
    _instance.notifyListeners();
  }

  List<int> get customPageTurnConfig {
    String? configStr = _styleValue<String>('customPageTurnConfig');
    if (configStr == null) {
      // Default: left column = prev (1), middle column = menu (3), right column = next (2)
      // Index mapping: 0=none, 1=next, 2=prev, 3=menu
      // Grid layout: 0,1,2,3,4,5,6,7,8 (row by row)
      return [2, 3, 1, 2, 3, 1, 2, 3, 1]; // prev, menu, next for all rows
    }
    return configStr.split(',').map((e) => int.parse(e)).toList();
  }

  set bookCoverWidth(double width) {
    prefs.setDouble('bookCoverWidth', width);
    notifyListeners();
  }

  double get bookCoverWidth {
    // Harmony may reload integral doubles as ints after a process restart.
    final value = prefs.get('bookCoverWidth');
    if (value is! num || !value.isFinite) return 120;
    return value.toDouble().clamp(80.0, 260.0);
  }

  bool get bookshelfListMode => prefs.getBool('bookshelfListMode') ?? false;

  set bookshelfListMode(bool value) {
    prefs.setBool('bookshelfListMode', value);
    notifyListeners();
  }

  set bookshelfFolderStyle(BookshelfFolderStyle style) {
    prefs.setString('bookshelfFolderStyle', style.code);
    notifyListeners();
  }

  BookshelfFolderStyle get bookshelfFolderStyle {
    return BookshelfFolderStyle.fromCode(
      prefs.getString('bookshelfFolderStyle') ??
          BookshelfFolderStyle.stacked.code,
    );
  }

  // Device-local setting; never included in synchronization or backups.
  bool get inPlaceImportEnabled =>
      prefs.getBool('inPlaceImportEnabled') ?? false;

  set inPlaceImportEnabled(bool value) {
    prefs.setBool('inPlaceImportEnabled', value);
    notifyListeners();
  }

  set showBookFormatBadge(bool status) {
    prefs.setBool('showBookFormatBadge', status);
    notifyListeners();
  }

  bool get showBookFormatBadge {
    return prefs.getBool('showBookFormatBadge') ?? true;
  }

  set showReadingStatusFilter(bool status) {
    prefs.setBool('showReadingStatusFilter', status);
    notifyListeners();
  }

  bool get showReadingStatusFilter {
    return prefs.getBool('showReadingStatusFilter') ?? true;
  }

  bool get showBookIndexBadge => prefs.getBool('showBookIndexBadge') ?? true;

  set showBookIndexBadge(bool value) {
    prefs.setBool('showBookIndexBadge', value);
    notifyListeners();
  }

  set showBookTitleOnDefaultCover(bool status) {
    prefs.setBool('showBookTitleOnDefaultCover', status);
    notifyListeners();
  }

  bool get showBookTitleOnDefaultCover {
    return prefs.getBool('showBookTitleOnDefaultCover') ?? true;
  }

  set showAuthorOnDefaultCover(bool status) {
    prefs.setBool('showAuthorOnDefaultCover', status);
    notifyListeners();
  }

  bool get showAuthorOnDefaultCover {
    return prefs.getBool('showAuthorOnDefaultCover') ?? true;
  }

  set openBookAnimation(bool status) {
    prefs.setBool('openBookAnimation', status);
    notifyListeners();
  }

  bool get openBookAnimation {
    return prefs.getBool('openBookAnimation') ?? true;
  }

  set onlySyncWhenWifi(bool status) {
    prefs.setBool('onlySyncWhenWifi', status);
    notifyListeners();
  }

  bool get onlySyncWhenWifi {
    return prefs.getBool('onlySyncWhenWifi') ?? false;
  }

  set useBookStyles(bool status) {
    _writeStyleValue('useBookStyles', status);
    _instance.notifyListeners();
  }

  bool get useBookStyles {
    return _styleValue<bool>('useBookStyles') ?? false;
  }

  set bottomNavigatorShowNote(bool status) {
    prefs.setBool('bottomNavigatorShowNote', status);
    notifyListeners();
  }

  bool get bottomNavigatorShowNote {
    return prefs.getBool('bottomNavigatorShowNote') ?? true;
  }

  set bottomNavigatorShowStatistics(bool status) {
    prefs.setBool('bottomNavigatorShowStatistics', status);
    notifyListeners();
  }

  bool get bottomNavigatorShowStatistics {
    return prefs.getBool('bottomNavigatorShowStatistics') ?? true;
  }

  bool get bottomNavigatorShowAI {
    return prefs.getBool('bottomNavigatorShowAI') ?? true;
  }

  set bottomNavigatorShowAI(bool status) {
    prefs.setBool('bottomNavigatorShowAI', status);
    notifyListeners();
  }

  bool get bottomNavigatorShowRemote {
    return prefs.getBool('bottomNavigatorShowRemote') ?? true;
  }

  set bottomNavigatorShowRemote(bool status) {
    prefs.setBool('bottomNavigatorShowRemote', status);
    notifyListeners();
  }

  // Book detail section visibility. All default to true so existing users see
  // the same page as before until they explicitly hide a section.
  bool _bookDetailShow(String key) => prefs.getBool(key) ?? true;

  void _setBookDetailShow(String key, bool status) {
    prefs.setBool(key, status);
    notifyListeners();
  }

  bool get bookDetailShowBasicInfo => _bookDetailShow('bookDetailShowBasicInfo');

  set bookDetailShowBasicInfo(bool status) =>
      _setBookDetailShow('bookDetailShowBasicInfo', status);

  bool get bookDetailShowTags => _bookDetailShow('bookDetailShowTags');

  set bookDetailShowTags(bool status) =>
      _setBookDetailShow('bookDetailShowTags', status);

  bool get bookDetailShowStatistics =>
      _bookDetailShow('bookDetailShowStatistics');

  set bookDetailShowStatistics(bool status) =>
      _setBookDetailShow('bookDetailShowStatistics', status);

  bool get bookDetailShowReadingRounds =>
      _bookDetailShow('bookDetailShowReadingRounds');

  set bookDetailShowReadingRounds(bool status) =>
      _setBookDetailShow('bookDetailShowReadingRounds', status);

  bool get bookDetailShowBookReview =>
      _bookDetailShow('bookDetailShowBookReview');

  set bookDetailShowBookReview(bool status) =>
      _setBookDetailShow('bookDetailShowBookReview', status);

  bool get bookDetailShowWeread => _bookDetailShow('bookDetailShowWeread');

  set bookDetailShowWeread(bool status) =>
      _setBookDetailShow('bookDetailShowWeread', status);

  bool get bookDetailShowBangumi => _bookDetailShow('bookDetailShowBangumi');

  set bookDetailShowBangumi(bool status) =>
      _setBookDetailShow('bookDetailShowBangumi', status);

  bool get bookDetailShowReadingData =>
      _bookDetailShow('bookDetailShowReadingData');

  set bookDetailShowReadingData(bool status) =>
      _setBookDetailShow('bookDetailShowReadingData', status);

  /// Vertical alignment of the detailed reading data panel in the wide
  /// two-column layout. Defaults to center; unknown stored values fall back
  /// to center.
  BookDetailReadingDataAlignment get bookDetailReadingDataAlignment =>
      BookDetailReadingDataAlignment.fromCode(
          prefs.getString('bookDetailReadingDataAlignment'));

  set bookDetailReadingDataAlignment(BookDetailReadingDataAlignment alignment) {
    prefs.setString('bookDetailReadingDataAlignment', alignment.code);
    notifyListeners();
  }

  set syncCompletedToast(bool status) {
    prefs.setBool('syncCompletedToast', status);
    notifyListeners();
  }

  bool get syncCompletedToast {
    return prefs.getBool('syncCompletedToast') ?? true;
  }

  set autoSync(bool status) {
    prefs.setBool('autoSync', status);
    notifyListeners();
  }

  bool get autoSync {
    return prefs.getBool('autoSync') ?? true;
  }

  set syncPreviewBeforeSync(bool status) {
    prefs.setBool('syncPreviewBeforeSync', status);
    notifyListeners();
  }

  /// Off by default so an existing one-tap sync keeps its current behaviour.
  bool get syncPreviewBeforeSync {
    return prefs.getBool('syncPreviewBeforeSync') ?? false;
  }

  bool get readingTimedSync => prefs.getBool('readingTimedSync') ?? false;

  set readingTimedSync(bool value) {
    prefs.setBool('readingTimedSync', value);
    notifyListeners();
  }

  int get readingSyncMinutes {
    final value = prefs.getInt('readingSyncMinutes') ?? (progressOnly ? 15 : 5);
    return readingSyncIntervals.contains(value) ? value : 5;
  }

  set readingSyncMinutes(int value) {
    if (!readingSyncIntervals.contains(value)) {
      throw ArgumentError.value(
          value, 'value', 'Unsupported reading sync interval');
    }
    prefs.setInt('readingSyncMinutes', value);
    notifyListeners();
  }

  bool get syncAiSettingsToWebdav {
    return prefs.getBool('syncAiSettingsToWebdav') ?? false;
  }

  set syncAiSettingsToWebdav(bool value) {
    prefs.setBool('syncAiSettingsToWebdav', value);
    notifyListeners();
  }

  String? get syncAiSettingsEncryptionPassword {
    final value = prefs.getString('syncAiSettingsEncryptionPassword');
    return value == null || value.isEmpty ? null : value;
  }

  Future<void> saveSyncAiSettingsEncryptionPassword(String password) async {
    await prefs.setString('syncAiSettingsEncryptionPassword', password);
    notifyListeners();
  }

  Future<void> clearSyncAiSettingsEncryptionPassword() async {
    await prefs.remove('syncAiSettingsEncryptionPassword');
    notifyListeners();
  }

  set readingInfo(ReadingInfoModel info) {
    _writeStyleValue('readingInfo', jsonEncode(info.toJson()));
    _instance.notifyListeners();
  }

  ReadingInfoModel get readingInfo {
    String? readingInfoJson = _styleValue<String>('readingInfo');
    if (readingInfoJson == null) {
      return ReadingInfoModel();
    }
    final Map<String, dynamic> json =
        Map<String, dynamic>.from(jsonDecode(readingInfoJson));
    if (json.containsKey('header') || json.containsKey('footer')) {
      return ReadingInfoModel.fromJson(json);
    }

    return ReadingInfoModel(
      header: ReadingInfoSectionModel(
        left: _decodeReadingInfoEnum(
          json['headerLeft'],
          ReadingInfoEnum.chapterTitle,
        ),
        center: _decodeReadingInfoEnum(
          json['headerCenter'],
          ReadingInfoEnum.none,
        ),
        right: _decodeReadingInfoEnum(
          json['headerRight'],
          ReadingInfoEnum.none,
        ),
        verticalMargin: prefs.getDouble('pageHeaderMargin') ??
            MediaQuery.of(navigatorKey.currentContext!).padding.bottom,
        leftMargin: prefs.getDouble('pageHeaderLeftMargin') ?? 20,
        rightMargin: prefs.getDouble('pageHeaderRightMargin') ?? 20,
        fontSize: prefs.getDouble('pageHeaderFontSize') ?? 10,
      ),
      footer: ReadingInfoSectionModel(
        left: _decodeReadingInfoEnum(
          json['footerLeft'],
          ReadingInfoEnum.batteryAndTime,
        ),
        center: _decodeReadingInfoEnum(
          json['footerCenter'],
          ReadingInfoEnum.chapterProgress,
        ),
        right: _decodeReadingInfoEnum(
          json['footerRight'],
          ReadingInfoEnum.bookProgress,
        ),
        verticalMargin: prefs.getDouble('pageFooterMargin') ??
            MediaQuery.of(navigatorKey.currentContext!).padding.bottom,
        leftMargin: prefs.getDouble('pageFooterLeftMargin') ?? 20,
        rightMargin: prefs.getDouble('pageFooterRightMargin') ?? 20,
        fontSize: prefs.getDouble('pageFooterFontSize') ?? 10,
      ),
    );
  }

  set isSystemTts(bool status) {
    prefs.setBool('isSystemTts', status);
    notifyListeners();
  }

  bool get showTextUnderIconButton {
    return prefs.getBool('showTextUnderIconButton') ?? true;
  }

  set showTextUnderIconButton(bool show) {
    prefs.setBool('showTextUnderIconButton', show);
    notifyListeners();
  }

  DateTime? get lastUploadBookDate {
    String? lastUploadBookDateStr = prefs.getString('lastUploadBookDate');
    if (lastUploadBookDateStr == null) return null;
    return DateTime.parse(lastUploadBookDateStr);
  }

  set lastUploadBookDate(DateTime? date) {
    if (date == null) {
      prefs.remove('lastUploadBookDate');
    } else {
      prefs.setString('lastUploadBookDate', date.toIso8601String());
    }
    notifyListeners();
  }

  int get lastServerPort {
    return prefs.getInt('lastServerPort') ?? 0;
  }

  set lastServerPort(int port) {
    prefs.setInt('lastServerPort', port);
    notifyListeners();
  }

  SortFieldEnum get sortField {
    return SortFieldEnum.values.firstWhere(
      (element) => element.name == prefs.getString('sortField'),
      orElse: () => SortFieldEnum.lastReadTime,
    );
  }

  set sortField(SortFieldEnum field) {
    prefs.setString('sortField', field.name);
    notifyListeners();
  }

  SortOrderEnum get sortOrder {
    return SortOrderEnum.values.firstWhere(
      (element) => element.name == prefs.getString('sortOrder'),
      orElse: () => SortOrderEnum.descending,
    );
  }

  set sortOrder(SortOrderEnum order) {
    prefs.setString('sortOrder', order.name);
    notifyListeners();
  }

  bool get notesExportMergeChapters {
    return prefs.getBool('notesExportMergeChapters') ?? true;
  }

  set notesExportMergeChapters(bool value) {
    prefs.setBool('notesExportMergeChapters', value);
    notifyListeners();
  }

  NotesSortField get notesViewSortFieldPref {
    final stored = prefs.getString('notesViewSortField');
    return NotesSortField.values.firstWhere(
      (field) => field.name == stored,
      orElse: () => NotesSortField.cfi,
    );
  }

  set notesViewSortFieldPref(NotesSortField field) {
    prefs.setString('notesViewSortField', field.name);
    notifyListeners();
  }

  SortDirection get notesViewSortDirectionPref {
    final stored = prefs.getString('notesViewSortDirection');
    return SortDirection.values.firstWhere(
      (dir) => dir.name == stored,
      orElse: () => SortDirection.asc,
    );
  }

  set notesViewSortDirectionPref(SortDirection direction) {
    prefs.setString('notesViewSortDirection', direction.name);
    notifyListeners();
  }

  NotesSortField get notesExportSortFieldPref {
    final stored = prefs.getString('notesExportSortField');
    return NotesSortField.values.firstWhere(
      (field) => field.name == stored,
      orElse: () => NotesSortField.cfi,
    );
  }

  set notesExportSortFieldPref(NotesSortField field) {
    prefs.setString('notesExportSortField', field.name);
    notifyListeners();
  }

  SortDirection get notesExportSortDirectionPref {
    final stored = prefs.getString('notesExportSortDirection');
    return SortDirection.values.firstWhere(
      (dir) => dir.name == stored,
      orElse: () => SortDirection.asc,
    );
  }

  set notesExportSortDirectionPref(SortDirection direction) {
    prefs.setString('notesExportSortDirection', direction.name);
    notifyListeners();
  }

  ExcerptShareTemplateEnum get excerptShareTemplate {
    return ExcerptShareTemplateEnum.values.firstWhere(
      (element) => element.name == prefs.getString('excerptShareTemplate'),
      orElse: () => ExcerptShareTemplateEnum.defaultTemplate,
    );
  }

  set excerptShareTemplate(ExcerptShareTemplateEnum template) {
    prefs.setString('excerptShareTemplate', template.name);
    notifyListeners();
  }

  FontModel get excerptShareFont {
    String? fontJson = prefs.getString('excerptShareFont');
    if (fontJson == null) {
      return FontModel(
          label: L10n.of(navigatorKey.currentContext!).systemFont,
          name: 'customFont0',
          path: 'SourceHanSerifSC-Regular.otf');
    }
    return FontModel.fromJson(fontJson);
  }

  set excerptShareFont(FontModel font) {
    prefs.setString('excerptShareFont', font.toJson());
    notifyListeners();
  }

  int get excerptShareColorIndex {
    return prefs.getInt('excerptShareColorIndex') ?? 0;
  }

  set excerptShareColorIndex(int index) {
    prefs.setInt('excerptShareColorIndex', index);
    notifyListeners();
  }

  int get excerptShareBgimgIndex {
    return prefs.getInt('excerptShareBgimgIndex') ?? 1;
  }

  set excerptShareBgimgIndex(int index) {
    prefs.setInt('excerptShareBgimgIndex', index);
    notifyListeners();
  }

  void saveTranslateServiceConfig(
      TranslateService service, Map<String, dynamic> config) {
    prefs.setString(
        'translateServiceConfig_${service.name}', jsonEncode(config));
    notifyListeners();
  }

  Map<String, dynamic>? getTranslateServiceConfig(TranslateService service) {
    String? configJson =
        prefs.getString('translateServiceConfig_${service.name}');
    if (configJson == null) {
      return null;
    }
    return jsonDecode(configJson) as Map<String, dynamic>;
  }

  set iapPurchaseStatus(bool isPurchased) {
    prefs.setBool('iapPurchaseStatus', isPurchased);
    // notifyListeners();
  }

  bool get iapPurchaseStatus {
    return prefs.getBool('iapPurchaseStatus') ?? false;
  }

  set iapLastCheckTime(DateTime checkTime) {
    prefs.setString('iapLastCheckTime', checkTime.toIso8601String());
    // notifyListeners();
  }

  DateTime get iapLastCheckTime {
    String? lastCheckTimeStr = prefs.getString('iapLastCheckTime');
    if (lastCheckTimeStr == null) {
      return DateTime(1970, 1, 1);
    }
    return DateTime.parse(lastCheckTimeStr);
  }

  WritingModeEnum get writingMode {
    return WritingModeEnum.fromCode(
        _styleValue<String>('writingMode') ?? 'auto');
  }

  bool get ignoreBlankParagraphs =>
      _styleValue<bool>('ignoreBlankParagraphs') ?? false;
  set ignoreBlankParagraphs(bool value) {
    _writeStyleValue('ignoreBlankParagraphs', value);
    _instance.notifyListeners();
  }

  bool get verticalRedFrame => _styleValue<bool>('verticalRedFrame') ?? false;
  set verticalRedFrame(bool value) {
    _writeStyleValue('verticalRedFrame', value);
    _instance.notifyListeners();
  }

  set writingMode(WritingModeEnum mode) {
    _writeStyleValue('writingMode', mode.code);
    _instance.notifyListeners();
  }

  TranslationModeEnum get translationMode {
    return TranslationModeEnum.fromCode(
        prefs.getString('translationMode') ?? 'off');
  }

  set translationMode(TranslationModeEnum mode) {
    prefs.setString('translationMode', mode.code);
    notifyListeners();
  }

  BgimgModel get bgimg {
    String? bgimgJson = _styleValue<String>('bgimg');
    if (bgimgJson == null) {
      return BgimgModel(
          type: BgimgType.none, path: 'none', alignment: BgimgAlignment.center);
    }
    return BgimgModel.fromJson(jsonDecode(bgimgJson));
  }

  set bgimg(BgimgModel bgimg) {
    _writeStyleValue('bgimg', jsonEncode(bgimg.toJson()));
    _instance.notifyListeners();
  }

  // Keep the stored preference compatible with the previous manual-only switch.
  bool get autoCheckUpdates =>
      !(prefs.getBool('manualUpdateCheckOnly') ?? false);

  set autoCheckUpdates(bool value) {
    prefs.setBool('manualUpdateCheckOnly', !value);
    notifyListeners();
  }

  bool get enableJsForEpub {
    return prefs.getBool('enableJsForEpub') ?? false;
  }

  set enableJsForEpub(bool enable) {
    prefs.setBool('enableJsForEpub', enable);
    notifyListeners();
  }

  bool get httpProxyEnabled {
    return prefs.getBool('httpProxyEnabled') ?? false;
  }

  set httpProxyEnabled(bool enabled) {
    prefs.setBool('httpProxyEnabled', enabled);
    notifyListeners();
  }

  String get httpProxyHost {
    return prefs.getString('httpProxyHost') ?? '';
  }

  set httpProxyHost(String host) {
    prefs.setString('httpProxyHost', host);
    notifyListeners();
  }

  int get httpProxyPort {
    return prefs.getInt('httpProxyPort') ?? 7890;
  }

  set httpProxyPort(int port) {
    prefs.setInt('httpProxyPort', port);
    notifyListeners();
  }

  String get httpProxyTestUrl {
    return prefs.getString('httpProxyTestUrl') ?? 'https://google.com';
  }

  set httpProxyTestUrl(String url) {
    prefs.setString('httpProxyTestUrl', url);
    notifyListeners();
  }

  String? get lastAppVersion {
    return prefs.getString('lastAppVersion');
  }

  Future<void> saveLastAppVersion(String version) async {
    if (!await prefs.setString('lastAppVersion', version)) {
      throw StateError('Cannot save displayed release notes version');
    }
    notifyListeners();
  }

  set lastAppVersion(String? version) {
    if (version != null) {
      prefs.setString('lastAppVersion', version);
    } else {
      prefs.remove('lastAppVersion');
    }
    notifyListeners();
  }

  set customCSSEnabled(bool enabled) {
    prefs.setBool('customCSSEnabled', enabled);
    notifyListeners();
  }

  bool get customCSSEnabled {
    return prefs.getBool('customCSSEnabled') ?? false;
  }

  set customCSS(String css) {
    prefs.setString('customCSS', css);
    notifyListeners();
  }

  String get customCSS {
    return prefs.getString('customCSS') ?? '';
  }

  List<CustomCssProfile> get customCssProfiles {
    final defaults = List.generate(customCssProfileCount,
        (i) => CustomCssProfile(css: i == 0 ? customCSS : ''));
    // Reserve the original eight slots and their book mappings. New templates
    // occupy later slots and never become active merely by upgrading.
    for (var i = 0; i < customCssTemplates.length; i++) {
      defaults[8 + i] = customCssTemplates[i];
    }
    final raw = prefs.getString('customCssProfiles');
    if (raw == null) return defaults;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return defaults;
      for (var i = 0; i < decoded.length && i < defaults.length; i++) {
        if (decoded[i] is Map) {
          defaults[i] = CustomCssProfile.fromJson(decoded[i]);
        }
      }
    } on FormatException {
      // Preserve legacy CSS when a settings backup is malformed.
    }
    return defaults;
  }

  Future<void> saveCustomCssProfile(int index, CustomCssProfile profile) async {
    RangeError.checkValidIndex(index, customCssProfiles);
    final profiles = customCssProfiles;
    profiles[index] = profile;
    await saveCustomCssProfiles(profiles);
  }

  Future<void> saveCustomCssProfiles(List<CustomCssProfile> profiles) async {
    if (profiles.length != customCssProfileCount) {
      throw ArgumentError('Expected $customCssProfileCount CSS slots');
    }
    await prefs.setString('customCssProfiles',
        jsonEncode(profiles.map((p) => p.toJson()).toList()));
    notifyListeners();
  }

  Map<String, dynamic> get _bookCustomCssSelections {
    try {
      final value =
          jsonDecode(prefs.getString('bookCustomCssSelections') ?? '{}');
      return value is Map<String, dynamic> ? value : {};
    } on FormatException {
      return {};
    }
  }

  bool hasBookCustomCssSelection(String bookKey) =>
      _bookCustomCssSelections[bookKey] is Map;

  /// Books that have switched back to the shared style use its CSS too.
  String? customCssScope(String? bookKey) =>
      Prefs.forReading(bookKey)._bookStyleProfile?['enabled'] == false
          ? null
          : bookKey;

  CustomCssSelection? _decodeBookCssSelection(Object? value) {
    if (value is! Map || value['index'] is! int || value['enabled'] is! bool) {
      return null;
    }
    final index = value['index'] as int;
    if (index < 0 || index >= customCssProfileCount) return null;
    return CustomCssSelection(
        index: index,
        enabled: value['enabled'] as bool,
        indices: _validCssIndices(value['indices']));
  }

  CustomCssSelection customCssSelection([String? bookKey]) {
    final scope = customCssScope(bookKey);
    if (scope != null) {
      final local = _decodeBookCssSelection(_bookCustomCssSelections[scope]);
      if (local != null) return local;
    }
    final defaultIndex = prefs.getInt('customCssDefaultIndex') ?? 0;
    final index = defaultIndex >= 0 && defaultIndex < customCssProfileCount
        ? defaultIndex
        : 0;
    List<int>? indices;
    try {
      final raw = prefs.getString('customCssDefaultIndices');
      if (raw != null) indices = _validCssIndices(jsonDecode(raw));
    } on FormatException {/* Use the legacy single selection. */}
    return CustomCssSelection(
        index: index, enabled: customCSSEnabled, indices: indices);
  }

  List<int>? _validCssIndices(Object? value) {
    if (value is! List ||
        value.any((x) => x is! int || x < 0 || x >= customCssProfileCount)) {
      return null;
    }
    return value.cast<int>().toSet().toList()..sort();
  }

  String customCssForBook([String? bookKey]) {
    final profiles = customCssProfiles;
    return customCssSelection(bookKey)
        .activeIndices
        .map((index) => profiles[index])
        .where((p) => !p.isHighlight && !p.isFilter)
        // EPUB chapters have blob URLs; root-relative fonts cannot resolve
        // there. Resolve against this device's active local reader server.
        .map(
            (p) => p.compileCss(fontOrigin: 'http://127.0.0.1:$lastServerPort'))
        .where((css) => css.trim().isNotEmpty)
        .join('\n\n');
  }

  List<CustomCssProfile> textFiltersForBook([String? bookKey]) {
    final selection = customCssSelection(bookKey);
    if (!selection.enabled) return [];
    final profiles = customCssProfiles;
    return selection.activeIndices
        .map((i) => profiles[i])
        .where((p) => p.isFilter)
        .toList();
  }

  List<Map<String, String>> customHighlightRulesForBook([String? bookKey]) {
    final selection = customCssSelection(bookKey);
    if (!selection.enabled) return [];
    final profiles = customCssProfiles;
    return selection.activeIndices
        .map((i) => profiles[i])
        .where((p) => p.isHighlight)
        .map((p) => {
              'name': p.name,
              'pattern': p.pattern,
              'scope': p.scope,
              'css': p.compiledCss
            })
        .toList();
  }

  /// A deleted/reused slot must not activate a new rule in an unrelated book.
  Future<void> disableCustomCssSlots(Set<int> slots) async {
    final selection = customCssSelection();
    await saveCustomCssSelection(CustomCssSelection(
        index: selection.index,
        enabled: selection.enabled,
        indices:
            selection.activeIndices.where((i) => !slots.contains(i)).toList()));
    final selections = _bookCustomCssSelections;
    for (final key in selections.keys.toList()) {
      final local = _decodeBookCssSelection(selections[key]);
      if (local == null) continue;
      selections[key] = CustomCssSelection(
              index: local.index,
              enabled: local.enabled,
              indices:
                  local.activeIndices.where((i) => !slots.contains(i)).toList())
          .toJson();
    }
    await prefs.setString('bookCustomCssSelections', jsonEncode(selections));
    notifyListeners();
  }

  Future<void> saveCustomCssSelection(CustomCssSelection selection,
      {String? bookKey}) async {
    RangeError.checkValidIndex(selection.index, customCssProfiles);
    final indices = _validCssIndices(selection.activeIndices);
    if (indices == null) throw ArgumentError('Invalid CSS selection');
    if (bookKey == null) {
      await prefs.setInt('customCssDefaultIndex', selection.index);
      await prefs.setBool('customCSSEnabled', selection.enabled);
      await prefs.setString('customCssDefaultIndices', jsonEncode(indices));
    } else {
      final selections = _bookCustomCssSelections;
      selections[bookKey] = CustomCssSelection(
              index: selection.index,
              enabled: selection.enabled,
              indices: indices)
          .toJson();
      if (!await prefs.setString(
          'bookCustomCssSelections', jsonEncode(selections))) {
        throw StateError('Could not save book CSS selection');
      }
    }
    notifyListeners();
  }

  Future<void> clearBookCustomCssSelection(String bookKey) async {
    final selections = _bookCustomCssSelections..remove(bookKey);
    await prefs.setString('bookCustomCssSelections', jsonEncode(selections));
    notifyListeners();
  }

  Map<String, TranslationModeEnum> get bookTranslationModes {
    String? modesJson = prefs.getString('bookTranslationModes');
    if (modesJson == null) return {};

    Map<String, dynamic> decoded = jsonDecode(modesJson);
    return decoded.map((key, value) =>
        MapEntry(key, TranslationModeEnum.fromCode(value as String)));
  }

  set bookTranslationModes(Map<String, TranslationModeEnum> modes) {
    Map<String, String> encoded =
        modes.map((key, value) => MapEntry(key, value.code));
    prefs.setString('bookTranslationModes', jsonEncode(encoded));
    notifyListeners();
  }

  TranslationModeEnum getBookTranslationMode(int bookId) {
    return bookTranslationModes[bookId.toString()] ?? TranslationModeEnum.off;
  }

  void setBookTranslationMode(int bookId, TranslationModeEnum mode) {
    Map<String, TranslationModeEnum> modes = bookTranslationModes;
    String bookIdStr = bookId.toString();

    if (mode == TranslationModeEnum.off) {
      modes.remove(bookIdStr); // 默认状态不保存，节省空间
    } else {
      modes[bookIdStr] = mode;
    }
    bookTranslationModes = modes;
  }

  bool get allowMixWithOtherAudio {
    return prefs.getBool('allowMixWithOtherAudio') ?? false;
  }

  set allowMixWithOtherAudio(bool allow) {
    prefs.setBool('allowMixWithOtherAudio', allow);
    notifyListeners();
  }

  TextAlignmentEnum get textAlignment {
    return TextAlignmentEnum.fromCode(
        _styleValue<String>('textAlignment') ?? 'auto');
  }

  set textAlignment(TextAlignmentEnum alignment) {
    _writeStyleValue('textAlignment', alignment.code);
    _instance.notifyListeners();
  }

  BgimgFitEnum get bgimgFit {
    return BgimgFitEnum.fromCode(_styleValue<String>('bgimgFit') ?? 'cover');
  }

  set bgimgFit(BgimgFitEnum fit) {
    _writeStyleValue('bgimgFit', fit.code);
    _instance.notifyListeners();
  }

  AiPanelPositionEnum get aiPanelPosition {
    return AiPanelPositionEnum.fromCode(
        prefs.getString('aiPanelPosition') ?? 'right');
  }

  set aiPanelPosition(AiPanelPositionEnum position) {
    prefs.setString('aiPanelPosition', position.code);
    notifyListeners();
  }

  CodeHighlightThemeEnum get codeHighlightTheme {
    return CodeHighlightThemeEnum.fromCode(
        _styleValue<String>('codeHighlightTheme') ?? 'default');
  }

  set codeHighlightTheme(CodeHighlightThemeEnum theme) {
    _writeStyleValue('codeHighlightTheme', theme.code);
    _instance.notifyListeners();
  }

  // AI chat display mode configuration
  AiChatDisplayMode get aiChatDisplayMode {
    return AiChatDisplayMode.fromCode(
        prefs.getString('aiChatDisplayMode') ?? 'adaptive');
  }

  set aiChatDisplayMode(AiChatDisplayMode mode) {
    prefs.setString('aiChatDisplayMode', mode.code);
    notifyListeners();
  }

  int get readerMenuOpacityPercent {
    final value = prefs.get('readerMenuOpacityPercent');
    return value is num && value.isFinite ? value.round().clamp(20, 100) : 100;
  }

  set readerMenuOpacityPercent(int value) {
    prefs.setInt('readerMenuOpacityPercent', value.clamp(20, 100));
    notifyListeners();
  }

  int get readerPopupMaxHeightPercent {
    final value = prefs.get('readerPopupMaxHeightPercent');
    return value is num && value.isFinite ? value.round().clamp(40, 80) : 80;
  }

  set readerPopupMaxHeightPercent(int value) {
    prefs.setInt('readerPopupMaxHeightPercent', value.clamp(40, 80));
    notifyListeners();
  }

  bool get adjustableReaderPopups =>
      prefs.getBool('adjustableReaderPopups') ?? false;

  set adjustableReaderPopups(bool value) {
    prefs.setBool('adjustableReaderPopups', value);
    notifyListeners();
  }

  bool get readerPopupAdjustmentEnabled =>
      aiChatDisplayMode == AiChatDisplayMode.popup && adjustableReaderPopups;

  // AI panel width (for split mode)
  double get aiPanelWidth {
    return prefs.getDouble('aiPanelWidth') ?? 300;
  }

  set aiPanelWidth(double width) {
    prefs.setDouble('aiPanelWidth', width);
    notifyListeners();
  }

  // AI panel height (for split mode)
  double get aiPanelHeight {
    return prefs.getDouble('aiPanelHeight') ?? 300;
  }

  set aiPanelHeight(double height) {
    prefs.setDouble('aiPanelHeight', height);
    notifyListeners();
  }
}

ReadingInfoEnum _decodeReadingInfoEnum(
  Object? value,
  ReadingInfoEnum fallback,
) {
  if (value is! String) return fallback;
  for (final item in ReadingInfoEnum.values) {
    if (item.name == value) {
      return item;
    }
  }
  return fallback;
}
