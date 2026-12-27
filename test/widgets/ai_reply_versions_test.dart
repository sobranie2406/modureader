import 'dart:convert';
import 'dart:io';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/providers/ai_chat.dart';
import 'package:modu_reader/providers/ai_history.dart';
import 'package:modu_reader/service/ai/ai_history.dart';
import 'package:modu_reader/service/ai/ai_estimate_calibrator.dart';
import 'package:modu_reader/service/ai/ai_tokenizer_registry.dart';
import 'package:modu_reader/service/ai/ai_usage_store.dart';
import 'package:modu_reader/service/ai/langchain_runner.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:modu_reader/widgets/ai/ai_chat_stream.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationCachePath() async => '$path/cache';
  @override
  Future<String?> getApplicationDocumentsPath() async => path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

String _event(String text) => 'data: ${jsonEncode({
          'id': 'fixture',
          'object': 'chat.completion.chunk',
          'created': 1,
          'model': 'GLM-4-Flash',
          'choices': [
            {
              'index': 0,
              'delta': {'content': text},
              'finish_reason': null,
            }
          ],
        })}\n\n';

String _usageEvent() => 'data: ${jsonEncode({
          'id': 'fixture',
          'object': 'chat.completion.chunk',
          'created': 1,
          'model': 'GLM-4-Flash',
          'choices': <Object>[],
          'usage': {
            'prompt_tokens': 60,
            'completion_tokens': 45,
            'total_tokens': 105,
          },
        })}\n\n';

