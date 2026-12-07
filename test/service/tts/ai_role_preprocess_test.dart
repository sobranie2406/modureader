import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/tts_role_config.dart';
import 'package:modu_reader/service/tts/ai_role_preprocess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
        return '${kTtsRoleNarrationMark}甲句。\n${kTtsRoleDialogueMark}乙句。';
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
      expect(roles[AiRolePreprocessor.normalize('乙句。')],
          TtsSpeakerRole.dialogue);
    });

    test('a quoted dialogue spanning two sentences stays dialogue in both',
        () async {
      // Echo every incoming line back as dialogue, regardless of how the
      // sentence splitter chopped the quote. The point of this test is that
      // every fragment of the quote receives the dialogue role.
      final processor = AiRolePreprocessor(ask: (text) async {
        return text
            .split('\n')
            .map((line) => '${kTtsRoleDialogueMark}$line')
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
      expect(roles[AiRolePreprocessor.normalize('别走。')],
          TtsSpeakerRole.dialogue);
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
        return lines
            .map((line) => '${kTtsRoleNarrationMark}$line')
            .join('\n');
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
  });
}
