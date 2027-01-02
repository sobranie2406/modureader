import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:modu_reader/dao/book.dart';
import 'package:modu_reader/dao/tag.dart';
import 'package:modu_reader/service/ai/tools/apply_book_tags_tool.dart';
import 'package:modu_reader/service/ai/tools/repository/tag_repository.dart';
import 'package:modu_reader/service/ai/write_confirmation.dart';
import 'package:modu_reader/service/private_library.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/dao/database.dart';
import 'package:modu_reader/l10n/generated/L10n_en.dart' show L10nEn;
import 'package:modu_reader/service/ai/tools/ai_tool_registry.dart';
import 'package:modu_reader/service/ai/tools/bookshelf_lookup_tool.dart';
import 'package:modu_reader/service/ai/tools/current_time_tool.dart';
import 'package:modu_reader/service/ai/tools/groups_list_tool.dart';
import 'package:modu_reader/service/ai/tools/notes_search_tool.dart';
import 'package:modu_reader/service/ai/tools/reading_history_tool.dart';
import 'package:modu_reader/service/ai/tools/reading_rounds_tool.dart';
import 'package:modu_reader/service/ai/tools/reading_stats_tool.dart';
import 'package:modu_reader/service/ai/tools/repository/books_repository.dart';
import 'package:modu_reader/service/ai/tools/repository/notes_repository.dart';
import 'package:modu_reader/service/ai/tools/repository/reading_history_repository.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../sync/row_sync_test.dart' show bookRow;

class _Paths extends PathProviderPlatform {
  _Paths(this.root);
  final String root;
  @override
  Future<String?> getApplicationCachePath() async => '$root/cache';
  @override
  Future<String?> getApplicationDocumentsPath() async => root;
  @override
  Future<String?> getApplicationSupportPath() async => root;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Directory root;
  late PathProviderPlatform oldPaths;
  late String oldDocumentPath;

  setUp(() async {
    await DBHelper.close();
    root = await Directory.systemTemp.createTemp('modu-ai-tools-');
    oldPaths = PathProviderPlatform.instance;
    oldDocumentPath = documentPath;
    PathProviderPlatform.instance = _Paths(root.path);
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    await initBasePath();

    final db = await DBHelper().database;
    await db.insert('tb_groups', {
      'id': 1,
      'name': 'Fiction',
      'parent_id': 0,
      'is_deleted': 0,
    });
    await db.insert('tb_groups', {
      'id': 2,
      'name': 'SciFi',
      'parent_id': 0,
      'is_deleted': 0,
    });
    await db.insert('tb_groups', {
      'id': 3,
      'name': 'Deleted',
      'parent_id': 0,
      'is_deleted': 1,
    });

    await db.insert('tb_books', {
      ...bookRow(1, md5: 'book-1'),
      'title': 'Two rounds',
      'author': 'Author A',
      'group_id': 1,
    });
    await db.insert('tb_books', {
      ...bookRow(2, md5: 'book-2'),
      'title': 'SciFi book',
      'author': 'Author B',
      'group_id': 2,
    });
    await db.insert('tb_books', {
      ...bookRow(3, md5: 'book-3'),
      'title': 'Gone',
      'group_id': 2,
      'is_deleted': 1,
    });

    for (final row in [
      {
        'book_id': 1,
        'round_number': 1,
        'status': 'finished',
        'start_time': '2026-12-20T09:00:00',
        'end_time': '2026-12-25T10:00:00',
        'start_percentage': 0.0,
        'end_percentage': 0.6,
        'total_reading_time': 0,
        'create_time': '2026-12-20T09:00:00',
        'update_time': '2026-12-25T10:00:00',
      },
      {
        'book_id': 1,
        'round_number': 2,
        'status': 'reading',
        'start_time': '2026-12-26T09:00:00',
        'start_percentage': 0.0,
        'end_percentage': 0.0,
        'total_reading_time': 0,
        'create_time': '2026-12-26T09:00:00',
        'update_time': '2026-12-26T09:00:00',
      },
      {
        'book_id': 1,
        'round_number': 3,
        'status': 'cancelled',
        'start_time': '2026-12-27T09:00:00',
        'start_percentage': 0.0,
        'end_percentage': 0.0,
        'total_reading_time': 0,
        'create_time': '2026-12-27T09:00:00',
        'update_time': '2026-12-27T09:00:00',
      },
      {
        'book_id': 2,
        'round_number': 1,
        'status': 'finished',
        'start_time': '2026-12-20T09:00:00',
        'end_time': '2026-12-24T10:00:00',
        'start_percentage': 0.0,
        'end_percentage': 1.0,
        'total_reading_time': 0,
        'create_time': '2026-12-20T09:00:00',
        'update_time': '2026-12-24T10:00:00',
      },
    ]) {
      await db.insert('tb_reading_rounds', row);
    }

    final today = DateTime.now().toIso8601String();
    for (final row in [
      {'book_id': 1, 'date': today, 'reading_time': 600, 'round': 1},
      {'book_id': 1, 'date': today, 'reading_time': 300, 'round': 1},
      {'book_id': 1, 'date': today, 'reading_time': 900, 'round': 2},
      {'book_id': 2, 'date': today, 'reading_time': 120, 'round': 1},
    ]) {
      await db.insert('tb_reading_time', row);
    }

    await db.insert('tb_notes', {
      'book_id': 1,
      'content': 'Bookmark position',
      'cfi': 'epubcfi(/6/2)',
      'chapter': 'Chapter 1',
      'type': 'bookmark',
      'color': '0.5',
      'reader_note': '',
      'create_time': '2026-12-26T09:00:00',
      'update_time': '2026-12-26T09:00:00',
    });
  });

