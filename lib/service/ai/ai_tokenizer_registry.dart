import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:langchain_core/chat_models.dart';
import 'package:modu_reader/service/ai/ai_bpe_tokenizer.dart';
import 'package:modu_reader/service/ai/ai_usage_estimator.dart';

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
      if (pattern.endsWith('*')) {
        final prefix = pattern.substring(0, pattern.length - 1);
        if (candidate.startsWith(prefix) && best < 2) best = 2;
        continue;
      }
      if (pattern.contains('*')) {
        final regex = RegExp(
            '^${pattern.split('*').map(RegExp.escape).join('.*')}\$');
        if (regex.hasMatch(candidate) && best < 1) best = 1;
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
  final Set<String> _attempted = {};

  List<AiTokenizerRule> get rules => List.unmodifiable([
        for (final list in _pluginRules.values) ...list,
      ]);

  List<AiTokenizerRule> rulesForPlugin(String pluginId) =>
      List.unmodifiable(_pluginRules[pluginId] ?? const []);

  void registerPluginTokenizers(String pluginId, List<AiTokenizerRule> rules) {
    _pluginRules[pluginId] = List.unmodifiable(rules);
    notifyListeners();
  }

  void unregisterPlugin(String pluginId) {
    if (_pluginRules.remove(pluginId) != null) notifyListeners();
  }

  AiTokenizerRule? resolveRule({
    required String providerId,
    required String model,
  }) {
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

  /// Reads and parses the vocabulary files for all registered rules. Existing
  /// tokenizers stay cached; failures simply leave the heuristic fallback.
  Future<void> warmUp() async {
    for (final rule in rules) {
      if (_attempted.contains(rule.vocabPath)) continue;
      _attempted.add(rule.vocabPath);
      try {
        final file = File(rule.vocabPath);
        if (!await file.exists()) continue;
        final content = await file.readAsString();
        final tokenizer = AiBpeTokenizer.parseTiktoken(content,
            encoding: rule.encoding);
        if (tokenizer.vocabularySize > 0) {
          _tokenizers[rule.vocabPath] = tokenizer;
        }
      } catch (_) {
        // Keep the heuristic fallback when a vocabulary cannot be read.
      }
    }
  }

  /// Exact token count for [text] when a loaded tokenizer matches the model.
  int? countTokens(String text, {required String providerId, required String model}) {
    final rule = resolveRule(providerId: providerId, model: model);
    if (rule == null) return null;
    final tokenizer = _tokenizers[rule.vocabPath];
    if (tokenizer == null) return null;
    return tokenizer.count(text);
  }

  bool hasLoadedTokenizer({required String providerId, required String model}) {
    final rule = resolveRule(providerId: providerId, model: model);
    return rule != null && _tokenizers[rule.vocabPath] != null;
  }

  /// Tokenizer-based approximation of a chat request. Per-message framing is
  /// added using the same small overhead as the heuristic estimator; the
  /// real chat template can differ slightly.
  int? countMessages(List<ChatMessage> messages,
      {required String providerId, required String model}) {
    final rule = resolveRule(providerId: providerId, model: model);
    if (rule == null) return null;
    final tokenizer = _tokenizers[rule.vocabPath];
    if (tokenizer == null) return null;
    var total = AiTokenEstimator.tokensPerRequest +
        AiTokenEstimator.tokensPerTool;
    for (final message in messages) {
      total += AiTokenEstimator.tokensPerMessage;
      if (message is AIChatMessage) {
        total += tokenizer.count(message.content);
        total += tokenizer.count(message.reasoningContent);
        for (final call in message.toolCalls) {
          total += tokenizer.count(call.name) +
              tokenizer.count(call.argumentsRaw);
        }
      } else {
        total += tokenizer.count(message.contentAsString);
      }
    }
    return total;
  }

  @visibleForTesting
  void registerTokenizerForTest(AiTokenizerRule rule, AiBpeTokenizer tokenizer) {
    _attempted.add(rule.vocabPath);
    _tokenizers[rule.vocabPath] = tokenizer;
  }

  @visibleForTesting
  void resetForTest() {
    _pluginRules.clear();
    _tokenizers.clear();
    _attempted.clear();
  }
}
