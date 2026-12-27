import 'package:modu_reader/service/private_library.dart';
import 'package:modu_reader/dao/base_dao.dart';
import 'package:modu_reader/dao/book.dart';
import 'package:modu_reader/dao/reading_round.dart';
import 'package:modu_reader/enums/sync_direction.dart';
import 'package:modu_reader/enums/sync_trigger.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/reading_time.dart';
import 'package:modu_reader/models/reading_time_deletion.dart';
import 'package:modu_reader/providers/reading_data_revision.dart';
import 'package:modu_reader/providers/sync.dart';

typedef BookReadingDay = ({String date, String? lastReadingTime, int seconds});

class ReadingTimeDao extends BaseDao {
  ReadingTimeDao();

  static const String table = 'tb_reading_time';
  static const String dailyBookReadingQuery = '''
    SELECT day AS date, reading_time,
           CASE WHEN DATE(last_finish) = day THEN strftime('%H:%M', last_finish)
                ELSE strftime('%Y-%m-%d %H:%M', last_finish)
           END AS last_reading_time
    FROM (
      SELECT DATE(date) AS day, SUM(reading_time) AS reading_time,
             MAX(CASE WHEN length(date) > 10
                      THEN datetime(date, '+' || reading_time || ' seconds')
                 END) AS last_finish
      FROM tb_reading_time WHERE book_id = ?
      GROUP BY DATE(date)
    )
    ORDER BY day DESC
  ''';

  Future<void> insertReadingTime(
    ReadingTime readingTime, {
    DateTime? startedAt,
  }) async {
    final db = await database;
    final start = startedAt ?? readingTime.startedAt;
    final hasTime = startedAt != null || (readingTime.date?.length ?? 0) > 10;
    final date = start != null && hasTime
        ? start.toLocal().toIso8601String().substring(0, 19)
        : readingTime.dateOnly ??
            DateTime.now().toIso8601String().substring(0, 10);
    readingTime.date = date;

    if (readingTime.readingTime <= 0) return;

    // 轮次以数据库为准：同步可能刚把 current_round 推进到下一轮，
    // 阅读页里的 Book 实例仍是旧的；若沿用旧值，就会把新时长记到上一轮。
    final currentRound = await rawQuerySingle<int>(
      'SELECT current_round FROM tb_books WHERE id = ?',
      arguments: [readingTime.bookId],
      mapper: (row) => (row['current_round'] as int?) ?? 1,
    );
    if (currentRound != null && currentRound > 0) {
      readingTime.round = currentRound;
    }

    // Each completed reading interval is an independent sync event. Daily
    // statistics already use SUM/GROUP BY; never modify a shared daily total.
    await db.insert(table, {
      'book_id': readingTime.bookId,
      'date': date,
      'reading_time': readingTime.readingTime,
      'round': readingTime.round,
    });

    // 同步把本次时长累加到该书进行中的轮次（多刷统计）
    await readingRoundDao.accumulateReadingTime(
      bookId: readingTime.bookId,
      roundNumber: readingTime.round,
      seconds: readingTime.readingTime,
    );

    // 通知统计（打卡/热力图）重算
    bumpReadingDataRevision();
  }

  Future<void> insertReadingSession({
    required int bookId,
    required int readingTime,
    DateTime? startedAt,
    int round = 1,
  }) async {
    final session = ReadingTime(
      bookId: bookId,
      readingTime: readingTime,
      round: round,
    );

    await insertReadingTime(session, startedAt: startedAt);
  }

  Future<List<ReadingTime>> selectAllReadingTime() async {
    return queryList(
      table,
      mapper: ReadingTime.fromDb,
      orderBy: 'datetime(date) DESC, id DESC',
      where: PrivateLibrary.instance.bookIdPredicate(),
    );
  }

  Future<int> selectTotalReadingTime() async {
    final result = await rawQuerySingle(
      'SELECT SUM(reading_time) AS total_sum FROM $table WHERE ${PrivateLibrary.instance.bookIdPredicate()}',
      mapper: (row) => row['total_sum'] as int? ?? 0,
    );
    return result ?? 0;
  }

  Future<int> selectTotalNumberOfBook() async {
    final result = await rawQuerySingle(
      'SELECT COUNT(DISTINCT book_id) AS total_count FROM $table WHERE ${PrivateLibrary.instance.bookIdPredicate()}',
      mapper: (row) => row['total_count'] as int? ?? 0,
    );
    return result ?? 0;
  }

