import 'package:flutter_test/flutter_test.dart';
import 'package:langchain_core/chat_models.dart';
import 'package:langchain_core/language_models.dart';
import 'package:langchain_core/tools.dart';
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/service/ai/ai_usage_collector.dart';
import 'package:modu_reader/service/ai/ai_usage_estimator.dart';
import 'package:modu_reader/service/ai/ai_usage_record.dart';

LanguageModelUsage _usage({int? prompt, int? completion, int? total}) {
  return LanguageModelUsage(
    promptTokens: prompt,
    responseTokens: completion,
    totalTokens: total,
  );
}

void main() {
  group('AiTokenEstimator', () {
    test('counts CJK characters one token each and other text four chars per token',
        () {
      expect(AiTokenEstimator.estimateText(''), 0);
      expect(AiTokenEstimator.estimateText('   \n\t'), 0);
      expect(AiTokenEstimator.estimateText('你好'), 2);
      expect(AiTokenEstimator.estimateText('你好，世界！'), 6);
      expect(AiTokenEstimator.estimateText('hello world'), 3);
      expect(AiTokenEstimator.estimateText('hello 你好'), 4);
    });

    test('adds message and request framing overhead', () {
      expect(
        AiTokenEstimator.estimateMessages([ChatMessage.humanText('你好')]),
        AiTokenEstimator.tokensPerRequest +
            AiTokenEstimator.tokensPerMessage +
            2,
      );
      expect(
        AiTokenEstimator.estimateMessages(const []),
        AiTokenEstimator.tokensPerRequest,
      );
    });

    test('includes AI tool calls in prompt message estimates', () {
      final message = AIChatMessage(
        content: 'hello',
        toolCalls: const [
          AIChatMessageToolCall(
            id: 'call-1',
            name: 'demo',
            argumentsRaw: '{"a":1}',
            arguments: {},
          ),
        ],
      );
      final textOnly = AiTokenEstimator.estimateMessages([
        const AIChatMessage(content: 'hello'),
      ]);
      expect(
        AiTokenEstimator.estimateMessages([message]),
        greaterThan(textOnly),
      );
    });

    test('estimates tool definitions and tool-call responses', () {
      const tools = [
        ToolSpec(name: 'demo', description: 'demo', inputJsonSchema: {}),
      ];
      expect(AiTokenEstimator.estimateTools(tools), 8 + 1 + 1 + 1);
      expect(AiTokenEstimator.estimateTools(const []), 0);
      const call = AIChatMessageToolCall(
        id: '1',
        name: 'demo',
        argumentsRaw: '{"a":1}',
        arguments: {},
      );
      expect(
        AiTokenEstimator.estimateResponse(
          content: 'hello',
          reasoning: '思考',
          toolCalls: const [call],
        ),
        greaterThan(AiTokenEstimator.estimateText('思考')),
      );
    });
  });

  group('AiUsageCollector', () {
    final messages = [ChatMessage.humanText('你好')];

    test('uses the final OpenAI-compatible total instead of summing chunks',
        () {
      final collector = AiUsageCollector()..beginRequest();
      collector.observe(_usage());
      collector.observe(_usage(prompt: 10, completion: 20, total: 30));
      collector.finishRequest(messages: messages, outputText: '世界');
      final snapshot = collector.snapshot();
      expect(snapshot.promptTokens, 10);
      expect(snapshot.completionTokens, 20);
      expect(snapshot.totalTokens, 30);
      expect(snapshot.promptEstimated, isFalse);
      expect(snapshot.completionEstimated, isFalse);
      expect(snapshot.requestCount, 1);
    });

    test('takes the latest cumulative snapshot from Gemini-style chunks', () {
      final collector = AiUsageCollector()..beginRequest();
      collector.observe(_usage(prompt: 10, completion: 2, total: 12));
      collector.observe(_usage(prompt: 10, completion: 5, total: 15));
      collector.observe(_usage(prompt: 10, completion: 9, total: 19));
      collector.finishRequest(messages: messages, outputText: '');
      final snapshot = collector.snapshot();
      expect(snapshot.promptTokens, 10);
      expect(snapshot.completionTokens, 9);
      expect(snapshot.totalTokens, 19);
      expect(snapshot.estimated, isFalse);
    });

    test('combines Anthropic start input with final output totals', () {
      final collector = AiUsageCollector()..beginRequest();
      collector.observe(_usage(prompt: 12, completion: 1, total: 13));
      collector.observe(_usage(completion: 30, total: 30));
      collector.finishRequest(messages: messages, outputText: '');
      final snapshot = collector.snapshot();
      expect(snapshot.promptTokens, 12);
      expect(snapshot.completionTokens, 30);
      expect(snapshot.totalTokens, 42);
      expect(snapshot.estimated, isFalse);
    });

    test('estimates both sides when a provider reports no usage', () {
      final collector = AiUsageCollector()..beginRequest();
      collector.finishRequest(messages: messages, outputText: '世界');
      final snapshot = collector.snapshot();
      expect(snapshot.promptTokens, 3 + 4 + 2);
      expect(snapshot.completionTokens, 2);
      expect(snapshot.totalTokens, 11);
      expect(snapshot.promptEstimated, isTrue);
      expect(snapshot.completionEstimated, isTrue);
      expect(snapshot.estimated, isTrue);
      expect(snapshot.requestCount, 1);
    });

    test('keeps reported prompt tokens and estimates only the missing side',
        () {
      final collector = AiUsageCollector()..beginRequest();
      collector.observe(_usage(prompt: 100));
      collector.finishRequest(messages: messages, outputText: '世界');
      final snapshot = collector.snapshot();
      expect(snapshot.promptTokens, 100);
      expect(snapshot.promptEstimated, isFalse);
      expect(snapshot.completionTokens, 2);
      expect(snapshot.completionEstimated, isTrue);
      expect(snapshot.totalTokens, 102);
    });

    test('derives the missing side from a reported total', () {
      final collector = AiUsageCollector()..beginRequest();
      collector.observe(_usage(prompt: 100, total: 130));
      collector.finishRequest(messages: messages, outputText: '世界');
      final snapshot = collector.snapshot();
      expect(snapshot.promptTokens, 100);
      expect(snapshot.completionTokens, 30);
      expect(snapshot.completionEstimated, isFalse);
      expect(snapshot.totalTokens, 130);
    });

    test('splits a total-only report using the heuristic ratio', () {
      final collector = AiUsageCollector()..beginRequest();
      collector.observe(_usage(total: 100));
      collector.finishRequest(messages: messages, outputText: '世界');
      final snapshot = collector.snapshot();
      // Heuristic: prompt 9, completion 2 -> prompt gets 9/11 of the total.
      expect(snapshot.promptTokens, 82);
      expect(snapshot.completionTokens, 18);
      expect(snapshot.totalTokens, 100);
      expect(snapshot.promptEstimated, isTrue);
      expect(snapshot.completionEstimated, isTrue);
    });

    test('sums separate agent requests', () {
      final collector = AiUsageCollector();
      for (var i = 0; i < 2; i++) {
        collector.beginRequest();
        collector.observe(_usage(prompt: 10, completion: 20, total: 30));
        collector.finishRequest(messages: messages, outputText: '');
      }
      final snapshot = collector.snapshot();
      expect(snapshot.promptTokens, 20);
      expect(snapshot.completionTokens, 40);
      expect(snapshot.totalTokens, 60);
      expect(snapshot.requestCount, 2);
    });

    test('ignores duplicate finishes and requests that never started', () {
      final collector = AiUsageCollector();
      collector.finishRequest(messages: messages, outputText: '');
      expect(collector.snapshot().requestCount, 0);

      collector.beginRequest();
      collector.finishRequest(messages: messages, outputText: '');
      collector.finishRequest(messages: messages, outputText: '');
      expect(collector.snapshot().requestCount, 1);
    });
  });

  group('computeAiCallCost', () {
    test('multiplies token counts by per-million prices', () {
      const pricing = AiModelPricing(
        inputPerMillion: 2,
        outputPerMillion: 8,
        currency: 'CNY',
      );
      expect(
        computeAiCallCost(
          promptTokens: 1000000,
          completionTokens: 500000,
          totalTokens: 1500000,
          pricing: pricing,
        ),
        closeTo(6.0, 1e-9),
      );
    });

    test('bills reasoning tokens present only in the total at output price',
        () {
      const pricing = AiModelPricing(
        inputPerMillion: 2,
        outputPerMillion: 8,
        currency: 'CNY',
      );
      // 50 candidate tokens + 30 extra thinking tokens.
      expect(
        computeAiCallCost(
          promptTokens: 100,
          completionTokens: 50,
          totalTokens: 180,
          pricing: pricing,
        ),
        closeTo(100 / 1000000 * 2 + 80 / 1000000 * 8, 1e-12),
      );
    });

    test('returns null when no usable price is configured', () {
      expect(
        computeAiCallCost(
          promptTokens: 100,
          completionTokens: 50,
          totalTokens: 150,
          pricing: null,
        ),
        isNull,
      );
      expect(
        computeAiCallCost(
          promptTokens: 100,
          completionTokens: 50,
          totalTokens: 150,
          pricing: const AiModelPricing(),
        ),
        isNull,
      );
      expect(
        computeAiCallCost(
          promptTokens: 100,
          completionTokens: 50,
          totalTokens: 150,
          pricing: const AiModelPricing(
            inputPerMillion: 0,
            outputPerMillion: 0,
          ),
        ),
        isNull,
      );
    });

    test('supports input-only pricing', () {
      const pricing = AiModelPricing(inputPerMillion: 1);
      expect(
        computeAiCallCost(
          promptTokens: 1000000,
          completionTokens: 1000000,
          totalTokens: 2000000,
          pricing: pricing,
        ),
        closeTo(1.0, 1e-9),
      );
    });
  });

  group('AiUsageRecord', () {
    test('snapshots price and duration and round-trips JSON', () {
      final started = DateTime(2026, 12, 21, 10);
      final record = AiUsageRecord.fromSnapshot(
        startedAt: started,
        finishedAt: started.add(const Duration(milliseconds: 1500)),
        usage: const AiUsageSnapshot(
          promptTokens: 1000,
          completionTokens: 500,
          totalTokens: 1500,
          promptEstimated: false,
          completionEstimated: false,
          requestCount: 2,
        ),
        providerId: 'deepseek',
        providerTitle: 'DeepSeek',
        protocol: 'openai',
        model: 'deepseek-v4-flash',
        purpose: 'chat',
        success: true,
        cancelled: false,
        pricing: const AiModelPricing(
          inputPerMillion: 2,
          outputPerMillion: 8,
          currency: 'CNY',
        ),
        id: 'fixed-id',
      );
      expect(record.cost,
          closeTo(1000 / 1000000 * 2 + 500 / 1000000 * 8, 1e-12));
      expect(record.durationMs, 1500);
      expect(record.estimated, isFalse);

      final decoded = AiUsageRecord.fromJson(record.toJson());
      expect(decoded.id, 'fixed-id');
      expect(decoded.providerTitle, 'DeepSeek');
      expect(decoded.model, 'deepseek-v4-flash');
      expect(decoded.requestCount, 2);
      expect(decoded.cost, record.cost);
      expect(decoded.currency, 'CNY');
      expect(decoded.inputPricePerMillion, 2);
      expect(decoded.outputPricePerMillion, 8);
      expect(decoded.estimated, isFalse);
    });

    test('leaves cost null when the provider has no pricing', () {
      final record = AiUsageRecord.fromSnapshot(
        startedAt: DateTime(2026, 12, 21),
        finishedAt: DateTime(2026, 12, 21, 0, 0, 1),
        usage: const AiUsageSnapshot(
          promptTokens: 10,
          completionTokens: 5,
          totalTokens: 15,
          promptEstimated: true,
          completionEstimated: false,
          requestCount: 1,
        ),
        providerId: 'fixture',
        providerTitle: 'Fixture',
        protocol: 'openai',
        model: 'fixture-model',
        purpose: 'connectionTest',
        success: false,
        cancelled: true,
      );
      expect(record.cost, isNull);
      expect(record.hasPricing, isFalse);
      expect(record.estimated, isTrue);
      expect(record.cancelled, isTrue);
      final decoded = AiUsageRecord.fromJson(record.toJson());
      expect(decoded.cost, isNull);
      expect(decoded.cancelled, isTrue);
      expect(decoded.purpose, 'connectionTest');
    });
  });

  group('AiUsageSummary', () {
    AiUsageRecord record({
      required String id,
      required int prompt,
      required int completion,
      required int total,
      bool estimated = false,
      bool success = true,
      double? cost,
      String? currency,
    }) {
      return AiUsageRecord(
        id: id,
        timestamp: DateTime(2026, 12, 21, 10).millisecondsSinceEpoch,
        providerId: 'p',
        providerTitle: 'Provider',
        protocol: 'openai',
        model: 'm',
        purpose: 'chat',
        promptTokens: prompt,
        completionTokens: completion,
        totalTokens: total,
        promptEstimated: estimated,
        completionEstimated: false,
        requestCount: 2,
        durationMs: 100,
        success: success,
        cancelled: false,
        cost: cost,
        currency: currency,
      );
    }

    test('aggregates tokens, calls, estimated/failed counts and costs', () {
      final summary = AiUsageSummary.fromRecords([
        record(
          id: 'a',
          prompt: 100,
          completion: 50,
          total: 150,
          cost: 0.01,
          currency: 'CNY',
        ),
        record(
          id: 'b',
          prompt: 10,
          completion: 5,
          total: 15,
          estimated: true,
          success: false,
          cost: 0.02,
          currency: 'USD',
        ),
      ]);
      expect(summary.calls, 2);
      expect(summary.modelRequests, 4);
      expect(summary.promptTokens, 110);
      expect(summary.completionTokens, 55);
      expect(summary.totalTokens, 165);
      expect(summary.estimatedCalls, 1);
      expect(summary.failedCalls, 1);
      expect(summary.costByCurrency['CNY'], 0.01);
      expect(summary.costByCurrency['USD'], 0.02);

      final decoded = AiUsageSummary.fromJson(summary.toJson());
      expect(decoded.calls, 2);
      expect(decoded.totalTokens, 165);
      expect(decoded.costByCurrency['USD'], 0.02);
    });
  });

  group('formatAiCost', () {
    test('keeps precision for small costs and two decimals otherwise', () {
      expect(formatAiCost(0.00084, 'CNY'), '¥0.00084');
      expect(formatAiCost(0.5, 'USD'), '\$0.50');
      expect(formatAiCost(2.5, 'CNY'), '¥2.50');
      expect(formatAiCost(0, 'CNY'), '¥0.00');
      expect(aiCurrencySymbol('EUR'), '€');
    });
  });
}
