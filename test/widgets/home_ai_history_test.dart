import 'dart:convert';
import 'dart:io';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/providers/ai_chat.dart';
import 'package:modu_reader/providers/ai_history.dart';
import 'package:modu_reader/service/ai/ai_history.dart';
import 'package:modu_reader/service/ai/reading_request_snapshot.dart';
import 'package:modu_reader/service/ai/reading_skill_execution.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:modu_reader/widgets/ai/ai_chat_stream.dart';
import 'package:modu_reader/widgets/markdown/styled_markdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:langchain_core/chat_models.dart';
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

void main() {
  testWidgets(
      'home AI history lists reading conversations and opens them without leaving home',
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
        Directory.systemTemp.createTempSync('modu-home-history-');
    final oldPaths = PathProviderPlatform.instance;
    final oldDocumentPath = documentPath;
    PathProviderPlatform.instance = _Paths(directory.path);
    documentPath = directory.path;
    addTearDown(() {
      documentPath = oldDocumentPath;
      PathProviderPlatform.instance = oldPaths;
      directory.deleteSync(recursive: true);
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.runAsync(() async {
      await container.read(aiChatProvider(AiChatScope.library).future);
      await container.read(aiChatProvider(AiChatScope.reader).future);
      await container.read(aiHistoryProvider.notifier).refresh();
      final history = container.read(aiHistoryProvider.notifier);
      await history.upsert(AiChatHistoryEntry(
        id: 'home-session',
        scope: 'library',
        serviceId: provider.id,
        model: provider.model,
        createdAt: 1,
        updatedAt: 10,
        messages: [ChatMessage.humanText('首页问题'), ChatMessage.ai('首页回答')],
        completed: true,
        historyKey: 'home.custom.1',
        homePromptId: 'custom.1',
      ));
      await history.upsert(AiChatHistoryEntry(
        id: 'reader-session',
        scope: 'reader',
        serviceId: provider.id,
        model: provider.model,
        createdAt: 2,
        updatedAt: 20,
        messages: [
          ChatMessage.humanText('阅读页问题'),
          ChatMessage.ai('阅读页回答正文')
        ],
        completed: true,
        historyKey: 'reader',
        readingRequest: ReadingRequestSnapshot(
            bookId: 7,
            chapterHref: 'ch-2',
            request: ReadingSkillRequest(useAgent: true, messages: [
              ChatMessage.system('SNAPSHOT_ONLY'),
              ChatMessage.humanText('阅读页问题')
            ])),
      ));
      await history.upsert(AiChatHistoryEntry(
        id: 'skill-session',
        scope: 'reader',
        serviceId: provider.id,
        model: provider.model,
        createdAt: 3,
        updatedAt: 30,
        messages: [ChatMessage.humanText('总结这一章'), ChatMessage.ai('章节总结回答')],
        completed: true,
        historyKey: 'skill.smart_summary',
        skillLabels: {0: '智能总结'},
      ));
    });
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: L10n.supportedLocales,
          localizationsDelegates: const [
            L10n.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate
          ],
          home: const Scaffold(body: AiChatStream(showAllScopesHistory: true)),
        )));
    await tester.pumpAndSettle();
    // Reader-scoped history is invisible in the default library drawer...
    expect(find.text('阅读页问题'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('ai-chat-history')));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    // ...but the home history lists every scope, including reading skills,
    // with reading conversations placed above the home conversations so they
    // cannot hide behind identical prompt titles. Each carries a badge.
    expect(find.text('首页问题'), findsOneWidget);
    expect(find.text('阅读页问题'), findsOneWidget);
    expect(find.text('总结这一章'), findsOneWidget);
    expect(find.text('阅读对话'), findsNWidgets(2));
    expect(tester.getTopLeft(find.text('总结这一章')).dy,
        lessThan(tester.getTopLeft(find.text('首页问题')).dy));
    expect(tester.getTopLeft(find.text('阅读页问题')).dy,
        lessThan(tester.getTopLeft(find.text('首页问题')).dy));
    expect(tester.takeException(), isNull);
    // A home prompt must keep its home policy even with a non-default key.
    await tester.tap(find.text('首页问题'));
    await tester.pumpAndSettle();
    final library = container.read(aiChatProvider(AiChatScope.library).notifier);
    expect(library.currentHistoryKey, 'home.custom.1');
    expect(library.isDetachedHistory, isFalse);
    await tester.tap(find.byKey(const ValueKey('ai-chat-history')));
    await tester.pumpAndSettle();
    // Open the reading conversation: it renders on the home AI page without
    // navigating to the reader and without touching the stored scope/key.
    await tester.tap(find.text('阅读页问题'));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
    expect(
        find.byWidgetPredicate((widget) =>
            widget is StyledMarkdown && widget.data.contains('阅读页回答正文')),
        findsOneWidget);
    expect(find.text('首页问题'), findsNothing);
    expect(library.isDetachedHistory, isTrue);
    expect(library.currentSessionId, 'reader-session');
    expect(container.read(aiChatProvider(AiChatScope.reader)).value, isEmpty);
    await tester.runAsync(() async {
      final disk = await AiHistoryStore.readHistory();
      final reader = disk.singleWhere((e) => e.id == 'reader-session');
      expect(reader.scope, 'reader');
      expect(reader.historyKey, 'reader');
      expect(reader.readingRequest!.bookId, 7);
      expect(disk, hasLength(3));
    });
    // Reopen the history drawer from the detached conversation and return to
    // the home list; the home conversation must still be there.
    await tester.tap(find.byKey(const ValueKey('ai-chat-history')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-history-back-home')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai-history-back-home')));
    await tester.pumpAndSettle();
    expect(library.isDetachedHistory, isFalse);
    expect(container.read(aiChatProvider(AiChatScope.library)).value, isEmpty);
    // Close the drawer with the scrim before re-opening it below.
    await tester.tapAt(const Offset(380, 400));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
    // A second reader window/instance saves a conversation directly to disk
    // while this home page stays mounted. Opening the history picker reloads
    // in place and shows it (with its reading badge) at the top.
    final external = AiChatHistoryEntry(
      id: 'external-reader-session',
      scope: 'reader',
      serviceId: provider.id,
      model: provider.model,
      createdAt: 50,
      updatedAt: 60,
      messages: [
        ChatMessage.humanText('另一个窗口的阅读对话'),
        ChatMessage.ai('另一个窗口的回答')
      ],
      completed: true,
      historyKey: 'skill.custom.42',
      readingRequest: ReadingRequestSnapshot(
          bookId: 9,
          chapterHref: 'ch-3',
          request: ReadingSkillRequest(
              useAgent: true,
              messages: [ChatMessage.humanText('另一个窗口的阅读对话')])),
    );
    final historyFile = File('${directory.path}/ai/ai_history.json');
    final raw = (jsonDecode(historyFile.readAsStringSync()) as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList()
      ..add(external.toJson())
      ..sort((a, b) =>
          (b['updatedAt'] as int).compareTo(a['updatedAt'] as int));
    historyFile.writeAsStringSync(jsonEncode(raw));
    await tester.tap(find.byKey(const ValueKey('ai-chat-history')));
    // The picker reloads history asynchronously from disk; alternate real
    // event-loop turns with frame pumps until the read completes.
    for (var i = 0; i < 20; i++) {
      await tester.pump();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    expect(find.text('另一个窗口的阅读对话'), findsOneWidget);
    expect(
        find.text('阅读对话 · 书籍 #9 · Fixture · GLM-4-Flash'), findsOneWidget);
    expect(tester.getTopLeft(find.text('另一个窗口的阅读对话')).dy,
        lessThan(tester.getTopLeft(find.text('总结这一章')).dy));
    expect(find.text('阅读对话'), findsNWidgets(3));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