void main() {
  setUp(() {
    AiEstimateCalibrator.instance.resetForTest();
    AiTokenizerRegistry.instance.resetForTest();
  });

  testWidgets(
      'regenerating keeps previous replies as switchable versions with their own usage',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    Prefs().enabledAiToolIds = [];
    const provider = AiProvider(
        id: 'fixture',
        title: 'Fixture',
        url: 'https://example.test/v1',
        protocol: AiProtocol.openai,
        model: 'GLM-4-Flash',
        apiKeys: [AiApiKey(id: 'fixture', key: 'not-a-real-key')]);
    Prefs().saveAiProviders([provider]);
    Prefs().selectedAiService = provider.id;
    final directory =
        Directory.systemTemp.createTempSync('modu-reply-versions-');
    final oldPaths = PathProviderPlatform.instance;
    final oldDocumentPath = documentPath;
    PathProviderPlatform.instance = _Paths(directory.path);
    documentPath = directory.path;
    addTearDown(() {
      documentPath = oldDocumentPath;
      PathProviderPlatform.instance = oldPaths;
      try {
        directory.deleteSync(recursive: true);
      } catch (_) {
        // A cancelled test may still hold a handle to its temporary file.
      }
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.runAsync(() async {
      await AiUsageStore.instance.reload();
      await container.read(aiChatProvider(AiChatScope.library).future);
      await container.read(aiHistoryProvider.notifier).refresh();
    });
    late WidgetRef ref;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: const [
          L10n.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Consumer(builder: (context, widgetRef, _) {
          ref = widgetRef;
          return const AiChatStream(scope: AiChatScope.library);
        }),
      ),
    ));
    await tester.pumpAndSettle();

    final chat = container.read(aiChatProvider(AiChatScope.library).notifier);
    Future<List<String>> ask(String reply, bool regenerate) async {
      final runner = CancelableLangchainRunner();
      final events = await http.runWithClient(
        () => chat
            .sendMessageStream('请介绍一下', ref, regenerate, requestRunner: runner)
            .toList(),
        () => MockClient((_) async => http.Response(
            '${_event(reply)}${_usageEvent()}data: [DONE]\n\n', 200,
            headers: {'content-type': 'text/event-stream; charset=utf-8'})),
      );
      return events.last.map((message) => message.contentAsString).toList();
    }

    await tester.runAsync(() async {
      final first = await ask('第一版回答', false);
      expect(first.last, '第一版回答');
      expect(chat.replyVersionsAt(1), isEmpty);
      expect(chat.liveInputTokens, isNotNull);
      expect(chat.liveInputTokens!, greaterThan(0));
      expect(chat.liveCachedInputTokens, 0);
      expect(chat.usageRecordIdAt(1), isNotNull);
      final recordId = chat.usageRecordIdAt(1)!;
      final record = AiUsageStore.instance.records
          .firstWhere((item) => item.id == recordId);
      expect(record.promptTokens, 60);
      expect(record.completionTokens, 45);
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-reply-usage-button')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('ai-reply-version-label-1')), findsNothing);

    await tester.runAsync(() async {
      final second = await ask('第二版回答', true);
      expect(second.last, '第二版回答');
      expect(chat.liveCachedInputTokens, greaterThan(0));
      expect(
          chat.liveCachedInputTokens, lessThanOrEqualTo(chat.liveInputTokens!));
      final versions = chat.replyVersionsAt(1);
      expect(versions, hasLength(2));
      expect(versions[0].content, '第一版回答');
      expect(versions[1].content, '第二版回答');
      expect(chat.selectedReplyVersionAt(1), 1);
      expect(versions[0].usageRecordId, isNotNull);
      expect(versions[1].usageRecordId, isNotNull);
      expect(versions[0].usageRecordId, isNot(versions[1].usageRecordId));
      expect(chat.usageRecordIdAt(1), versions[1].usageRecordId);
      final disk = await AiHistoryStore.readHistory();
      expect(disk.single.replyVersions[1], hasLength(2));
      expect(disk.single.selectedReplyVersion[1], 1);
      expect(disk.single.messages[1].contentAsString, '第二版回答');
    });
    await tester.pumpAndSettle();

    expect(
        find.byKey(const ValueKey('ai-reply-version-label-1')), findsOneWidget);
    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-reply-usage-button')), findsOneWidget);

    await tester.runAsync(() async {
      final usageId = chat.usageRecordIdAt(1);
      await expectLater(
        http.runWithClient(
          () => chat
              .sendMessageStream('请介绍一下', ref, true,
                  requestRunner: CancelableLangchainRunner())
              .drain<void>(),
          () => MockClient((_) async => http.Response(
              '{"error":{"message":"Unauthorized"}}', 401,
              headers: {'content-type': 'application/json'})),
        ),
        throwsA(isA<StateError>()),
      );
      expect(chat.isRegenerating, isFalse);
      expect(chat.state.value!.last.contentAsString, '第二版回答');
      expect(chat.replyVersionsAt(1), hasLength(2));
      expect(chat.usageRecordIdAt(1), usageId);
      final saved = (await AiHistoryStore.readHistory()).single;
      expect(saved.completed, isTrue);
      expect(saved.messages.last.contentAsString, '第二版回答');
      expect(saved.replyVersions[1], hasLength(2));
    });
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      // Closing the stream before a response must leave the last good reply on disk.
      await chat
          .sendMessageStream('请介绍一下', ref, true,
              requestRunner: CancelableLangchainRunner())
          .first;
      final saved = (await AiHistoryStore.readHistory()).single;
      expect(saved.completed, isTrue);
      expect(saved.messages.last.contentAsString, '第二版回答');
      await chat.restoreAfterCancelledRegenerate();
      expect(chat.state.value!.last.contentAsString, '第二版回答');
      expect(chat.selectedReplyVersionAt(1), 1);
      expect(chat.usageRecordIdAt(1), saved.usageRecordIds[1]);
    });
    await tester.pumpAndSettle();

    // Selecting a version updates the visible reply and persists it.
    await tester.runAsync(() async {
      await chat.selectReplyVersion(1, 0);
      final selectedVersion = chat.replyVersionsAt(1)[0];
      expect(chat.usageRecordIdAt(1), selectedVersion.usageRecordId);
      final disk = await AiHistoryStore.readHistory();
      expect(disk.single.selectedReplyVersion[1], 0);
      expect(disk.single.usageRecordIds[1], selectedVersion.usageRecordId);
      expect(disk.single.messages[1].contentAsString, '第一版回答');
    });
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    expect(chat.state.value![1].contentAsString, '第一版回答');
    expect(chat.selectedReplyVersionAt(1), 0);

    // The arrows switch between the saved versions in place.
    await tester.tap(find.byKey(const ValueKey('ai-reply-version-next-1')));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    expect(chat.state.value![1].contentAsString, '第二版回答');
    expect(chat.selectedReplyVersionAt(1), 1);

    await tester.tap(find.byKey(const ValueKey('ai-reply-version-prev-1')));
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    expect(chat.state.value![1].contentAsString, '第一版回答');

    await tester.tap(find.byKey(const ValueKey('ai-reply-usage-button')));
    await tester.pumpAndSettle();
    expect(find.text('本轮消耗额度'), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-reply-usage-total')), findsOneWidget);
    expect(find.text('60 tokens'), findsOneWidget);
    expect(find.text('45 tokens'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
