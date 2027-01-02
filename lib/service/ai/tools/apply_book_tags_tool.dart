import 'package:modu_reader/dao/tag.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/tag.dart';
import 'package:modu_reader/service/ai/tools/base_tool.dart';
import 'package:modu_reader/service/ai/tools/input/apply_book_tags_input.dart';
import 'package:modu_reader/service/ai/tools/repository/books_repository.dart';
import 'package:modu_reader/service/ai/tools/repository/tag_repository.dart';
import 'package:modu_reader/service/ai/tools/ai_tool_registry.dart';
import 'package:modu_reader/utils/color/hash_color.dart';
import 'package:modu_reader/utils/color/rgb.dart';

const _applyBookTagsToolId = 'apply_book_tags';

final applyBookTagsToolDefinition = AiToolDefinition(
  id: _applyBookTagsToolId,
  displayNameBuilder: (L10n l10n) => l10n.aiToolApplyBookTagsName,
  descriptionBuilder: (L10n l10n) => l10n.aiToolApplyBookTagsDescription,
  build: (context) =>
      ApplyBookTagsTool(context.tagRepository, context.booksRepository).tool,
);

class ApplyBookTagsTool
    extends RepositoryTool<ApplyBookTagsInput, Map<String, dynamic>> {
  ApplyBookTagsTool(this._tagRepository, this._booksRepository)
      : super(
          name: _applyBookTagsToolId,
          description:
              'Plan tag changes: create or update tags and set each book\'s final tags. Returns a plan requiring user confirmation.',
          inputJsonSchema: const {
            'type': 'object',
            'properties': {
              'books': {
                'type': 'array',
                'description': 'Books whose final tag set should change.',
                'items': {
                  'type': 'object',
                  'required': ['bookId', 'bookTitle', 'tags'],
                  'properties': {
                    'bookId': {'type': 'integer'},
                    'bookTitle': {'type': 'string'},
                    'tags': {
                      'type': 'array',
                      'items': {'type': 'string'},
                      'description': 'Final tag names for this book.'
                    }
                  }
                }
              },
              'createTags': {
                'type': 'array',
                'description': 'Optional. New tags to create.',
                'items': {
                  'type': 'object',
                  'required': ['name'],
                  'properties': {
                    'name': {'type': 'string'},
                    'rgb': {
                      'type': 'integer',
                      'minimum': 0,
                      'maximum': 16777215,
                      'description': 'RGB as a 24-bit integer.',
                    }
                  }
                }
              },
              'updateTags': {
                'type': 'array',
                'description': 'Optional. Existing tags to rename or recolor.',
                'items': {
                  'type': 'object',
                  'required': ['id'],
                  'properties': {
                    'id': {'type': 'integer'},
                    'name': {'type': 'string'},
                    'rgb': {
                      'type': 'integer',
                      'minimum': 0,
                      'maximum': 16777215,
                      'description': 'RGB as a 24-bit integer.',
                    }
                  }
                }
              }
            }
          },
          timeout: const Duration(seconds: 12),
        );

  final TagRepository _tagRepository;
  final BooksRepository _booksRepository;

  @override
  ApplyBookTagsInput parseInput(Map<String, dynamic> json) {
    for (final book in json['books'] as List? ?? const []) {
      if (book['tags'] is! List) {
        throw const FormatException(
            'Each book requires an explicit tags list.');
      }
    }
    return ApplyBookTagsInput.fromJson(json);
  }

  @override
  Future<Map<String, dynamic>> run(ApplyBookTagsInput input) async {
    final conflicts = <Map<String, dynamic>>[];
    final createPlans = <String, Map<String, dynamic>>{};
    final updatePlans = <Map<String, dynamic>>[];
    final mergePlans = <Map<String, dynamic>>[];
    final booksOutput = <Map<String, dynamic>>[];

    final existingTags = await _tagRepository.fetchAllTags();
    final colors = {
      for (final t in existingTags)
        t.name.toLowerCase(): rgbString(t.color ?? hashColor(t.name)),
    };

    // Plan updates with merge
    for (final update in input.updateTags.where((u) => u.isValid)) {
      final existing = await _tagRepository.fetchTagById(update.id);
      if (existing == null) {
        conflicts.add({
          'type': 'missing_tag',
          'id': update.id,
          'message': 'Tag id ${update.id} not found'
        });
        continue;
      }
      Tag target = existing;
      if (update.name != null) {
        final collision = await _tagRepository.fetchTagByName(update.name!);
        if (collision != null && collision.id != existing.id) {
          mergePlans.add({
            'sourceId': existing.id,
            'sourceName': existing.name,
            'targetId': collision.id,
            'targetName': collision.name
          });
          colors.remove(existing.name.toLowerCase());
          target = collision;
        }
      }
      if (update.rgb == null &&
          (update.name == null || update.name == target.name)) {
        continue;
      }
      colors.remove(target.name.toLowerCase());
      final name = update.name ?? target.name;
      colors[name.toLowerCase()] =
          rgbString(update.rgb ?? target.color ?? hashColor(name));
      updatePlans.add({
        'oldName': target.name,
        'id': target.id,
        if (update.name != null) 'name': update.name,
        if (update.rgb != null) 'rgb': rgbString(update.rgb),
      });
    }

    // Plan createTags
    for (final create in input.createTags.where((c) => c.isValid)) {
      if (colors.containsKey(create.name.toLowerCase())) {
        throw ArgumentError(
            'Tag already exists: ${create.name}. Use updateTags.');
      }
      createPlans[create.name.toLowerCase()] = {
        'name': create.name,
        'rgb': rgbString(
          create.rgb ?? hashColor(create.name),
        ),
      };
    }

    final seen = <int>{};
    for (final bookReq in input.books.where((b) => b.isValid)) {
      if (!seen.add(bookReq.bookId)) {
        throw ArgumentError('Only one final tag list per book is allowed.');
      }
      final book = await _booksRepository.fetchByIds([bookReq.bookId]);
      final found = book[bookReq.bookId];
      if (found == null || found.isDeleted) {
        conflicts.add({
          'type': 'missing_book',
          'bookId': bookReq.bookId,
          'bookTitle': bookReq.bookTitle,
          'message': 'Book not found or deleted'
        });
        continue;
      }

      final desiredNames = bookReq.tags
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList();

      final currentTags = await bookTagDao.fetchTagsForBook(found.id);
      for (final name in desiredNames) {
        final key = name.toLowerCase();
        if (!colors.containsKey(key)) {
          createPlans.putIfAbsent(
              key,
              () => {
                    'name': name,
                    'rgb': rgbString(hashColor(name)),
                  });
        }
      }

      booksOutput.add({
        'bookId': found.id,
        'bookTitle': found.title,
        'previousTags': [for (final t in currentTags) t.name],
        'finalTags': desiredNames
            .map(
              (n) => {
                'name': n,
                'rgb': createPlans[n.toLowerCase()]?['rgb'] ??
                    colors[n.toLowerCase()],
              },
            )
            .toList(),
      });
    }

    return {
      'requiresConfirmation': true,
      'plan': {
        'books': booksOutput,
        'createTags': createPlans.values.toList(),
        'updateTags': updatePlans,
        'mergeTags': mergePlans,
      },
      'conflicts': conflicts,
    };
  }
}
