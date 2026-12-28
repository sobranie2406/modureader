import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:langchain_core/chat_models.dart';
import 'package:langchain_core/tools.dart';
import 'package:modu_reader/service/ai/ai_bpe_tokenizer.dart';
import 'package:modu_reader/service/ai/ai_usage_estimator.dart';
import 'package:modu_reader/utils/log/common.dart';

/// One model-to-vocabulary mapping contributed by a plugin.
class AiTokenizerRule {
  const AiTokenizerRule({
    required this.id,
    required this.name,
    required this.pluginId,
    required this.models,
    required this.vocabPath,
    this.providerId,
    this.encoding = 'tiktoken',
  });

  final String id;
  final String name;
  final String pluginId;
  final List<String> models;

  /// Absolute path of the vocabulary file inside the plugin directory.
  final String vocabPath;
  final String? providerId;
  final String encoding;

  bool matchesProvider(String provider) {
    final wanted = providerId?.trim().toLowerCase() ?? '';
    return wanted.isEmpty || wanted == provider.toLowerCase();
  }

  /// Higher is more specific; 0 means the model is not covered.
  int matchScore(String model) {
    final candidate = model.trim().toLowerCase();
    if (candidate.isEmpty) return 0;
    var best = 0;
    for (final raw in models) {
      final pattern = raw.trim().toLowerCase();
      if (pattern.isEmpty) continue;
      if (pattern == candidate) return 3;
      if (!pattern.contains('*')) continue;
      final parts = pattern.split('*');
      if (!candidate.startsWith(parts.first) ||
          !candidate.endsWith(parts.last)) {
        continue;
      }
      final end = candidate.length - parts.last.length;
      var cursor = parts.first.length;
      for (final part in parts.skip(1).take(parts.length - 2)) {
        if (cursor > end) break;
        final next = candidate.indexOf(part, cursor);
        cursor = next < 0 ? end + 1 : next + part.length;
      }
      if (cursor <= end) {
        final score = parts.length == 2 && parts.last.isEmpty ? 2 : 1;
        if (score > best) best = score;
      }
    }
    return best;
  }
}

/// Runtime registry for tokenizers contributed by enabled plugins. Like the
/// pricing registry it is rebuilt from manifests on every start and never
/// persisted. Vocabulary files are read lazily by [warmUp] and cached.
class AiTokenizerRegistry extends ChangeNotifier {
  AiTokenizerRegistry();

  static final AiTokenizerRegistry instance = AiTokenizerRegistry();

  final Map<String, List<AiTokenizerRule>> _pluginRules = {};
  final Map<String, AiBpeTokenizer> _tokenizers = {};

  final Set<String> _countLogged = {};
  final Set<String> _warnedPaths = {};

  List<AiTokenizerRule> get rules => List.unmodifiable([
        for (final list in _pluginRules.values) ...list,
      ]);

  List<AiTokenizerRule> rulesForPlugin(String pluginId) =>
      List.unmodifiable(_pluginRules[pluginId] ?? const []);

  void _evictPlugin(String pluginId) {
    for (final rule
        in _pluginRules.remove(pluginId) ?? const <AiTokenizerRule>[]) {
      _tokenizers.remove(rule.vocabPath);
      _warnedPaths.remove(rule.vocabPath);
    }
    _countLogged.removeWhere((key) => key.startsWith('$pluginId/'));
  }

  void registerPluginTokenizers(String pluginId, List<AiTokenizerRule> rules) {
    _evictPlugin(pluginId);
    _pluginRules[pluginId] = List.unmodifiable(rules);
    AnxLog.info(
        '[Tokenizer] registered plugin=$pluginId rules=${rules.length}');
    notifyListeners();
  }

  void unregisterPlugin(String pluginId) {
    if (_pluginRules.containsKey(pluginId)) {
      _evictPlugin(pluginId);
      AnxLog.info('[Tokenizer] unregistered plugin=$pluginId');
      notifyListeners();
    }
  }

  AiTokenizerRule? resolveRule({
    required String providerId,
    required String model,
    String? forcedRuleId,
  }) {
    if (forcedRuleId != null && forcedRuleId.isNotEmpty) {
      for (final rule in rules) {
        if (rule.id != forcedRuleId) continue;
        if (!rule.matchesProvider(providerId) || rule.matchScore(model) == 0) {
          return null;
        }
        return rule;
      }
      return null;
    }
    AiTokenizerRule? best;
    var bestScore = 0;
    for (final rule in rules) {
      if (!rule.matchesProvider(providerId)) continue;
      final modelScore = rule.matchScore(model);
      if (modelScore == 0) continue;
      final score =
          modelScore + ((rule.providerId?.trim().isNotEmpty ?? false) ? 2 : 0);
      if (score > bestScore) {
        bestScore = score;
        best = rule;
      }
    }
    return best;
  }

