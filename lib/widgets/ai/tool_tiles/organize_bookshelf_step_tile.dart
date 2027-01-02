import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/providers/tb_groups.dart';
import 'package:modu_reader/service/ai/tools/models/bookshelf_organize_plan.dart';
import 'package:modu_reader/service/ai/tools/models/bookshelf_organize_plan_group.dart';
import 'package:modu_reader/utils/ai_reasoning_parser.dart';
import 'package:modu_reader/widgets/ai/tool_tiles/apply_book_tags_step_tile.dart'
    show writePlanStatusText;
import 'package:modu_reader/widgets/ai/tool_tiles/tool_tile_base.dart';

/// Read-only view of a `bookshelf_organize` plan and the outcome of its
/// confirmation. The confirmation happens in the write confirmation window
/// while the agent waits; this tile never applies anything itself.
class OrganizeBookshelfStepTile extends StatelessWidget {
  const OrganizeBookshelfStepTile({super.key, required this.step});

  final ParsedToolStep step;

  @override
  Widget build(BuildContext context) {
    final statusColor = ToolTileBase.statusColorFor(step.status);
    return ToolTileBase(
      title: step.name,
      leadingIcon: Icons.auto_awesome_mosaic,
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
    BookshelfOrganizePlan? plan;
    try {
      final decoded = jsonDecode(output);
      if (decoded is! Map) throw const FormatException('bad envelope');
      final error = ToolTileBase.errorMessageFrom(decoded);
      if (error != null) {
        return Text(
          L10n.of(context).failedToApplyPlan(error),
          style: theme.textTheme.bodySmall,
        );
      }
      final raw = decoded['data'];
      if (raw is! Map) throw const FormatException('missing data');
      data = Map<String, dynamic>.from(raw);
      final planJson = data['plan'];
      if (planJson is Map) {
        plan =
            BookshelfOrganizePlan.fromJson(Map<String, dynamic>.from(planJson));
      }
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
    if (plan == null) {
      return Text(
        L10n.of(context).noReorganizationPlanGenerated,
        style: theme.textTheme.bodySmall,
      );
    }

    return ShelfPlanPreview(
        plan: plan, status: writePlanStatusText(context, data));
  }
}

class ShelfPlanPreview extends ConsumerWidget {
  const ShelfPlanPreview({super.key, required this.plan, this.status});
  final BookshelfOrganizePlan plan;
  final String? status;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final groups = ref.watch(groupDaoProvider);
    final lookup = groups.maybeWhen(
      data: (items) => {for (final group in items) group.id: group.name},
      orElse: () => const <int, String>{},
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (status != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(status!, style: theme.textTheme.labelMedium),
          ),
        if (plan.summary != null && plan.summary!.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(plan.summary!, style: theme.textTheme.bodyMedium),
          ),
        for (final group in plan.groups)
          _buildGroupBlock(context, group, lookup, theme),
        if (plan.ungroupedBooks.isNotEmpty)
          _buildUngroupedBlock(context, plan, theme),
        if (plan.cleanupGroupIds.isNotEmpty)
          _buildCleanupSection(context, plan, lookup, theme),
      ],
    );
  }

  Widget _buildGroupBlock(
    BuildContext context,
    BookshelfOrganizePlanGroup group,
    Map<int, String> groupLookup,
    ThemeData theme,
  ) {
    final title =
        group.proposedName ?? group.currentName ?? groupLookup[group.groupId];
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title ?? L10n.of(context).groupWithId(group.groupId),
            style: theme.textTheme.titleSmall,
          ),
          if (group.createNew)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: _chip(
                theme,
                L10n.of(context).newGroup,
              ),
            ),
          if (group.willRename)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: _chip(
                theme,
                L10n.of(context)
                    .renameFrom(group.currentName ?? '${group.groupId}'),
              ),
            ),
          if (group.books.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final book in group.books)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '• ${book.title}${book.author != null ? ' — ${book.author}' : ''}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                L10n.of(context).noBooksAssignedInThisPlan,
                style: theme.textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }

  Widget _chip(ThemeData theme, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: theme.colorScheme.secondaryContainer,
      ),
      child: Text(text, style: theme.textTheme.bodySmall),
    );
  }

  Widget _buildUngroupedBlock(
    BuildContext context,
    BookshelfOrganizePlan plan,
    ThemeData theme,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            L10n.of(context).booksToUngroup,
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          for (final book in plan.ungroupedBooks)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '• ${book.title}${book.author != null ? ' — ${book.author}' : ''}',
                style: theme.textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCleanupSection(
    BuildContext context,
    BookshelfOrganizePlan plan,
    Map<int, String> lookup,
    ThemeData theme,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            L10n.of(context).groupsToRemove,
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          for (final id in plan.cleanupGroupIds)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '• ${lookup[id] ?? L10n.of(context).groupWithId(id)}',
                style: theme.textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }
}
