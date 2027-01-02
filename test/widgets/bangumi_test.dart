import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/page/settings_page/bangumi_settings.dart';
import 'package:modu_reader/page/settings_page/appearance.dart';
import 'package:modu_reader/service/bangumi/bangumi_api.dart';
import 'package:modu_reader/service/bangumi/bangumi_store.dart';
import 'package:modu_reader/utils/settings_search/settings_search_index.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_book_card.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_link_page.dart';
import 'package:modu_reader/widgets/book_detail_typography.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MemoryBangumiStore extends BangumiStore {
  MemoryBangumiStore() : super('test');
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

  @override
  Future<Map<String, dynamic>> saveInfo(
      String expectedRevision, Map<String, dynamic> info) async {
    if (BangumiData.revision(data) != expectedRevision) return data;
    return data = BangumiData.normalize({
      ...data,
      'sections': {
        ...bangumiMap(data['sections']),
        'info': {
          'stamp': BangumiData.stamp([expectedRevision]),
          'data': info
        },
      },
    });
  }

  @override
  Future<Map<String, dynamic>> saveComments(
      String expectedRevision, BangumiCommentsPage page,
      {bool reset = false}) async {
    if (BangumiData.revision(data) != expectedRevision) return data;
    final items = <int, Map<String, dynamic>>{};
    if (!reset) {
      for (final raw
          in (BangumiData.content(data, 'comments')['items'] as List? ??
              const [])) {
        if (raw is Map<String, dynamic> && raw['id'] is int) {
          items[raw['id'] as int] = raw;
        }
      }
    }
    var truncated = false;
    for (final raw in page.comments) {
      final comment = bangumiComment(raw);
      if (comment == null) continue;
      final id = comment['id'] as int;
      if (items.containsKey(id)) continue;
      if (items.length >= bangumiMaxCachedComments) {
        truncated = true;
        break;
      }
      items[id] = comment;
    }
    if (BangumiData.bookId(data) == null) return data;
    return data = BangumiData.normalize({
      ...data,
      'sections': {
        ...bangumiMap(data['sections']),
        'comments': {
          'stamp': BangumiData.stamp([
            expectedRevision,
            if (BangumiData.section(data, 'comments')['stamp']
                case final String s)
              s,
          ]),
          'data': {
            'total': page.total,
            'nextOffset': page.nextOffset,
            'hasMore': page.hasMore && !truncated,
            'items': items.values.toList(),
          },
        },
      },
    });
  }
}

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4AWMAAQAABQABDQottAAAAABJRU5ErkJggg==';

Map<String, dynamic> details(
        {String title = '示例书名', String summary = 'External description'}) =>
    {
      'id': 1001,
      'type': 1,
      'name': 'Original Title',
      'name_cn': title,
      'platform': '小说',
      'date': '2020-01-01',
      'summary': summary,
      'cover': 'https://lain.bgm.tv/pic/cover/l/demo.jpg',
      'rating': {
        'score': 8.4,
        'rank': 149,
        'total': 3,
        'count': {'8': 2, '10': 1}
      },
      'tags': [
        {'name': '科幻', 'count': 359},
        {'name': '小说', 'count': 242}
      ],
      'infobox': [
        {'key': '作者', 'value': '示例作者'},
        {'key': '出版社', 'value': '示例出版社'},
        {'key': 'ISBN', 'value': '9780000000000'},
      ],
    };

