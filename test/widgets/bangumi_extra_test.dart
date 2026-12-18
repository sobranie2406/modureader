import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/page/settings_page/bangumi_settings.dart';
import 'package:modu_reader/service/bangumi/bangumi_api.dart';
import 'package:modu_reader/service/bangumi/bangumi_oauth.dart';
import 'package:modu_reader/service/bangumi/bangumi_oauth_builtin.dart';
import 'package:modu_reader/service/bangumi/bangumi_store.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_book_card.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_collection_editor.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_collections_page.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_episodes_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _token = 'example-secret-pat-123456';

class MemoryStore extends BangumiStore {
  MemoryStore() : super('test');
  Map<String, dynamic> data = BangumiData.empty();
  @override
  Future<Map<String, dynamic>> read() async => data;
  @override
  Future<Map<String, dynamic>> bind(Map<String, dynamic>? info) async {
    final stamp = BangumiData.stamp(
        [if (BangumiData.revision(data) case final String s) s]);
    return data = BangumiData.normalize({
      'version': 1,
      'binding': {'bookId': info?['id'], 'stamp': stamp},
      'sections': {
        if (info != null) 'info': {'stamp': stamp, 'data': info}
      },
    });
  }
}

Map<String, dynamic> info({int? eps = 36, int? volumes = 2}) => {
  'id': 1001,
  'type': 1,
  'name': 'Original Title',
  'name_cn': '示例书名',
  'platform': '小说',
  'date': '2020-01-01',
  'summary': 'External description',
  'cover': 'https://lain.bgm.tv/pic/cover/l/demo.jpg',
  'rating': {'score': 8.4, 'rank': 149, 'total': 3, 'count': {'8': 2, '10': 1}},
  'tags': [{'name': '科幻', 'count': 359}],
  'infobox': [{'key': '作者', 'value': '示例作者'}],
  if (eps != null) 'eps': eps,
  if (volumes != null) 'volumes': volumes,
};

class FakeApi extends BangumiApi {
  FakeApi() : super(userAgent: 'test-agent');
  Map<String, dynamic>? mine = {'type': 3, 'rate': 8, 'comment': 'old', 'ep_status': 0, 'vol_status': 0};
  final List<Map<String, dynamic>> saves = [];
  final List<bool> creates = [];
  int collectionCalls = 0;
  bool failSave = false;
  bool failCollectionRead = false;
  bool failEpisodeRead = false;
  int episodeCount = 0;
  final stateOffsets = <int>[];
  int reviewsCalls = 0;
  bool failReviews = false;
  final reviewItems = [
    {
      'id': 1,
      'entry_id': 378357,
      'title': 'Long review title',
      'summary': 'Long review summary',
      'user': 'Reader',
      'replies': 2,
      'createdAt': 1786408635,
    }
  ];
  int relatedCalls = 0;
  int collectionListCalls = 0;
  int episodeStateCalls = 0;
  bool failEpisodeWrite = false;
  final Map<int, int> episodeStates = {};
  final List<Map<String, dynamic>> episodeWrites = [];
  final List<Map<String, dynamic>> episodeBulkWrites = [];
  int? lastType;
  bool failCollectionList = false;

  @override
  Future<Map<String, dynamic>?> myCollection(int subjectId, String token) async {
    collectionCalls++;
    if (failCollectionRead) throw const BangumiException('network');
    return mine == null ? null : {...mine!, 'subject_id': subjectId};
  }

  @override
  Future<void> saveCollection(int subjectId, String token,
      Map<String, dynamic> payload,
      {bool create = false}) async {
    if (failSave) throw const BangumiException('network');
    saves.add(payload);
    creates.add(create);
    final base = mine ?? {'type': payload['type'] ?? 3, 'rate': 0, 'comment': '', 'ep_status': 0, 'vol_status': 0};
    mine = {...base, ...payload};
  }

