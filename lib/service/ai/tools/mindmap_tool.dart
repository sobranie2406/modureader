import 'dart:async';

import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/service/ai/tools/ai_tool_registry.dart';
import 'package:modu_reader/service/ai/tools/input/mindmap_input.dart';
import 'package:modu_reader/service/ai/tools/util/mindmap_outline_parser.dart';

import 'base_tool.dart';

class MindmapTool extends RepositoryTool<MindmapInput, Map<String, dynamic>> {
  MindmapTool()
      : _parser = MindmapOutlineParser(),
        super(
          name: 'mindmap_draw',
          description:
              'Parse an indented bullet outline into the JSON structure of a mind map.',
          inputJsonSchema: const {
            'type': 'object',
            'required': ['title', 'hierarchicalList'],
            'properties': {
              'title': {
                'type': 'string',
                'description': 'Required. Root label.',
              },
              'hierarchicalList': {
                'type': 'string',
                'description':
                    'Required. Markdown-like bullet list; indentation sets nesting.',
              },
            },
          },
          timeout: const Duration(seconds: 4),
        );

  final MindmapOutlineParser _parser;

  @override
  MindmapInput parseInput(Map<String, dynamic> json) {
    return MindmapInput.fromJson(json);
  }

  @override
  Future<Map<String, dynamic>> run(MindmapInput input) async {
    final result = _parser.parse(
      title: input.title,
      outline: input.hierarchicalList,
    );

    return Map<String, dynamic>.from(result.toJson());
  }
}

final AiToolDefinition mindmapToolDefinition = AiToolDefinition(
  id: 'mindmap_draw',
  displayNameBuilder: (L10n l10n) => l10n.aiToolMindmapName,
  descriptionBuilder: (L10n l10n) => l10n.aiToolMindmapDescription,
  build: (context) => MindmapTool().tool,
);