  static AiBpeTokenizer _loadVocab(String path) =>
      AiBpeTokenizer.parseTiktoken(File(path).readAsStringSync());

  /// Only load the vocabulary chosen for this request. Parse off the UI isolate.
  Future<void> warmUp(AiTokenizerRule rule) async {
    if (_tokenizers.containsKey(rule.vocabPath)) return;
    try {
      final tokenizer = await compute(_loadVocab, rule.vocabPath);
      // A plugin may have been disabled or updated while the file was loading.
      if (_pluginRules[rule.pluginId]?.contains(rule) != true) return;
      if (tokenizer.vocabularySize > 0) {
        _tokenizers[rule.vocabPath] = tokenizer;
        return;
      }
    } on Exception {
      // Fall back to the built-in estimate and retry on the next request.
    }
    if (_warnedPaths.add(rule.vocabPath)) {
      AnxLog.warning('[Tokenizer] vocabulary unavailable for ${rule.id}');
    }
  }

  /// Estimated token count for [text] when a loaded tokenizer matches the model.
  int? countTokens(String text,
      {required String providerId,
      required String model,
      String? forcedRuleId}) {
    final rule = resolveRule(
        providerId: providerId, model: model, forcedRuleId: forcedRuleId);
    if (rule == null) return null;
    final tokenizer = _tokenizers[rule.vocabPath];
    if (tokenizer == null) return null;
    final count = tokenizer.count(text);
    if (_countLogged.add('${rule.id}|tokens')) {
      AnxLog.info(
          '[Tokenizer] live count rule=${rule.id} provider=$providerId model=$model chars=${text.length} tokens=$count');
    }
    return count;
  }

  bool hasLoadedTokenizer(
      {required String providerId,
      required String model,
      String? forcedRuleId}) {
    final rule = resolveRule(
        providerId: providerId, model: model, forcedRuleId: forcedRuleId);
    return rule != null && _tokenizers[rule.vocabPath] != null;
  }

  /// Tokenizer-based approximation of a chat request. Pass the agent's
  /// [systemMessage] and [tools] when they are not already part of [messages]
  /// (the runner adds them separately), so the count matches the real prompt.
  /// Per-message/tool framing uses the same small overhead as the heuristic
  /// estimator; the real chat template can differ slightly.
  int? countMessages(List<ChatMessage> messages,
      {required String providerId,
      required String model,
      String? forcedRuleId,
      ChatMessage? systemMessage,
      List<ToolSpec>? tools,
      bool includeReasoning = false}) {
    final rule = resolveRule(
        providerId: providerId, model: model, forcedRuleId: forcedRuleId);
    if (rule == null) return null;
    final tokenizer = _tokenizers[rule.vocabPath];
    if (tokenizer == null) return null;
    var total = AiTokenEstimator.tokensPerRequest;
    if (systemMessage != null) {
      total += AiTokenEstimator.tokensPerMessage;
      total += tokenizer.count(systemMessage.contentAsString);
    }
    for (final message in messages) {
      total += AiTokenEstimator.tokensPerMessage;
      if (message is AIChatMessage) {
        total += tokenizer.count(message.content);
        // Requests carrying tools must echo previous reasoning content.
        if (includeReasoning) {
          total += tokenizer.count(message.reasoningContent);
        }
        for (final call in message.toolCalls) {
          total +=
              tokenizer.count(call.name) + tokenizer.count(call.argumentsRaw);
        }
      } else {
        total += tokenizer.count(message.contentAsString);
      }
    }
    if (tools != null) {
      for (final tool in tools) {
        // Count the same JSON shape an OpenAI-compatible request carries.
        total += tokenizer.count(jsonEncode({
          'type': 'function',
          'function': {
            'name': tool.name,
            'description': tool.description,
            'parameters': tool.inputJsonSchema,
          },
        }));
      }
    }
    if (_countLogged.add('${rule.id}|messages')) {
      AnxLog.info(
          '[Tokenizer] input count rule=${rule.id} provider=$providerId model=$model messages=${messages.length} system=${systemMessage != null} tools=${tools?.length ?? 0} tokens=$total');
    }
    return total;
  }

  @visibleForTesting
  void registerTokenizerForTest(
      AiTokenizerRule rule, AiBpeTokenizer tokenizer) {
    _tokenizers[rule.vocabPath] = tokenizer;
  }

  @visibleForTesting
  void resetForTest() {
    _pluginRules.clear();
    _tokenizers.clear();

    _countLogged.clear();
    _warnedPaths.clear();
  }
}
