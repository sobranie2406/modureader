import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/dao/database.dart';
import 'package:modu_reader/dao/reading_time.dart';
import 'package:modu_reader/service/ai/tools/input/reading_history_input.dart';
import 'package:modu_reader/service/ai/tools/reading_history_tool.dart';
import 'package:modu_reader/service/ai/tools/repository/reading_history_repository.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../sync/row_sync_test.dart' show bookRow;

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
    root = await Directory.systemTemp.createTemp('modu-reading-round-');
    oldPaths = PathProviderPlatform.instance;
    oldDocumentPath = documentPath;
    PathProviderPlatform.instance = _Paths(root.path);
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    await initBasePath();
    final db = await DBHelper().database;
    await db.insert(
        'tb_books', {...bookRow(1, md5: 'public'), 'title': 'Two rounds'});
    for (final row in [
      {
        'book_id': 1,
        'date': '2026-12-26 09:00:00',
        'reading_time': 600,
        'round': 1
      },
      {
        'book_id': 1,
        'date': '2026-12-26 10:00:00',
        'reading_time': 300,
        'round': 1
      },
      {
        'book_id': 1,
        'date': '2026-12-26 20:00:00',
        'reading_time': 900,
        'round': 2
      },
    ]) {
      await db.insert('tb_reading_time', row);
    }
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

  test('queryReadingHistory can keep reading rounds separate', () async {
    final byDay = await readingTimeDao.queryReadingHistory();
    expect(byDay, hasLength(1));
    expect(byDay.single.readingTime, 1800);
    expect(byDay.single.round, 1);

    final byRound =
        await readingTimeDao.queryReadingHistory(groupByRound: true);
    expect(byRound, hasLength(2));
    final rounds = byRound.map((entry) => entry.round).toList()..sort();
    expect(rounds, [1, 2]);
    final byNumber = {
      for (final entry in byRound) entry.round: entry.readingTime
    };
    expect(byNumber[1], 900);
    expect(byNumber[2], 900);
  });

  test('reading_history tool exposes round and total rounds', () async {
    final tool = ReadingHistoryTool(const ReadingHistoryRepository());
    final result = await tool.run(const ReadingHistoryInput());
    expect(result['totalEntries'], 2);
    expect(result['totalRounds'], 2);
    expect(result['totalReadingDuration'], contains('1800'));
    final records = result['records'] as List;
    expect(records, hasLength(2));
    final rounds = records.map((item) => (item as Map)['round']).toList()
      ..sort();
    expect(rounds, [1, 2]);
  });
}
