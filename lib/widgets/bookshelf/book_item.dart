import 'package:modu_reader/providers/private_library.dart';
import 'package:modu_reader/service/private_library.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/enums/book_sync_status.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/providers/sync_status.dart';
import 'package:modu_reader/providers/bookshelf_pins.dart';
import 'package:modu_reader/service/book.dart';
import 'package:modu_reader/service/knowledge/book_knowledge_index_queue.dart';
import 'package:modu_reader/service/knowledge/book_knowledge_index_service.dart';
import 'package:modu_reader/widgets/bookshelf/book_bottom_sheet.dart';
import 'package:modu_reader/widgets/bookshelf/book_cover.dart';
import 'package:modu_reader/widgets/page_router/reader_cover_hero.dart';
import 'package:modu_reader/widgets/bookshelf/book_type_badges.dart';
import 'package:modu_reader/widgets/bookshelf/book_sync_status_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef BookSelectionChanged = void Function(Book book, bool selected);

const _listDragPreviewSize = Size(100, 150);

enum _DragChromePhase { idle, dragging, settling }

class BookItem extends ConsumerStatefulWidget {
  const BookItem({
    super.key,
    required this.book,
    this.listMode = false,
    this.selectionMode = false,
    this.selected = false,
    this.onSelectionChanged,
    this.dragBooks = const [],
  });

  final Book book;
  final bool listMode;
  final bool selectionMode;
  final bool selected;
  final BookSelectionChanged? onSelectionChanged;
  final List<Book> dragBooks;

  @override
  ConsumerState<BookItem> createState() => _BookItemState();
}

class _BookItemState extends ConsumerState<BookItem> {
  // Sync status/progress refreshes must not dispose the button that is awaiting
  // an open popup's result, otherwise Flutter silently drops onSelected.
  var menuKey = GlobalKey<PopupMenuButtonState<BookAction>>();
  final _coverKey = GlobalKey();
  OverlayEntry? _dragPreviewEntry;
  Offset _dragPreviewPosition = Offset.zero;
  Offset? _dragReturnTarget;
  bool _dragPreviewExiting = false;
  var _dragPhase = _DragChromePhase.idle;
  var _chromeRevealSerial = 0;
  Book get book => widget.book;
  bool get selectionMode => widget.selectionMode;
  bool get selected => widget.selected;
  BookSelectionChanged? get onSelectionChanged => widget.onSelectionChanged;

