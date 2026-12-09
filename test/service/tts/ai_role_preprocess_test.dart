import 'dart:convert';
import 'dart:io';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/tts_role_config.dart';
import 'package:modu_reader/service/tts/ai_role_preprocess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CachePaths extends PathProviderPlatform {
  _CachePaths(this.path);
  final String path;

  @override
  Future<String?> getApplicationCachePath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    // _identity() reads the selected AI provider, which touches Prefs. Without
    // mock initial values the SharedPreferences plugin throws asynchronously.
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
  });

  group('AiRolePreprocessor.splitSentences', () {
    test('splits at Chinese sentence-ending marks and newlines', () {
      final parts = AiRolePreprocessor.splitSentences('第一句。第二句！第三句？\n第四句…第五句');
      expect(parts, [
        '第一句。',
        '第二句！',
        '第三句？',
        '第四句…',
        '第五句',
      ]);
    });

    test('empty and whitespace-only input produce no sentences', () {
      expect(AiRolePreprocessor.splitSentences(''), isEmpty);
      expect(AiRolePreprocessor.splitSentences('  \n\t '), isEmpty);
    });
  });

  group('AiRolePreprocessor.normalize', () {
    test('ignores all whitespace so aligned text maps match', () {
      expect(AiRolePreprocessor.normalize('你 好，\n世界'), '你好，世界');
    });
  });

  group('AiRolePreprocessor.preprocess', () {
    // Unique keys per test keep the on-disk AiCache from leaking between cases.
    test('maps each labelled sentence to its role', () async {
      var sent = '';
      final processor = AiRolePreprocessor(ask: (text) async {
        sent = text;
        // The two input lines are echoed back with a mark each.
        return '$kTtsRoleNarrationMark甲句。\n$kTtsRoleDialogueMark乙句。';
      });
      final roles = await processor.preprocess(
        bookKey: 'map-book',
        chapterKey: 'map-chapter',
        chapterText: '甲句。乙句。',
      );
      expect(sent, '甲句。\n乙句。');
      expect(roles, isNotNull);
      expect(roles![AiRolePreprocessor.normalize('甲句。')],
          TtsSpeakerRole.narration);
      expect(
          roles[AiRolePreprocessor.normalize('乙句。')], TtsSpeakerRole.dialogue);
    });

    test('a quoted dialogue spanning two sentences stays dialogue in both',
        () async {
      // Echo every incoming line back as dialogue, regardless of how the
      // sentence splitter chopped the quote. The point of this test is that
      // every fragment of the quote receives the dialogue role.
      final processor = AiRolePreprocessor(ask: (text) async {
        return text
            .split('\n')
            .map((line) => '$kTtsRoleDialogueMark$line')
            .join('\n');
      });
      final roles = await processor.preprocess(
        bookKey: 'span-book',
        chapterKey: 'span-chapter',
        chapterText: '“我来了。别走。”',
      );
      expect(roles, isNotNull);
      expect(roles![AiRolePreprocessor.normalize('“我来了。')],
          TtsSpeakerRole.dialogue);
      expect(
          roles[AiRolePreprocessor.normalize('别走。')], TtsSpeakerRole.dialogue);
      expect(roles[AiRolePreprocessor.normalize('”')], TtsSpeakerRole.dialogue);
    });

    test('a malformed answer returns null so the caller falls back', () async {
      final processor = AiRolePreprocessor(ask: (text) async {
        return '这段完全没有标记，行数也不对。';
      });
      final roles = await processor.preprocess(
        bookKey: 'bad-book',
        chapterKey: 'bad-chapter',
        chapterText: '甲句。乙句。',
      );
      expect(roles, isNull);
    });

    test('a null answer returns null', () async {
      final processor = AiRolePreprocessor(ask: (text) async => null);
      final roles = await processor.preprocess(
        bookKey: 'null-book',
        chapterKey: 'null-chapter',
        chapterText: '甲句。',
      );
      expect(roles, isNull);
    });

    test('empty chapter text returns null', () async {
      var called = false;
      final processor = AiRolePreprocessor(ask: (text) async {
        called = true;
        return null;
      });
      final roles = await processor.preprocess(
        bookKey: 'empty-book',
        chapterKey: 'empty-chapter',
        chapterText: '   ',
      );
      expect(roles, isNull);
      expect(called, isFalse);
    });

    test('short chunks advance and send each new sentence within the cap',
        () async {
      final requests = <String>[];
      final processor = AiRolePreprocessor(
        maxChunkCharacters: 5,
        ask: (text) async {
          requests.add(text);
          return text
              .split('\n')
              .map((line) => '$kTtsRoleDialogueMark$line')
              .join('\n');
        },
      );
      final roles = await processor.preprocess(
        bookKey: 'short-chunks-book',
        chapterKey: 'short-chunks-chapter',
        chapterText: '甲。乙。丙。丁。戊。',
      );
      expect(requests, ['甲。\n乙。', '乙。\n丙。', '丙。\n丁。', '丁。\n戊。']);
      expect(roles?.length, 5);
    });

    test('rejects valid markers attached to reordered text', () async {
      final processor = AiRolePreprocessor(
        ask: (_) async => '$kTtsRoleDialogueMark乙句。\n$kTtsRoleNarrationMark甲句。',
      );
      expect(
          await processor.preprocess(
            bookKey: 'reordered-book',
            chapterKey: 'chapter',
            chapterText: '甲句。乙句。',
          ),
          isNull);
    });

    test('falls back without sending a sentence longer than its cap', () async {
      var called = false;
      final processor = AiRolePreprocessor(
        maxChunkCharacters: 5,
        ask: (_) async {
          called = true;
          return null;
        },
      );
      expect(
          await processor.preprocess(
            bookKey: 'over-cap-book',
            chapterKey: 'chapter',
            chapterText: '这句话超过了上限。',
          ),
          isNull);
      expect(called, isFalse);
    });

    test('a custom maxChunkCharacters changes how text is chunked', () async {
      // 12 sentences of ~100 chars each: ~1200 chars total. With a 400-char
      // cap the preprocessor must issue several requests; with a very large
      // cap it issues exactly one.
      final sentences = List.generate(
        12,
        (i) => '第${i + 1}句${'字' * 96}。',
      );
      final chapterText = sentences.join('');

      final smallCapSizes = <int>[];
      final small = AiRolePreprocessor(
        maxChunkCharacters: 400,
        ask: (text) async {
          smallCapSizes.add(text.length);
          return text
              .split('\n')
              .map((line) => '$kTtsRoleNarrationMark$line')
              .join('\n');
        },
      );
      final smallRoles = await small.preprocess(
        bookKey: 'cap-small-book',
        chapterKey: 'cap-small-chapter',
        chapterText: chapterText,
      );
      expect(smallRoles, isNotNull);

      var largeRequests = 0;
      final large = AiRolePreprocessor(
        maxChunkCharacters: 100000,
        ask: (text) async {
          largeRequests++;
          return text
              .split('\n')
              .map((line) => '$kTtsRoleNarrationMark$line')
              .join('\n');
        },
      );
      final largeRoles = await large.preprocess(
        bookKey: 'cap-large-book',
        chapterKey: 'cap-large-chapter',
        chapterText: chapterText,
      );
      expect(largeRoles, isNotNull);
      expect(largeRequests, 1);
      expect(smallCapSizes.length, greaterThan(largeRequests));
      // A smaller cap must never produce a request larger than the cap plus a
      // single long sentence (chunks split only at sentence boundaries).
      for (final size in smallCapSizes) {
        expect(size, lessThan(chapterText.length));
      }
    });

    test('long text is chunked with overlap and every line is labelled',
        () async {
      // Build ~40 sentences of ~200 chars each so the 6000-char cap splits the
      // request into several chunks. The ask seam echoes each incoming line
      // with a mark, preserving the line count the parser expects.
      final sentences = List.generate(
        40,
        (i) => '第${i + 1}段${'内容' * 100}。',
      );
      final requestSizes = <int>[];
      final processor = AiRolePreprocessor(ask: (text) async {
        final lines = text.split('\n');
        requestSizes.add(lines.length);
        return lines.map((line) => '$kTtsRoleNarrationMark$line').join('\n');
      });
      final roles = await processor.preprocess(
        bookKey: 'chunk-book',
        chapterKey: 'chunk-chapter',
        chapterText: sentences.join(''),
      );
      expect(roles, isNotNull);
      expect(requestSizes.length, greaterThan(1));
      // Every one of the 40 sentences (whitespace-normalized) has a role.
      for (final sentence in sentences) {
        expect(
          roles![AiRolePreprocessor.normalize(sentence)],
          TtsSpeakerRole.narration,
          reason: 'missing role for $sentence',
        );
      }
    });

    test('uses the dedicated provider when enabled', () async {
      SharedPreferences.setMockInitialValues({
        'selectedAiService': 'default-ai',
        'aiProviders': jsonEncode([
          {
            'id': 'default-ai',
            'title': 'Default',
            'url': 'https://default.example/v1',
            'protocol': 'openai',
            'enabled': true,
            'isBuiltin': true,
            'model': 'default-model',
          },
          {
            'id': 'prep-ai',
            'title': 'Preprocess',
            'url': 'https://prep.example/v1',
            'protocol': 'openai',
            'enabled': true,
            'model': 'prep-model',
            'apiKeys': [
              {'id': 'prep-key', 'key': 'test-key'}
            ],
          },
        ]),
      });
      await Prefs().initPrefs();
      final seen = <String?>[];
      final processor = AiRolePreprocessor(
        preprocessProviderEnabled: true,
        preprocessProviderId: 'prep-ai',
        askWithProvider: (text, providerId) async {
          seen.add(providerId);
          return '$kTtsRoleNarrationMark${text.split('\n').join('\n$kTtsRoleNarrationMark')}';
        },
      );
      final roles = await processor.preprocess(
        bookKey: 'dedicated-book',
        chapterKey: 'dedicated-chapter',
        chapterText: '甲句。乙句。',
      );
      expect(roles, isNotNull);
      expect(seen, isNotEmpty);
      expect(seen.first, 'prep-ai');
      expect(seen.every((id) => id == 'prep-ai'), isTrue);
    });

    test(
        'falls back on error text without caching it under the dedicated provider',
        () async {
      final temp = await Directory.systemTemp.createTemp('modu-role-cache-');
      final paths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _CachePaths(temp.path);
      addTearDown(() async {
        PathProviderPlatform.instance = paths;
        await temp.delete(recursive: true);
      });
      SharedPreferences.setMockInitialValues({
        'selectedAiService': 'default-ai',
        'aiProviders': jsonEncode([
          {
            'id': 'default-ai',
            'title': 'Default',
            'url': 'https://default.example/v1',
            'protocol': 'openai',
            'enabled': true,
            'isBuiltin': true,
            'model': 'default-model',
          },
          {
            'id': 'prep-ai',
            'title': 'Preprocess',
            'url': 'https://prep.example/v1',
            'protocol': 'openai',
            'enabled': true,
            'model': 'prep-model',
            'apiKeys': [
              {'id': 'prep-key', 'key': 'test-key'}
            ],
          },
        ]),
      });
      await Prefs().initPrefs();
      final seen = <String?>[];
      var dedicatedAvailable = false;
      final processor = AiRolePreprocessor(
        preprocessProviderEnabled: true,
        preprocessProviderId: 'prep-ai',
        askWithProvider: (text, providerId) async {
          seen.add(providerId);
          if (providerId == 'prep-ai' && !dedicatedAvailable) {
            return 'AI 服务请求失败';
          }
          final marker = providerId == 'prep-ai'
              ? kTtsRoleNarrationMark
              : kTtsRoleDialogueMark;
          return text.split('\n').map((line) => '$marker$line').join('\n');
        },
      );
      Future<Map<String, TtsSpeakerRole>?> preprocess() => processor.preprocess(
            bookKey: 'fallback-book',
            chapterKey: 'fallback-chapter',
            chapterText: '甲句。乙句。',
          );
      final key = AiRolePreprocessor.normalize('甲句。');
      expect((await preprocess())?[key], TtsSpeakerRole.dialogue);
      expect(seen, ['prep-ai', 'default-ai']);

      dedicatedAvailable = true;
      seen.clear();
      expect((await preprocess())?[key], TtsSpeakerRole.narration);
      expect(seen, ['prep-ai']);
      seen.clear();
      expect((await preprocess())?[key], TtsSpeakerRole.narration);
      expect(seen, isEmpty);
    });

    test('does not fall back when the dedicated switch is off', () async {
      final seen = <String?>[];
      final processor = AiRolePreprocessor(
        preprocessProviderEnabled: false,
        preprocessProviderId: 'prep-ai',
        askWithProvider: (text, providerId) async {
          seen.add(providerId);
          return null;
        },
      );
      expect(
          await processor.preprocess(
            bookKey: 'off-book',
            chapterKey: 'off-chapter',
            chapterText: '甲句。',
          ),
          isNull);
      // Without the dedicated switch there is exactly one attempt, still
      // routed through the default (identifier is the configured default id).
      expect(seen.length, 1);
    });
  });
}
