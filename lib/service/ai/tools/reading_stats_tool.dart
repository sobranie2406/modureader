import 'dart:async';

import 'package:modu_reader/dao/database.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/service/ai/tools/ai_tool_registry.dart';
import 'package:modu_reader/service/ai/tools/base_tool.dart';
import 'package:modu_reader/service/statistic/reading_insights.dart';
import 'package:modu_reader/utils/date/convert_seconds.dart';

class ReadingStatsTool extends RepositoryTool<JsonMap, Map<String, dynamic>> {
  ReadingStatsTool()
      : super(
          name: 'reading_stats',
          description:
              'Get aggregated reading statistics computed from the local reading history: total reading time, active days, best single day, daily average, this week\'s reading time/days/books, recently read books, and most annotated books. Use for habit summaries, weekly reports, and reading insights instead of aggregating reading_history yourself.',
          inputJsonSchema: const {
            'type': 'object',
            'properties': <String, dynamic>{},
          },
          timeout: const Duration(seconds: 5),
        );

  @override
  JsonMap parseInput(Map<String, dynamic> json) => json;

  @override
  Future<Map<String, dynamic>> run(JsonMap input) async {
    final insights = await ReadingInsights.load(
      await DBHelper().database,
      now: DateTime.now(),
    );

    return {
      'totalReadingSeconds': insights.totalSeconds,
      'totalReadingDuration': convertSeconds(insights.totalSeconds),
      'activeDays': insights.activeDays,
      'bestDaySeconds': insights.bestDaySeconds,
      'bestDayDuration': convertSeconds(insights.bestDaySeconds),
      'dailyAverageSeconds': insights.dailyAverageSeconds,
      'dailyAverageDuration': convertSeconds(insights.dailyAverageSeconds),
      'weekReadingSeconds': insights.weekSeconds,
      'weekReadingDuration': convertSeconds(insights.weekSeconds),
      'weekDays': insights.weekDays,
      'weekBooks': insights.weekBooks,
      'recentBooks': insights.recent
          .map((entry) => {
                'bookId': entry.book.id,
                'title': entry.book.title,
                'author': entry.book.author,
                'lastDay': entry.lastDay?.toIso8601String(),
              })
          .toList(growable: false),
      'mostAnnotatedBooks': insights.mostAnnotated
          .map((entry) => {
                'bookId': entry.book.id,
                'title': entry.book.title,
                'author': entry.book.author,
                'noteCount': entry.noteCount,
              })
          .toList(growable: false),
    };
  }
}

final AiToolDefinition readingStatsToolDefinition = AiToolDefinition(
  id: 'reading_stats',
  displayNameBuilder: (L10n l10n) => l10n.aiToolReadingStatsName,
  descriptionBuilder: (L10n l10n) => l10n.aiToolReadingStatsDescription,
  build: (context) => ReadingStatsTool().tool,
);