  Future<int> selectTotalNumberOfDate() async {
    final result = await rawQuerySingle(
      'SELECT COUNT(DISTINCT DATE(date)) AS total_count FROM $table WHERE ${PrivateLibrary.instance.bookIdPredicate()}',
      mapper: (row) => row['total_count'] as int? ?? 0,
    );
    return result ?? 0;
  }

  Future<int> selectTotalNumberOfNotes() async {
    final result = await rawQuerySingle(
      'SELECT COUNT(*) AS total_count FROM tb_notes WHERE ${PrivateLibrary.instance.bookIdPredicate()}',
      mapper: (row) => row['total_count'] as int? ?? 0,
    );
    return result ?? 0;
  }

  Future<List<int>> selectReadingTimeOfWeek(DateTime dateTime) async {
    final start = dateTime.subtract(Duration(days: dateTime.weekday - 1));
    final end = start.add(const Duration(days: 6));
    final rows = await rawQueryList(
      '''
      SELECT DATE(date) AS day, SUM(reading_time) AS total_sum
      FROM $table
      WHERE (${PrivateLibrary.instance.bookIdPredicate()}) AND DATE(date) BETWEEN DATE(?) AND DATE(?)
      GROUP BY day
      ''',
      arguments: [
        start.toIso8601String().substring(0, 10),
        end.toIso8601String().substring(0, 10),
      ],
      mapper: (row) => row,
    );

    final totals = {
      for (final row in rows)
        row['day'] as String: row['total_sum'] as int? ?? 0,
    };

    return List<int>.generate(7, (index) {
      final day = start.add(Duration(days: index));
      final key = day.toIso8601String().substring(0, 10);
      return totals[key] ?? 0;
    });
  }

  Future<List<int>> selectReadingTimeOfMonth(DateTime dateTime) async {
    final firstDay = DateTime(dateTime.year, dateTime.month, 1);
    final lastDay = DateTime(dateTime.year, dateTime.month + 1, 0);

    final rows = await rawQueryList(
      '''
      SELECT DATE(date) AS day, SUM(reading_time) AS total_sum
      FROM $table
      WHERE (${PrivateLibrary.instance.bookIdPredicate()}) AND DATE(date) BETWEEN DATE(?) AND DATE(?)
      GROUP BY day
      ''',
      arguments: [
        firstDay.toIso8601String().substring(0, 10),
        lastDay.toIso8601String().substring(0, 10),
      ],
      mapper: (row) => row,
    );

    final totals = {
      for (final row in rows)
        row['day'] as String: row['total_sum'] as int? ?? 0,
    };

    final daysInMonth = lastDay.day;
    return List<int>.generate(daysInMonth, (index) {
      final day = firstDay.add(Duration(days: index));
      final key = day.toIso8601String().substring(0, 10);
      return totals[key] ?? 0;
    });
  }

  Future<List<int>> selectReadingTimeOfYear(DateTime dateTime) async {
    final yearStart = DateTime(dateTime.year, 1, 1);
    final yearEnd = DateTime(dateTime.year, 12, 31);

    final rows = await rawQueryList(
      '''
      SELECT strftime('%Y-%m', date) AS month, SUM(reading_time) AS total_sum
      FROM $table
      WHERE (${PrivateLibrary.instance.bookIdPredicate()}) AND DATE(date) BETWEEN DATE(?) AND DATE(?)
      GROUP BY month
      ''',
      arguments: [
        yearStart.toIso8601String().substring(0, 10),
        yearEnd.toIso8601String().substring(0, 10),
      ],
      mapper: (row) => row,
    );

    final totals = {
      for (final row in rows)
        row['month'] as String: row['total_sum'] as int? ?? 0,
    };

    return List<int>.generate(12, (index) {
      final monthKey = DateTime(dateTime.year, index + 1, 1)
          .toIso8601String()
          .substring(0, 7);
      return totals[monthKey] ?? 0;
    });
  }

  Future<List<BookReadingDay>> selectReadingTimeByBookId(int bookId) {
    return rawQueryList(
      dailyBookReadingQuery,
      mapper: (row) => (
        date: row['date'] as String? ?? '',
        lastReadingTime: row['last_reading_time'] as String?,
        seconds: row['reading_time'] as int,
      ),
      arguments: [bookId],
    );
  }

