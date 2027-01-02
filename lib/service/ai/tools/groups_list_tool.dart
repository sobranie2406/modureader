import 'dart:async';

import 'package:modu_reader/dao/book.dart';
import 'package:modu_reader/dao/database.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/service/ai/tools/ai_tool_registry.dart';
import 'package:modu_reader/service/ai/tools/base_tool.dart';

class GroupsListTool extends RepositoryTool<JsonMap, Map<String, dynamic>> {
  GroupsListTool()
      : super(
          name: 'groups_list',
          description:
              'List bookshelf groups with id, name, parentId, and visible book count. '
              'Call this before bookshelf_organize to learn the real group IDs and names, '
              'because a book\'s groupId alone does not reveal the group name.',
          inputJsonSchema: const {
            'type': 'object',
            'properties': <String, dynamic>{},
          },
          timeout: const Duration(seconds: 4),
        );

  @override
  JsonMap parseInput(Map<String, dynamic> json) => json;

  @override
  Future<Map<String, dynamic>> run(JsonMap input) async {
    final db = await DBHelper().database;
    final rows = await db.rawQuery(
      'SELECT id, name, parent_id FROM tb_groups '
      'WHERE is_deleted = 0 AND id > 0 ORDER BY id ASC',
    );

    final books = await bookDao.selectNotDeleteBooks(visibleOnly: true);
    final counts = <int, int>{};
    for (final book in books) {
      counts[book.groupId] = (counts[book.groupId] ?? 0) + 1;
    }

    final groups = rows
        .map((row) {
          final id = (row['id'] as num?)?.toInt();
          if (id == null || id <= 0) return null;
          return {
            'id': id,
            'name': (row['name'] as String?) ?? '',
            'parentId': (row['parent_id'] as num?)?.toInt(),
            'bookCount': counts[id] ?? 0,
          };
        })
        .whereType<Map<String, dynamic>>()
        .toList(growable: false);

    return {
      'totalGroups': groups.length,
      'groups': groups,
    };
  }
}

final AiToolDefinition groupsListToolDefinition = AiToolDefinition(
  id: 'groups_list',
  displayNameBuilder: (L10n l10n) => l10n.aiToolGroupsListName,
  descriptionBuilder: (L10n l10n) => l10n.aiToolGroupsListDescription,
  build: (context) => GroupsListTool().tool,
);