  @override
  Future<BangumiReviewsPage> reviews(int subjectId,
      {int offset = 0, int limit = 20}) async {
    reviewsCalls++;
    if (failReviews) throw const BangumiException('network');
    return BangumiReviewsPage(
      items: offset == 0 ? [...reviewItems] : const [],
      total: reviewItems.length,
      nextOffset: reviewItems.length,
      hasMore: false,
    );
  }

  @override
  Future<Map<String, dynamic>> blog(int entryId) async => {
    'id': entryId,
    'title': 'Long review title',
    'content': 'Full review body text',
    'user': 'Reader',
  };

  @override
  Future<List<Map<String, dynamic>>> relatedSubjects(int subjectId) async {
    relatedCalls++;
    return [
      {'id': 90411, 'type': 1, 'name': 'Series', 'name_cn': '系列', 'relation': '系列'}
    ];
  }

  @override
  Future<List<Map<String, dynamic>>> subjectCharacters(int subjectId) async => const [];
  @override
  Future<List<Map<String, dynamic>>> subjectPersons(int subjectId) async => [
    {'id': 16302, 'name': 'Author', 'relation': '作者', 'career': ['writer']}
  ];

  @override
  Future<BangumiEpisodePage> episodes(int subjectId,
      {int type = 0, int offset = 0, int limit = 100}) async {
    if (episodeCount > 0) {
      final end = (offset + limit).clamp(0, episodeCount);
      return BangumiEpisodePage(
        items: [
          for (var i = offset; i < end; i++) {'id': i + 1, 'name': 'Chapter', 'sort': i + 1},
        ],
        total: episodeCount,
        nextOffset: end,
        hasMore: end < episodeCount,
      );
    }
    return BangumiEpisodePage(
        items: [
          {'id': 7, 'subject_id': 1001, 'type': 0, 'sort': 1, 'ep': 1, 'name': 'First', 'name_cn': '第一话'},
          {'id': 8, 'subject_id': 1001, 'type': 0, 'sort': 2, 'ep': 2, 'name': 'Second', 'name_cn': '第二话'},
        ],
        total: 2,
        nextOffset: 2,
        hasMore: false,
      );

  }

  @override
  Future<Map<int, int>> myEpisodeStates(int subjectId, String accessToken,
      {int offset = 0, int limit = 100}) async {
    episodeStateCalls++;
    stateOffsets.add(offset);
    if (failEpisodeRead) throw const BangumiException('network');
    return {...episodeStates};
  }

  @override
  Future<void> setEpisodeState(
      int episodeId, String accessToken, int type) async {
    if (failEpisodeWrite) throw const BangumiException('network');
    episodeWrites.add({'id': episodeId, 'type': type});
    episodeStates[episodeId] = type;
  }

  @override
  Future<void> setEpisodeStates(int subjectId, String accessToken,
      List<int> episodeIds, int type) async {
    if (failEpisodeWrite) throw const BangumiException('network');
    episodeBulkWrites.add({'ids': episodeIds, 'type': type});
    for (final id in episodeIds) {
      episodeStates[id] = type;
    }
  }

  @override
  Future<Map<String, dynamic>> me(String accessToken) async =>
      {'id': 1, 'username': 'reader', 'nickname': 'Reader'};

  @override
  Future<BangumiCollectionListPage> myCollections(String accessToken,
      {int subjectType = 1, int? type, int offset = 0, int limit = 20}) async {
    collectionListCalls++;
    lastType = type;
    if (failCollectionList) throw const BangumiException('unauthorized');
    return BangumiCollectionListPage(
      items: [
        {
          'subject_id': 100,
          'type': 2,
          'rate': 9,
          'title': 'Collected Book',
          'comment': 'great book',
          'private': false,
          'updated_at': '2026-12-01T00:00:00+08:00',
        }
      ],
      total: 1,
      nextOffset: 1,
      hasMore: false,
    );
  }

  @override
  void close() {}
}

Widget app(Widget body) => MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: L10n.localizationsDelegates,
    supportedLocales: L10n.supportedLocales,
    home: body);