  /// Returns grouped reading-time records, newest first.
  ///
  /// By default records are grouped by book and calendar day (used by the
  /// plugin statistics API). When [groupByRound] is true, each record
  /// represents one reading round of a book on a day and includes its
  /// `round` number (used by the AI reading-history tool).
  Future<List<ReadingTime>> queryReadingHistory({
    int? bookId,
    DateTime? from,
    DateTime? to,
    int? limit,
    bool groupByRound = false,
  }) async {
    final where = <String>[PrivateLibrary.instance.bookIdPredicate()];
    final whereArgs = <Object?>[];

    if (bookId != null) {
      where.add('book_id = ?');
      whereArgs.add(bookId);
    }

    String? toDateTimeString(DateTime? date) => date?.toIso8601String();

    final fromStr = toDateTimeString(from);
    final toStr = toDateTimeString(to);

    if (fromStr != null) {
      where.add('datetime(date) >= datetime(?)');
      whereArgs.add(fromStr);
    }

    if (toStr != null) {
      where.add('datetime(date) <= datetime(?)');
      whereArgs.add(toStr);
    }

    return queryList(
      table,
      mapper: ReadingTime.fromDb,
      columns: [
        'MIN(id) AS id',
        'book_id',
        'DATE(date) AS date',
        if (groupByRound) 'round',
        'SUM(reading_time) AS reading_time'
      ],
      groupBy:
          groupByRound ? 'book_id, DATE(date), round' : 'book_id, DATE(date)',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: where.isEmpty ? null : whereArgs,
      orderBy: groupByRound
          ? 'datetime(date) DESC, round DESC, id DESC'
          : 'datetime(date) DESC, id DESC',
      limit: limit,
    );
  }

  Future<List<Map<int, int>>> selectThisWeekBooks() async {
    final monday =
        DateTime.now().subtract(Duration(days: DateTime.now().weekday - 1));
    final rows = await rawQueryList(
      '''
      SELECT book_id, SUM(reading_time) AS total_sum
      FROM $table
      WHERE (${PrivateLibrary.instance.bookIdPredicate()}) AND DATE(date) >= DATE(?)
      GROUP BY book_id
      ORDER BY total_sum DESC
      ''',
      arguments: [monday.toIso8601String().substring(0, 10)],
      mapper: (row) => {
        (row['book_id'] as int?) ?? 0: row['total_sum'] as int? ?? 0,
      },
    );
    return rows;
  }

  Future<int> selectTotalReadingTimeByBookId(int bookId) async {
    final total = await rawQuerySingle(
      'SELECT SUM(reading_time) AS total_sum FROM $table WHERE book_id = ?',
      arguments: [bookId],
      mapper: (row) => row['total_sum'] as int? ?? 0,
    );
    return total ?? 0;
  }

  /// 某本书某一轮次的累计阅读时长（秒）
  Future<int> selectTotalReadingTimeByBookAndRound(
      int bookId, int round) async {
    final total = await rawQuerySingle(
      'SELECT SUM(reading_time) AS total_sum FROM $table '
      'WHERE book_id = ? AND round = ?',
      arguments: [bookId, round],
      mapper: (row) => row['total_sum'] as int? ?? 0,
    );
    return total ?? 0;
  }

  Future<List<Map<Book, int>>> selectBookReadingTimeOfDay(DateTime date) async {
    final rows = await _aggregateByBook(
      where: 'DATE(date) = DATE(?)',
      whereArgs: [date.toIso8601String().substring(0, 10)],
    );
    return _attachBooks(rows);
  }

  Future<List<Map<Book, int>>> selectBookReadingTimeOfWeek(
      DateTime date) async {
    final start = date.subtract(Duration(days: date.weekday - 1));
    final end = start.add(const Duration(days: 6));
    final rows = await _aggregateByBook(
      where: 'DATE(date) BETWEEN DATE(?) AND DATE(?)',
      whereArgs: [
        start.toIso8601String().substring(0, 10),
        end.toIso8601String().substring(0, 10),
      ],
    );
    return _attachBooks(rows);
  }

  Future<List<Map<Book, int>>> selectBookReadingTimeOfMonth(
      DateTime date) async {
    final start = DateTime(date.year, date.month, 1);
    final end = DateTime(date.year, date.month + 1, 0);
    final rows = await _aggregateByBook(
      where: 'DATE(date) BETWEEN DATE(?) AND DATE(?)',
      whereArgs: [
        start.toIso8601String().substring(0, 10),
        end.toIso8601String().substring(0, 10),
      ],
    );
    return _attachBooks(rows);
  }

  Future<List<Map<Book, int>>> selectBookReadingTimeOfYear(
      DateTime date) async {
    final start = DateTime(date.year, 1, 1);
    final end = DateTime(date.year, 12, 31);
    final rows = await _aggregateByBook(
      where: 'DATE(date) BETWEEN DATE(?) AND DATE(?)',
      whereArgs: [
        start.toIso8601String().substring(0, 10),
        end.toIso8601String().substring(0, 10),
      ],
    );
    return _attachBooks(rows);
  }

