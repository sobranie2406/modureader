import 'dart:convert';
import 'dart:io';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/current_reading_state.dart';
import 'package:modu_reader/providers/ai_chat.dart';
import 'package:modu_reader/providers/ai_history.dart';
import 'package:modu_reader/providers/current_reading.dart';
import 'package:modu_reader/service/ai/ai_history.dart';
import 'package:modu_reader/service/ai/reading_request_snapshot.dart';
import 'package:modu_reader/service/ai/reading_skill_execution.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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
      'home AI continues a stored reader chat without opening the book or tools',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    const provider = AiProvider(
        id: 'fixture',
        title: 'Fixture',
        url: 'https://example.test/v1',
        protocol: AiProtocol.openai,
        model: 'GLM-4-Flash',
        apiKeys: [AiApiKey(id: 'test', key: 'fake')]);
    Prefs().saveAiProviders([provider]);
    Prefs().selectedAiService = provider.id;
    // Even with reader tools enabled globally, a detached continuation must
    // send none of them and must not read the currently open book.
    Prefs().enabledAiToolIds = [
      'book_content_search',
      'current_chapter_content',
      'bookshelf_lookup',
      'reading_history',
      'apply_book_tags',
    ];
    final dir =
        Directory.systemTemp.createTempSync('modu-detached-reader-history-');
    final paths = PathProviderPlatform.instance;
    final document = documentPath;
    PathProviderPlatform.instance = _Paths(dir.path);
    documentPath = dir.path;
    final container = ProviderContainer();
    addTearDown(() {
      container.dispose();
      PathProviderPlatform.instance = paths;
      documentPath = document;
      dir.deleteSync(recursive: true);
    });
    late WidgetRef ref;
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: Consumer(builder: (context, widgetRef, _) {
          ref = widgetRef;
          return const SizedBox();
        })));
    final requests = <Map<String, dynamic>>[];
    await tester.runAsync(() async {
      await container.read(aiChatProvider(AiChatScope.library).future);
      await container.read(aiChatProvider(AiChatScope.reader).future);
      await container.read(aiHistoryProvider.notifier).refresh();
      // Another book is open in the reader: continuing the stored chat must
      // neither require it nor leak its title/content.
      container.read(currentReadingProvider.notifier).start(
          CurrentReadingState(
              book: Book.mock().copyWith(title: 'OTHER_BOOK_SENTINEL'),
              chapterHref: 'other-chapter'));
      final original = AiChatHistoryEntry(
        id: 'reader-session',
        scope: 'reader',
        serviceId: provider.id,
        model: provider.model,
        createdAt: 1,
        updatedAt: 2,
        messages: [
          ChatMessage.humanText('这本书的第二章讲了什么？'),
          ChatMessage.ai('这是原来的阅读对话回答。')
        ],
        completed: true,
        historyKey: 'reader',
        readingRequest: ReadingRequestSnapshot(
            bookId: 77,
            chapterHref: 'chapter-2',
            request: ReadingSkillRequest(useAgent: true, messages: [
              ChatMessage.system('READER_SNAPSHOT_SENTINEL'),
              ChatMessage.humanText('这本书的第二章讲了什么？')
            ])),
      );
      await container.read(aiHistoryProvider.notifier).upsert(original);
      final library = container.read(aiChatProvider(AiChatScope.library).notifier);
      library.loadDetachedHistoryEntry(
          (await AiHistoryStore.readHistory()).single);
      expect(library.isDetachedHistory, isTrue);
      await http.runWithClient(() async {
        await library
            .sendMessageStream('请用一句话再总结一下', ref, false)
            .toList();
      },
          () => MockClient((request) async {
                requests.add(jsonDecode(request.body) as Map<String, dynamic>);
                return http.Response(
                    'data: ${jsonEncode({
                          'id': 'fixture',
                          'object': 'chat.completion.chunk',
                          'created': 1,
                          'model': 'GLM-4-Flash',
                          'choices': [
                            {
                              'index': 0,
                              'delta': {'content': '继续对话的回答。'},
                              'finish_reason': null
                            }
                          ]
                        })}\n\ndata: [DONE]\n\n',
                    200,
                    headers: {
                      'content-type': 'text/event-stream; charset=utf-8'
                    });
              }));
      expect(requests, hasLength(1));
      final sent = requests.single;
      expect(sent['tools'], anyOf(isNull, isEmpty));
      expect(jsonEncode(sent), contains('这本书的第二章讲了什么？'));
      expect(jsonEncode(sent), contains('这是原来的阅读对话回答。'));
      expect(jsonEncode(sent), contains('请用一句话再总结一下'));
      expect(jsonEncode(sent), isNot(contains('OTHER_BOOK_SENTINEL')));
      expect(jsonEncode(sent), isNot(contains('READER_SNAPSHOT_SENTINEL')));
      final saved = (await AiHistoryStore.readHistory()).single;
      expect(saved.id, 'reader-session');
      expect(saved.scope, 'reader');
      expect(saved.historyKey, 'reader');
      expect(saved.completed, isTrue);
      expect(saved.messages, hasLength(4));
      expect(saved.messages.last.contentAsString, '继续对话的回答。');
      expect(saved.readingRequest!.bookId, 77);
      expect(saved.readingRequest!.chapterHref, 'chapter-2');
      expect(saved.readingRequest!.request.messages.first.contentAsString,
          'READER_SNAPSHOT_SENTINEL');
      expect(container.read(aiChatProvider(AiChatScope.library)).value,
          hasLength(4));
    });
    await tester.pumpWidget(const SizedBox());
  });
}
