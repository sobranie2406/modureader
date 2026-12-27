import 'dart:async';

import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/service/ai/tools/ai_tool_registry.dart';
import 'package:modu_reader/service/ai/tools/input/reading_history_input.dart';
import 'package:modu_reader/service/ai/tools/repository/reading_history_repository.dart';
import 'package:modu_reader/utils/date/convert_seconds.dart';

import 'base_tool.dart';

class ReadingHistoryTool
    extends RepositoryTool<ReadingHistoryInput, Map<String, dynamic>> {
  ReadingHistoryTool(this._repository)
      : super(
          name: 'reading_history',
          description:
              'Retrieve historical reading rounds recorded by the app. Each entry is one reading round of a book on a day and includes its round number and readingDuration for that round. Use this to analyse habits or reference when the user last read a book. Supports optional filters for book, date range, and record count. totalReadingDuration sums all returned rounds; totalEntries is the number of rounds.',
          inputJsonSchema: const {
            'type': 'object',
            'properties': {
              'book_id': {
                'type': 'integer',
                'description':
                    'Optional. Only include history for the specified book ID.',
              },
              'from': {
                'type': 'string',
                'description':
                    'Optional. ISO-8601 date or timestamp marking the earliest entry to include.',
              },
              'to': {
                'type': 'string',
                'description':
                    'Optional. ISO-8601 date or timestamp marking the latest entry to include.',
              },
              'limit': {
                'type': 'integer',
                'description':
                    'Optional. Upper bound on the number of records to return (range 1-100).',
              },
            },
          },
          timeout: const Duration(seconds: 4),
        );

  final ReadingHistoryRepository _repository;

  @override
  ReadingHistoryInput parseInput(Map<String, dynamic> json) {
    final to = json['to'];
    if (to is String && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(to)) {
      return ReadingHistoryInput.fromJson({...json, 'to': '${to}T23:59:59'});
    }
    return ReadingHistoryInput.fromJson(json);
  }

  @override
  Future<Map<String, dynamic>> run(ReadingHistoryInput input) async {
    final records = await _repository.fetchHistory(
      bookId: input.bookId,
      from: input.from,
      to: input.to,
      limit: input.resolvedLimit(),
    );

    final totalSeconds =
        records.fold<int>(0, (sum, item) => sum + item.entry.readingTime);

    return {
      'bookId': input.bookId,
      'from': input.from?.toIso8601String(),
      'to': input.to?.toIso8601String(),
      'totalEntries': records.length,
      'totalReadingDuration': convertSeconds(totalSeconds),
      'totalRounds': records.length,
      'records': records.map((record) => record.toMap()).toList(),
    };
  }

  @override
  bool shouldLogError(Object error) {
    return error is! TimeoutException;
  }
}

final AiToolDefinition readingHistoryToolDefinition = AiToolDefinition(
  id: 'reading_history',
  displayNameBuilder: (L10n l10n) => l10n.aiToolReadingHistoryName,
  descriptionBuilder: (L10n l10n) => l10n.aiToolReadingHistoryDescription,
  build: (context) => ReadingHistoryTool(context.readingHistoryRepository).tool,
);