  Future<Map<DateTime, int>> selectAllReadingTimeGroupByDay() async {
    final rows = await rawQueryList(
      '''
      SELECT DATE(date) AS day, SUM(reading_time) AS total_time
      FROM $table WHERE ${PrivateLibrary.instance.bookIdPredicate()}
      GROUP BY day
      ORDER BY day ASC
      ''',
      mapper: (row) => row,
    );

    final result = <DateTime, int>{};
    for (final row in rows) {
      final date = DateTime.parse(row['day'] as String);
      result[date] = row['total_time'] as int? ?? 0;
    }
    return result;
  }

  Future<List<Map<Book, int>>> selectBookReadingTimeOfAll() async {
    final rows = await _aggregateByBook();
    return _attachBooks(rows);
  }

  Future<Map<String, dynamic>?> selectLatestReadingRecord() async {
    return await rawQuerySingle(
      '''
      SELECT book_id, date, reading_time
      FROM $table WHERE ${PrivateLibrary.instance.bookIdPredicate()}
      ORDER BY datetime(date) DESC, id DESC
      LIMIT 1
      ''',
      mapper: (row) => row,
    );
  }

  Future<void> deleteReadingTimeInScopes(
      Iterable<ReadingTimeDeletion> scopes) async {
    final pending = scopes.toList(growable: false);
    if (pending.isEmpty) return;

    await transaction((txn) async {
      for (final scope in pending) {
        await txn.delete(table, where: scope.where, whereArgs: scope.whereArgs);
      }
    });

    // 删除记录同样影响打卡/热力图统计
    bumpReadingDataRevision();

    Sync().syncData(SyncDirection.both, null, trigger: SyncTrigger.auto);
  }

  Future<List<Map<String, dynamic>>> _aggregateByBook({
    String? where,
    List<Object?>? whereArgs,
  }) async {
    final db = await database;
    return db.rawQuery(
      '''
      SELECT book_id, SUM(reading_time) AS total_time
      FROM $table
      ${where != null ? 'WHERE $where' : ''}
      GROUP BY book_id
      ORDER BY total_time DESC
      ''',
      whereArgs,
    );
  }

  Future<List<Map<Book, int>>> _attachBooks(
      List<Map<String, dynamic>> rows) async {
    final ids = rows
        .map((row) => row['book_id'] as int?)
        .whereType<int>()
        .toSet()
        .toList();
    if (ids.isEmpty) {
      return const [];
    }

    // Deleting a book does not delete its reading history. Keep its metadata
    // visible here; ordinary bookshelf queries still exclude deleted books.
    final books = await bookDao.selectBooksByIds(ids,
        includeDeleted: true, visibleOnly: true);
    final bookMap = {for (final book in books) book.id: book};

    final result = <Map<Book, int>>[];
    for (final row in rows) {
      final bookId = row['book_id'] as int?;
      if (bookId == null) continue;
      final book = bookMap[bookId];
      if (book == null) continue;
      result.add({book: row['total_time'] as int? ?? 0});
    }
    return result;
  }

  Future<List<Map<String, dynamic>>> selectBookDailyReadingTime({
    required int bookId,
    required int days,
  }) async {
    final startDate = DateTime.now().subtract(Duration(days: days - 1));

    return rawQueryList(
      '''
      SELECT DATE(date) as day, SUM(reading_time) as total_time
      FROM $table
      WHERE book_id = ? AND DATE(date) >= DATE(?)
      GROUP BY day
      ORDER BY day ASC
      ''',
      arguments: [
        bookId,
        startDate.toIso8601String().substring(0, 10),
      ],
      mapper: (row) => {
        'day': row['day'] as String,
        'total_time': row['total_time'] as int? ?? 0,
      },
    );
  }

  Future<Map<DateTime, int>> selectDailyReadingTimeSince(
      DateTime startDate) async {
    final rows = await rawQueryList(
      '''
      SELECT DATE(date) as day, SUM(reading_time) as total_time
      FROM $table
      WHERE (${PrivateLibrary.instance.bookIdPredicate()}) AND DATE(date) >= DATE(?)
      GROUP BY day
      ORDER BY day ASC
      ''',
      arguments: [startDate.toIso8601String().substring(0, 10)],
      mapper: (row) => row,
    );

    final result = <DateTime, int>{};
    for (final row in rows) {
      final day = row['day'] as String?;
      if (day == null) continue;
      result[DateTime.parse(day)] = row['total_time'] as int? ?? 0;
    }
    return result;
  }
}

final readingTimeDao = ReadingTimeDao();
