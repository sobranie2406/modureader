import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/ai/tools/models/bookshelf_organize_plan.dart';
import 'package:modu_reader/service/ai/write_confirmation.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'package:modu_reader/utils/color/hash_color.dart';
import 'package:modu_reader/utils/color/rgb.dart';
import 'package:modu_reader/widgets/common/tag_chip.dart';

/// Shows the write-confirmation window for [proposal].
///
/// Wide screens get a centered card (tap outside to ignore); narrow or short
/// screens get a draggable bottom sheet (swipe down to ignore). No answer
/// within [timeout] closes the window and returns a timeout outcome so the
/// agent can continue knowing nothing was applied.
Future<WriteConfirmationOutcome> showWriteConfirmationDialog(
  BuildContext context,
  WriteConfirmationProposal proposal, {
  Duration timeout = writeConfirmationTimeout,
  Future<void>? cancelled,
}) async {
  final size = MediaQuery.sizeOf(context);
  final useSheet = size.width < 480 || size.height < 480;
  final WriteConfirmationOutcome? result;
  if (useSheet) {
    result = await showModalBottomSheet<WriteConfirmationOutcome>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: size.height * 0.82),
            child: Material(
              color: theme.colorScheme.surfaceContainerHigh,
              shape: RoundedRectangleBorder(
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(20)),
                side: BorderSide(
                    color: theme.colorScheme.outlineVariant
                        .withValues(alpha: 0.9)),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 2),
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.onSurfaceVariant
                            .withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Flexible(
                    child: _WriteConfirmationContent(
                      proposal: proposal,
                      timeout: timeout,
                      cancelled: cancelled,
                      onOutcome: (outcome) =>
                          Navigator.of(sheetContext).pop(outcome),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  } else {
    result = await showGeneralDialog<WriteConfirmationOutcome>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black38,
      transitionDuration: AppMotion.duration(const Duration(milliseconds: 160)),
      pageBuilder: (dialogContext, _, __) {
        final theme = Theme.of(dialogContext);
        return SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 400,
                  maxHeight: size.height * 0.72,
                ),
                child: Material(
                  color: theme.colorScheme.surfaceContainerHigh,
                  elevation: 8,
                  shadowColor: Colors.black.withValues(alpha: 0.45),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(
                        color: theme.colorScheme.outlineVariant
                            .withValues(alpha: 0.9)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _WriteConfirmationContent(
                    proposal: proposal,
                    timeout: timeout,
                    cancelled: cancelled,
                    onOutcome: (outcome) =>
                        Navigator.of(dialogContext).pop(outcome),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    );
  }
  return result ??
      const WriteConfirmationOutcome(
        decision: WriteConfirmationDecision.ignored,
        applied: false,
        message:
            'The user dismissed the confirmation without deciding; nothing was applied.',
      );
}

class _WriteConfirmationContent extends StatefulWidget {
  const _WriteConfirmationContent({
    required this.proposal,
    required this.timeout,
    required this.cancelled,
    required this.onOutcome,
  });

  final WriteConfirmationProposal proposal;
  final Duration timeout;
  final Future<void>? cancelled;
  final ValueChanged<WriteConfirmationOutcome> onOutcome;

  @override
  State<_WriteConfirmationContent> createState() =>
      _WriteConfirmationContentState();
}

class _WriteConfirmationContentState extends State<_WriteConfirmationContent> {
  late int _remainingSeconds;
  Timer? _timer;
  bool _applying = false;
  bool _finished = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _remainingSeconds = widget.timeout.inSeconds;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _applying) return;
      setState(() {
        _remainingSeconds = _remainingSeconds > 0 ? _remainingSeconds - 1 : 0;
      });
      if (_remainingSeconds <= 0) {
        _finish(const WriteConfirmationOutcome(
          decision: WriteConfirmationDecision.timeout,
          applied: false,
          message:
              'Confirmation timed out after 60 seconds; nothing was applied.',
        ));
      }
    });
    widget.cancelled?.then((_) {
      if (!mounted) return;
      _finish(const WriteConfirmationOutcome(
        decision: WriteConfirmationDecision.ignored,
        applied: false,
        message: 'The request was cancelled; the write was not applied.',
      ));
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _finish(WriteConfirmationOutcome outcome) {
    if (_finished || !mounted) return;
    _finished = true;
    _timer?.cancel();
    widget.onOutcome(outcome);
  }

  void _deny() {
    _finish(const WriteConfirmationOutcome(
      decision: WriteConfirmationDecision.rejected,
      applied: false,
      message: 'The user rejected this write operation; nothing was applied.',
    ));
  }

  Future<void> _allow() async {
    if (_applying || _finished) return;
    setState(() {
      _applying = true;
      _error = null;
    });
    try {
      final container = ProviderScope.containerOf(context, listen: false);
      await applyWriteConfirmationProposal(widget.proposal, container: container);
      _finish(const WriteConfirmationOutcome(
        decision: WriteConfirmationDecision.allowed,
        applied: true,
        message: 'The write was applied.',
      ));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _applying = false;
        _error = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.edit_note,
                  size: 20, color: theme.colorScheme.onSurface),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _titleFor(context, widget.proposal.toolName),
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      ModuStrings.text(
                        context,
                        '允许后将写入书库，拒绝或忽略不会改动任何数据。',
                        'Allowing applies the changes to your library; rejecting or ignoring changes nothing.',
                      ),
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 12),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: _WritePlanDetails(proposal: widget.proposal),
          ),
        ),
        const Divider(height: 8),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                ModuStrings.format(
                  context,
                  '{seconds} 秒后自动忽略',
                  'Ignored automatically in {seconds}s',
                  values: {'seconds': '$_remainingSeconds'},
                ),
                key: const ValueKey('write-confirmation-countdown'),
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              if (_error != null) ...[
                const SizedBox(height: 6),
                Text(
                  ModuStrings.format(
                    context,
                    '写入失败：{error}',
                    'Failed to apply: {error}',
                    values: {'error': _error!},
                  ),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.error),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('write-confirmation-deny'),
                      onPressed: _applying ? null : _deny,
                      child: Text(ModuStrings.text(context, '拒绝', 'Deny')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('write-confirmation-allow'),
                      onPressed: _applying ? null : _allow,
                      child: _applying
                          ? const SizedBox(
                              height: 16,
                              width: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(ModuStrings.text(context, '允许', 'Allow')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _titleFor(BuildContext context, String toolName) {
    switch (toolName) {
      case 'apply_book_tags':
        return ModuStrings.text(
            context, '允许 Agent 修改标签？', 'Allow the agent to update tags?');
      case 'bookshelf_organize':
        return ModuStrings.text(context, '允许 Agent 整理书架？',
            'Allow the agent to reorganize the bookshelf?');
      default:
        return ModuStrings.text(
            context, '允许 Agent 执行写入？', 'Allow the agent to make changes?');
    }
  }
}

class _WritePlanDetails extends StatelessWidget {
  const _WritePlanDetails({required this.proposal});

  final WriteConfirmationProposal proposal;

  @override
  Widget build(BuildContext context) {
    if (proposal.toolName == 'apply_book_tags') {
      return _buildTagsPlan(context);
    }
    if (proposal.toolName == 'bookshelf_organize') {
      try {
        return _buildOrganizePlan(
            context, BookshelfOrganizePlan.fromJson(proposal.plan));
      } catch (_) {
        // Fall through to the raw JSON preview.
      }
    }
    return SelectableText(
      jsonEncode(proposal.plan),
      style: Theme.of(context).textTheme.bodySmall,
    );
  }

  Widget _buildTagsPlan(BuildContext context) {
    final theme = Theme.of(context);
    final books =
        (proposal.plan['books'] as List? ?? []).whereType<Map>().toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (proposal.conflicts.isNotEmpty) ...[
          Text(ModuStrings.text(context, '冲突', 'Conflicts'),
              style: theme.textTheme.titleSmall),
          for (final conflict in proposal.conflicts)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                conflict['message']?.toString() ?? conflict.toString(),
                style: theme.textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 8),
        ],
        if (books.isEmpty)
          Text(
            ModuStrings.text(
                context, '没有书籍标签变更。', 'No book tag changes.'),
            style: theme.textTheme.bodySmall,
          )
        else
          for (final book in books)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(book['bookTitle']?.toString() ?? '',
                      style: theme.textTheme.titleMedium),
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
                            color: rgb == null ? hashColor(name) : colorFromRgb(rgb),
                            dense: true,
                            selected: true,
                          );
                        })
                        .toList(),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  Widget _buildOrganizePlan(
      BuildContext context, BookshelfOrganizePlan plan) {
    final theme = Theme.of(context);
    final blocks = <Widget>[];
    if (plan.summary != null && plan.summary!.trim().isNotEmpty) {
      blocks.add(Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(plan.summary!, style: theme.textTheme.bodyMedium),
      ));
    }
    for (final group in plan.groups) {
      final title = group.proposedName ??
          group.currentName ??
          ModuStrings.format(context, '分组 {id}', 'Group {id}',
              values: {'id': '${group.groupId}'});
      blocks.add(Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.titleSmall),
            if (group.createNew)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: _chip(context, ModuStrings.text(context, '新建分组', 'New group')),
              ),
            if (group.willRename)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: _chip(
                  context,
                  ModuStrings.format(
                    context,
                    '重命名自 {name}',
                    'Renamed from {name}',
                    values: {
                      'name': group.currentName ?? '${group.groupId}',
                    },
                  ),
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
                  ModuStrings.text(
                      context, '此分组未分配书籍。', 'No books assigned to this group.'),
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ));
    }
    if (plan.ungroupedBooks.isNotEmpty) {
      blocks.add(Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(ModuStrings.text(context, '移出分组的书籍', 'Books moved out of groups'),
                style: theme.textTheme.titleSmall),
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
      ));
    }
    if (plan.cleanupGroupIds.isNotEmpty) {
      blocks.add(Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(ModuStrings.text(context, '将删除的分组', 'Groups to remove'),
                style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            for (final id in plan.cleanupGroupIds)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  ModuStrings.format(context, '分组 {id}', 'Group {id}',
                      values: {'id': '$id'}),
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ));
    }
    if (blocks.isEmpty) {
      blocks.add(Text(
        ModuStrings.text(context, '计划为空。', 'The plan is empty.'),
        style: theme.textTheme.bodySmall,
      ));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: blocks,
    );
  }

  Widget _chip(BuildContext context, String text) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: theme.colorScheme.secondaryContainer,
      ),
      child: Text(text, style: theme.textTheme.bodySmall),
    );
  }
}
