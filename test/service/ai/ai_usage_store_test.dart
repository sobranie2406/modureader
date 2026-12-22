import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/service/ai/ai_usage_record.dart';
import 'package:modu_reader/service/ai/ai_usage_store.dart';
import 'package:path/path.dart' as p;

AiUsageRecord _record(
  int index, {
  int prompt = 10,
  int completion = 5,
  double? cost,
  String? currency,
  String purpose = 'chat',
  DateTime? time,
}) {
  return AiUsageRecord(
    id: 'r$index',
    timestamp: (time ?? DateTime(2026, 12, 21, 10, index)).millisecondsSinceEpoch,
    providerId: 'provider',
    providerTitle: 'Provider',
    protocol: 'openai',
    model: 'model',
    purpose: purpose,
    promptTokens: prompt,
    completionTokens: completion,
    totalTokens: prompt + completion,
    promptEstimated: false,
    completionEstimated: false,
    requestCount: 1,
    durationMs: 10,
    success: true,
    cancelled: false,
    cost: cost,
    currency: currency,
  );
}

void main() {
  late Directory tempDir;
  late File file;
  late AiUsageStore store;

  AiUsageStore createStore({int maxRecords = 2000}) => AiUsageStore(
        fileProvider: () async => file,
        maxRecords: maxRecords,
      );

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('modu_ai_usage_test');
    file = File(p.join(tempDir.path, 'ai', 'ai_usage_log.json'));
    store = createStore();
  });

  tearDown(() async {
    store.dispose();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('persists records and reloads them newest first', () async {
    await store.ensureLoaded();
    expect(store.records, isEmpty);
    await store.add(_record(1));
    await store.add(_record(2));
    expect(store.records.map((record) => record.id), ['r2', 'r1']);
    expect(store.lifetime.calls, 2);
    expect(store.lifetime.totalTokens, 30);
    expect(await file.exists(), isTrue);

    final reloaded = createStore();
    await reloaded.ensureLoaded();
    expect(reloaded.records.map((record) => record.id), ['r2', 'r1']);
    expect(reloaded.lifetime.calls, 2);
    expect(reloaded.lifetime.totalTokens, 30);
    reloaded.dispose();
  });

  test('caps details but keeps lifetime totals', () async {
    final capped = createStore(maxRecords: 2);
    await capped.ensureLoaded();
    for (var i = 1; i <= 4; i++) {
      await capped.add(_record(i, cost: 0.01, currency: 'CNY'));
    }
    expect(capped.records.map((record) => record.id), ['r4', 'r3']);
    expect(capped.lifetime.calls, 4);
    expect(capped.lifetime.totalTokens, 60);
    expect(capped.lifetime.costByCurrency['CNY'], closeTo(0.04, 1e-9));
    capped.dispose();

    final reloaded = createStore(maxRecords: 2);
    await reloaded.ensureLoaded();
    expect(reloaded.records.map((record) => record.id), ['r4', 'r3']);
    expect(reloaded.lifetime.calls, 4);
    expect(reloaded.lifetime.totalTokens, 60);
    reloaded.dispose();
  });

  test('clear removes details and lifetime totals but keeps monthly totals',
      () async {
    await store.ensureLoaded();
    await store.add(_record(1, cost: 0.5, currency: 'USD'));
    await store.clear();
    expect(store.records, isEmpty);
    expect(store.lifetime.calls, 0);
    expect(store.lifetime.costByCurrency, isEmpty);
    final december = DateTime(2026, 12, 1);
    expect(store.monthlySummary(december).calls, 1);
    expect(store.monthlySummary(december).costByCurrency['USD'],
        closeTo(0.5, 1e-9));

    final reloaded = createStore();
    await reloaded.ensureLoaded();
    expect(reloaded.records, isEmpty);
    expect(reloaded.lifetime.calls, 0);
    expect(reloaded.monthlySummary(december).calls, 1);
    expect(reloaded.monthlySummary(december).costByCurrency['USD'],
        closeTo(0.5, 1e-9));
    reloaded.dispose();
  });

  test('backs up corrupt files and starts empty', () async {
    await file.parent.create(recursive: true);
    await file.writeAsString('not json');
    await store.ensureLoaded();
    expect(store.records, isEmpty);
    final backups = tempDir
        .listSync(recursive: true)
        .where((entity) => entity.path.contains('.corrupt-'))
        .toList();
    expect(backups, hasLength(1));
    await store.add(_record(1));
    expect(store.records, hasLength(1));
  });

  test('notifies listeners when loaded, added and cleared', () async {
    var notifications = 0;
    store.addListener(() => notifications++);
    await store.ensureLoaded();
    expect(notifications, 1);
    await store.add(_record(1));
    expect(notifications, 2);
    await store.clear();
    expect(notifications, 3);
  });

  test('keeps working when storage is unavailable', () async {
    final unavailable = AiUsageStore(
      fileProvider: () async => throw FileSystemException('unavailable'),
    );
    await unavailable.ensureLoaded();
    expect(unavailable.records, isEmpty);
    await expectLater(
      unavailable.add(_record(1)),
      throwsA(isA<FileSystemException>()),
    );
    unavailable.dispose();
  });

  test('keeps monthly totals when details are capped and reloads them',
      () async {
    final capped = createStore(maxRecords: 2);
    await capped.ensureLoaded();
    await capped.add(_record(1, cost: 0.01, currency: 'CNY'));
    await capped.add(_record(2, cost: 0.02, currency: 'CNY'));
    await capped.add(_record(3, cost: 0.03, currency: 'CNY'));
    expect(capped.records.map((record) => record.id), ['r3', 'r2']);
    final december = DateTime(2026, 12, 1);
    expect(capped.monthlySummary(december).calls, 3);
    expect(capped.monthlySummary(december).costByCurrency['CNY'],
        closeTo(0.06, 1e-9));
    expect(capped.monthlySummary(DateTime(2027, 1, 1)).calls, 0);
    capped.dispose();

    final reloaded = createStore(maxRecords: 2);
    await reloaded.ensureLoaded();
    expect(reloaded.records.map((record) => record.id), ['r3', 'r2']);
    expect(reloaded.monthlySummary(december).calls, 3);
    expect(reloaded.monthlySummary(december).costByCurrency['CNY'],
        closeTo(0.06, 1e-9));
    reloaded.dispose();
  });

  test('tracks unpriced calls and monthly boundaries separately', () async {
    await store.ensureLoaded();
    await store.add(_record(1,
        time: DateTime(2026, 12, 31, 23), cost: 0.01, currency: 'CNY'));
    await store.add(_record(2, time: DateTime(2027, 1, 1, 0, 5)));
    await store.add(_record(3,
        time: DateTime(2027, 1, 2, 9), cost: 0.02, currency: 'USD'));
    final january = DateTime(2027, 1, 15);
    final summary = store.monthlySummary(january);
    expect(summary.calls, 2);
    expect(summary.unpricedCalls, 1);
    expect(summary.costByCurrency['USD'], closeTo(0.02, 1e-9));
    expect(summary.costByCurrency.containsKey('CNY'), isFalse);
    expect(
        store.monthlySummary(DateTime(2026, 12, 1)).costByCurrency['CNY'],
        closeTo(0.01, 1e-9));
    await store.clear();
    expect(store.monthlySummary(january).calls, 2);
    expect(store.monthly, isNotEmpty);
  });

  test('rebuilds monthly totals from legacy files without monthly buckets',
      () async {
    await file.parent.create(recursive: true);
    final legacy = jsonEncode({
      'version': 1,
      'lifetime': {
        'calls': 1,
        'costByCurrency': {'CNY': 0.5}
      },
      'records': [
        {
          'id': 'legacy',
          'timestamp': DateTime(2026, 12, 21, 10).millisecondsSinceEpoch,
          'providerId': 'provider',
          'providerTitle': 'Provider',
          'protocol': 'openai',
          'model': 'model',
          'purpose': 'chat',
          'promptTokens': 10,
          'completionTokens': 5,
          'totalTokens': 15,
          'promptEstimated': false,
          'completionEstimated': false,
          'requestCount': 1,
          'durationMs': 10,
          'success': true,
          'cancelled': false,
          'currency': 'CNY',
          'cost': 0.5,
        },
      ],
    });
    await file.writeAsString(legacy);
    await store.ensureLoaded();
    final december = DateTime(2026, 12, 1);
    expect(store.monthlySummary(december).calls, 1);
    expect(store.monthlySummary(december).costByCurrency['CNY'],
        closeTo(0.5, 1e-9));
  });
}
