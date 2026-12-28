import 'dart:convert';

import 'package:langchain_core/chat_models.dart';
import 'package:langchain_core/tools.dart';

/// Heuristic token estimation, used only when a provider does not report
/// usage for a request.
///
/// Provider-reported counts always take precedence. The heuristic intentionally
/// leans slightly high: every CJK character counts as one token (rather than
/// the sub-character average of most tokenizers), other text uses the common
/// "four characters per token" approximation, and every message/tool adds a
/// small framing overhead. It is meant for cost awareness, not billing.
abstract final class AiTokenEstimator {
  /// Chat-format overhead for one message (role + separators).
  static const int tokensPerMessage = 4;

  /// Priming tokens added to every model request.
  static const int tokensPerRequest = 3;

  /// Framing overhead for one tool definition.
  static const int tokensPerTool = 8;

  /// Overhead for one tool call emitted by the model.
  static const int tokensPerToolCall = 6;

  static int estimateText(String text) {
    if (text.isEmpty) return 0;
    var cjk = 0;
    var other = 0;
    for (final rune in text.runes) {
      if (_isCjk(rune)) {
        cjk++;
      } else if (!_isWhitespace(rune)) {
        other++;
      }
    }
    return cjk + (other / 4).ceil();
  }

  /// Estimates the chat request. Pass the agent's [systemMessage] and [tools]
  /// when they are not already part of [messages], so the baseline matches
  /// what is actually sent to the provider.
  static int estimateMessages(
    List<ChatMessage> messages, {
    ChatMessage? systemMessage,
    List<ToolSpec>? tools,
    bool includeReasoning = false,
  }) {
    var tokens = tokensPerRequest;
    if (systemMessage != null) {
      tokens += tokensPerMessage;
      tokens += estimateText(_messageText(systemMessage));
    }
    for (final message in messages) {
      tokens += tokensPerMessage;
      tokens += estimateText(
          _messageText(message, includeReasoning: includeReasoning));
    }
    tokens += estimateTools(tools);
    return tokens;
  }

  static int estimateTools(List<ToolSpec>? tools) {
    if (tools == null || tools.isEmpty) return 0;
    var tokens = 0;
    for (final tool in tools) {
      tokens += tokensPerTool;
      tokens += estimateText(tool.name);
      tokens += estimateText(tool.description);
      tokens += estimateText(jsonEncode(tool.inputJsonSchema));
    }
    return tokens;
  }

  /// Stable fingerprint of the prompt prefix that a prompt cache can reuse:
  /// the system prompt, the tool definitions, and the first message. A
  /// changed fingerprint means the cached prefix cannot be reused.
  static String requestPrefixFingerprint({
    required List<ChatMessage> messages,
    ChatMessage? systemMessage,
    List<ToolSpec>? tools,
  }) {
    final buffer = StringBuffer();
    if (systemMessage != null) buffer.write(_messageText(systemMessage));
    buffer.write('\u0001');
    for (final tool in tools ?? const <ToolSpec>[]) {
      buffer
        ..write(tool.name)
        ..write('\u0002')
        ..write(tool.description)
        ..write('\u0002')
        ..write(jsonEncode(tool.inputJsonSchema))
        ..write('\u0003');
    }
    buffer.write('\u0001');
    // System context can precede the actual conversation in a reading chat.
    for (final message in messages) {
      buffer.write(
          jsonEncode([message is SystemChatMessage, _messageText(message)]));
      if (message is! SystemChatMessage) break;
    }
    return _fnv1a32(buffer.toString());
  }

  static String _fnv1a32(String text) {
    var hash = 0x811c9dc5;
    for (final code in text.codeUnits) {
      hash ^= code;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  /// Estimates a model response from its visible text, reasoning text, and any
  /// tool calls it emitted.
  static int estimateResponse({
    String content = '',
    String reasoning = '',
    List<AIChatMessageToolCall> toolCalls = const [],
  }) {
    var tokens = estimateText(content) + estimateText(reasoning);
    for (final call in toolCalls) {
      tokens += tokensPerToolCall;
      tokens += estimateText(call.name);
      tokens += estimateText(call.argumentsRaw);
    }
    return tokens;
  }

  static String _messageText(ChatMessage message,
      {bool includeReasoning = false}) {
    if (message is AIChatMessage) {
      // Reasoning content is echoed only when the request carries tools.
      final buffer = StringBuffer(message.content);
      if (includeReasoning) buffer.write(message.reasoningContent);
      for (final call in message.toolCalls) {
        buffer
          ..write(call.name)
          ..write(call.argumentsRaw);
      }
      return buffer.toString();
    }
    return message.contentAsString;
  }

  static bool _isCjk(int rune) {
    return (rune >= 0x3000 && rune <= 0x30FF) || // CJK punctuation, kana
        (rune >= 0x3400 && rune <= 0x4DBF) || // Extension A
        (rune >= 0x4E00 && rune <= 0x9FFF) || // Unified ideographs
        (rune >= 0xAC00 && rune <= 0xD7AF) || // Hangul syllables
        (rune >= 0xF900 && rune <= 0xFAFF) || // Compatibility ideographs
        (rune >= 0xFF00 && rune <= 0xFFEF) || // Full-width forms
        (rune >= 0x20000 && rune <= 0x2FA1F); // Extensions B-F
  }

  static bool _isWhitespace(int rune) {
    return rune == 0x20 ||
        rune == 0x09 ||
        rune == 0x0A ||
        rune == 0x0D ||
        rune == 0xA0 ||
        rune == 0x3000;
  }
}