class FakeBangumiApi extends BangumiApi {
  FakeBangumiApi() : super(userAgent: 'test-agent');
  int searchCalls = 0, infoCalls = 0, coverCalls = 0;
  String? lastKeyword;
  Completer<Map<String, dynamic>>? pendingInfo;
  bool fail = false, failCover = false;
  int commentsCalls = 0, collectionCalls = 0;
  final List<int> commentOffsets = [];
  bool failComments = false, failMine = false;
  String? failMineCode;
  String? lastToken;
  Map<String, dynamic>? myCollectionData;
  final commentRows = [
    for (var i = 1; i <= 3; i++)
      {
        'id': i,
        'user': 'reader $i',
        'comment': 'review $i',
        'rate': 8,
        'updatedAt': 1765500000,
      }
  ];
  final Map<String, dynamic> infoData = details();
  @override
  Future<BangumiSearchPage> searchBooks(String keyword,
      {int offset = 0, int limit = 10}) async {
    searchCalls++;
    lastKeyword = keyword;
    return BangumiSearchPage(
        books: [infoData], total: 1, limit: 10, nextOffset: 1, hasMore: false);
  }

  @override
  Future<Map<String, dynamic>> info(int id) async {
    infoCalls++;
    if (pendingInfo != null) return pendingInfo!.future;
    if (fail) throw const BangumiException('network');
    return {...infoData};
  }

  @override
  Future<Uint8List> cover(String url) async {
    coverCalls++;
    if (failCover) throw const BangumiException('network');
    return base64Decode(_png);
  }

  @override
  Future<BangumiCommentsPage> comments(int subjectId,
      {int offset = 0, int limit = 20}) async {
    commentsCalls++;
    commentOffsets.add(offset);
    if (failComments) throw const BangumiException('network');
    final end = (offset + 2).clamp(0, commentRows.length);
    final rows = offset >= commentRows.length
        ? <Map<String, dynamic>>[]
        : commentRows.sublist(offset, end);
    final next = offset + rows.length;
    return BangumiCommentsPage(
      comments: [
        for (final row in rows) {...row}
      ],
      total: commentRows.length,
      nextOffset: next,
      hasMore: rows.isNotEmpty && next < commentRows.length,
    );
  }

