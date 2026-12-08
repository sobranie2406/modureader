import 'dart:math' as math;

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/models/tts_role_config.dart';
import 'package:modu_reader/service/ai/ai_cache.dart';
import 'package:modu_reader/service/ai/index.dart';
import 'package:modu_reader/utils/ai_reasoning_parser.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'package:langchain_core/chat_models.dart';

/// System prompt for the optional AI role pre-pass.
///
/// The reader feeds the model one sentence per line. Keeping the line count
/// fixed is what lets the Dart side map each answer line back to one sentence
/// without any fuzzy text matching. Context across lines is deliberately
/// requested so a quote opened in one sentence and closed in the next is still
/// classified as dialogue.
const String kTtsRolePreprocessPrompt = '''
你是中文小说朗读的角色标注器。请把下面的文本区分为「对话」和「旁白」两类。

规则：
1. 输入的每一行是一句话。请为【每一行】输出且只输出一行标注，保持行数完全不变，不要拆分、合并、增删任何行。
2. 输出格式：每行以 ⟦对话⟧ 或 ⟦旁白⟧ 开头，后紧跟【逐字原样】的该行原文，不要改写、总结、增删任何字。
3. 引号内的内容、以及「说/道/问/答/喊」等引语，属于对话；其余叙述、描写、心理活动属于旁白。
4. 跨行未闭合的引号，其后续行仍算对话，直到遇到闭合引号。请结合整段上下文判断，不要孤立地看每一行。
5. 只输出标注后的文本，不要输出解释、序号或任何多余内容。

文本：
''';

const String kTtsRoleDialogueMark = '⟦对话⟧';
const String kTtsRoleNarrationMark = '⟦旁白⟧';

class _Chunk {
  const _Chunk({required this.start, required this.texts});

  /// Index of [texts] inside the full sentence list.
  final int start;
  final List<String> texts;
}

/// Characters that end a Chinese sentence. A passage may contain both
/// narration and dialogue, so alignment has to happen at sentence level, not
/// passage level, or a mixed paragraph would lose the split that PR #69 added.
const String _kSentenceEnds = '。！？!?…';

/// Marks a batch of collected passages as dialogue or narration with the
/// reader's default AI provider.
///
/// Every method is fail-safe: a missing key, an error response, or a response
/// whose shape does not match the request returns `null`, and the caller falls
/// back to the built-in quote-stack splitter. Nothing is ever shown to the
/// reader, so a failed pre-pass must never interrupt playback.
class AiRolePreprocessor {
  const AiRolePreprocessor({
    this.ask,
    int? maxChunkCharacters,
  }) : _maxChunkCharacters = maxChunkCharacters ?? defaultMaxChunkCharacters;

  /// Test seam: replace the remote call with a deterministic function.
  final Future<String?> Function(String text)? ask;

  /// Upper bound for one AI request. Longer chapters are sent in chunks with a
  /// one-to-two sentence overlap so a quote spanning the boundary still has
  /// context on both sides. Readers can lower this in settings when their
  /// provider is slow or metered; callers pass the configured value in.
  static const int defaultMaxChunkCharacters = 6000;
  static const int overlapSentences = 2;

  /// The effective cap for this instance. Kept private so the static default
  /// above remains the single documented fallback value.
  final int _maxChunkCharacters;

