import 'dart:convert';
import 'dart:ui' show Color;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:modu_reader/service/private_library.dart';
import 'package:sqflite/sqflite.dart';
import 'package:modu_reader/dao/tag.dart';
import 'package:modu_reader/service/ai/tools/models/bookshelf_organize_plan.dart';
import 'package:modu_reader/service/ai/tools/repository/tag_repository.dart';
import 'package:modu_reader/service/bookshelf/bookshelf_organize_service.dart';
import 'package:modu_reader/utils/color/rgb.dart';

/// How long the user has to answer a write confirmation before it is ignored.
const Duration writeConfirmationTimeout = Duration(seconds: 60);

enum WriteConfirmationDecision { allowed, rejected, ignored, timeout }

/// A write tool returned a plan that needs the user's approval before it is
/// applied. Parsed from the standard tool output envelope
/// `{"status":"ok","name":...,"data":{"requiresConfirmation":true,"plan":{...}}}`.
class WriteConfirmationProposal {
  const WriteConfirmationProposal({
    required this.toolName,
    required this.plan,
    this.conflicts = const [],
  });

  final String toolName;
  final Map<String, dynamic> plan;
  final List<Map<String, dynamic>> conflicts;

  static WriteConfirmationProposal? tryParse(String observation) {
    try {
      final decoded = jsonDecode(observation);
      if (decoded is! Map || decoded['status'] != 'ok') return null;
      final data = decoded['data'];
      if (data is! Map) return null;
      final requiresConfirmation = data['requiresConfirmation'] == true ||
          data['requires_confirmation'] == true;
      if (!requiresConfirmation) return null;
      final plan = data['plan'];
      if (plan is! Map) return null;
      final conflicts = (data['conflicts'] as List?)
              ?.whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList(growable: false) ??
          const <Map<String, dynamic>>[];
      final name = decoded['name']?.toString() ?? '';
      if (name != 'apply_book_tags' && name != 'bookshelf_organize') {
        return null;
      }
      return WriteConfirmationProposal(
        toolName: name,
        plan: Map<String, dynamic>.from(plan),
        conflicts: conflicts,
      );
    } catch (_) {
      return null;
    }
  }
}

class WriteConfirmationOutcome {
  const WriteConfirmationOutcome({
    required this.decision,
    required this.applied,
    this.message,
    this.error,
  });

  final WriteConfirmationDecision decision;
  final bool applied;
  final String? message;
  final String? error;

  Map<String, dynamic> toData() => {
        'decision': decision.name,
        'applied': applied,
        if (message != null) 'message': message,
        if (error != null) 'error': error,
      };
}

typedef ConfirmWriteHandler = Future<WriteConfirmationOutcome> Function(
  WriteConfirmationProposal proposal, {
  Future<void>? cancelled,
});

/// UI layer registers the handler that shows the confirmation window.
abstract final class WriteConfirmationRegistry {
  static ConfirmWriteHandler? handler;

  static void resetForTesting() => handler = null;
}

/// Applies an approved write plan. Only called after the user allowed it.
Future<void> applyWriteConfirmationProposal(
  WriteConfirmationProposal proposal, {
  required ProviderContainer container,
}) async {
  switch (proposal.toolName) {
    case 'apply_book_tags':
      await tagDao.transaction((txn) => _applyBookTagsPlan(proposal.plan, txn));
    case 'bookshelf_organize':
      final plan = BookshelfOrganizePlan.fromJson(proposal.plan);
      await container.read(bookshelfOrganizeServiceProvider).applyPlan(plan);
    default:
      throw StateError('Unsupported write tool: ${proposal.toolName}');
  }
}

Future<void> _applyBookTagsPlan(
    Map<String, dynamic> plan, Transaction txn) async {
  final repo = TagRepository(txn: txn);
  final links = repo.bookTagDao;
  final books = plan['books'] as List? ?? const [];
  // Verify the preview before the first write, including changes made while waiting.
  for (final book in books) {
    final id = book['bookId'] as int;
    final rows = await txn.query('tb_books',
        columns: ['title'],
        where:
            'id = ? AND is_deleted = 0 AND (${PrivateLibrary.instance.bookPredicate()})',
        whereArgs: [id]);
    final before = (book['previousTags'] as List).toSet();
    final current = await links.fetchTagsForBook(id);
    if (rows.isEmpty ||
        rows.single['title'] != book['bookTitle'] ||
        current.length != before.length ||
        current.any((tag) => !before.contains(tag.name))) {
      throw StateError('Book or tags changed. Generate a new plan.');
    }
  }
  for (final merge in plan['mergeTags'] as List? ?? const []) {
    final source = await repo.fetchTagById(merge['sourceId'] as int);
    final target = await repo.fetchTagById(merge['targetId'] as int);
    if (source == null ||
        target == null ||
        source.id == target.id ||
        source.name != merge['sourceName'] ||
        target.name != merge['targetName']) {
      throw StateError('Tags changed before merge.');
    }
    await repo.mergeTags(source: source, target: target);
  }
  for (final update in plan['updateTags'] as List? ?? const []) {
    final id = update['id'] as int;
    final name = update['name'] as String?;
    final existing = await repo.fetchTagById(id);
    final collision = name == null ? null : await repo.fetchTagByName(name);
    if (existing == null ||
        existing.name != update['oldName'] ||
        (collision != null && collision.id != id)) {
      throw StateError('Tags changed before update.');
    }
    await repo.updateTag(
        id: id, newName: name, color: _colorFromPlan(update['rgb']));
  }
  for (final create in plan['createTags'] as List? ?? const []) {
    final name = create['name'] as String;
    if (await repo.fetchTagByName(name) != null) {
      throw StateError('Tag already exists: $name');
    }
    await repo.ensureTag(name, color: _colorFromPlan(create['rgb']));
  }
  // Use the same final list as the preview, after any global renames/merges.
  for (final book in books) {
    final id = book['bookId'] as int;
    final desired = <int>{};
    for (final item in book['finalTags'] as List) {
      final tag = await repo.fetchTagByName(item['name'] as String);
      if (tag == null) throw StateError('Missing tag in plan.');
      desired.add(tag.id);
    }
    final current = (await links.fetchTagIdsForBook(id)).toSet();
    for (final tagId in desired.difference(current)) {
      await links.addRelation(bookId: id, tagId: tagId);
    }
    for (final tagId in current.difference(desired)) {
      await links.removeRelation(bookId: id, tagId: tagId);
    }
  }
}

Color? _colorFromPlan(dynamic value) {
  final rgb = parseRgb(value);
  return rgb == null ? null : colorFromRgb(rgb);
}