  @override
  Future<Map<String, dynamic>?> myCollection(
      int subjectId, String accessToken) async {
    collectionCalls++;
    lastToken = accessToken;
    if (failMine) throw const BangumiException('network');
    if (failMineCode != null) throw BangumiException(failMineCode!);
    return myCollectionData == null
        ? null
        : {...myCollectionData!, 'subject_id': subjectId};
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
    SharedPreferences.setMockInitialValues({'bangumiEnabled': true});
    await Prefs().initPrefs();
  });

  Future<void> size(WidgetTester tester, {double width = 440}) async {
    tester.view.physicalSize = Size(width, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('settings page persists switch and a validated local PAT',
      (tester) async {
    SharedPreferences.setMockInitialValues({'bangumiEnabled': false});
    await Prefs().initPrefs();
    await size(tester);
    await tester.pumpWidget(app(const BangumiSettingsPage()));
    await tester.pumpAndSettle();
    expect(Prefs().bangumiEnabled, false);
    expect(find.byType(TextField), findsNWidgets(1));
    expect(find.text('Save token'), findsOneWidget);
    expect(find.byKey(const ValueKey('bangumi-token-get')), findsOneWidget);
    expect(find.byKey(const ValueKey('bangumi-advanced-toggle')), findsOneWidget);
    expect(find.byKey(const ValueKey('bangumi-api-base')), findsNothing);
    final tokenField = find.byKey(const ValueKey('bangumi-token'));
    await tester.enterText(tokenField, 'short');
    await tester.tap(find.text('Save token'));
    await tester.pumpAndSettle();
    expect(Prefs().bangumiAccessToken, '');
    expect(find.textContaining('token format is invalid'), findsOneWidget);
    await tester.enterText(tokenField, 'example-secret-pat-123456');
    await tester.tap(find.text('Save token'));
    await tester.pumpAndSettle();
    expect(Prefs().bangumiAccessToken, 'example-secret-pat-123456');
    expect(find.text('Token saved'), findsOneWidget);
    expect(find.textContaining('example-secret-pat'), findsNothing);
    expect(tester.widget<TextField>(tokenField).controller?.text, '');
    expect(tester.widget<TextField>(tokenField).obscureText, true);
    await tester.tap(find.byKey(const ValueKey('bangumi-token-clear')));
    await tester.pumpAndSettle();
    expect(Prefs().bangumiAccessToken, '');
    expect(find.text('Token cleared'), findsOneWidget);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(Prefs().bangumiEnabled, true);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(Prefs().bangumiEnabled, false);
    expect(tester.takeException(), isNull);
  });

  testWidgets('custom relay validates, confirms token routing and can reset',
      (tester) async {
    SharedPreferences.setMockInitialValues({'bangumiEnabled': true});
    await Prefs().initPrefs();
    await size(tester);
    await tester.pumpWidget(app(const BangumiSettingsPage()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
        find.byKey(const ValueKey('bangumi-advanced-toggle')));
    await tester.tap(find.byKey(const ValueKey('bangumi-advanced-toggle')));
    await tester.pumpAndSettle();
    final apiField = find.byKey(const ValueKey('bangumi-api-base'));
    final nextField = find.byKey(const ValueKey('bangumi-next-base'));
    final saveEndpoints = find.byKey(const ValueKey('bangumi-endpoints-save'));

    Future<void> tapVisible(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tester.enterText(apiField, 'http://relay.example');
    await tapVisible(saveEndpoints);
    expect(find.textContaining('Invalid address'), findsOneWidget);
    expect(Prefs().bangumiApiBase, '');

    await tester.enterText(apiField, '');
    await tester.enterText(nextField, 'https://relay.example/next/');
    await tapVisible(saveEndpoints);
    expect(Prefs().bangumiNextBase, 'https://relay.example/next');
    expect(Prefs().bangumiApiBase, '');
    expect(find.text('Custom endpoints saved'), findsOneWidget);

    await tester.enterText(apiField, 'https://relay.example/api/');
    await tapVisible(saveEndpoints);
    expect(find.text('Use a custom Bangumi API address?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(Prefs().bangumiApiBase, '');
    await tapVisible(saveEndpoints);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(Prefs().bangumiApiBase, 'https://relay.example/api');
    expect(find.textContaining('Custom endpoints in use'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('bangumi-token')),
        'example-secret-pat-123456');
    await tapVisible(find.byKey(const ValueKey('bangumi-token-save')));
    expect(find.text('Send the token to a custom address?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(Prefs().bangumiAccessToken, '');

    await tapVisible(find.byKey(const ValueKey('bangumi-endpoints-reset')));
    expect(Prefs().bangumiApiBase, '');
    expect(Prefs().bangumiNextBase, '');
    expect(find.text('Official addresses restored'), findsOneWidget);
    expect(find.byKey(const ValueKey('bangumi-endpoints-reset')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('custom relay hosts are shown on the native book card',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'bangumiEnabled': true,
      'bangumiApiBase': 'https://relay.example/api',
    });
    await Prefs().initPrefs();
    await size(tester);
    final store = MemoryBangumiStore(), api = FakeBangumiApi();
    await store.bind(details());
    await tester.pumpWidget(app(Scaffold(
        body: SingleChildScrollView(
            child: BangumiBookCard(
      book: Book.mock(),
      store: store,
      apiFactory: () => api,
      onAdopt: ({String? description, Uint8List? cover}) async {},
    )))));
    await tester.pumpAndSettle();
    expect(
        find.textContaining(
            'Custom endpoints in use · API: relay.example · Reviews: next.bgm.tv · Covers: lain.bgm.tv'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('appearance exposes Bangumi beside WeRead and search resolves it',
      (tester) async {
    final ids = settingsSearchIndex.map((e) => e.id).toList();
    expect(ids, containsAll(['bangumi-connection', 'bangumi-enable']));
    expect(searchSettings('Bangumi').map((e) => e.id),
        contains('bangumi-connection'));
    expect(searchSettings('番组计划').map((e) => e.id),
        contains('bangumi-connection'));
    expect(searchSettings('启用 Bangumi 资料').map((e) => e.id),
        contains('bangumi-enable'));
    expect(searchSettings('Enable Bangumi information').map((e) => e.id),
        contains('bangumi-enable'));
    await size(tester);
    await tester.pumpWidget(app(const Scaffold(body: AppearanceSetting())));
    await tester.pumpAndSettle();
    final list = tester.widget<ListView>(find.byType(ListView).first);
    final delegate = list.childrenDelegate as SliverChildBuilderDelegate;
    final context = tester.element(find.byType(AppearanceSetting));
    final sections = [
      for (var i = 0; i < delegate.childCount!; i++)
        (delegate.builder(context, i) as dynamic).title as Text,
    ];
    final index = sections.indexWhere((t) => t.data == 'Book information');
    expect(index, greaterThan(0));
    expect(sections[index - 1].data, L10n.of(context).settingsBookshelfCover);
    // The book-details visibility section sits between Book information and
    // the bottom navigation section, so Bangumi still precedes bottom nav.
    expect(sections[index + 1].data, 'Book details');
    expect(sections[index + 2].data,
        L10n.of(context).settingsAppearanceBottomNavigatorShow);
    expect(tester.takeException(), isNull);
  });

  testWidgets('search is explicit; candidate requires edition confirmation',
      (tester) async {
    await size(tester);
    final api = FakeBangumiApi();
    Map<String, dynamic>? selected;
    await tester.pumpWidget(app(Builder(
        builder: (context) => Scaffold(
            body: TextButton(
                onPressed: () async {
                  selected = await Navigator.push(
                      context,
                      MaterialPageRoute<Map<String, dynamic>>(
                          builder: (_) => BangumiLinkPage(
                              title: 'Local title',
                              author: 'Author',
                              apiFactory: () => api)));
                },
                child: const Text('Open'))))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(api.searchCalls, 0);
    await tester.tap(find.text('Search Bangumi books'));
    await tester.pumpAndSettle();
    expect(api.searchCalls, 1);
    expect(api.lastKeyword, 'Local title Author');
    await tester.tap(find.byKey(const ValueKey('bangumi-candidate-1001')));
    await tester.pumpAndSettle();
    expect(api.infoCalls, 1);
    expect(find.text('Confirm edition and link'), findsOneWidget);
    expect(find.text('9780000000000'), findsOneWidget);
    expect(find.text('示例出版社'), findsOneWidget);
    expect(selected, null);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(selected, null);
    await tester.tap(find.byKey(const ValueKey('bangumi-candidate-1001')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(selected?['id'], 1001);
    expect(tester.takeException(), isNull);
  });

  for (final width in [360.0, 1000.0]) {
    testWidgets(
        'cached detail on $width width is native, cached-first and adoptable',
        (tester) async {
      await size(tester, width: width);
      final store = MemoryBangumiStore(), api = FakeBangumiApi();
      await store.bind(details());
      String? adopted;
      Uint8List? adoptedCover;
      await tester.pumpWidget(app(Scaffold(
          body: SingleChildScrollView(
              child: BangumiBookCard(
        book: Book.mock(),
        store: store,
        apiFactory: () => api,
        onAdopt: ({String? description, Uint8List? cover}) async {
          adopted = description;
          adoptedCover = cover;
        },
      )))));
      await tester.pumpAndSettle();
      expect(api.infoCalls, 0);
      expect(api.searchCalls, 0);
      expect(find.text('Bangumi · External information'), findsOneWidget);
      expect(find.text('示例书名'), findsOneWidget);
      expect(find.text('Original Title'), findsOneWidget);
      expect(find.text('示例作者'), findsAtLeastNWidgets(1));
      expect(find.text('8.4'), findsOneWidget);
      expect(find.text('3 ratings'), findsOneWidget);
      expect(find.text('Bangumi rank #149'), findsOneWidget);
      expect(find.text('科幻 · 359'), findsOneWidget);
      expect(find.text('External description'), findsOneWidget);
      expect(find.text('9780000000000'), findsOneWidget);
      final theme = Theme.of(tester.element(find.byType(BangumiBookCard)));
      expect(
          tester.widget<Text>(find.text('示例书名')).style,
          BookDetailTypography.title(
              tester.element(find.byType(BangumiBookCard))));
      expect(tester.widget<Text>(find.text('Original Title')).style,
          theme.textTheme.bodySmall);
      expect(
          tester.widget<Text>(find.text('示例作者').first).style,
          BookDetailTypography.author(
              tester.element(find.byType(BangumiBookCard))));
      for (final title in [
        'Bangumi rating',
        'Description',
        'Publication details',
        'Tags'
      ]) {
        expect(tester.widget<Text>(find.text(title)).style,
            theme.textTheme.titleMedium,
            reason: title);
      }
      final bars = tester
          .widgetList<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator))
          .map((b) => b.value)
          .toList();
      // Bars are rendered from score 10 down to 1: score 10 has 1/3, score 8 has 2/3.
      expect(bars, [1 / 3, 2 / 3]);
      final titleRect = tester.getRect(find.text('示例书名'));
      final descRect = tester.getRect(find.text('Description'));
      if (width > 760) {
        expect(descRect.left, greaterThan(titleRect.right));
      } else {
        expect(descRect.top, greaterThan(titleRect.bottom));
      }
      expect(find.byType(Image), findsOneWidget);
      expect(api.coverCalls, 1);
      await tester.ensureVisible(find.text('Use this description'));
      await tester.tap(find.text('Use this description'));
      await tester.pumpAndSettle();
      expect(adopted, null);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(adopted, null);
      await tester.tap(find.text('Use this description'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(adopted, 'External description');
      await tester.ensureVisible(find.text('Preview and replace cover'));
      await tester.tap(find.text('Preview and replace cover'));
      await tester.pumpAndSettle();
      expect(find.text('Replace local cover?'), findsOneWidget);
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(adoptedCover, isNotNull);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'failed refresh preserves cache; disabling ignores late network response',
      (tester) async {
    await size(tester);
    final store = MemoryBangumiStore(), api = FakeBangumiApi();
    await store.bind(details());
    await tester.pumpWidget(app(Scaffold(
        body: SingleChildScrollView(
            child: BangumiBookCard(
      book: Book.mock(),
      store: store,
      apiFactory: () => api,
      onAdopt: ({String? description, Uint8List? cover}) async {},
    )))));
    await tester.pumpAndSettle();
    api.fail = true;
    await tester.tap(find.text('Refresh book information'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Bangumi information is unavailable'),
        findsOneWidget);
    expect(BangumiData.content(store.data, 'info')['name_cn'], '示例书名');
    api.fail = false;
    api.pendingInfo = Completer<Map<String, dynamic>>();
    await tester.tap(find.text('Refresh book information'));
    await tester.pump();
    await Prefs().saveBangumiEnabled(false);
    await tester.pump();
    api.pendingInfo!.complete({...details(title: 'Late response')});
    await tester.pumpAndSettle();
    expect(BangumiData.content(store.data, 'info')['name_cn'], '示例书名');
    expect(find.text('Bangumi rating'), findsNothing);
    expect(find.textContaining('Disabled. Enable in Settings'), findsOneWidget);
    await tester.tap(find.text('Unlink'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(BangumiData.bookId(store.data), isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'refresh replaces cached details after confirmation-free explicit action',
      (tester) async {
    await size(tester);
    final store = MemoryBangumiStore(), api = FakeBangumiApi();
    await store.bind(details());
    await tester.pumpWidget(app(Scaffold(
        body: SingleChildScrollView(
            child: BangumiBookCard(
      book: Book.mock(),
      store: store,
      apiFactory: () => api,
      onAdopt: ({String? description, Uint8List? cover}) async {},
    )))));
    await tester.pumpAndSettle();
    api.infoData['name_cn'] = '新书名';
    await tester.tap(find.text('Refresh book information'));
    await tester.pumpAndSettle();
    expect(api.infoCalls, 1);
    expect(BangumiData.content(store.data, 'info')['name_cn'], '新书名');
    expect(find.text('新书名'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('comments expand, cache pages and stop at the last page',
      (tester) async {
    await size(tester);
    final store = MemoryBangumiStore(), api = FakeBangumiApi();
    await store.bind(details());
    await tester.pumpWidget(app(Scaffold(
        body: SingleChildScrollView(
            child: BangumiBookCard(
      book: Book.mock(),
      store: store,
      apiFactory: () => api,
      onAdopt: ({String? description, Uint8List? cover}) async {},
    )))));
    await tester.pumpAndSettle();
    expect(find.text('Public reviews'), findsOneWidget);
    expect(find.text('review 1'), findsNothing);
    expect(api.commentsCalls, 0);
    final toggle = find.byKey(const ValueKey('bangumi-comments-toggle'));
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(api.commentsCalls, 1);
    expect(api.commentOffsets, [0]);
    expect(find.text('review 1'), findsOneWidget);
    expect(find.text('review 2'), findsOneWidget);
    expect(find.text('review 3'), findsNothing);
    expect(find.text('reader 1'), findsOneWidget);
    expect(find.text('★ 8'), findsNWidgets(2));
    expect(BangumiData.content(store.data, 'comments')['total'], 3);
    expect(find.text('Load more reviews'), findsOneWidget);
    await tester
        .ensureVisible(find.byKey(const ValueKey('bangumi-comments-more')));
    await tester.tap(find.byKey(const ValueKey('bangumi-comments-more')));
    await tester.pumpAndSettle();
    expect(api.commentOffsets, [0, 2]);
    expect(find.text('review 3'), findsOneWidget);
    expect(find.text('Load more reviews'), findsNothing);
    var items = BangumiData.content(store.data, 'comments')['items'] as List;
    expect(items.map((c) => c['id']), [1, 2, 3]);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('review 1'), findsNothing);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(api.commentsCalls, 2);
    expect(find.text('review 1'), findsOneWidget);
    // Cached comments survive a fresh card instance without any request.
    await tester.pumpWidget(app(const SizedBox()));
    await tester.pumpWidget(app(Scaffold(
        body: SingleChildScrollView(
            child: BangumiBookCard(
      book: Book.mock(),
      store: store,
      apiFactory: () => api,
      onAdopt: ({String? description, Uint8List? cover}) async {},
    )))));
    await tester.pumpAndSettle();
    expect(find.text('3 in total · from Bangumi users'), findsOneWidget);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(api.commentsCalls, 2);
    expect(find.text('review 3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('comments failure is sanitized and keeps cached items',
      (tester) async {
    await size(tester);
    final store = MemoryBangumiStore(), api = FakeBangumiApi();
    final bound = await store.bind(details());
    await store.saveComments(
        BangumiData.revision(bound)!,
        const BangumiCommentsPage(
          comments: [
            {'id': 9, 'user': 'cached', 'comment': 'cached review'}
          ],
          total: 9,
          nextOffset: 1,
          hasMore: true,
        ));
    await tester.pumpWidget(app(Scaffold(
        body: SingleChildScrollView(
            child: BangumiBookCard(
      book: Book.mock(),
      store: store,
      apiFactory: () => api,
      onAdopt: ({String? description, Uint8List? cover}) async {},
    )))));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.byKey(const ValueKey('bangumi-comments-toggle')));
    await tester.tap(find.byKey(const ValueKey('bangumi-comments-toggle')));
    await tester.pumpAndSettle();
    expect(api.commentsCalls, 0);
    expect(find.text('cached review'), findsOneWidget);
    expect(find.text('Load more reviews'), findsOneWidget);
    api.failComments = true;
    await tester
        .ensureVisible(find.byKey(const ValueKey('bangumi-comments-refresh')));
    await tester.tap(find.byKey(const ValueKey('bangumi-comments-refresh')));
    await tester.pumpAndSettle();
    expect(api.commentsCalls, 1);
    expect(find.textContaining('Bangumi information is unavailable'),
        findsOneWidget);
    expect(find.text('cached review'), findsOneWidget);
    expect(find.textContaining('secret'), findsNothing);
    expect(
        (BangumiData.content(store.data, 'comments')['items'] as List).length,
        1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('personal collection shows status, rating and review with PAT',
      (tester) async {
    const token = 'example-secret-pat-123456';
    SharedPreferences.setMockInitialValues(
        {'bangumiEnabled': true, 'bangumiAccessToken': token});
    await Prefs().initPrefs();
    await size(tester);
    final store = MemoryBangumiStore(), api = FakeBangumiApi();
    await store.bind(details());
    api.myCollectionData = {
      'type': 3,
      'rate': 8,
      'comment': 'my personal review',
    };
    Widget card() => app(Scaffold(
            body: SingleChildScrollView(
                child: BangumiBookCard(
          book: Book.mock(),
          store: store,
          apiFactory: () => api,
          onAdopt: ({String? description, Uint8List? cover}) async {},
        ))));
    await tester.pumpWidget(card());
    await tester.pumpAndSettle();
    expect(api.collectionCalls, 1);
    expect(api.lastToken, token);
    expect(find.text('My Bangumi collection'), findsOneWidget);
    expect(find.text('My status: Reading'), findsOneWidget);
    expect(find.text('My rating: 8 / 10'), findsOneWidget);
    expect(find.text('my personal review'), findsOneWidget);
    expect(find.textContaining('example-secret'), findsNothing);
    // Personal state is never written to the public cache or sidecar.
    expect(jsonEncode(store.data), isNot(contains('my personal review')));
    expect(jsonEncode(store.data), isNot(contains(token)));
    await Prefs().saveBangumiAccessToken('another-secret-pat-999999');
    await tester.pumpAndSettle();
    expect(api.collectionCalls, 2);
    expect(api.lastToken, 'another-secret-pat-999999');
    api.myCollectionData = {'type': 2, 'rate': 0};
    await Prefs().saveBangumiAccessToken('third-secret-pat-000000');
    await tester.pumpAndSettle();
    expect(find.text('My status: Read'), findsOneWidget);
    expect(find.text('My rating: Not rated'), findsOneWidget);
    expect(find.text('my personal review'), findsNothing);
    await Prefs().saveBangumiAccessToken(null);
    await tester.pumpAndSettle();
    expect(find.text('My Bangumi collection'), findsNothing);
    expect(find.textContaining('third-secret'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('personal collection shows not-collected and sanitized errors',
      (tester) async {
    const token = 'example-secret-pat-123456';
    SharedPreferences.setMockInitialValues(
        {'bangumiEnabled': true, 'bangumiAccessToken': token});
    await Prefs().initPrefs();
    await size(tester);
    final store = MemoryBangumiStore(), api = FakeBangumiApi();
    await store.bind(details());
    Widget card() => app(Scaffold(
            body: SingleChildScrollView(
                child: BangumiBookCard(
          book: Book.mock(),
          store: store,
          apiFactory: () => api,
          onAdopt: ({String? description, Uint8List? cover}) async {},
        ))));
    await tester.pumpWidget(card());
    await tester.pumpAndSettle();
    expect(api.collectionCalls, 1);
    expect(find.text('Not in your collection.'), findsOneWidget);
    await tester.pumpWidget(app(const SizedBox()));
    api.failMineCode = 'unauthorized';
    await tester.pumpWidget(card());
    await tester.pumpAndSettle();
    expect(api.collectionCalls, 2);
    expect(find.textContaining('personal access token is invalid or expired'),
        findsOneWidget);
    expect(find.textContaining('example-secret'), findsNothing);
    await tester.pumpWidget(app(const SizedBox()));
    api.failMineCode = 'invalidToken';
    await tester.pumpWidget(card());
    await tester.pumpAndSettle();
    expect(find.textContaining('token format is invalid'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
