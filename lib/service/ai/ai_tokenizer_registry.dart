import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:langchain_core/chat_models.dart';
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
  final Set<String> _countLogged = {};
  final Set<String> _warnedPaths = {};
  bool _loggedNoRules = false;

  List<AiTokenizerRule> get rules => List.unmodifiable([
        for (final list in _pluginRules.values) ...list,
      ]);

  List<AiTokenizerRule> rulesForPlugin(String pluginId) =>
      List.unmodifiable(_pluginRules[pluginId] ?? const []);

  void registerPluginTokenizers(String pluginId, List<AiTokenizerRule> rules) {
    _pluginRules[pluginId] = List.unmodifiable(rules);
    _countLogged.removeWhere((key) => key.startsWith('$pluginId/'));
    AnxLog.info('[Tokenizer] registered plugin=$pluginId rules=${rules.length} '
        '${rules.map((rule) => '${rule.id} models=${rule.models} encoding=${rule.encoding} vocab=${rule.vocabPath}').join('; ')}');
    notifyListeners();
  }

  void unregisterPlugin(String pluginId) {
    if (_pluginRules.remove(pluginId) != null) {
      _countLogged.removeWhere((key) => key.startsWith('$pluginId/'));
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

  /// Reads and parses the vocabulary files for all registered rules. Existing
  /// tokenizers stay cached; failures simply leave the heuristic fallback.
  Future<void> warmUp() async {
    final current = rules;
    if (current.isEmpty) {
      if (!_loggedNoRules) {
        _loggedNoRules = true;
        AnxLog.info(
            '[Tokenizer] no rules registered; estimates use calibration/heuristic');
      }
      return;
    }
    _loggedNoRules = false;
    for (final rule in current) {
      if (_attempted.contains(rule.vocabPath)) continue;
      final stopwatch = Stopwatch()..start();
      try {
        final file = File(rule.vocabPath);
        if (!await file.exists()) {
          if (_warnedPaths.add(rule.vocabPath)) {
            AnxLog.warning(
                '[Tokenizer] vocab missing rule=${rule.id} path=${rule.vocabPath}; will retry');
          }
          continue;
        }
        final content = await file.readAsString();
        final tokenizer = AiBpeTokenizer.parseTiktoken(content,
            encoding: rule.encoding);
        if (tokenizer.vocabularySize > 0) {
          _tokenizers[rule.vocabPath] = tokenizer;
          _attempted.add(rule.vocabPath);
          AnxLog.info(
              '[Tokenizer] loaded rule=${rule.id} encoding=${rule.encoding} entries=${tokenizer.vocabularySize} bytes=${content.length} ms=${stopwatch.elapsedMilliseconds}');
        } else if (_warnedPaths.add(rule.vocabPath)) {
          AnxLog.warning(
              '[Tokenizer] vocab empty rule=${rule.id} path=${rule.vocabPath}; will retry');
        }
      } catch (error) {
        // Keep the heuristic fallback and retry on the next warmUp.
        if (_warnedPaths.add(rule.vocabPath)) {
          AnxLog.warning(
              '[Tokenizer] vocab load failed rule=${rule.id} path=${rule.vocabPath}: $error; will retry');
        }
      }
    }
  }

  /// Exact token count for [text] when a loaded tokenizer matches the model.
  int? countTokens(String text, {required String providerId, required String model, String? forcedRuleId}) {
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

  bool hasLoadedTokenizer({required String providerId, required String model, String? forcedRuleId}) {
    final rule = resolveRule(
        providerId: providerId, model: model, forcedRuleId: forcedRuleId);
    return rule != null && _tokenizers[rule.vocabPath] != null;
  }

  /// Tokenizer-based approximation of a chat request. Per-message framing is
  /// added using the same small overhead as the heuristic estimator; the
  /// real chat template can differ slightly.
  int? countMessages(List<ChatMessage> messages,
      {required String providerId, required String model, String? forcedRuleId}) {
    final rule = resolveRule(
        providerId: providerId, model: model, forcedRuleId: forcedRuleId);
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
    if (_countLogged.add('${rule.id}|messages')) {
      AnxLog.info(
          '[Tokenizer] input count rule=${rule.id} provider=$providerId model=$model messages=${messages.length} tokens=$total');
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
    _countLogged.clear();
    _warnedPaths.clear();
    _loggedNoRules = false;
  }
}
