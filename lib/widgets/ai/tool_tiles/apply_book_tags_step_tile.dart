import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/utils/ai_reasoning_parser.dart';
import 'package:modu_reader/utils/color/hash_color.dart';
import 'package:modu_reader/utils/color/rgb.dart';
import 'package:modu_reader/widgets/ai/tool_tiles/tool_tile_base.dart';
import 'package:modu_reader/widgets/common/tag_chip.dart';

/// Read-only view of an `apply_book_tags` plan and the outcome of its
/// confirmation. The confirmation itself happens in the write confirmation
/// window while the agent waits; this tile never applies anything itself.
class ApplyBookTagsStepTile extends StatelessWidget {
  const ApplyBookTagsStepTile({super.key, required this.step});

  final ParsedToolStep step;

  @override
  Widget build(BuildContext context) {
    final statusColor = ToolTileBase.statusColorFor(step.status);
    return ToolTileBase(
      title: step.name,
      leadingIcon: Icons.label_important,
      statusColor: statusColor,
      initiallyExpanded: true,
      contentBuilder: (_) => _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final theme = Theme.of(context);
    final output = step.output;
    if (output == null || output.trim().isEmpty) {
      return Text(
        L10n.of(context).waitingForToolOutput,
        style: theme.textTheme.bodySmall,
      );
    }
    final Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(output);
      final error = ToolTileBase.errorMessageFrom(decoded);
      if (error != null) {
        return Text(
          L10n.of(context).failedToApplyPlan(error),
          style: theme.textTheme.bodySmall,
        );
      }
      final raw = decoded is Map ? decoded['data'] : null;
      if (raw is! Map) throw const FormatException('missing data');
      data = Map<String, dynamic>.from(raw);
    } catch (_) {
      final plain = ToolTileBase.plainOutputSummary(output);
      if (plain.isNotEmpty) {
        return Text(
          L10n.of(context).failedToApplyPlan(plain),
          style: theme.textTheme.bodySmall,
        );
      }
      return Text(
        L10n.of(context).unexpectedToolOutputFormat,
        style: theme.textTheme.bodySmall,
      );
    }
    final plan = data['plan'] is Map
        ? Map<String, dynamic>.from(data['plan'] as Map)
        : <String, dynamic>{};
    return TagPlanPreview(
        plan: plan,
        conflicts: (data['conflicts'] as List? ?? []).whereType<Map>().toList(),
        status: writePlanStatusText(context, data));
  }
}

class TagPlanPreview extends StatelessWidget {
  const TagPlanPreview(
      {super.key, required this.plan, required this.conflicts, this.status});
  final Map<String, dynamic> plan;
  final List<Map> conflicts;
  final String? status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = L10n.of(context);
    List<Map> items(String key) =>
        (plan[key] as List? ?? []).whereType<Map>().toList();
    final books = items('books');
    final merges = items('mergeTags');
    final updates = items('updateTags');
    final creates = items('createTags');
    String label(Map tag) =>
        [tag['name'], tag['rgb']].whereType<Object>().join('  ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (status != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(status!, style: theme.textTheme.labelMedium),
          ),
        if (conflicts.isNotEmpty) ...[
          Text(l.aiWriteConflicts, style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          for (final conflict in conflicts)
            Text(
              conflict['message']?.toString() ?? conflict.toString(),
              style: theme.textTheme.bodySmall,
            ),
          const SizedBox(height: 8),
        ],
        for (final merge in merges)
          Text(
              '${l.aiWriteMergeTags}  ${merge['sourceName'] ?? merge['sourceId']} → ${merge['targetName'] ?? merge['targetId']}'),
        for (final update in updates)
          Text(
              '${l.tagEditTitle}  ${update['oldName'] ?? update['id']} → ${label(update)}'),
        for (final create in creates)
          Text('${l.tagNewPlaceholder}  ${label(create)}'),
        for (final book in books)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    book['bookTitle']?.toString() ?? '',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  if (book['previousTags'] is List)
                    Text("${(book['previousTags'] as List).join(', ')} →"),
                  if ((book['finalTags'] as List? ?? []).isEmpty)
                    Text(l.tagsEmptyHint),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: (book['finalTags'] as List? ?? [])
                        .whereType<Map>()
                        .map((tag) {
                      final name = tag['name']?.toString() ?? '';
                      final rgb = parseRgb(tag['rgb']);
                      return TagChip(
                        label: name,
                        color:
                            rgb == null ? hashColor(name) : colorFromRgb(rgb),
                        dense: true,
                        selected: true,
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
        if (books.isEmpty &&
            merges.isEmpty &&
            updates.isEmpty &&
            creates.isEmpty &&
            conflicts.isEmpty)
          Text(l.planDetailsMissing, style: theme.textTheme.bodySmall),
      ],
    );
  }
}

/// Human-readable outcome of a write plan confirmation stored in a tool
/// `data` payload (`decision` / `applied` / `error`).
String? writePlanStatusText(BuildContext context, Map<String, dynamic> data) {
  final l = L10n.of(context);
  if (data['requiresConfirmation'] == true) return l.aiWriteWaiting;
  final error = data['error'];
  if (error != null && error.toString().trim().isNotEmpty) {
    return l.failedToApplyPlan('$error');
  }
  if (data['applied'] == true) return l.completed;
  return switch (data['decision']) {
    'rejected' => l.aiWriteRejected,
    'ignored' => l.aiWriteIgnored,
    'timeout' => l.aiWriteTimeout,
    'allowed' => l.aiWriteNotApplied,
    _ => null,
  };
}