  Future<Map<String, TtsSpeakerRole>?> preprocess({
    required String bookKey,
    required String chapterKey,
    required String chapterText,
  }) async {
    // Split the whole chapter into sentences first. Both the AI prompt and
    // TtsRolePlan use splitSentences, so every label lines up with the exact
    // fragment that will later be synthesised.
    final texts = splitSentences(chapterText)
        .map((text) => text.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((text) => text.isNotEmpty)
        .toList(growable: false);
    if (texts.isEmpty) return null;

    final identity = _identity(bookKey, chapterKey);
    final hash = Object.hash(identity, texts.join('\n'));

    final cached = await _readCache(hash);
    if (cached != null && cached.isNotEmpty) {
      final roles = _parseRoles(cached, texts.length);
      if (roles != null) return _toMap(texts, roles);
      // A stale entry that no longer matches this request is ignored; the
      // fresh result below overwrites it under the same hash only if the input
      // is identical, so a mismatch here means a hash collision and is safe
      // to discard.
    }

    final rolesByIndex = List<TtsSpeakerRole?>.filled(texts.length, null);
    for (final chunk in _chunk(texts)) {
      final answer = await _ask(chunk.texts.join('\n'));
      if (answer == null || answer.isEmpty) return null;
      final parsed = _parseRoles(answer, chunk.texts.length);
      if (parsed == null) return null;
      for (var index = 0; index < parsed.length; index++) {
        rolesByIndex[chunk.start + index] = parsed[index];
      }
    }

    // A gap means a chunk failed to align. Conservatively fall back to the
    // quote-stack splitter for the whole batch instead of mixing strategies.
    if (rolesByIndex.any((role) => role == null)) return null;
    final roles = rolesByIndex.cast<TtsSpeakerRole>();

    await _writeCache(
      hash,
      roles.asMap().entries
          .map((entry) => '${_mark(entry.value)}${texts[entry.key]}')
          .join('\n'),
      identity,
    );
    return _toMap(texts, roles);
  }

  List<_Chunk> _chunk(List<String> texts) {
    final chunks = <_Chunk>[];
    var cursor = 0;
    while (cursor < texts.length) {
      final buffer = StringBuffer();
      var end = cursor;
      for (; end < texts.length; end++) {
        final line = texts[end];
        final required = buffer.isEmpty ? line.length : line.length + 1;
        if (buffer.isNotEmpty && buffer.length + required > _maxChunkCharacters) {
          break;
        }
        if (buffer.isNotEmpty) buffer.writeln();
        buffer.write(line);
      }
      // A single passage longer than the cap still has to be sent, otherwise
      // the loop would never advance.
      if (end == cursor) end = math.min(cursor + 1, texts.length);
      chunks.add(_Chunk(
        start: cursor,
        texts: List.unmodifiable(texts.sublist(cursor, end)),
      ));
      if (end >= texts.length) break;
      // Carry the last one or two passages into the next chunk. Those lines are
      // answered twice; the later answer simply overwrites the earlier one.
      cursor = math.max(0, end - overlapSentences);
    }
    return chunks;
  }

  List<TtsSpeakerRole>? _parseRoles(String answer, int expected) {
    final lines = answer
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
    if (lines.length != expected) return null;
    final roles = <TtsSpeakerRole>[];
    for (final line in lines) {
      if (line.startsWith(kTtsRoleDialogueMark)) {
        roles.add(TtsSpeakerRole.dialogue);
      } else if (line.startsWith(kTtsRoleNarrationMark)) {
        roles.add(TtsSpeakerRole.narration);
      } else {
        return null;
      }
    }
    return roles;
  }

  Map<String, TtsSpeakerRole> _toMap(
    List<String> texts,
    List<TtsSpeakerRole> roles,
  ) {
    final map = <String, TtsSpeakerRole>{};
    for (var index = 0; index < texts.length; index++) {
      map[_normalize(texts[index])] = roles[index];
    }
    return map;
  }

  /// Matches [TtsRolePlan]'s normalization so a collected passage finds its
  /// role even when the model reflowed whitespace inside a line.
  static String normalize(String text) => text.replaceAll(RegExp(r'\s'), '');
  String _normalize(String text) => normalize(text);

  /// Splits a passage into sentence units at Chinese sentence-ending marks and
  /// newlines. Both the AI input builder and [TtsRolePlan] use this so the
  /// labels line up with the fragments that are actually synthesised.
  static List<String> splitSentences(String text) {
    if (text.trim().isEmpty) return const [];
    final result = <String>[];
    final buffer = StringBuffer();
    for (final rune in text.runes) {
      final char = String.fromCharCode(rune);
      buffer.write(char);
      if (_kSentenceEnds.contains(char) || char == '\n') {
        final unit = buffer.toString().trim();
        if (unit.isNotEmpty) result.add(unit);
        buffer.clear();
      }
    }
    final tail = buffer.toString().trim();
    if (tail.isNotEmpty) result.add(tail);
    return result;
  }

  String _mark(TtsSpeakerRole role) => role == TtsSpeakerRole.dialogue
      ? kTtsRoleDialogueMark
      : kTtsRoleNarrationMark;

  /// Changing provider or model invalidates cached annotations.
  String _identity(String bookKey, String chapterKey) {
    var providerId = 'unknown';
    var model = '';
    try {
      providerId = Prefs().selectedAiService;
      for (final raw in Prefs().getAiProviders()) {
        if (raw is! Map<String, dynamic>) continue;
        final provider = AiProvider.fromJson(raw);
        if (provider.id == providerId) {
          model = provider.model;
          break;
        }
      }
    } catch (_) {
      // Preferences can be unavailable in early startup and in unit tests.
    }
    return 'ttsRolePreprocess|$bookKey|$chapterKey|$providerId|$model';
  }

  Future<String?> _ask(String text) async {
    if (ask != null) {
      try {
        return await ask!(text);
      } catch (_) {
        return null;
      }
    }
    try {
      final messages = <ChatMessage>[
        SystemChatMessage(content: kTtsRolePreprocessPrompt),
        HumanChatMessage(content: ChatMessageContent.text(text)),
      ];
      String? last;
      await for (final emission in aiGenerateStream(messages)) {
        last = emission;
      }
      if (last == null) return null;
      final answer = splitReasoningEnvelope(last).answerContent.trim();
      if (answer.isEmpty || answer.contains('AI service not configured')) {
        return null;
      }
      return answer;
    } catch (error) {
      AnxLog.warning('AI role preprocess failed: $error');
      return null;
    }
  }

  Future<String?> _readCache(int hash) async {
    try {
      final entry = await AiCache.getAiCache(hash);
      return entry?.data;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(int hash, String data, String identity) async {
    try {
      await AiCache.setAiCache(hash, data, identity, const <ChatMessage>[]);
    } catch (_) {
      // A full or unavailable cache must not break pre-processing.
    }
  }
}
