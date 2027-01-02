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
              'Daily reading-time log: each entry is one book\'s reading time for a day and round (readingDuration, round). Use for "when did the user read" or daily totals. For per-round start/end progress use reading_rounds; for aggregated totals use reading_stats.',
          inputJsonSchema: const {
            'type': 'object',
            'properties': {
              'bookId': {
                'type': 'integer',
                'description': 'Optional. Only this book ID.',
              },
              'from': {
                'type': 'string',
                'description':
                    'Optional. ISO-8601 earliest date or timestamp.',
              },
              'to': {
                'type': 'string',
                'description':
                    'Optional. ISO-8601 latest date or timestamp.',
              },
              'limit': {
                'type': 'integer',
                'description':
                    'Optional. Max records (1-100).',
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
