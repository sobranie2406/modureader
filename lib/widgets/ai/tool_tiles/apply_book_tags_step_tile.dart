import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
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
        ModuStrings.text(context, '等待工具输出', 'Waiting for tool output'),
        style: theme.textTheme.bodySmall,
      );
    }
    final Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(output);
      final error = ToolTileBase.errorMessageFrom(decoded);
      if (error != null) {
        return Text(
          ModuStrings.text(context, '打标签失败：', 'Tagging failed: ') + error,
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
          ModuStrings.text(context, '打标签失败：', 'Tagging failed: ') + plain,
          style: theme.textTheme.bodySmall,
        );
      }
      return Text(
        ModuStrings.text(context, '无法解析计划', 'Could not parse the plan'),
        style: theme.textTheme.bodySmall,
      );
    }
    final plan = data['plan'] is Map
        ? Map<String, dynamic>.from(data['plan'] as Map)
        : <String, dynamic>{};
    final books = (plan['books'] as List? ?? []).whereType<Map>().toList();
    final conflicts =
        (data['conflicts'] as List? ?? []).whereType<Map>().toList();
    final status = writePlanStatusText(context, data);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (status != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(status, style: theme.textTheme.labelMedium),
          ),
        if (conflicts.isNotEmpty) ...[
          Text(ModuStrings.text(context, '冲突', 'Conflicts'),
              style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          for (final conflict in conflicts)
            Text(
              conflict['message']?.toString() ?? conflict.toString(),
              style: theme.textTheme.bodySmall,
            ),
          const SizedBox(height: 8),
        ],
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
                            color: rgb == null
                                ? hashColor(name)
                                : colorFromRgb(rgb),
                            dense: true,
                            selected: true,
                          );
                        })
                        .toList(),
                  ),
                ],
              ),
            ),
          ),
        if (books.isEmpty && conflicts.isEmpty && status == null)
          Text(
            ModuStrings.text(
                context, '没有书籍标签变更。', 'No book tag changes.'),
            style: theme.textTheme.bodySmall,
          ),
      ],
    );
  }
}

/// Human-readable outcome of a write plan confirmation stored in a tool
/// `data` payload (`decision` / `applied` / `error`).
String? writePlanStatusText(BuildContext context, Map<String, dynamic> data) {
  if (data['requiresConfirmation'] == true) {
    return ModuStrings.text(context, '等待确认…', 'Waiting for confirmation…');
  }
  final error = data['error'];
  if (error != null && error.toString().trim().isNotEmpty) {
    return ModuStrings.format(
      context,
      '执行失败：{error}',
      'Failed: {error}',
      values: {'error': '$error'},
    );
  }
  if (data['applied'] == true) {
    return ModuStrings.text(context, '已应用', 'Applied');
  }
  switch (data['decision']) {
    case 'rejected':
      return ModuStrings.text(context, '已拒绝', 'Rejected');
    case 'ignored':
      return ModuStrings.text(context, '已忽略', 'Ignored');
    case 'timeout':
      return ModuStrings.text(context, '超时已忽略', 'Timed out and ignored');
    case 'allowed':
      return ModuStrings.text(context, '已允许但未应用', 'Allowed but not applied');
  }
  return null;
}