  tearDown(() async {
    await DBHelper.close();
    PathProviderPlatform.instance = oldPaths;
    documentPath = oldDocumentPath;
    try {
      await root.delete(recursive: true);
    } catch (_) {
      // Windows may briefly keep a handle on the temp database.
    }
  });

  test('reading_rounds returns duration and progress per round', () async {
    final result = await ReadingRoundsTool().run({'bookId': 1});
    expect(result['totalRounds'], 2);
    final records = (result['records'] as List).cast<Map<String, dynamic>>();
    final byNumber = {for (final r in records) r['roundNumber']: r};
    expect(byNumber.keys.toSet(), {1, 2});

    final first = byNumber[1]!;
    expect(first['bookTitle'], 'Two rounds');
    expect(first['status'], 'finished');
    expect(first['totalReadingSeconds'], 900);
    expect(first['totalReadingDuration'], contains('900'));
    expect(first['startPercentage'], 0.0);
    expect(first['endPercentage'], 0.6);
    expect(first['startTime'], '2026-12-20T09:00:00');
    expect(first['endTime'], '2026-12-25T10:00:00');

    final second = byNumber[2]!;
    expect(second['status'], 'reading');
    expect(second['totalReadingSeconds'], 900);
  });

  test('reading_rounds excludes cancelled rounds and respects limit', () async {
    final limited = await ReadingRoundsTool().run({'limit': 1});
    expect(limited['records'] as List, hasLength(1));
    expect(limited['totalRounds'], 3);
    expect(limited['records'].first['roundNumber'], 2);

    final all = await ReadingRoundsTool().run({});
    final records = (all['records'] as List).cast<Map<String, dynamic>>();
    expect(all['totalRounds'], 3);
    expect(records.map((r) => r['status']), isNot(contains('cancelled')));
    expect(records.map((r) => r['roundNumber']), isNot(contains(3)));
  });

  test(
      'reading_rounds limits a large shelf and excludes private and deleted books',
      () async {
    final db = await DBHelper().database;
    final batch = db.batch();
    for (var i = 4; i <= 1003; i++) {
      batch.insert('tb_books', bookRow(i, md5: 'book-$i'));
    }
    await batch.commit(noResult: true);
    await db.execute('''
      INSERT INTO tb_reading_rounds(book_id, round_number, status, create_time, update_time)
      SELECT id, 1, 'reading', '2026-12-01', '2026-12-01' FROM tb_books WHERE id >= 3
    ''');
    final library = PrivateLibrary.instance;
    library.setPluginActive(true);
    addTearDown(() => library.setPluginActive(false));
    await library.unlock();
    await library.setBooksPrivate([await bookDao.selectBookById(2)], true);
    library.lock();
    final tool = ReadingRoundsTool();
    final data = await tool.run({'limit': 500});
    expect(data['totalRounds'], 1002);
    expect(data['records'] as List, hasLength(100));
    for (final id in [2, 3]) {
      expect((await tool.run({'bookId': id}))['totalRounds'], 0);
    }
    await expectLater(tool.run({'bookId': 'bad'}), throwsFormatException);
  });

  final tagTool = ApplyBookTagsTool(TagRepository(), const BooksRepository());
  Future<void> applyTags(Map<String, dynamic> input) async {
    final data = await tagTool.run(tagTool.parseInput(input));
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await applyWriteConfirmationProposal(
        WriteConfirmationProposal(
            toolName: 'apply_book_tags', plan: data['plan']),
        container: container);
  }

  test('a failed final link rolls back all tag operations and relations',
      () async {
    final db = await DBHelper().database;
    final source = await tagDao.insertTag('Old');
    await tagDao.insertTag('New');
    final other = await tagDao.insertTag('First');
    await bookTagDao.addRelation(bookId: 1, tagId: source);
    final before = await db.query('tb_styles', orderBy: 'id');
    final input = {
      'updateTags': [
        {'id': source, 'name': 'New'},
        {'id': other, 'name': 'Second'}
      ],
      'createTags': [
        {'name': 'Travel', 'rgb': 0x123456}
      ],
      'books': [
        {
          'bookId': 2,
          'bookTitle': 'SciFi book',
          'tags': ['Travel']
        }
      ]
    };
    await db.execute('''CREATE TRIGGER fail_link BEFORE INSERT ON tb_styles
      WHEN NEW.font_size = 2 AND NEW.line_height = 2
      BEGIN SELECT RAISE(ABORT, 'forced link failure'); END''');
    await expectLater(
        applyTags(input),
        throwsA(
            predicate((e) => e.toString().contains('forced link failure'))));
    expect(await db.query('tb_styles', orderBy: 'id'), equals(before));
    await db.execute('DROP TRIGGER fail_link');
    await applyTags(input);
    expect((await bookTagDao.fetchTagsForBook(1)).single.name, 'New');
    expect((await bookTagDao.fetchTagsForBook(2)).single.name, 'Travel');
    expect((await tagDao.getTagById(other))!.name, 'Second');
    expect(await tagDao.getTagById(source), isNull);
  });

