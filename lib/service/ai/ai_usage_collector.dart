import 'package:langchain_core/chat_models.dart';
import 'package:langchain_core/language_models.dart';
import 'package:langchain_core/tools.dart';
import 'package:modu_reader/service/ai/ai_usage_estimator.dart';

/// Token usage for one finished AI call. A call can contain several model
/// requests when tools are involved.
class AiUsageSnapshot {
  const AiUsageSnapshot({
    required this.promptTokens,
    required this.completionTokens,
    required this.totalTokens,
    required this.promptEstimated,
    required this.completionEstimated,
    required this.requestCount,
  });

  static const AiUsageSnapshot empty = AiUsageSnapshot(
    promptTokens: 0,
    completionTokens: 0,
    totalTokens: 0,
    promptEstimated: false,
    completionEstimated: false,
    requestCount: 0,
  );

  final int promptTokens;
  final int completionTokens;
  final int totalTokens;

  /// Whether the prompt count had to be estimated for at least one request.
  final bool promptEstimated;

  /// Whether the completion count had to be estimated for at least one request.
  final bool completionEstimated;

  /// Number of model requests aggregated into this snapshot.
  final int requestCount;

  bool get estimated => promptEstimated || completionEstimated;

  @override
  String toString() => 'AiUsageSnapshot(prompt: $promptTokens, '
      'completion: $completionTokens, total: $totalTokens, '
      'promptEstimated: $promptEstimated, '
      'completionEstimated: $completionEstimated, requests: $requestCount)';
}

/// Aggregates streamed [LanguageModelUsage] values into one call total.
///
/// Providers differ in how they report usage while streaming:
/// - OpenAI-compatible providers usually send a single final total;
/// - Gemini sends a cumulative snapshot with every chunk;
/// - Anthropic sends input tokens up front and the final output total at the
///   end.
///
/// Keeping the latest non-null value for each field therefore works for all
/// three shapes, while summing chunks would double-count. Agent iterations are
/// separate model requests, so each finished request is added to the total.
class AiUsageCollector {
  int? _currentPrompt;
  int? _currentCompletion;
  int? _currentTotal;
  bool _requestOpen = false;

  int _promptTokens = 0;
  int _completionTokens = 0;
  int _totalTokens = 0;
  bool _promptEstimated = false;
  bool _completionEstimated = false;
  int _requestCount = 0;

  /// Marks the start of one model request. Safe to call once per request.
  void beginRequest() {
    _currentPrompt = null;
    _currentCompletion = null;
    _currentTotal = null;
    _requestOpen = true;
  }

  /// Records the usage carried by one streamed chunk.
  void observe(LanguageModelUsage usage) {
    _requestOpen = true;
    if (usage.promptTokens != null) _currentPrompt = usage.promptTokens;
    if (usage.responseTokens != null) _currentCompletion = usage.responseTokens;
    if (usage.totalTokens != null) _currentTotal = usage.totalTokens;
  }

  /// Finishes the current request, estimating whatever the provider did not
  /// report, and adds it to the call total. Repeated calls for the same request
  /// are ignored.
  /// Finishes the current request and returns the snapshot for that single
  /// request, or null when no request is open.
  AiUsageSnapshot? finishRequest({
    required List<ChatMessage> messages,
    List<ToolSpec>? tools,
    String outputText = '',
    bool includeReasoning = false,
  }) {
    if (!_requestOpen) return null;
    _requestOpen = false;

    final estimatedPrompt = AiTokenEstimator.estimateMessages(messages,
        tools: tools, includeReasoning: includeReasoning);
    final estimatedCompletion = AiTokenEstimator.estimateText(outputText);

    final reportedPrompt = _currentPrompt;
    final reportedCompletion = _currentCompletion;
    final reportedTotal = _currentTotal;

    int prompt;
    int completion;
    var promptEstimated = false;
    var completionEstimated = false;

    if (reportedPrompt != null) {
      prompt = reportedPrompt;
    } else if (reportedCompletion != null && reportedTotal != null) {
      prompt = _clampNonNegative(reportedTotal - reportedCompletion);
    } else {
      prompt = estimatedPrompt;
      promptEstimated = true;
    }

    if (reportedCompletion != null) {
      completion = reportedCompletion;
    } else if (reportedPrompt != null && reportedTotal != null) {
      completion = _clampNonNegative(reportedTotal - reportedPrompt);
    } else {
      completion = estimatedCompletion;
      completionEstimated = true;
    }

    // Only a total was reported: keep that real total but split it using the
    // heuristic ratio, and flag both parts as inferred.
    if (reportedPrompt == null &&
        reportedCompletion == null &&
        reportedTotal != null) {
      final estimatedTotal = estimatedPrompt + estimatedCompletion;
      if (estimatedTotal > 0) {
        prompt = (reportedTotal * estimatedPrompt / estimatedTotal).round();
        completion = _clampNonNegative(reportedTotal - prompt);
      } else {
        prompt = reportedTotal;
        completion = 0;
      }
      promptEstimated = true;
      completionEstimated = true;
    }

    final resolvedTotal = reportedTotal == null
        ? prompt + completion
        : (reportedTotal > prompt + completion
            ? reportedTotal
            : prompt + completion);

    _promptTokens += prompt;
    _completionTokens += completion;
    _totalTokens += resolvedTotal;
    _promptEstimated = _promptEstimated || promptEstimated;
    _completionEstimated = _completionEstimated || completionEstimated;
    _requestCount += 1;

    _currentPrompt = null;
    _currentCompletion = null;
    _currentTotal = null;
    return AiUsageSnapshot(
      promptTokens: prompt,
      completionTokens: completion,
      totalTokens: resolvedTotal,
      promptEstimated: promptEstimated,
      completionEstimated: completionEstimated,
      requestCount: 1,
    );
  }

  AiUsageSnapshot snapshot() => AiUsageSnapshot(
        promptTokens: _promptTokens,
        completionTokens: _completionTokens,
        totalTokens: _totalTokens,
        promptEstimated: _promptEstimated,
        completionEstimated: _completionEstimated,
        requestCount: _requestCount,
      );

  static int _clampNonNegative(int value) => value < 0 ? 0 : value;
}
