import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/service/ai/tools/models/bookshelf_organize_plan.dart';
import 'package:modu_reader/service/ai/write_confirmation.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'tool_tiles/apply_book_tags_step_tile.dart';
import 'tool_tiles/organize_bookshelf_step_tile.dart';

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
  final container = ProviderScope.containerOf(context, listen: false);
  final WriteConfirmationDecision? result;
  if (useSheet) {
    result = await showModalBottomSheet<WriteConfirmationDecision>(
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
    result = await showGeneralDialog<WriteConfirmationDecision>(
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
  // Finish the route before starting I/O. Dismissing the route cannot
  // override a write that the user has already authorized.
  if (result != WriteConfirmationDecision.allowed) {
    return WriteConfirmationOutcome(
      decision: result ?? WriteConfirmationDecision.ignored,
      applied: false,
      message: 'No changes made.',
    );
  }
  try {
    await applyWriteConfirmationProposal(proposal, container: container);
    return const WriteConfirmationOutcome(
        decision: WriteConfirmationDecision.allowed, applied: true);
  } catch (error) {
    return WriteConfirmationOutcome(
        decision: WriteConfirmationDecision.allowed,
        applied: false,
        error: error.toString());
  }
}

class _WriteConfirmationContent extends StatefulWidget {
  const _WriteConfirmationContent({
    required this.proposal,
    required this.timeout,
    required this.cancelled,
  });

  final WriteConfirmationProposal proposal;
  final Duration timeout;
  final Future<void>? cancelled;

  @override
  State<_WriteConfirmationContent> createState() =>
      _WriteConfirmationContentState();
}

class _WriteConfirmationContentState extends State<_WriteConfirmationContent> {
  late int _remainingSeconds;
  Timer? _timer;

  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _remainingSeconds = widget.timeout.inSeconds;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _finished) return;
      setState(() => _remainingSeconds--);
      if (_remainingSeconds <= 0) _finish(WriteConfirmationDecision.timeout);
    });
    widget.cancelled?.then((_) => _finish(WriteConfirmationDecision.ignored));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _finish(WriteConfirmationDecision decision) {
    if (_finished || !mounted) return;
    _finished = true;
    _timer?.cancel();
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    if (route.isCurrent) {
      Navigator.of(context).pop(decision);
    } else {
      Navigator.of(context).removeRoute(route, decision);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = L10n.of(context);
    final tags = widget.proposal.toolName == 'apply_book_tags';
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
                      tags ? l.aiWriteTags : l.aiWriteShelf,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l.aiWriteHint,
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
            child: tags
                ? TagPlanPreview(
                    plan: widget.proposal.plan,
                    conflicts: widget.proposal.conflicts)
                : ShelfPlanPreview(
                    plan: BookshelfOrganizePlan.fromJson(widget.proposal.plan)),
          ),
        ),
        const Divider(height: 8),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l.aiWriteCountdown(_remainingSeconds),
                key: const ValueKey('write-confirmation-countdown'),
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('write-confirmation-deny'),
                      onPressed: () =>
                          _finish(WriteConfirmationDecision.rejected),
                      child: Text(l.aiWriteDeny),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('write-confirmation-allow'),
                      onPressed: () =>
                          _finish(WriteConfirmationDecision.allowed),
                      child: Text(l.aiWriteAllow),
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
}
