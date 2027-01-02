import 'dart:async';

import 'package:modu_reader/dao/database.dart';
import 'package:modu_reader/dao/reading_round.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/service/private_library.dart';
import 'package:modu_reader/models/reading_round.dart';
import 'package:modu_reader/service/ai/tools/ai_tool_registry.dart';
import 'package:modu_reader/service/ai/tools/base_tool.dart';
import 'package:modu_reader/utils/date/convert_seconds.dart';

class ReadingRoundsTool extends RepositoryTool<JsonMap, Map<String, dynamic>> {
  ReadingRoundsTool()
      : super(
          name: 'reading_rounds',
          description:
              'Per-round reading records for each read-through of a book: roundNumber, status (reading or finished), start/end time, startPercentage/endPercentage (0..1 fractions), totalReadingSeconds, totalReadingDuration. Cancelled rounds are excluded. Use for reread progress; for the daily time log use reading_history; for aggregated stats use reading_stats.',
          inputJsonSchema: const {
            'type': 'object',
            'properties': {
              'bookId': {
                'type': 'integer',
                'description': 'Optional. Only rounds for this book ID.',
              },
              'limit': {
                'type': 'integer',
                'description': 'Optional. Max rounds (1-100, default 20).',
              },
            },
          },
          timeout: const Duration(seconds: 4),
        );

  @override
  JsonMap parseInput(Map<String, dynamic> json) => json;

  @override
  Future<Map<String, dynamic>> run(JsonMap input) async {
    final bookId = _positiveInt(input['bookId']);
    final limit = (_positiveInt(input['limit']) ?? 20).clamp(1, 100);

    if (input['bookId'] != null && bookId == null) {
      throw const FormatException('Expected a positive integer bookId');
    }
    final db = await DBHelper().database;
    final filter = '''
      FROM ${ReadingRoundDao.table} r JOIN tb_books b ON b.id = r.book_id
      WHERE b.is_deleted = 0 AND (${PrivateLibrary.instance.bookPredicate('b')})
        AND r.status != ? ${bookId == null ? '' : 'AND r.book_id = ?'}
    ''';
    final args = [ReadingRound.statusCancelled, if (bookId != null) bookId];
    // Limit first so only the returned rounds need a duration calculation.
    final rows = await db.rawQuery('''
      WITH recent AS (
        SELECT r.*, b.title, b.author $filter
        ORDER BY r.update_time DESC, r.round_number DESC, r.book_id ASC LIMIT ?
      )
      SELECT recent.*, (SELECT COUNT(*) $filter) AS total,
        COALESCE((SELECT SUM(t.reading_time) FROM tb_reading_time t
          WHERE t.book_id = recent.book_id AND t.round = recent.round_number), 0) AS seconds
      FROM recent
      ORDER BY update_time DESC, round_number DESC, book_id ASC
    ''', [...args, limit, ...args]);
    return {
      'bookId': bookId,
      'totalRounds': rows.isEmpty ? 0 : rows.first['total'],
      'records': rows.map(_serialize).toList(growable: false),
    };
  }

  int? _positiveInt(dynamic value) {
    if (value is num) {
      final parsed = value.toInt();
      if (parsed > 0 && parsed == value) return parsed;
    }
    return null;
  }

  Map<String, dynamic> _serialize(Map<String, Object?> row) {
    final round =
        ReadingRound.fromDb({...row, 'total_reading_time': row['seconds']});
    return {
      'bookId': round.bookId,
      'bookTitle': row['title'],
      'author': row['author'],
      'roundNumber': round.roundNumber,
      'status': round.status,
      'startTime': round.startTime,
      'endTime': round.endTime,
      'startPercentage': round.startPercentage,
      'endPercentage': round.endPercentage,
      'totalReadingSeconds': round.totalReadingTime,
      'totalReadingDuration': convertSeconds(round.totalReadingTime),
    };
  }
}

final AiToolDefinition readingRoundsToolDefinition = AiToolDefinition(
  id: 'reading_rounds',
  displayNameBuilder: (L10n l10n) => l10n.aiToolReadingRoundsName,
  descriptionBuilder: (L10n l10n) => l10n.aiToolReadingRoundsDescription,
  build: (context) => ReadingRoundsTool().tool,
);