  test('preview and applied tags agree after rename and recolor', () async {
    final tag = await tagDao.insertTag('Old');
    await bookTagDao.addRelation(bookId: 1, tagId: tag);
    final input = {
      'updateTags': [
        {'id': tag, 'name': 'New', 'rgb': 0x123456}
      ],
      'books': [
        {
          'bookId': 1,
          'bookTitle': 'Two rounds',
          'tags': ['New']
        }
      ],
    };
    final data = await tagTool.run(tagTool.parseInput(input));
    final plan = data['plan'];
    expect(plan['createTags'], isEmpty);
    expect(plan['books'].single['finalTags'].single['rgb'], '0x123456');
    await applyTags(input);
    final applied = (await bookTagDao.fetchTagsForBook(1)).single;
    expect(applied.name, 'New');
    expect(applied.color!.toARGB32(), 0xff123456);
  });

  test('omitting tags cannot silently clear a book', () {
    expect(
        () => tagTool.parseInput({
              'books': [
                {'bookId': 1, 'bookTitle': 'Two rounds'}
              ]
            }),
        throwsFormatException);
  });

  test('groups_list lists visible groups with book counts', () async {
    final result = await GroupsListTool().run({});
    expect(result['totalGroups'], 2);
    final groups = (result['groups'] as List).cast<Map<String, dynamic>>();
    final byId = {for (final g in groups) g['id']: g};
    expect(byId[1]!['name'], 'Fiction');
    expect(byId[1]!['bookCount'], 1);
    expect(byId[1]!['parentId'], 0);
    expect(byId[2]!['name'], 'SciFi');
    expect(byId[2]!['bookCount'], 1);
    expect(byId.containsKey(3), isFalse);
    expect(byId.containsKey(0), isFalse);
  });

  test('reading_stats aggregates reading time and books', () async {
    final result = await ReadingStatsTool().run({});
    expect(result['totalReadingSeconds'], 1920);
    expect(result['totalReadingDuration'], contains('1920'));
    expect(result['activeDays'], 1);
    expect(result['bestDaySeconds'], 1920);
    expect(result['dailyAverageSeconds'], 1920);
    expect(result['weekReadingSeconds'], 1920);
    expect(result['weekDays'], 1);
    expect(result['weekBooks'], 2);
    expect(result['recentBooks'] as List, isNotEmpty);
  });

  test('notes_search results expose bookmark type and progress', () async {
    final results = await const NotesRepository().searchNotes(bookId: 1);
    expect(results, hasLength(1));
    final map = results.single.toMap();
    expect(map['type'], 'bookmark');
    expect(map['bookmarkPercentage'], 0.5);
    expect(map['createdAt'], startsWith('2026-12-26T09:00:00'));
  });

  test('built-in tool catalog has localized names and descriptions', () {
    final en = L10nEn();
    for (final definition in AiToolRegistry.current.definitions) {
      expect(definition.displayNameOrDefault(en), isNotEmpty,
          reason: definition.id);
      expect(definition.descriptionOrDefault(en), isNotEmpty,
          reason: definition.id);
    }
  });

  test('tool schemas use camelCase keys matching their input models', () {
    final history = ReadingHistoryTool(const ReadingHistoryRepository())
        .tool
        .inputJsonSchema;
    final historyProps = history['properties'] as Map;
    expect(historyProps.containsKey('bookId'), isTrue);
    expect(historyProps.containsKey('book_id'), isFalse);

    final notes = NotesSearchTool(const NotesRepository()).tool.inputJsonSchema;
    final notesProps = notes['properties'] as Map;
    expect(notesProps.containsKey('bookId'), isTrue);
    expect(notesProps.containsKey('book_id'), isFalse);

    final lookup =
        BookshelfLookupTool(const BooksRepository()).tool.inputJsonSchema;
    final lookupProps = lookup['properties'] as Map;
    expect(lookupProps.containsKey('groupId'), isTrue);
    expect(lookupProps.containsKey('includeDeleted'), isTrue);
    expect(lookupProps.containsKey('group_id'), isFalse);
    expect(lookupProps.containsKey('include_deleted'), isFalse);

    final time = CurrentTimeTool().tool.inputJsonSchema;
    final timeProps = time['properties'] as Map;
    expect(timeProps.containsKey('includeTimezone'), isTrue);
    expect(timeProps.containsKey('include_timezone'), isFalse);

    final rounds = ReadingRoundsTool().tool.inputJsonSchema;
    final roundsProps = rounds['properties'] as Map;
    expect(roundsProps.containsKey('bookId'), isTrue);
  });
}
