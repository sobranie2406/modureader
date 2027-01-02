import 'dart:async';

import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/service/ai/tools/ai_tool_registry.dart';
import 'package:modu_reader/service/ai/tools/input/bookshelf_organize_input.dart';
import 'package:modu_reader/service/ai/tools/repository/books_repository.dart';
import 'package:modu_reader/service/ai/tools/repository/groups_repository.dart';

import 'base_tool.dart';

class BookshelfOrganizeTool
    extends RepositoryTool<BookshelfOrganizeInput, Map<String, dynamic>> {
  BookshelfOrganizeTool(
    this._booksRepository,
    this._groupsRepository,
  ) : super(
          name: 'bookshelf_organize',
          description:
              'Draft a bookshelf re-organization plan without changing data; the user confirms it in the app. Resolve IDs with bookshelf_lookup and groups_list first.',
          inputJsonSchema: const {
            'type': 'object',
            'properties': {
              'groups': {
                'type': 'array',
                'description': 'Target groups with their final member books.',
                'minItems': 1,
                'items': {
                  'type': 'object',
                  'properties': {
                    'groupId': {
                      'type': 'integer',
                      'description':
                          'Existing group ID, or a member book ID when createNew is true. '
                          'For a new group the value must be one of its own bookIds. '
                          'To rename an existing group keep its real group ID and set createNew to false.',
                    },
                    'bookIds': {
                      'type': 'array',
                      'items': {'type': 'integer'},
                      'description':
                          'Final book IDs in this group. A book ID may appear in exactly one '
                          'group or in ungroupedBookIds, never in both.',
                      'minItems': 1,
                    },
                    'name': {
                      'type': 'string',
                      'description': 'Optional. Name for an existing group.',
                    },
                    'renameTo': {
                      'type': 'string',
                      'description': 'Optional. New name for an existing group.',
                    },
                    'createNew': {
                      'type': 'boolean',
                      'description':
                          'Optional. True to create a new group, false to keep or rename an '
                          'existing group. Omit only when the group already exists.',
                    },
                  },
                },
              },
              'ungroupedBookIds': {
                'type': 'array',
                'items': {'type': 'integer'},
                'description':
                    'Optional. Book IDs to move out of all groups. These IDs must not '
                    'appear in any group bookIds list.',
                'minItems': 1,
              },
              'cleanupGroupIds': {
                'type': 'array',
                'items': {'type': 'integer'},
                'description': 'Optional. Group IDs to delete after the move.',
                'minItems': 1,
              },
              'summary': {
                'type': 'string',
                'description': 'Optional. Short summary for the user.',
              },
            },
          },
          timeout: const Duration(seconds: 8),
        );

  final BooksRepository _booksRepository;
  final GroupsRepository _groupsRepository;

  @override
  BookshelfOrganizeInput parseInput(Map<String, dynamic> json) {
    return BookshelfOrganizeInput.fromJson(json);
  }

  @override
  Future<Map<String, dynamic>> run(BookshelfOrganizeInput input) async {
    if (input.isEmpty) {
      throw ArgumentError('No bookshelf changes were provided.');
    }

    final allBookIds = input.allBookIds().toList(growable: false);
    if (allBookIds.isEmpty) {
      throw ArgumentError('Book IDs cannot be empty.');
    }

    final uniqueBookIds = allBookIds.toSet();
    if (uniqueBookIds.length != allBookIds.length) {
      throw ArgumentError(
        'Each book ID must appear in only one target group or ungrouped list.',
      );
    }

    final bookMap = await _booksRepository.fetchByIds(uniqueBookIds);
    final missingBooks = uniqueBookIds.where((id) => !bookMap.containsKey(id));
    if (missingBooks.isNotEmpty) {
      throw ArgumentError('Unknown book IDs: ${missingBooks.join(', ')}');
    }

    final deletedBooks = bookMap.values.where((book) => book.isDeleted);
    if (deletedBooks.isNotEmpty) {
      final ids = deletedBooks.map((book) => book.id).join(', ');
      throw ArgumentError('Cannot organize deleted books (ids: $ids).');
    }

    final allGroupIds = {
      ...input.groups.map((group) => group.groupId),
      ...input.cleanupGroupIds,
    }..removeWhere((id) => id <= 0);
    final existingGroups = await _groupsRepository.fetchByIds(allGroupIds);

    final groupsPlan = <Map<String, dynamic>>[];
    final newGroupIds = <int>{};

    for (final group in input.groups) {
      final books = group.bookIds.map((id) => bookMap[id]!).toList();
      final existing = existingGroups[group.groupId];
      final createNew = group.createNew ?? existing == null;

      if (createNew && books.isEmpty) {
        throw ArgumentError(
          'New group ${group.groupId} must include at least one book.',
        );
      }

      if (createNew && !books.any((book) => book.id == group.groupId)) {
        throw ArgumentError(
          'For a new group, use a book ID from its members as groupId to stay consistent with the app.',
        );
      }

      if (!createNew && existing == null) {
        throw ArgumentError(
          'Group ${group.groupId} does not exist. Set createNew=true to create it.',
        );
      }

      if (createNew && newGroupIds.contains(group.groupId)) {
        throw ArgumentError('Duplicate new group identifier ${group.groupId}.');
      }
      if (createNew) {
        newGroupIds.add(group.groupId);
      }

      final targetName = group.renameTo ?? group.name ?? existing?.name;
      groupsPlan.add({
        'groupId': group.groupId,
        'createNew': createNew,
        'currentName': existing?.name,
        'proposedName': targetName,
        'books': books.map(_serializeBook).toList(),
      });
    }

    final ungrouped = input.ungroupedBookIds
        .map((id) => bookMap[id]!)
        .map(_serializeBook)
        .toList(growable: false);

    final cleanupGroupIds = input.cleanupGroupIds
        .where((id) => id > 0)
        .where((id) => !input.groups.any((group) => group.groupId == id))
        .toSet()
        .toList()
      ..sort();

    final generatedSummary = input.summary ??
        _buildSummary(
          groupsPlan,
          ungrouped,
        );

    return {
      'requiresConfirmation': true,
      'plan': {
        'summary': generatedSummary,
        'groups': groupsPlan,
        'ungroupedBooks': ungrouped,
        'cleanupGroupIds': cleanupGroupIds,
        'stats': {
          'groups': groupsPlan.length,
          'movedBooks': groupsPlan.fold<int>(
            0,
            (acc, group) => acc + (group['books'] as List).length,
          ),
          'ungroupedBooks': ungrouped.length,
        },
      },
    };
  }

  Map<String, dynamic> _serializeBook(Book book) {
    return {
      'bookId': book.id,
      'title': book.title,
      if (book.author.trim().isNotEmpty) 'author': book.author,
      'previousGroupId': book.groupId,
    };
  }

  String _buildSummary(
    List<Map<String, dynamic>> groups,
    List<Map<String, dynamic>> ungrouped,
  ) {
    final movedCount = groups.fold<int>(
      0,
      (sum, group) => sum + (group['books'] as List).length,
    );
    final groupCount = groups.length;
    final ungroupedCount = ungrouped.length;
    final parts = <String>[];

    if (movedCount > 0) {
      parts.add(
        '$movedCount book${movedCount == 1 ? '' : 's'} assigned to $groupCount group${groupCount == 1 ? '' : 's'}.',
      );
    }
    if (ungroupedCount > 0) {
      parts.add(
        '$ungroupedCount book${ungroupedCount == 1 ? '' : 's'} left ungrouped.',
      );
    }
    if (parts.isEmpty) {
      parts.add('No bookshelf changes detected.');
    }
    return parts.join(' ');
  }
}

final AiToolDefinition bookshelfOrganizeToolDefinition = AiToolDefinition(
  id: 'bookshelf_organize',
  displayNameBuilder: (L10n l10n) => l10n.aiToolBookshelfOrganizeName,
  descriptionBuilder: (L10n l10n) => l10n.aiToolBookshelfOrganizeDescription,
  build: (context) =>
      BookshelfOrganizeTool(context.booksRepository, context.groupsRepository)
          .tool,
);
