import 'dart:convert';
import 'dart:ui' show Color;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:modu_reader/dao/book.dart';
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
      if (decoded is! Map) return null;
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
      if (name.isEmpty) return null;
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
      await _applyBookTagsPlan(proposal.plan);
    case 'bookshelf_organize':
      final plan = BookshelfOrganizePlan.fromJson(proposal.plan);
      await container.read(bookshelfOrganizeServiceProvider).applyPlan(plan);
    default:
      throw StateError('Unsupported write tool: ${proposal.toolName}');
  }
}

Future<void> _applyBookTagsPlan(Map<String, dynamic> plan) async {
  final tagRepo = TagRepository();

  for (final merge in (plan['mergeTags'] as List? ?? [])) {
    final sourceId = (merge['sourceId'] as num?)?.toInt();
    final targetId = (merge['targetId'] as num?)?.toInt();
    if (sourceId == null || targetId == null) continue;
    final source = await tagRepo.fetchTagById(sourceId);
    final target = await tagRepo.fetchTagById(targetId);
    if (source != null && target != null && source.id != target.id) {
      await tagRepo.mergeTags(source: source, target: target);
    }
  }

  for (final update in (plan['updateTags'] as List? ?? [])) {
    final id = (update['id'] as num?)?.toInt();
    if (id == null || id <= 0) continue;
    await tagRepo.updateTag(
      id: id,
      newName: update['name'] as String?,
      color: _colorFromPlan(update['rgb']),
    );
  }

  for (final create in (plan['createTags'] as List? ?? [])) {
    final name = (create['name'] ?? '').toString();
    if (name.isEmpty) continue;
    await tagRepo.ensureTag(name, color: _colorFromPlan(create['rgb']));
  }

  for (final change in (plan['bookChanges'] as List? ?? [])) {
    final bookId = (change['bookId'] as num?)?.toInt();
    if (bookId == null || bookId <= 0) continue;
    final book = await bookDao.selectBookById(bookId);
    final addNames = (change['add'] as List? ?? [])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty);
    final removeNames = (change['remove'] as List? ?? [])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty);

    for (final name in addNames) {
      final tag = await tagRepo.ensureTag(name);
      await bookTagDao.addRelation(bookId: book.id, tagId: tag.id);
    }
    for (final name in removeNames) {
      final tag = await tagRepo.fetchTagByName(name);
      if (tag != null) {
        await bookTagDao.removeRelation(bookId: book.id, tagId: tag.id);
      }
    }
  }
}

Color? _colorFromPlan(dynamic value) {
  final rgb = _parseRgb(value);
  if (rgb == null) return null;
  return colorFromRgb(rgb);
}

int? _parseRgb(dynamic value) {
  if (value == null) return null;
  if (value is num) return (value.toInt()) & 0x00FFFFFF;
  if (value is String) {
    var v = value.trim();
    if (v.startsWith('0x')) v = v.substring(2);
    if (v.startsWith('#')) v = v.substring(1);
    try {
      return int.parse(v, radix: 16) & 0x00FFFFFF;
    } catch (_) {
      return null;
    }
  }
  return null;
}