  @override
  void didUpdateWidget(covariant BookItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.book.id != widget.book.id) {
      // A genuinely different book must never inherit another book's popup.
      menuKey = GlobalKey<PopupMenuButtonState<BookAction>>();
    }
  }

  @override
  void dispose() {
    final entry = _dragPreviewEntry;
    _dragPreviewEntry = null;
    entry?.remove();
    entry?.dispose();
    super.dispose();
  }

  Offset _rememberDragAnchor(
      Draggable<Object> draggable, BuildContext context, Offset position) {
    final anchor = childDragAnchorStrategy(draggable, context, position);
    // The grid preview starts exactly where the real cover was laid out, instead
    // of moving its top-left corner under the finger. A list row has no cover to
    // line up with, so the fallback cover keeps the grab point under the finger.
    final grab = widget.listMode
        ? Offset(
            anchor.dx.clamp(0.0, _listDragPreviewSize.width).toDouble(),
            anchor.dy.clamp(0.0, _listDragPreviewSize.height).toDouble(),
          )
        : anchor;
    _dragPreviewPosition = position - grab;
    return anchor;
  }

  void _releaseDragPreview(OverlayEntry entry) {
    if (!identical(_dragPreviewEntry, entry)) return;
    _dragPreviewEntry = null;
    entry.remove();
    entry.dispose();
    if (!mounted) return;
    setState(() {
      if (_dragPhase == _DragChromePhase.settling) _chromeRevealSerial++;
      _dragPhase = _DragChromePhase.idle;
    });
  }

  /// Reintroduces shelf chrome only after the clean cover has landed. Before the
  /// first drag the shelf keeps its ordinary, static appearance.
  Widget _revealOnReturn(
    String slot,
    Widget child, {
    required double start,
    required double end,
    double scaleFrom = 1,
    double slide = 0,
  }) {
    if (_chromeRevealSerial == 0) return child;
    return _StaggeredReveal(
      key: ValueKey('shelf-reveal-$slot-$_chromeRevealSerial'),
      start: start,
      end: end,
      scaleFrom: scaleFrom,
      slide: slide,
      child: child,
    );
  }

  void _startDragPreview(List<Book> dragged) {
    final previous = _dragPreviewEntry;
    if (previous != null) {
      _dragPreviewEntry = null;
      previous.remove();
      previous.dispose();
    }
    final cover = _coverKey.currentContext?.findRenderObject();
    // List rows have no cover to measure; the collection folder and shelf use
    // the rendered cover, so its size follows every layout and preference.
    final size =
        cover is RenderBox && cover.hasSize ? cover.size : _listDragPreviewSize;
    // Only the clean cover travels. The shelf slot, including its overlays,
    // stays empty until the preview has landed again.
    setState(() {
      _dragPhase = _DragChromePhase.dragging;
    });
    _dragPreviewExiting = false;
    _dragReturnTarget = null;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _BookDragPreview(
        book: book,
        count: dragged.length,
        size: size,
        topLeft: _dragPreviewPosition,
        exiting: _dragPreviewExiting,
        returnTarget: _dragReturnTarget,
        onFinished: () => _releaseDragPreview(entry),
      ),
    );
    _dragPreviewEntry = entry;
    Overlay.of(context, rootOverlay: true).insert(entry);
  }

  void _finishDragPreview({required bool accepted}) {
    final entry = _dragPreviewEntry;
    if (entry == null || _dragPreviewExiting) return;
    // A quick release can precede the first frame of the overlay.
    if (!entry.mounted) {
      _releaseDragPreview(entry);
      return;
    }
    setState(() {
      _dragPhase = _DragChromePhase.settling;
    });
    _dragPreviewExiting = true;
    if (!accepted) {
      final cover = _coverKey.currentContext?.findRenderObject();
      if (cover is RenderBox && cover.attached && cover.hasSize) {
        _dragReturnTarget = cover.localToGlobal(Offset.zero);
      }
    }
    entry.markNeedsBuild();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(privateLibraryRevisionProvider);
    if (!PrivateLibrary.instance.isVisible(book)) {
      return const SizedBox.shrink();
    }
    final pinned = ref.watch(bookshelfPinsProvider).contains(bookPinKey(book));
    void toggleSelection() {
      onSelectionChanged?.call(book, !selected);
    }

    final bookSyncStatus =
        ref.watch(syncStatusProvider).whenOrNull(data: (data) {
              if (data.downloading.contains(book.id)) {
                return BookSyncStatusEnum.downloading;
              } else if (data.uploading.contains(book.id)) {
                return BookSyncStatusEnum.uploading;
              } else if (data.localOnly.contains(book.id)) {
                return BookSyncStatusEnum.localOnly;
              } else if (data.remoteOnly.contains(book.id)) {
                return BookSyncStatusEnum.remoteOnly;
              } else if (data.both.contains(book.id)) {
                return BookSyncStatusEnum.both;
              } else if (data.nonExistent.contains(book.id)) {
                return BookSyncStatusEnum.nonExistent;
              }
              return BookSyncStatusEnum.checking;
            }) ??
            BookSyncStatusEnum.checking;

    return AnimatedBuilder(
      animation: bookKnowledgeIndexQueue,
      builder: (context, _) {
        final queueItem = bookKnowledgeIndexQueue.itemFor(book.id);
        final item = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: selectionMode
              ? toggleSelection
              : () => pushToReadingPage(ref, context, book),
          onSecondaryTap: toggleSelection,
          child: widget.listMode
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Row(
                    children: [
                      if (selectionMode)
                        Checkbox(
                          value: selected,
                          onChanged: (_) => toggleSelection(),
                        ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Expanded(
                                child: Text(book.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium),
                              ),
                              if (pinned) const Icon(Icons.push_pin, size: 16),
                              if (Prefs().syncsBookFiles &&
                                  PrivateLibrary.instance.canSyncBook(book))
                                SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: BookSyncStatusIcon(
                                      syncStatus: bookSyncStatus),
                                ),
                            ]),
                            const SizedBox(height: 4),
                            Text(
                              [
                                if (book.author.trim().isNotEmpty) book.author,
                                '${(book.readingPercentage * 100).toStringAsFixed(0)}%',
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Flexible(child: BookTypeBadges(book: book)),
                                FutureBuilder<bool>(
                                  future: BookKnowledgeIndexService()
                                      .hasIndex(book),
                                  builder: (context, snapshot) {
                                    final indexed = snapshot.data == true ||
                                        queueItem?.status ==
                                            BookKnowledgeQueueStatus.completed;
                                    return indexed || queueItem != null
                                        ? Padding(
                                            padding:
                                                const EdgeInsets.only(left: 8),
                                            child: KnowledgeStatusBadge(
                                                indexed: indexed,
                                                item: queueItem),
                                          )
                                        : const SizedBox.shrink();
                                  },
                                ),
                              ],
                            ),
                            if (queueItem?.status.isActive == true)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: EinkStaticIndicator(
                                  child: LinearProgressIndicator(
                                      value: queueItem?.progress, minHeight: 2),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (selectionMode)
                        BookBottomSheet(
                          book: book,
                          menuOnly: true,
                          menuKey: menuKey,
                          child: const Padding(
                            padding: EdgeInsets.all(12),
                            child: Icon(Icons.more_vert),
                          ),
                        ),
                    ],
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Hero(
                        tag: book.coverFullPath,
                        transitionOnUserGestures: true,
                        createRectTween: readerCoverRectTween,
                        child: Container(
                          key: _coverKey,
                          decoration: BoxDecoration(
                            boxShadow: [
                              if (!Prefs().eInkMode)
                                BoxShadow(
                                  color: Colors.grey.withAlpha(100),
                                  spreadRadius: 5,
                                  blurRadius: 10,
                                  offset: const Offset(0, 2),
                                ),
                            ],
                          ),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              BookCover(book: book),
                              if (_dragPhase == _DragChromePhase.idle)
                                Positioned(
                                  left: 8,
                                  right: 40,
                                  bottom: 8,
                                  child: _revealOnReturn(
                                    'format',
                                    BookTypeBadges(book: book),
                                    start: 0,
                                    end: 0.58,
                                    scaleFrom: 0.88,
                                  ),
                                ),
                              FutureBuilder<bool>(
                                future:
                                    BookKnowledgeIndexService().hasIndex(book),
                                builder: (context, snapshot) {
                                  final indexed = snapshot.data == true ||
                                      queueItem?.status ==
                                          BookKnowledgeQueueStatus.completed;
                                  return Stack(
                                    children: [
                                      if (_dragPhase == _DragChromePhase.idle &&
                                          (indexed || queueItem != null))
                                        Positioned(
                                          left: 8,
                                          top: 8,
                                          child: _revealOnReturn(
                                            'knowledge',
                                            KnowledgeStatusBadge(
                                              indexed: indexed,
                                              item: queueItem,
                                            ),
                                            start: 0.04,
                                            end: 0.58,
                                            scaleFrom: 0.88,
                                          ),
                                        ),
                                      if (_dragPhase == _DragChromePhase.idle &&
                                          selectionMode)
                                        Positioned(
                                          right: 7,
                                          top: 7,
                                          child: _revealOnReturn(
                                            'selection',
                                            _SelectionIndicator(
                                              selected: selected,
                                            ),
                                            start: 0.16,
                                            end: 0.72,
                                            scaleFrom: 0.7,
                                          ),
                                        ),
                                      if (_dragPhase == _DragChromePhase.idle &&
                                          selectionMode)
                                        Positioned(
                                          right: 6,
                                          bottom: 6,
                                          child: _revealOnReturn(
                                            'menu',
                                            BookBottomSheet(
                                              book: book,
                                              menuOnly: true,
                                              menuKey: menuKey,
                                              child: DecoratedBox(
                                                decoration: BoxDecoration(
                                                  color: Colors.black
                                                      .withAlpha(150),
                                                  shape: BoxShape.circle,
                                                ),
                                                child: const Padding(
                                                  padding: EdgeInsets.all(5),
                                                  child: Icon(
                                                    Icons.more_vert,
                                                    color: Colors.white,
                                                    size: 18,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            start: 0.3,
                                            end: 0.88,
                                            scaleFrom: 0.7,
                                          ),
                                        ),
                                      if (_dragPhase == _DragChromePhase.idle &&
                                          queueItem?.status.isActive == true)
                                        Positioned(
                                          left: 0,
                                          right: 0,
                                          bottom: 0,
                                          child: _revealOnReturn(
                                            'progress',
                                            EinkStaticIndicator(
                                                child: LinearProgressIndicator(
                                              value: queueItem?.progress,
                                              minHeight: 4,
                                            )),
                                            start: 0.42,
                                            end: 1,
                                          ),
                                        ),
                                    ],
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 5),
                    SizedBox(
                      height: 55,
                      child: _dragPhase == _DragChromePhase.idle
                          ? _revealOnReturn(
                              'meta',
                              Column(
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          book.title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),
                                      if (Prefs().syncsBookFiles &&
                                          PrivateLibrary.instance
                                              .canSyncBook(book))
                                        SizedBox(
                                          height: 20,
                                          width: 20,
                                          child: BookSyncStatusIcon(
                                            syncStatus: bookSyncStatus,
                                          ),
                                        ),
                                      if (pinned)
                                        const Icon(Icons.push_pin, size: 16),
                                    ],
                                  ),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          book.author,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w300,
                                            fontSize: 9,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        '${(book.readingPercentage * 100).toStringAsFixed(0)}%',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w300,
                                          fontSize: 9,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              start: 0.08,
                              end: 0.66,
                              slide: 5,
                            )
                          : null,
                    ),
                  ],
                ),
        );
        if (onSelectionChanged == null) return item;
        final dragged = selected && widget.dragBooks.isNotEmpty
            ? List<Book>.unmodifiable(widget.dragBooks)
            : <Book>[book];
        final concealed = _dragPhase != _DragChromePhase.idle;
        // The source slot stays invisible while the preview travels and until it
        // has finished landing, so no faded overlays ghost behind the cover.
        Widget shelfItem = widget.listMode && !concealed
            ? _revealOnReturn(
                'list',
                item,
                start: 0,
                end: 0.7,
                slide: 4,
              )
            : item;
        final draggableChild = IgnorePointer(
          ignoring: concealed,
          child: Opacity(opacity: concealed ? 0 : 1, child: shelfItem),
        );
        return LongPressDraggable<List<Book>>(
          data: dragged,
          maxSimultaneousDrags: 1,
          rootOverlay: true,
          dragAnchorStrategy: _rememberDragAnchor,
          onDragStarted: () {
            _startDragPreview(dragged);
            if (!selected) onSelectionChanged?.call(book, true);
          },
          onDragUpdate: (details) {
            final entry = _dragPreviewEntry;
            if (entry == null || _dragPreviewExiting) return;
            _dragPreviewPosition += details.delta;
            entry.markNeedsBuild();
          },
          onDragEnd: (details) {
            _finishDragPreview(accepted: details.wasAccepted);
          },
          // The clean cover lives in a book-owned overlay entry so it can lift,
          // land, and only then let the shelf chrome animate back in.
          feedback: const SizedBox.shrink(),
          child: draggableChild,
        );
      },
    );
  }
}

class KnowledgeStatusBadge extends StatelessWidget {
  const KnowledgeStatusBadge(
      {super.key, required this.indexed, required this.item});

  final bool indexed;
  final BookKnowledgeQueueItem? item;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Prefs(),
      builder: (context, _) {
        final status = item?.status;
        if (!Prefs().showBookIndexBadge &&
            indexed &&
            (status == null ||
                status == BookKnowledgeQueueStatus.completed ||
                status == BookKnowledgeQueueStatus.cancelled)) {
          return const SizedBox.shrink();
        }
        String text(String zh, String en) => ModuStrings.text(context, zh, en);
        final indexedLabel =
            indexed ? text('已索引', 'Indexed') : text('未索引', 'Not indexed');
        final (label, color) = switch (status) {
          BookKnowledgeQueueStatus.queued => (
              text('排队中', 'Queued'),
              Colors.orange.shade700
            ),
          BookKnowledgeQueueStatus.extracting => (
              text('读取章节', 'Reading chapters'),
              Colors.blue.shade700
            ),
          BookKnowledgeQueueStatus.preparing => (
              text('整理章节', 'Preparing chapters'),
              Colors.blue.shade700
            ),
          BookKnowledgeQueueStatus.vectorizing => (
              '${text('向量化', 'Indexing')} ${((item?.progress ?? 0) * 100).round()}%',
              Colors.blue.shade700
            ),
          BookKnowledgeQueueStatus.cancelling => (
              text('正在取消', 'Cancelling'),
              Colors.orange.shade700
            ),
          BookKnowledgeQueueStatus.failed => (
              text('向量失败', 'Indexing failed'),
              Colors.red.shade700
            ),
          BookKnowledgeQueueStatus.cancelled => (
              indexedLabel,
              Colors.grey.shade700
            ),
          BookKnowledgeQueueStatus.completed || null => (
              indexedLabel,
              Colors.green.shade600
            ),
        };
        if (!indexed && status == null) return const SizedBox.shrink();

        return DecoratedBox(
          decoration: BoxDecoration(
            color: Prefs().eInkMode ? Colors.black : color,
            borderRadius: BorderRadius.circular(6),
            border: Prefs().eInkMode ? Border.all(color: Colors.black) : null,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            child: Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                height: 1.1,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        );
      });
}

class _SelectionIndicator extends StatelessWidget {
  const _SelectionIndicator({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: selected
            ? Theme.of(context).colorScheme.primary
            : Colors.black.withAlpha(110),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: SizedBox(
        width: 24,
        height: 24,
        child: selected
            ? const Icon(Icons.check, color: Colors.white, size: 17)
            : null,
      ),
    );
  }
}

/// Fades, lifts and slightly scales shelf chrome back in after the clean drag
/// cover has landed. [start] and [end] are fractions of one shared timeline,
/// which gives labels, selection mark and menu button a short stagger.
class _StaggeredReveal extends StatelessWidget {
  const _StaggeredReveal({
    super.key,
    required this.child,
    required this.start,
    required this.end,
    this.scaleFrom = 1,
    this.slide = 0,
  });

  final Widget child;
  final double start;
  final double end;
  final double scaleFrom;
  final double slide;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = AppMotion.disabled ||
        (MediaQuery.maybeOf(context)?.disableAnimations ?? false);
    if (reduceMotion) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 240),
      curve: Curves.linear,
      builder: (context, value, child) {
        final local = ((value - start) / (end - start)).clamp(0.0, 1.0);
        final eased = Curves.easeOutCubic.transform(local);
        Widget revealed = child!;
        if (scaleFrom != 1) {
          revealed = Transform.scale(
            scale: scaleFrom + (1 - scaleFrom) * eased,
            child: revealed,
          );
        }
        if (slide != 0) {
          revealed = Transform.translate(
            offset: Offset(0, slide * (1 - eased)),
            child: revealed,
          );
        }
        return Opacity(opacity: eased, child: revealed);
      },
      child: child,
    );
  }
}

