import 'dart:async';

import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/service/ai/tools/ai_tool_registry.dart';
import 'package:modu_reader/service/ai/tools/input/current_time_input.dart';

import 'base_tool.dart';

class CurrentTimeTool
    extends RepositoryTool<CurrentTimeInput, Map<String, dynamic>> {
  CurrentTimeTool()
      : super(
          name: 'current_time',
          description:
              'Get the device\'s current local/UTC time and Unix timestamp.',
          inputJsonSchema: const {
            'type': 'object',
            'properties': {
              'includeTimezone': {
                'type': 'boolean',
                'description':
                    'Optional. Include timezone name/offset (default true).',
              },
            },
          },
          timeout: const Duration(seconds: 1),
        );

  @override
  CurrentTimeInput parseInput(Map<String, dynamic> json) {
    return CurrentTimeInput.fromJson(json);
  }

  @override
  Future<Map<String, dynamic>> run(CurrentTimeInput input) async {
    final now = DateTime.now();
    final utc = now.toUtc();
    final offset = now.timeZoneOffset;

    return {
      'localIso': now.toIso8601String(),
      'utcIso': utc.toIso8601String(),
      'timestampMs': now.millisecondsSinceEpoch,
      if (input.includeTimezone)
        'timezone': {
          'name': now.timeZoneName,
          'offsetMinutes': offset.inMinutes,
        },
    };
  }
}

final AiToolDefinition currentTimeToolDefinition = AiToolDefinition(
  id: 'current_time',
  displayNameBuilder: (L10n l10n) => l10n.aiToolCurrentTimeName,
  descriptionBuilder: (L10n l10n) => l10n.aiToolCurrentTimeDescription,
  build: (context) => CurrentTimeTool().tool,
);
