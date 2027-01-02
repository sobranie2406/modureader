import 'dart:async';

import 'package:modu_reader/dao/book.dart';
import 'package:modu_reader/dao/reading_round.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/reading_round.dart';
import 'package:modu_reader/service/ai/tools/ai_tool_registry.dart';
import 'package:modu_reader/service/ai/tools/base_tool.dart';
import 'package:modu_reader/utils/date/convert_seconds.dart';

class ReadingRoundsTool
    extends RepositoryTool<JsonMap, Map<String, dynamic>> {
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
                'description':
                    'Optional. Max rounds (1-100, default 20).',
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

    final entries = <({Book book, ReadingRound round})>[];
    if (bookId != null) {
      final books =
          await bookDao.selectBooksByIds([bookId], visibleOnly: true);
      if (books.isNotEmpty) {
        final book = books.first;
        for (final round in await readingRoundDao.selectRoundsByBookId(book.id)) {
          entries.add((book: book, round: round));
        }
      }
    } else {
      final books = await bookDao.selectNotDeleteBooks(visibleOnly: true);
      for (final book in books) {
        for (final round
            in await readingRoundDao.selectRoundsByBookId(book.id)) {
          entries.add((book: book, round: round));
        }
      }
    }

    entries.sort((a, b) {
      final byUpdate = b.round.updateTime.compareTo(a.round.updateTime);
      if (byUpdate != 0) return byUpdate;
      return b.round.roundNumber.compareTo(a.round.roundNumber);
    });

    final records = entries
        .take(limit)
        .map((entry) => _serialize(entry.book, entry.round))
        .toList(growable: false);

    return {
      'bookId': bookId,
      'totalRounds': records.length,
      'records': records,
    };
  }

  int? _positiveInt(dynamic value) {
    if (value is num) {
      final parsed = value.toInt();
      if (parsed > 0) return parsed;
    }
    return null;
  }

  Map<String, dynamic> _serialize(Book book, ReadingRound round) {
    return {
      'bookId': book.id,
      'bookTitle': book.title,
      'author': book.author,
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
