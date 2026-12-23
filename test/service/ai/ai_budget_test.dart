import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:langchain_core/chat_models.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/service/ai/ai_budget.dart';
import 'package:modu_reader/service/ai/ai_call_purpose.dart';
import 'package:modu_reader/service/ai/ai_usage_record.dart';
import 'package:modu_reader/service/ai/ai_usage_store.dart';
import 'package:modu_reader/service/ai/index.dart';
import 'package:shared_preferences/shared_preferences.dart';

AiUsageRecord _record({
  required String id,
  required DateTime time,
  double? cost,
  String? currency,
  int prompt = 1000,
  int completion = 0,
}) {
  return AiUsageRecord(
    id: id,
    timestamp: time.millisecondsSinceEpoch,
    providerId: 'deepseek',
    providerTitle: 'DeepSeek',
    protocol: 'openai',
    model: 'deepseek-flash',
    purpose: 'chat',
    promptTokens: prompt,
    completionTokens: completion,
    totalTokens: prompt + completion,
    promptEstimated: false,
    completionEstimated: false,
    requestCount: 1,
    durationMs: 100,
    success: true,
    cancelled: false,
    cost: cost,
    currency: currency,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AiUsageStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    store = AiUsageStore.inMemory();
  });

  tearDown(() {
    store.dispose();
  });

  group('AiBudgetService', () {
    test('is disabled by default and until an amount is configured', () async {
      final now = DateTime(2026, 12, 22);
      var status = const AiBudgetService().evaluate(store: store, now: now);
      expect(status.configured, isFalse);
      expect(status.blocked, isFalse);
      Prefs().aiBudgetEnabled = true;
      status = const AiBudgetService().evaluate(store: store, now: now);
      expect(status.configured, isFalse);
      Prefs().aiBudgetAmount = 10;
      status = const AiBudgetService().evaluate(store: store, now: now);
      expect(status.configured, isTrue);
      expect(status.ratio, 0);
      expect(status.blocked, isFalse);
    });

    test('warns at 80 percent and blocks at 100 percent when enforcing',
        () async {
      final now = DateTime(2026, 12, 22, 12);
      Prefs().aiBudgetEnabled = true;
      Prefs().aiBudgetAmount = 10;
      Prefs().aiBudgetCurrency = 'CNY';
      Prefs().aiBudgetWarnPercent = 80;
      Prefs().aiBudgetEnforce = true;
      await store.add(_record(id: 'a', time: now, cost: 8, currency: 'CNY'));
      var status = const AiBudgetService().evaluate(store: store, now: now);
      expect(status.reachedWarn, isTrue);
      expect(status.reachedLimit, isFalse);
      expect(status.blocked, isFalse);
      expect(status.remaining, closeTo(2, 1e-9));
      await store.add(_record(id: 'b', time: now, cost: 2, currency: 'CNY'));
      status = const AiBudgetService().evaluate(store: store, now: now);
      expect(status.reachedLimit, isTrue);
      expect(status.blocked, isTrue);
      expect(status.remaining, 0);
      Prefs().aiBudgetEnforce = false;
      status = const AiBudgetService().evaluate(store: store, now: now);
      expect(status.reachedLimit, isTrue);
      expect(status.blocked, isFalse);
    });

    test('counts only the selected currency and the current month', () async {
      final now = DateTime(2027, 1, 10);
      Prefs().aiBudgetEnabled = true;
      Prefs().aiBudgetAmount = 10;
      Prefs().aiBudgetCurrency = 'CNY';
      await store.add(_record(
          id: 'old',
          time: DateTime(2026, 12, 31, 23),
          cost: 9,
          currency: 'CNY'));
      await store.add(_record(id: 'usd', time: now, cost: 9, currency: 'USD'));
      await store.add(_record(id: 'unpriced', time: now));
      await store.add(_record(id: 'cny', time: now, cost: 1, currency: 'CNY'));
      final status = const AiBudgetService().evaluate(store: store, now: now);
      expect(status.spent, closeTo(1, 1e-9));
      expect(status.unpricedCalls, 1);
      expect(status.reachedWarn, isFalse);
      expect(status.blocked, isFalse);
      expect(status.otherCurrencies['USD'], closeTo(9, 1e-9));
      expect(status.otherCurrencies.containsKey('CNY'), isFalse);
      expect(aiBudgetOtherCurrenciesText(status), '\$9.00');
    });
  });

  group('aiGenerateStream budget guard', () {
    const provider = AiProvider(
      id: 'fixture',
      title: 'Fixture',
      url: 'https://example.test/v1',
      protocol: AiProtocol.openai,
      model: 'fixture-model',
      apiKeys: [AiApiKey(id: 'fixture', key: 'not-a-real-key')],
    );

    test('blocks the request before any HTTP call when the limit is reached',
        () async {
      final now = DateTime.now();
      Prefs().aiBudgetEnabled = true;
      Prefs().aiBudgetAmount = 0.001;
      Prefs().aiBudgetCurrency = 'CNY';
      Prefs().aiBudgetEnforce = true;
      await store
          .add(_record(id: 'spent', time: now, cost: 1, currency: 'CNY'));
      var requests = 0;
      final visible = await http.runWithClient(() async {
        final chunks = <String>[];
        await for (final text in aiGenerateStream(
          [ChatMessage.humanText('你好')],
          providerOverride: provider,
          usageStore: store,
        )) {
          chunks.add(text);
        }
        return chunks.join();
      },
          () => MockClient((_) async {
                requests++;
                return http.Response('unexpected', 500);
              }));
      expect(requests, 0);
      expect(
        visible.contains('Monthly AI budget reached') ||
            visible.contains('本月 AI 费用已达上限'),
        isTrue,
      );
    });

    test('automated calls never receive budget warnings as content', () async {
      Prefs().aiBudgetEnabled = true;
      Prefs().aiBudgetAmount = 0.5;
      Prefs().aiBudgetCurrency = 'CNY';
      Prefs().aiBudgetEnforce = true;
      await store.add(
          _record(id: 'spent', time: DateTime.now(), cost: 1, currency: 'CNY'));
      for (final purpose in [
        AiCallPurpose.translation,
        AiCallPurpose.classicalTranslation,
        AiCallPurpose.ttsRolePreprocess,
        AiCallPurpose.plugin,
        AiCallPurpose.connectionTest,
      ]) {
        await expectLater(
          aiGenerateStream([ChatMessage.humanText('example')],
              purpose: purpose, providerOverride: provider, usageStore: store),
          emitsInOrder([emitsError(isA<StateError>()), emitsDone]),
        );
      }
      expect(store.records, hasLength(1));
    });

    test('does not block when the limit only warns', () async {
      final now = DateTime.now();
      Prefs().aiBudgetEnabled = true;
      Prefs().aiBudgetAmount = 0.001;
      Prefs().aiBudgetCurrency = 'CNY';
      Prefs().aiBudgetEnforce = false;
      await store
          .add(_record(id: 'spent', time: now, cost: 1, currency: 'CNY'));
      var requests = 0;
      await http.runWithClient(() async {
        await aiGenerateStream(
          [ChatMessage.humanText('你好')],
          providerOverride: provider,
          usageStore: store,
        ).drain<void>();
      },
          () => MockClient((_) async {
                requests++;
                return http.Response('server error', 500);
              }));
      expect(requests, greaterThan(0));
    });
  });
}
