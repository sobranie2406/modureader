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
              'Retrieve reading rounds recorded by the app. A reading round is one read-through of a book: round 1 is the first read, round 2 the second, and so on. Each entry includes the round number, status (reading or finished), start/end timestamps, start/end reading percentage (fractions on a 0..1 scale), total reading time in seconds, and a human-readable duration. Cancelled rounds are excluded. Use this to compare how far the user got in each reread and how long each round took. Supports optional filters for book and result count.',
          inputJsonSchema: const {
            'type': 'object',
            'properties': {
              'bookId': {
                'type': 'integer',
                'description':
                    'Optional. Only include rounds for the specified book ID.',
              },
              'limit': {
                'type': 'integer',
                'description':
                    'Optional. Upper bound on the number of rounds to return (range 1-100, default 20).',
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