void main() {
  setUpAll(() async {
    await L10n.delegate.load(const Locale('en'));
    await L10n.delegate.load(const Locale('zh', 'CN'));
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues(
        {'bangumiEnabled': true, 'bangumiAccessToken': _token});
    await Prefs().initPrefs();
  });

  Future<void> size(WidgetTester tester) async {
    tester.view.physicalSize = const Size(440, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('edit collection confirms, writes and reloads from server',
      (tester) async {
    await size(tester);
    final store = MemoryStore();
    await store.bind(info());
    final api = FakeApi();
    await tester.pumpWidget(app(Scaffold(
        body: SingleChildScrollView(
            child: BangumiBookCard(
      book: Book.mock(),
      store: store,
      apiFactory: () => api,
      onAdopt: ({String? description, Uint8List? cover}) async {},
    )))));
    await tester.pumpAndSettle();
    expect(find.text('My status: Reading'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('bangumi-mine-edit')));
    await tester.pumpAndSettle();
    expect(find.text('Edit my Bangumi collection'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('bangumi-edit-status-2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('bangumi-edit-save')));
    await tester.pumpAndSettle();
    expect(find.text('Write to your Bangumi collection?'), findsOneWidget);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(api.saves, hasLength(1));
    expect(api.saves.single['type'], 2);
    expect(find.text('My status: Read'), findsOneWidget);
    expect(api.collectionCalls, greaterThanOrEqualTo(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed write keeps the previous collection state', (tester) async {
    await size(tester);
    final store = MemoryStore();
    await store.bind(info());
    final api = FakeApi()..failSave = true;
    await tester.pumpWidget(app(Scaffold(
        body: SingleChildScrollView(
            child: BangumiBookCard(
      book: Book.mock(),
      store: store,
      apiFactory: () => api,
      onAdopt: ({String? description, Uint8List? cover}) async {},
    )))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bangumi-mine-edit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bangumi-edit-status-1')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('bangumi-edit-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(api.saves, isEmpty);
    expect(find.text('My status: Reading'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sync reading progress maps percentage to chapters and volumes',
      (tester) async {
    await size(tester);
    final store = MemoryStore();
    await store.bind(info());
    final api = FakeApi();
    await tester.pumpWidget(app(Scaffold(
        body: SingleChildScrollView(
            child: BangumiBookCard(
      book: Book.mock(),
      store: store,
      apiFactory: () => api,
      onAdopt: ({String? description, Uint8List? cover}) async {},
    )))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
        find.byKey(const ValueKey('bangumi-mine-sync-progress')));
    await tester.tap(find.byKey(const ValueKey('bangumi-mine-sync-progress')));
    await tester.pumpAndSettle();
    expect(find.text('Sync local reading progress to Bangumi?'), findsOneWidget);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(api.saves, hasLength(1));
    expect(api.saves.single['ep_status'], inInclusiveRange(1, 36));
    expect(api.saves.single['vol_status'], inInclusiveRange(1, 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('editor prefills progress from local percentage', (tester) async {
    await size(tester);
    BangumiCollectionDraft? draft;
    await tester.pumpWidget(app(Scaffold(
      body: Builder(
          builder: (context) => TextButton(
                onPressed: () async {
                  draft = await showBangumiCollectionEditor(context,
                      info: info(),
                      mine: {'type': 3, 'rate': 0, 'comment': ''},
                      readingPercentage: 0.5);
                },
                child: const Text('open'),
              )),
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bangumi-edit-fill-local')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('bangumi-edit-save')));
    await tester.pumpAndSettle();
    expect(find.text('Write to your Bangumi collection?'), findsOneWidget);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(draft, isNotNull);
    expect(draft!.create, false);
    expect(draft!.payload['ep_status'], 18);
    expect(draft!.payload['vol_status'], 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long reviews expand and open the full text', (tester) async {
    await size(tester);
    final store = MemoryStore();
    await store.bind(info());
    final api = FakeApi();
    await tester.pumpWidget(app(Scaffold(
        body: SingleChildScrollView(
            child: BangumiBookCard(
      book: Book.mock(),
      store: store,
      apiFactory: () => api,
      onAdopt: ({String? description, Uint8List? cover}) async {},
    )))));
    await tester.pumpAndSettle();
    expect(api.reviewsCalls, 0);
    await tester.ensureVisible(find.byKey(const ValueKey('bangumi-reviews-toggle')));
    await tester.tap(find.byKey(const ValueKey('bangumi-reviews-toggle')));
    await tester.pumpAndSettle();
    expect(api.reviewsCalls, 1);
    expect(find.text('Long review title'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('bangumi-review-open-1')));
    await tester.tap(find.byKey(const ValueKey('bangumi-review-open-1')));
    await tester.pumpAndSettle();
    expect(find.text('Full review body text'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('related entries and staff load on demand', (tester) async {
    await size(tester);
    final store = MemoryStore();
    await store.bind(info());
    final api = FakeApi();
    await tester.pumpWidget(app(Scaffold(
        body: SingleChildScrollView(
            child: BangumiBookCard(
      book: Book.mock(),
      store: store,
      apiFactory: () => api,
      onAdopt: ({String? description, Uint8List? cover}) async {},
    )))));
    await tester.pumpAndSettle();
    expect(api.relatedCalls, 0);
    await tester.ensureVisible(find.byKey(const ValueKey('bangumi-related-toggle')));
    await tester.tap(find.byKey(const ValueKey('bangumi-related-toggle')));
    await tester.pumpAndSettle();
    expect(api.relatedCalls, 1);
    expect(find.text('系列'), findsAtLeastNWidgets(1));
    expect(find.textContaining('Author'), findsAtLeastNWidgets(1));
    expect(tester.takeException(), isNull);
  });

  Future<void> tapKey(WidgetTester tester, String key) async {
    final button = find.byKey(ValueKey(key));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Future<void> episodesPanel(WidgetTester tester, FakeApi api,
      {bool enabled = true}) async {
    await size(tester);
    await tester.pumpWidget(app(Scaffold(
      body: SingleChildScrollView(
        child: BangumiEpisodesPanel(
            subjectId: 1001, apiFactory: () => api, enabled: enabled),
      ),
    )));
    await tester.pumpAndSettle();
    await tapKey(tester, 'bangumi-episodes-toggle');
  }

  testWidgets('bulk marking uses exactly the visible page and the same state offset',
      (tester) async {
    final api = FakeApi()..episodeCount = 80;
    await episodesPanel(tester, api);
    for (final start in [1, 51]) {
      final visible = [
        for (var id = 1; id <= 80; id++)
          if (find.byKey(ValueKey('bangumi-episode-$id-2'), skipOffstage: false)
              .evaluate().isNotEmpty) id,
      ];
      expect(visible, List.generate(start == 1 ? 50 : 30, (i) => i + start));
      await tapKey(tester, 'bangumi-episodes-all-done');
      expect(find.textContaining('All ${visible.length} episodes on this page'), findsOneWidget);
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(api.episodeBulkWrites.last['ids'], visible);
      await tapKey(tester, start == 1 ? 'bangumi-episodes-next' : 'bangumi-episodes-prev');
    }
    expect(api.stateOffsets, [0, 0, 50, 50, 0]);
    expect(find.byKey(const ValueKey('bangumi-episode-1-2')), findsOneWidget);
    expect(api.episodeBulkWrites, hasLength(2));
  });

  testWidgets('uncollected subjects cannot mark individual or bulk states',
      (tester) async {
    final api = FakeApi();
    await episodesPanel(tester, api, enabled: false);
    expect(find.textContaining('Add this entry'), findsOneWidget);
    expect(find.byKey(const ValueKey('bangumi-episode-7-2')), findsNothing);
    expect(find.byKey(const ValueKey('bangumi-episodes-all-done')), findsNothing);
    expect(api.episodeStateCalls, 0);
    expect(api.episodeBulkWrites, isEmpty);
  });

  for (final bulk in [true, false]) {
    testWidgets('failed episode readback can be refreshed without resubmitting (bulk=$bulk)',
        (tester) async {
      final api = FakeApi();
      await episodesPanel(tester, api);
      api.failEpisodeRead = true;
      await tapKey(tester, bulk ? 'bangumi-episodes-all-done' : 'bangumi-episode-7-2');
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Episode changes submitted'), findsOneWidget);
      expect(api.episodeStates[7], 2);
      api.failEpisodeRead = false;
      await tapKey(tester, 'bangumi-episodes-refresh');
      expect(find.textContaining('Episode changes submitted'), findsNothing);
      expect(api.episodeBulkWrites.length + api.episodeWrites.length, 1);
      expect(api.episodeStateCalls, 3);
    });
  }

  testWidgets('collection readback failure offers refresh instead of a duplicate write',
      (tester) async {
    await size(tester);
    final store = MemoryStore();
    await store.bind(info());
    final api = FakeApi();
    await tester.pumpWidget(app(Scaffold(
        body: SingleChildScrollView(child: BangumiBookCard(
          book: Book.mock(),
          store: store,
          apiFactory: () => api,
          onAdopt: ({String? description, Uint8List? cover}) async {},
        )))));
    await tester.pumpAndSettle();
    await tapKey(tester, 'bangumi-mine-sync-progress');
    api.failCollectionRead = true;
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Collection changes submitted'), findsOneWidget);
    expect(find.byKey(const ValueKey('bangumi-mine-edit')), findsNothing);
    api.failCollectionRead = false;
    await tapKey(tester, 'bangumi-mine-refresh');
    expect(find.byKey(const ValueKey('bangumi-mine-edit')), findsOneWidget);
    expect(api.saves, hasLength(1));
  });

  testWidgets('manual OAuth rejects codes, unrelated redirect URLs and wrong states',
      (tester) async {
    await size(tester);
    BangumiOAuthBuiltin.debugOverride = const BangumiOAuthConfig(
        clientId: 'builtin-client',
        redirectUri: BangumiOAuthConfig.callbackUri,
        tokenEndpoint: 'https://worker.example/oauth/token');
    addTearDown(() => BangumiOAuthBuiltin.debugOverride = null);
    await Prefs().saveBangumiOAuthPendingState('pending');
    await tester.pumpWidget(app(const BangumiSettingsPage()));
    await tester.pumpAndSettle();
    for (final url in [
      'bare-code',
      'modu://bangumi/callback?code=c',
      'modu://bangumi/callback?code=c&state=other',
      'https://example.com/callback?code=c&state=pending',
    ]) {
      await tester.enterText(find.byKey(const ValueKey('bangumi-oauth-manual')), url);
      await tester.pumpAndSettle();
      await tapKey(tester, 'bangumi-oauth-complete');
      expect(find.textContaining('Invalid or expired callback'), findsOneWidget);
      expect(Prefs().bangumiOAuthPendingState, 'pending');
      expect(Prefs().bangumiSignedIn, isFalse);
    }
  });

  testWidgets('episode states load on demand and one episode can be marked',
      (tester) async {
    await size(tester);
    final store = MemoryStore();
    await store.bind(info());
    final api = FakeApi();
    await tester.pumpWidget(app(Scaffold(
        body: SingleChildScrollView(
            child: BangumiBookCard(
      book: Book.mock(),
      store: store,
      apiFactory: () => api,
      onAdopt: ({String? description, Uint8List? cover}) async {},
    )))));
    await tester.pumpAndSettle();
    expect(api.episodeStateCalls, 0);
    await tester.ensureVisible(find.byKey(const ValueKey('bangumi-episodes-toggle')));
    await tester.tap(find.byKey(const ValueKey('bangumi-episodes-toggle')));
    await tester.pumpAndSettle();
    expect(api.episodeStateCalls, 1);
    expect(find.textContaining('第一话'), findsOneWidget);
    await tester.ensureVisible(
        find.byKey(const ValueKey('bangumi-episode-7-2')));
    await tester.tap(find.byKey(const ValueKey('bangumi-episode-7-2')));
    await tester.pumpAndSettle();
    expect(find.text('Mark this episode?'), findsOneWidget);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(api.episodeWrites, hasLength(1));
    expect(api.episodeWrites.single['id'], 7);
    expect(api.episodeWrites.single['type'], 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('episode states can be marked in bulk and failures are shown',
      (tester) async {
    await size(tester);
    final store = MemoryStore();
    await store.bind(info());
    final api = FakeApi()..failEpisodeWrite = true;
    await tester.pumpWidget(app(Scaffold(
        body: SingleChildScrollView(
            child: BangumiBookCard(
      book: Book.mock(),
      store: store,
      apiFactory: () => api,
      onAdopt: ({String? description, Uint8List? cover}) async {},
    )))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('bangumi-episodes-toggle')));
    await tester.tap(find.byKey(const ValueKey('bangumi-episodes-toggle')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
        find.byKey(const ValueKey('bangumi-episodes-all-done')));
    await tester.tap(find.byKey(const ValueKey('bangumi-episodes-all-done')));
    await tester.pumpAndSettle();
    expect(find.text('Mark all listed episodes?'), findsOneWidget);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(api.episodeBulkWrites, isEmpty);
    expect(
      find.textContaining('Saving the episode state failed'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('my collections page filters by status and shows entries',
      (tester) async {
    await size(tester);
    final api = FakeApi();
    await tester.pumpWidget(app(BangumiCollectionsPage(apiFactory: () => api)));
    await tester.pumpAndSettle();
    expect(api.collectionListCalls, 1);
    expect(api.lastType, null);
    expect(find.text('Collected Book'), findsOneWidget);
    expect(find.text('great book'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('bangumi-collections-type-2')));
    await tester.pumpAndSettle();
    expect(api.collectionListCalls, 2);
    expect(api.lastType, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('OAuth section is hidden when the build has no built-in configuration',
      (tester) async {
    await size(tester);
    await tester.pumpWidget(app(const BangumiSettingsPage()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bangumi-oauth-login')), findsNothing);
    expect(find.byKey(const ValueKey('bangumi-oauth-client-id')), findsNothing);
    expect(find.textContaining('OAuth sign-in'), findsNothing);
    expect(find.byKey(const ValueKey('bangumi-open-collections')), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('token exchange proxy is required to show the OAuth section',
      (tester) async {
    await size(tester);
    // A build with only a client id/secret and no token-exchange proxy must
    // not render the OAuth section: the app never ships a client secret.
    BangumiOAuthBuiltin.debugOverride = BangumiOAuthConfig(
        clientId: 'builtin-client',
        clientSecret: 'builtin-secret',
        redirectUri: 'modu://bangumi/callback');
    addTearDown(() => BangumiOAuthBuiltin.debugOverride = null);
    await tester.pumpWidget(app(const BangumiSettingsPage()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bangumi-oauth-login')), findsNothing);
    expect(find.textContaining('OAuth sign-in'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('built-in OAuth configuration shows only the sign-in action',
      (tester) async {
    await size(tester);
    BangumiOAuthBuiltin.debugOverride = BangumiOAuthConfig(
        clientId: 'builtin-client',
        redirectUri: 'modu://bangumi/callback',
        tokenEndpoint: 'https://worker.example/oauth/token');
    addTearDown(() => BangumiOAuthBuiltin.debugOverride = null);
    await tester.pumpWidget(app(const BangumiSettingsPage()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bangumi-oauth-login')), findsOneWidget);
    expect(find.byKey(const ValueKey('bangumi-oauth-client-id')), findsNothing);
    expect(find.byKey(const ValueKey('bangumi-oauth-client-secret')), findsNothing);
    expect(find.byKey(const ValueKey('bangumi-oauth-redirect')), findsNothing);
    expect(find.byKey(const ValueKey('bangumi-oauth-save')), findsNothing);
    expect(find.byKey(const ValueKey('bangumi-oauth-manual')), findsOneWidget);
    expect(Prefs().bangumiOAuthClientSecret, isEmpty);
    expect(find.textContaining('builtin-secret'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
