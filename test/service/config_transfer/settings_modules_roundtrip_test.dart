import 'dart:convert';
import 'dart:io';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/enums/page_turning_type.dart';
import 'package:modu_reader/models/book_style.dart';
import 'package:modu_reader/models/read_theme.dart';
import 'package:modu_reader/service/config_transfer/config_qr_bridge.dart';
import 'package:modu_reader/service/config_transfer/global_settings_transfer.dart';
import 'package:modu_reader/service/config_transfer/settings_modules.dart';
import 'package:modu_reader/service/config_transfer/settings_value_validation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final source = <String, Object>{
    'themeColor': 12,
    'appLayoutMode': 'narrow',
    'trueDarkMode': true,
    'showBookFormatBadge': false,
    'showBookIndexBadge': false,
    'pageTurnStyle': 'scroll',
    'pageCurl': true,
    'scrollPagePercent': 93,
    'continuousScroll': false,
    'scrollAutoAlign': false,
    'readerToolbar': '{"order":["classical","translation"],"hidden":["copy"]}',
    'classicalTranslationEngine': 'microsoft',
    'classicalTranslationDirection': 'toClassical',
    'classicalTranslationAiService': 'test-classical',
    'languageTranslationPrefetchPages': 0,
    'languageTranslationPrefetchRememberedPages': 2,
    'classicalTranslationPrefetchPages': 5,
    'classicalTranslationPrefetchRememberedPages': 4,
    'classicalTranslationTextStyle':
        '{"font":"serif","size":24,"bold":true,"italic":true}',
    'languageTranslationTextStyle':
        '{"font":"monospace","size":18,"bold":false,"italic":false}',
    'translateServiceConfig_classical':
        '{"microsoft_key":"secret","microsoft_region":"eastasia","baidu_appid":"123","baidu_key":"secret"}',
    'readerShortcuts': '{"next":[{"key":"n","modifiers":1}]}',
    'eInkRefreshPages': 10,
    'longPressSelectParagraph': true,
    'readStyle':
        BookStyle(fontSize: 1.8, fontFamily: 'source-only', simulateBold: true)
            .toJson(),
    'readingRules': '{"convertChineseMode":"none","bionicReading":true}',
    'customPageTurnConfig': '2,3,4,2,3,1,2,3,1',
    'bgimg':
        '{"type":"localFile","path":"source.png","alignment":"top","blur":5.0,"opacity":0.5}',
    'customCSS': 'p { color: red; }',
    'customCSSEnabled': true,
    'customCssDefaultIndices': '[0,1]',
    'customCssProfiles':
        '[{"name":"test","css":"p{color:red}","scope":"body","visual":"{\\"size\\":18}"}]',
    'selectionSearchSettings': '{"selectedId":"google","custom":[]}',
    'selectionSearchZoomPercent': 80,
    'aiProviders':
        '[{"id":"test","title":"Test","url":"https://example.test","protocol":"openai","keyIndex":5,"apiKeys":[{"id":"key","key":"test-only-secret"}]}]',
    'aiTemperature': 0.3,
    'enabledAiTools': <String>['search_books'],
    'readAnySkillStates': '{"summary":false}',
    'aiReadingSkillsVisible': false,
    'readAnySkillOrder': <String>['custom:first', 'builtin:mindmap'],
    'readAnySkillPrompts': '{"summary":"Summarize briefly"}',
    'vectorModelEnabled': false,
    'ocrModelId': 'ppocr-v5-mobile-1',
    'ocrModelDownloadSource': 'gitee',
    'ttsRate': 1.2,
    'ttsService': 'xiaomi',
    'ttsVoiceModel_xiaomi': 'mimo_default',
    'onlineTtsConfig_xiaomi':
        '{"key":"test-only-secret","instructions":"stable"}',
    'translateService': 'microsoftFree',
    'translateServiceConfig_microsoftApi': '{"api_key":"test-only-secret"}',
    'webdavInfo':
        '{"url":"https://example.test","password":"test-only-secret"}',
    'onlySyncWhenWifi': true,
    'remoteLibraryConnection':
        '{"url":"https://example.test/books","password":"test-only-secret"}',
    'remoteLibraryViewOptions':
        '{"sort":"size","ascending":false,"filter":"md"}',
    'excerptShareBgimgIndex': 3,
    'notesExportMergeChapters': false,
    'statisticsDashboardTiles': <String>['heatmap'],
    'historyOpenBookDirectly': true,
    'httpProxyPort': 8888,
    'clearLogWhenStart': false,
  };
  Future<void> initialize(Map<String, Object> data) async {
    SharedPreferences.setMockInitialValues(data);
    await Prefs().initPrefs();
  }

  Map<String, Object?> snapshot() => {
        for (final key in Prefs().prefs.getKeys()) key: Prefs().prefs.get(key),
      };

  test('the last reading time preference keeps its existing settings key',
      () async {
    await initialize({});
    expect(Prefs().showLastReadingTime, isTrue);

    await initialize({'showReadingIntervals': false});
    expect(Prefs().showLastReadingTime, isFalse);
    expect(settingsModuleForKey('showReadingIntervals'), 'reading');

    Prefs().showLastReadingTime = true;
    expect(Prefs().prefs.getBool('showReadingIntervals'), isTrue);
    Prefs().showLastReadingTime = false;
    final data = await GlobalSettingsTransfer.decode(
        await GlobalSettingsTransfer.export(Prefs()));
    expect(data['showReadingIntervals']['type'], 'bool');
    await initialize({});
    await GlobalSettingsTransfer.apply(Prefs(), data);
    expect(Prefs().showLastReadingTime, isFalse);
  });

  for (final (key, minimum) in [
    ('languageTranslationPrefetchPages', 0),
    ('classicalTranslationPrefetchPages', 0),
    ('languageTranslationPrefetchRememberedPages', 1),
    ('classicalTranslationPrefetchRememberedPages', 1),
  ]) {
    test('$key imports only integer windows $minimum to five atomically',
        () async {
      await initialize(source);
      final before = snapshot();
      for (final invalid in [minimum - 1, 6, 1.5, '2', true, null]) {
        await expectLater(
            GlobalSettingsTransfer.apply(Prefs(), {
              prefsBackupVersionKey: 1,
              'ttsRate': {'type': 'double', 'value': 0.5},
              key: {'type': 'int', 'value': invalid},
            }),
            throwsFormatException);
        expect(snapshot(), before);
      }
      for (final pages in [minimum, 5]) {
        await GlobalSettingsTransfer.apply(Prefs(), {
          prefsBackupVersionKey: 1,
          key: {'type': 'int', 'value': pages},
        });
        expect(Prefs().prefs.getInt(key), pages);
      }
    });
  }

  test('custom tap actions retain saved indices and allow Contents', () {
    expect(PageTurningType.none.index, 0);
    expect(PageTurningType.next.index, 1);
    expect(PageTurningType.prev.index, 2);
    expect(PageTurningType.menu.index, 3);
    expect(PageTurningType.contents.index, 4);
    expect(
        () => validateSettingsValue(
            'customPageTurnConfig', source['customPageTurnConfig']),
        returnsNormally);
    for (final invalid in [
      '-1,3,4,2,3,1,2,3,1',
      '${PageTurningType.values.length},3,4,2,3,1,2,3,1',
      '2,3,4,2,3,1,2,3',
      '2,3,4,2,3,1,2,3,x',
    ]) {
      expect(() => validateSettingsValue('customPageTurnConfig', invalid),
          throwsFormatException);
    }
  });

  test('old settings files and links skip retired remote embedding fields',
      () async {
    await initialize({});
    final oldFile = jsonEncode({
      'kind': GlobalSettingsTransfer.kind,
      'version': 2,
      'preferences': {
        prefsBackupVersionKey: 1,
        'vectorModelMode': {'type': 'string', 'value': 'remote'},
        'vectorModelConfig': {'type': 'string', 'value': '{"apiKey":"old"}'},
        'vectorLocalModelId': {'type': 'string', 'value': 'all-MiniLM-L6-v2'},
      },
    });
    for (final input in [oldFile, GlobalSettingsTransfer.link(oldFile)]) {
      final values = await GlobalSettingsTransfer.decode(input);
      await GlobalSettingsTransfer.apply(Prefs(), values);
      expect(values.keys, isNot(containsAll(retiredEmbeddingPreferenceKeys)));
      expect(Prefs().vectorLocalModelId, 'all-MiniLM-L6-v2');
    }
    expect(snapshot().keys.any(retiredEmbeddingPreferenceKeys.contains), false);
    final exported = await GlobalSettingsTransfer.export(Prefs(),
        scope: 'vector', includeSecrets: true);
    expect(
        jsonDecode(exported)['preferences']
            .keys
            .any(retiredEmbeddingPreferenceKeys.contains),
        false);
  });

  for (final modelId in [
    'ppocr-v6-small-1',
    'ppocr-v6-medium-1',
    'ppocr-v5-mobile-1'
  ]) {
    test('OCR model $modelId survives settings backup and restore', () async {
      await initialize(
          {'ocrModelId': modelId, 'ocrModelDownloadSource': 'gitee'});
      final data = await GlobalSettingsTransfer.decode(
          await GlobalSettingsTransfer.export(Prefs()));
      await initialize({});
      await GlobalSettingsTransfer.apply(Prefs(), data);
      expect(Prefs().ocrModelId, modelId);
      expect(Prefs().ocrModelDownloadSource, 'gitee');
    });
  }

  test(
      'night palette travels with reading settings without the local theme ID or image',
      () async {
    await initialize({});
    Prefs().nightReadTheme = ReadTheme(
        id: 5,
        backgroundColor: 'FF000000',
        textColor: 'FFADADAD',
        backgroundImagePath: '/device/image');
    final file = await GlobalSettingsTransfer.export(Prefs(), scope: 'reading');
    final data = await GlobalSettingsTransfer.decode(file);
    await initialize({});
    await GlobalSettingsTransfer.apply(Prefs(), data);
    final night = Prefs().nightReadTheme!;
    expect(night.backgroundColor, 'FF000000');
    expect(night.textColor, 'FFADADAD');
    expect(night.id, isNull);
    expect(night.backgroundImagePath, isEmpty);
  });

  for (final module in GlobalSettingsTransfer.scopes.skip(1)) {
    test('$module: file, link and QR roundtrip, scoped restore and isolation',
        () async {
      await initialize(source);
      final file = await GlobalSettingsTransfer.export(Prefs(),
          scope: module, includeSecrets: true);
      final expected = await GlobalSettingsTransfer.decode(file);
      final link = GlobalSettingsTransfer.link(file);
      expect(await GlobalSettingsTransfer.decode(link), expected);
      final directory =
          await Directory.systemTemp.createTemp('modu-module-qr-');
      try {
        final bytes = await ConfigQrBridge.generate(link);
        final image = File('${directory.path}/qr.png');
        await image.writeAsBytes(bytes!);
        final decoded = await ConfigQrBridge.decodeImage(image.path);
        expect(decoded, link);
        expect(await GlobalSettingsTransfer.decode(decoded!), expected);
      } finally {
        await directory.delete(recursive: true);
      }
      expect(GlobalSettingsTransfer.includedScopes(expected), [module]);

      // Import the same module from a whole-app backup, not just a scoped file.
      final full = await GlobalSettingsTransfer.decode(
          await GlobalSettingsTransfer.export(Prefs(), includeSecrets: true));
      expect(GlobalSettingsTransfer.selectScope(full, module), expected);
      await initialize({
        ...source,
        'webdavStatus': true,
        'autoSync': true,
        'readingTimedSync': true,
        'customStoragePath': '/target/private',
        'syncAiSettingsEncryptionPassword': 'target-local',
        'bookCustomCssSelections': '{"local-book":{"index":2,"enabled":true}}',
        'readStyle': BookStyle(fontFamily: 'target-font').toJson(),
        'readTheme': ReadTheme(
                id: 7,
                backgroundColor: 'FFFFFFFF',
                textColor: 'FF000000',
                backgroundImagePath: '/target/bg')
            .toJson(),
        'bgimg':
            '{"type":"localFile","path":"target.png","alignment":"bottom","blur":0.0,"opacity":1.0}',
      });
      // Seed stale values for EVERY explicit default in the selected module.
      for (final entry in expected.entries) {
        if (entry.value is Map && entry.value['type'] == 'reset') {
          await Prefs().prefs.setString(entry.key, 'stale target default');
        }
      }
      final before = snapshot();
      await GlobalSettingsTransfer.apply(Prefs(), expected);
      final after = snapshot();
      for (final key in {...before.keys, ...after.keys}) {
        if (module == 'webdav' &&
            ['webdavStatus', 'autoSync', 'readingTimedSync'].contains(key)) {
          expect(after[key], false, reason: key);
        } else if (!expected.containsKey(key)) {
          expect(after[key], before[key],
              reason: '$module changed unrelated $key');
        } else if (['readStyle', 'readTheme', 'bgimg'].contains(key)) {
          continue; // Mixed local/portable objects checked below.
        } else if (expected[key]['type'] == 'reset') {
          expect(after.containsKey(key), false, reason: key);
        } else {
          expect(after[key], expected[key]['value'], reason: key);
        }
      }
      expect(Prefs().bookStyle.fontFamily, 'target-font');
      expect(Prefs().readTheme.backgroundImagePath, '/target/bg');
      expect(Prefs().bgimg.path, 'target.png');
      if (module == 'reading') {
        expect(Prefs().bookStyle.fontSize, 1.8);
        expect(Prefs().bookStyle.simulateBold, isTrue);
        expect(Prefs().bgimg.opacity, 0.5);
      }
    });

    test(
        '$module: credential switch omits secrets and preserves target credentials',
        () async {
      await initialize(source);
      final file = await GlobalSettingsTransfer.export(Prefs(), scope: module);
      expect(file, isNot(contains('test-only-secret')));
      final values = await GlobalSettingsTransfer.decode(file);
      await initialize(source);
      await GlobalSettingsTransfer.apply(Prefs(), values);
      for (final key in source.keys.where(
          (key) => source[key].toString().contains('test-only-secret'))) {
        expect(Prefs().prefs.get(key), source[key], reason: key);
      }
    });
  }

  test('registry covers every exported field exactly once', () async {
    await initialize(source);
    final keys = settingsModuleKeys.values
        .expand((s) => s.split(RegExp(r'\s+')))
        .toList();
    expect(keys.toSet().length, keys.length);
    final values = await GlobalSettingsTransfer.decode(
        await GlobalSettingsTransfer.export(Prefs(), includeSecrets: true));
    for (final key in values.keys.where((k) => k != prefsBackupVersionKey)) {
      expect(settingsModuleForKey(key), isNotNull, reason: key);
    }
  });

  test(
      'legacy defaults and format 1 remain readable without resetting omissions',
      () async {
    await initialize({'ttsRate': 1.4, 'fullTextTranslateRpm': 9});
    final migrated = await GlobalSettingsTransfer.decode(
        await GlobalSettingsTransfer.export(Prefs(), scope: 'ai'));
    expect(migrated['aiRpm']['value'], 9);
    expect(Prefs().prefs.getInt('fullTextTranslateRpm'), 9);
    final values = await GlobalSettingsTransfer.decode(jsonEncode({
      'kind': GlobalSettingsTransfer.kind,
      'version': 1,
      'preferences': {
        prefsBackupVersionKey: 1,
        'ttsVolume': {'type': 'double', 'value': 0.4}
      },
    }));
    await GlobalSettingsTransfer.apply(Prefs(), values);
    expect(Prefs().ttsRate, 1.4);
  });

  test('defaults reject attempts to erase local data or omitted secrets',
      () async {
    await initialize(source);
    for (final key in [
      'customStoragePath',
      'webdavInfo',
      'syncAiSettingsEncryptionPassword',
      'readStyle'
    ]) {
      final before = snapshot();
      await expectLater(
          GlobalSettingsTransfer.apply(Prefs(), {
            prefsBackupVersionKey: 1,
            key: {'type': 'reset', 'value': null},
          }),
          throwsFormatException);
      expect(snapshot(), before);
    }
  });

  test('global import credential switch is independent and off by default',
      () async {
    await initialize(source);
    final full = await GlobalSettingsTransfer.decode(
        await GlobalSettingsTransfer.export(Prefs(), includeSecrets: true));
    final filtered = GlobalSettingsTransfer.forImport(full);
    expect(jsonEncode(filtered), isNot(contains('test-only-secret')));
    expect(GlobalSettingsTransfer.forImport(full, includeSecrets: true), full);
    await initialize({'onlineTtsConfig_xiaomi': '{"key":"target-key"}'});
    await GlobalSettingsTransfer.apply(Prefs(), filtered);
    expect(Prefs().getOnlineTtsConfig('xiaomi')['key'], 'target-key');
    expect(Prefs().ttsRate, 1.2);
  });

  test('legacy ReadAny payloads are detected without a scope selector', () {
    final link = 'readany:${base64Encode(utf8.encode(jsonEncode({
          'backendType': 'webdav',
          'config': {'url': 'https://example.test'},
        })))}';
    final values = GlobalSettingsTransfer.legacy(link)!;
    expect(GlobalSettingsTransfer.includedScopes(values), ['webdav']);
  });

  for (final entry in <String, String>{
    'aiProviders': '[{"id":7}]',
    'webdavInfo': '[]',
    'readingRules': '{"convertChineseMode":"none","bionicReading":"yes"}',
    'customPageTurnConfig': 'x',
    'pageTurnStyle': 'unknown',
    'readAnySkillStates': '{"summary":"yes"}',
    'onlineTtsConfig_xiaomi': '{"instructions":false}',
    'customCssDefaultIndices': '[99]',
    'customCssProfiles': '[{"name":5,"css":""}]',
    'chapterSplitCustomRules':
        '[{"id":"a","name":"a","pattern":"[","samples":[]}]',
  }.entries) {
    test('invalid ${entry.key} cannot partially modify preferences', () async {
      await initialize(source);
      final before = snapshot();
      await expectLater(
          GlobalSettingsTransfer.apply(Prefs(), {
            prefsBackupVersionKey: 1,
            'ttsRate': {'type': 'double', 'value': 0.5},
            entry.key: {'type': 'string', 'value': entry.value},
          }),
          throwsA(anything));
      expect(snapshot(), before);
    });
  }
}
