import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/models/tts_role_config.dart';
import 'package:modu_reader/service/ai/ai_cache.dart';
import 'package:modu_reader/service/ai/ai_key_rotator.dart';
import 'package:modu_reader/service/ai/index.dart';
import 'package:modu_reader/service/ai/ai_call_purpose.dart';
import 'package:modu_reader/service/ai/langchain_runner.dart';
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
    this.askWithProvider,
    int? maxChunkCharacters,
    this.preprocessProviderEnabled = false,
    this.preprocessProviderId = '',
  }) : _maxChunkCharacters = maxChunkCharacters ?? defaultMaxChunkCharacters;

  /// Test seam: replace the remote call with a deterministic function.
  final Future<String?> Function(String text)? ask;

  /// Test seam that also reports which provider id was used. When supplied it
  /// takes precedence over [ask] so fallback behaviour can be verified.
  final Future<String?> Function(String text, String? providerId)?
      askWithProvider;

  /// Optional dedicated provider for preprocessing, configured in the AI
  /// provider centre. When [preprocessProviderEnabled] is true and the id
  /// matches a usable provider, it is used instead of the default chat AI
  /// service; a failed request falls back to the default service.
  final bool preprocessProviderEnabled;
  final String preprocessProviderId;

  /// Upper bound for one AI request. Longer chapters are sent in chunks with a
  /// one-to-two sentence overlap so a quote spanning the boundary still has
  /// context on both sides. Readers can lower this in settings when their
  /// provider is slow or metered; callers pass the configured value in.
  static const int defaultMaxChunkCharacters =
      TtsRoleConfig.defaultAiPreprocessMaxChars;
  static const int overlapSentences = 2;

  /// The effective cap for this instance. Kept private so the static default
  /// above remains the single documented fallback value.
  final int _maxChunkCharacters;

  Future<Map<String, TtsSpeakerRole>?> preprocess({
    required String bookKey,
    required String chapterKey,
    required String chapterText,
    CancelableLangchainRunner? request,
  }) async {
    // Split the collected passages into sentences first. Both the AI prompt and
    // TtsRolePlan use splitSentences, so every label lines up with the exact
    // fragment that will later be synthesised.
    final texts = splitSentences(chapterText)
        .map((text) => text.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((text) => text.isNotEmpty)
        .toList(growable: false);
    if (texts.isEmpty ||
        texts.any((text) => text.length > _maxChunkCharacters)) {
      return null;
    }

    final provider = _providerIdentity();
    final identity = sha256
        .convert(utf8.encode(jsonEncode([
          'ttsRolePreprocess-v2',
          bookKey,
          chapterKey,
          provider.id,
          provider.model,
          provider.url,
          _maxChunkCharacters,
          texts,
        ])))
        .toString();
    final cacheKey = int.parse(identity.substring(0, 15), radix: 16);
    final cached = await _readCache(cacheKey, identity);
    if (request?.isCancelled == true) return null;
    if (cached != null &&
        cached.length == texts.length &&
        !cached.contains(RegExp(r'[^DN]'))) {
      return _toMap(texts, [
        for (final marker in cached.split(''))
          marker == 'D' ? TtsSpeakerRole.dialogue : TtsSpeakerRole.narration,
      ]);
    }

    var activeProviderId = provider.id;
    final roles = <TtsSpeakerRole>[];
    for (final chunk in _chunk(texts)) {
      if (request?.isCancelled == true) return null;
      var parsed = await _askRoles(chunk.texts, activeProviderId, request);
      if (parsed == null &&
          provider.fallbackId != null &&
          activeProviderId != provider.fallbackId &&
          request?.isCancelled != true) {
        AnxLog.info('AI role preprocess: trying the default service');
        activeProviderId = provider.fallbackId;
        parsed = await _askRoles(chunk.texts, activeProviderId, request);
      }
      if (parsed == null || request?.isCancelled == true) return null;
      // Keep the first result for overlapping context.
      roles.addAll(parsed.skip(roles.length - chunk.start));
    }
    if (roles.length != texts.length || request?.isCancelled == true) {
      return null;
    }
    // A chapter completed with fallback must not populate the dedicated cache.
    if (activeProviderId == provider.id) {
      await _writeCache(
          cacheKey,
          roles
              .map((role) => role == TtsSpeakerRole.dialogue ? 'D' : 'N')
              .join(),
          identity);
    }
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
        if (buffer.isNotEmpty &&
            buffer.length + required > _maxChunkCharacters) {
          break;
        }
        if (buffer.isNotEmpty) buffer.writeln();
        buffer.write(line);
      }
      chunks.add(_Chunk(
        start: cursor,
        texts: List.unmodifiable(texts.sublist(cursor, end)),
      ));
      if (end >= texts.length) break;
      var next = end;
      var size = texts[end].length;
      final earliest = math.max(cursor + 1, end - overlapSentences);
      while (next > earliest &&
          size + 1 + texts[next - 1].length <= _maxChunkCharacters) {
        size += 1 + texts[--next].length;
      }
      cursor = next;
    }
    return chunks;
  }

  List<TtsSpeakerRole>? _parseRoles(String answer, List<String> texts) {
    final lines = answer
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
    if (lines.length != texts.length) return null;
    final roles = <TtsSpeakerRole>[];
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      final TtsSpeakerRole role;
      final String mark;
      if (line.startsWith(kTtsRoleDialogueMark)) {
        role = TtsSpeakerRole.dialogue;
        mark = kTtsRoleDialogueMark;
      } else if (line.startsWith(kTtsRoleNarrationMark)) {
        role = TtsSpeakerRole.narration;
        mark = kTtsRoleNarrationMark;
      } else {
        return null;
      }
      if (normalize(line.substring(mark.length)) != normalize(texts[index])) {
        return null;
      }
      roles.add(role);
    }
    return roles;
  }

  Map<String, TtsSpeakerRole> _toMap(
    List<String> texts,
    List<TtsSpeakerRole> roles,
  ) {
    final map = <String, TtsSpeakerRole>{};
    final ambiguous = <String>{};
    for (var index = 0; index < texts.length; index++) {
      final key = normalize(texts[index]);
      final previous = map[key];
      if (previous != null && previous != roles[index]) ambiguous.add(key);
      map[key] = roles[index];
    }
    return map..removeWhere((key, _) => ambiguous.contains(key));
  }

  /// Matches [TtsRolePlan]'s normalization so a collected passage finds its
  /// role even when the model reflowed whitespace inside a line.
  static String normalize(String text) => text.replaceAll(RegExp(r'\s'), '');

  /// Splits a passage into sentence units at Chinese sentence-ending marks and
  /// newlines. Both the AI input builder and [TtsRolePlan] use this so the
  /// labels line up with the fragments that are actually synthesised.
  static List<String> splitSentences(String text,
      {bool preserveWhitespace = false}) {
    if (text.trim().isEmpty) return const [];
    final result = <String>[];
    final buffer = StringBuffer();
    for (final rune in text.runes) {
      final char = String.fromCharCode(rune);
      buffer.write(char);
      if (_kSentenceEnds.contains(char) || char == '\n') {
        final unit = buffer.toString();
        if (unit.trim().isNotEmpty) {
          result.add(preserveWhitespace ? unit : unit.trim());
        }
        buffer.clear();
      }
    }
    final tail = buffer.toString();
    if (tail.trim().isNotEmpty) {
      result.add(preserveWhitespace ? tail : tail.trim());
    }
    return result;
  }

  ({String? id, String model, String url, String? fallbackId})
      _providerIdentity() {
    try {
      final prefs = Prefs();
      final selected = prefs.selectedAiService;
      final providers = prefs
          .getAiProviders()
          .whereType<Map<String, dynamic>>()
          .map(AiProvider.fromJson)
          .toList();
      final defaultProvider =
          providers.where((item) => item.id == selected).firstOrNull ??
              providers.where((item) => item.enabled).firstOrNull;
      final defaultId = defaultProvider?.id ?? selected;
      final dedicated =
          preprocessProviderEnabled && preprocessProviderId.isNotEmpty
              ? providers
                  .where((item) =>
                      item.id == preprocessProviderId &&
                      item.enabled &&
                      AiKeyRotator.hasValidKey(item) &&
                      item.model.trim().isNotEmpty)
                  .firstOrNull
              : null;
      final provider = dedicated ?? defaultProvider;
      if (provider != null) {
        return (
          id: provider.id,
          model: provider.model,
          url: provider.url,
          fallbackId:
              dedicated != null && provider.id != defaultId ? defaultId : null,
        );
      }
      final legacy = prefs.getAiConfig(selected);
      return (
        id: defaultId,
        model: legacy['model'] ?? '',
        url: legacy['url'] ?? '',
        fallbackId: null,
      );
    } catch (_) {
      return (id: null, model: '', url: '', fallbackId: null);
    }
  }

  Future<List<TtsSpeakerRole>?> _askRoles(
    List<String> texts,
    String? providerId,
    CancelableLangchainRunner? request,
  ) async {
    final answer = await _ask(texts.join('\n'), providerId, request);
    return answer == null ? null : _parseRoles(answer, texts);
  }

  Future<String?> _ask(
    String text,
    String? providerId,
    CancelableLangchainRunner? request,
  ) async {
    try {
      if (askWithProvider != null) {
        return await askWithProvider!(text, providerId);
      }
      if (ask != null) return await ask!(text);
      final messages = <ChatMessage>[
        SystemChatMessage(content: kTtsRolePreprocessPrompt),
        HumanChatMessage(content: ChatMessageContent.text(text)),
      ];
      String? last;
      await for (final emission in aiGenerateStream(messages,
          identifier: providerId,
          requestRunner: request,
          purpose: AiCallPurpose.ttsRolePreprocess)) {
        last = emission;
      }
      if (last == null) return null;
      final answer = splitReasoningEnvelope(last).answerContent.trim();
      if (answer.isEmpty || answer.contains('AI service not configured')) {
        return null;
      }
      return answer;
    } catch (error) {
      AnxLog.warning('AI role preprocess failed: ${error.runtimeType}');
      return null;
    }
  }

  Future<String?> _readCache(int hash, String identity) async {
    try {
      final entry = await AiCache.getAiCache(hash);
      return entry?.identifier == identity ? entry!.data : null;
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
