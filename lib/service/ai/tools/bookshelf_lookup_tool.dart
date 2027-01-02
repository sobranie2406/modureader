import 'dart:async';

import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/service/ai/tools/ai_tool_registry.dart';
import 'package:modu_reader/service/ai/tools/input/bookshelf_lookup_input.dart';
import 'package:modu_reader/service/ai/tools/repository/books_repository.dart';

import 'base_tool.dart';

class BookshelfLookupTool
    extends RepositoryTool<BookshelfLookupInput, Map<String, dynamic>> {
  BookshelfLookupTool(this._repository)
      : super(
          name: 'bookshelf_lookup',
          description:
              'Find books on the local shelf by title, author, or group. Use before citing a book so you reference real items. Returns id, title, author, description, readingPercentage, lastReadPosition, groupId, and last-updated time.',
          inputJsonSchema: const {
            'type': 'object',
            'properties': {
              'query': {
                'type': 'string',
                'description':
                    'Optional. Matches titles or authors. Omit to list a whole group.',
              },
              'groupId': {
                'type': 'integer',
                'description': 'Optional. Bookshelf group ID (see groups_list).',
              },
              'includeDeleted': {
                'type': 'boolean',
                'description':
                    'Optional. Include deleted books (default false).',
              },
              'limit': {
                'type': 'integer',
                'description':
                    'Optional. Max books (1-50).',
              },
            },
          },
          timeout: const Duration(seconds: 3),
        );

  final BooksRepository _repository;

  @override
  BookshelfLookupInput parseInput(Map<String, dynamic> json) {
    return BookshelfLookupInput.fromJson(json);
  }

  @override
  Future<Map<String, dynamic>> run(BookshelfLookupInput input) async {
    final results = await _repository.searchBooks(
      keyword: input.query,
      groupId: input.groupId,
      includeDeleted: input.includeDeleted,
      limit: input.resolvedLimit(),
    );

    return {
      'query': input.query,
      'groupId': input.groupId,
      'includeDeleted': input.includeDeleted,
      'results': results.map((entry) => entry.toMap()).toList(),
    };
  }

  @override
  bool shouldLogError(Object error) {
    return error is! TimeoutException;
  }
}

final AiToolDefinition bookshelfLookupToolDefinition = AiToolDefinition(
  id: 'bookshelf_lookup',
  displayNameBuilder: (L10n l10n) => l10n.aiToolBookshelfLookupName,
  descriptionBuilder: (L10n l10n) => l10n.aiToolBookshelfLookupDescription,
  build: (context) => BookshelfLookupTool(context.booksRepository).tool,
);
