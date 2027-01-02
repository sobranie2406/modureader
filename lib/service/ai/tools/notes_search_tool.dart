import 'dart:async';

import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/service/ai/tools/ai_tool_registry.dart';
import 'package:modu_reader/service/ai/tools/input/notes_search_input.dart';
import 'package:modu_reader/service/ai/tools/repository/notes_repository.dart';

import 'base_tool.dart';

class NotesSearchTool
    extends RepositoryTool<NotesSearchInput, Map<String, dynamic>> {
  NotesSearchTool(this._repository)
      : super(
          name: 'notes_search',
          description:
              'Search the user\'s notes, highlights, and bookmarks by keyword, book, or time range. Returns chapter context, type, content, reader notes, bookmark progress, and timestamps.',
          inputJsonSchema: const {
            'type': 'object',
            'properties': {
              'keyword': {
                'type': 'string',
                'description':
                    'Optional. Matches content, reader notes, or chapter titles.',
              },
              'bookId': {
                'type': 'integer',
                'description': 'Optional. Limit to one book ID.',
              },
              'from': {
                'type': 'string',
                'description':
                    'Optional. ISO-8601 lower bound on updated time.',
              },
              'to': {
                'type': 'string',
                'description':
                    'Optional. ISO-8601 upper bound on updated time.',
              },
              'limit': {
                'type': 'integer',
                'description': 'Optional. Maximum results (1-50).',
              },
            },
            // 'required': const <String>[],
          },
          timeout: const Duration(seconds: 4),
        );

  final NotesRepository _repository;

  @override
  NotesSearchInput parseInput(Map<String, dynamic> json) {
    return NotesSearchInput.fromJson(json);
  }

  @override
  Future<Map<String, dynamic>> run(NotesSearchInput input) async {
    final results = await _repository.searchNotes(
      keyword: input.keyword,
      bookId: input.bookId,
      from: input.from,
      to: input.to,
      limit: input.resolvedLimit(),
    );

    return {
      'keyword': input.keyword,
      'bookId': input.bookId,
      'from': input.from?.toIso8601String(),
      'to': input.to?.toIso8601String(),
      'results': results.map((entry) => entry.toMap()).toList(),
    };
  }

  @override
  bool shouldLogError(Object error) {
    return error is! TimeoutException;
  }
}

final AiToolDefinition notesSearchToolDefinition = AiToolDefinition(
  id: 'notes_search',
  displayNameBuilder: (L10n l10n) => l10n.aiToolNotesSearchName,
  descriptionBuilder: (L10n l10n) => l10n.aiToolNotesSearchDescription,
  build: (context) => NotesSearchTool(context.notesRepository).tool,
);