/// The cover that follows the pointer. It lifts from the real cover's rect and
/// owns its exit so a cancelled drag can glide back into the shelf slot.
class _BookDragPreview extends StatefulWidget {
  const _BookDragPreview({
    required this.book,
    required this.count,
    required this.size,
    required this.topLeft,
    required this.exiting,
    required this.returnTarget,
    required this.onFinished,
  });

  final Book book;
  final int count;
  final Size size;
  final Offset topLeft;
  final bool exiting;
  final Offset? returnTarget;
  final VoidCallback onFinished;

  @override
  State<_BookDragPreview> createState() => _BookDragPreviewState();
}

class _BookDragPreviewState extends State<_BookDragPreview>
    with TickerProviderStateMixin {
  static const _liftDuration = Duration(milliseconds: 170);
  static const _settleDuration = Duration(milliseconds: 200);
  static const _dismissDuration = Duration(milliseconds: 140);
  static const _liftScale = 0.035;
  static const _liftElevation = 14.0;
  static const _previewKey = ValueKey('book-drag-preview');

  late final AnimationController _lift;
  late final AnimationController _exit;
  var _started = false;
  var _reduceMotion = false;
  var _liftAtExit = 0.0;
  var _exitFrom = Offset.zero;

  @override
  void initState() {
    super.initState();
    _lift = AnimationController(vsync: this);
    _exit = AnimationController(vsync: this);
    _exit.addStatusListener(_handleExitStatus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _reduceMotion = AppMotion.disabled ||
        (MediaQuery.maybeOf(context)?.disableAnimations ?? false);
    _lift.duration = _reduceMotion ? Duration.zero : _liftDuration;
    if (_reduceMotion) {
      _lift.value = 1;
    } else {
      _lift.forward();
    }
  }

  void _handleExitStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onFinished();
    });
  }

  @override
  void didUpdateWidget(covariant _BookDragPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.exiting && !oldWidget.exiting) {
      _lift.stop();
      _liftAtExit = Curves.easeOutCubic.transform(_lift.value);
      _exitFrom = widget.topLeft;
      _exit.duration = _reduceMotion
          ? Duration.zero
          : widget.returnTarget != null
              ? _settleDuration
              : _dismissDuration;
      _exit.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _exit.removeStatusListener(_handleExitStatus);
    _lift.dispose();
    _exit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_lift, _exit]),
      builder: (context, _) {
        final lift = widget.exiting
            ? _liftAtExit * (1 - Curves.easeInOutCubic.transform(_exit.value))
            : Curves.easeOutCubic.transform(_lift.value);
        final exitProgress = Curves.easeOutCubic.transform(_exit.value);
        final target = widget.returnTarget;
        var topLeft = widget.topLeft;
        if (widget.exiting && target != null) {
          topLeft = Offset.lerp(_exitFrom, target, exitProgress)!;
        }
        final dismissed = widget.exiting && target == null;
        final opacity =
            dismissed ? 1 - Curves.easeIn.transform(_exit.value) : 1.0;
        return Positioned(
          left: topLeft.dx,
          top: topLeft.dy,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: Opacity(
                opacity: opacity.clamp(0.0, 1.0),
                child: Transform.scale(
                  scale: 1 + _liftScale * lift,
                  child: Material(
                    color: Colors.transparent,
                    elevation: Prefs().eInkMode ? 0 : _liftElevation * lift,
                    borderRadius: BorderRadius.circular(8),
                    child: Badge(
                      isLabelVisible: widget.count > 1,
                      label: Text('${widget.count}'),
                      child: SizedBox(
                        key: _previewKey,
                        width: widget.size.width,
                        height: widget.size.height,
                        child: BookCover(book: widget.book),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
