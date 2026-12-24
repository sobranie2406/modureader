import 'package:intl/intl.dart';
import 'package:modu_reader/models/toc_item.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/page/book_player/epub_player.dart';
import 'package:modu_reader/providers/book_toc.dart';
import 'package:flutter/material.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

class BookToc extends ConsumerStatefulWidget {
  const BookToc({
    super.key,
    required this.epubPlayerKey,
    required this.hideAppBarAndBottomBar,
    required this.closeDrawer,
  });

  final GlobalKey<EpubPlayerState> epubPlayerKey;
  final Function hideAppBarAndBottomBar;
  final VoidCallback closeDrawer;

  @override
  ConsumerState<BookToc> createState() => _BookTocState();
}

class _BookTocState extends ConsumerState<BookToc> {
  late List<TocItem> tocItems;
  List<_VisibleTocEntry> _visibleItems = const [];
  final Set<String> _expandedItemKeys = {};
  final ItemScrollController _itemScrollController = ItemScrollController();
  final ItemPositionsListener _itemPositionsListener =
      ItemPositionsListener.create();
  String? _lastAutoScrolledHref;
  String? _pendingScrollKey;
  bool _pendingScrollAnimated = false;

  final _counts = <String, int?>{};
  final _number = NumberFormat.decimalPattern('en');
  bool _counting = false;

  @override
  void initState() {
    super.initState();
    _itemPositionsListener.itemPositions.addListener(_countVisible);
  }

  @override
  void dispose() {
    _itemPositionsListener.itemPositions.removeListener(_countVisible);
    super.dispose();
  }

  // Read one chapter at a time. Recheck visibility after each result so a
  // quick scroll doesn't queue every chapter between here and the destination.
  Future<void> _countVisible() async {
    if (_counting) return;
    _counting = true;
    try {
      while (mounted) {
        final player = widget.epubPlayerKey.currentState;
        if (player == null ||
            player.supportsDocumentImages ||
            player.isPdfDocument) {
          return;
        }
        final item = _itemPositionsListener.itemPositions.value
            .where((p) =>
                p.itemTrailingEdge > 0 &&
                p.itemLeadingEdge < 1 &&
                p.index >= 0 &&
                p.index < _visibleItems.length)
            .map((p) => _visibleItems[p.index].item)
            .where((item) =>
                item.subitems.isEmpty &&
                item.href.isNotEmpty &&
                !_counts.containsKey(item.href))
            .firstOrNull;
        if (item == null) break;
        final count = await player.chapterWordCount(item.href);
        if (!mounted || player != widget.epubPlayerKey.currentState) return;
        setState(() => _counts[item.href] = count);
      }
    } finally {
      _counting = false;
    }
  }

  String _chapterLabel(TocItem item) {
    final count = _counts[item.href];
    if (count == null || item.subitems.isNotEmpty) return item.label;
    final value = _number.format(count);
    final suffix = ModuStrings.format(context, '{count} 字', '{count} words',
        values: {'count': value});
    return '${item.label.trim()} · $suffix';
  }

  String _keyForItem(TocItem item) => '${item.id}_${item.href}';

  List<TocItem>? _findPath(List<TocItem> items, String href) {
    for (final item in items) {
      if (item.href == href) {
        return [item];
      }
      final nested = _findPath(item.subitems, href);
      if (nested != null) {
        return [item, ...nested];
      }
    }
    return null;
  }

  void _ensureItemVisible(TocItem item, {bool animated = false}) {
    if (!mounted) {
      return;
    }
    final path = _findPath(tocItems, item.href);
    if (path == null) {
      return;
    }

    final keysToExpand = <String>{};
    for (final ancestor in path) {
      if (ancestor.subitems.isNotEmpty) {
        final key = _keyForItem(ancestor);
        if (!_expandedItemKeys.contains(key)) {
          keysToExpand.add(key);
        }
      }
    }

    void scheduleScroll() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        final key = _keyForItem(item);
        if (!_itemScrollController.isAttached) {
          _pendingScrollKey = key;
          _pendingScrollAnimated = animated;
          return;
        }
        final index = _visibleItems.indexWhere((entry) => entry.key == key);
        if (index == -1) {
          _pendingScrollKey = key;
          _pendingScrollAnimated = animated;
          return;
        }
        _pendingScrollKey = null;
        _pendingScrollAnimated = false;
        if (AppMotion.disabled) {
          _itemScrollController.jumpTo(index: index);
          return;
        }
        final duration = animated
            ? const Duration(milliseconds: 250)
            : const Duration(milliseconds: 1);
        _itemScrollController.scrollTo(
          index: index,
          duration: duration,
          curve: Curves.easeInOut,
          alignment: 0.0,
        );
      });
    }

    if (keysToExpand.isNotEmpty) {
      setState(() {
        _expandedItemKeys.addAll(keysToExpand);
      });
    }
    scheduleScroll();
  }

  void _scrollToCurrent({bool animated = false}) {
    final currentHref = widget.epubPlayerKey.currentState?.chapterHref ?? '';
    if (currentHref.isEmpty) {
      return;
    }
    final path = _findPath(tocItems, currentHref);
    if (path == null || path.isEmpty) {
      return;
    }
    _ensureItemVisible(path.last, animated: animated);
  }

  void _toggleExpanded(TocItem item) {
    final key = _keyForItem(item);
    setState(() {
      if (_expandedItemKeys.contains(key)) {
        _expandedItemKeys.remove(key);
      } else {
        _expandedItemKeys.add(key);
      }
    });
  }

  void _pruneExpandedKeys(List<TocItem> items) {
    final validKeys = <String>{};

    void collect(List<TocItem> children) {
      for (final child in children) {
        final key = _keyForItem(child);
        validKeys.add(key);
        if (child.subitems.isNotEmpty) {
          collect(child.subitems);
        }
      }
    }

    collect(items);
    _expandedItemKeys.removeWhere((key) => !validKeys.contains(key));
  }

  List<_VisibleTocEntry> _buildVisibleItems(List<TocItem> items) {
    final entries = <_VisibleTocEntry>[];

    void visit(List<TocItem> nodes, int depth) {
      for (final node in nodes) {
        final key = _keyForItem(node);
        final isExpanded = _expandedItemKeys.contains(key);
        entries.add(
          _VisibleTocEntry(
            item: node,
            key: key,
            depth: depth,
            isExpanded: isExpanded,
          ),
        );
        if (node.subitems.isNotEmpty && isExpanded) {
          visit(node.subitems, depth + 1);
        }
      }
    }

    visit(items, 0);
    return entries;
  }

  void _fulfillPendingScrollIfPossible() {
    if (!mounted) {
      return;
    }
    final pendingKey = _pendingScrollKey;
    if (pendingKey == null) {
      return;
    }
    if (!_itemScrollController.isAttached) {
      return;
    }

    final index = _visibleItems.indexWhere((entry) => entry.key == pendingKey);
    if (index == -1) {
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      if (!_itemScrollController.isAttached) {
        return;
      }
      _pendingScrollKey = null;
      if (AppMotion.disabled) {
        _pendingScrollAnimated = false;
        _itemScrollController.jumpTo(index: index);
        return;
      }
      final duration = _pendingScrollAnimated
          ? const Duration(milliseconds: 250)
          : const Duration(milliseconds: 1);
      _pendingScrollAnimated = false;
      _itemScrollController.scrollTo(
        index: index,
        duration: duration,
        curve: Curves.easeInOut,
        alignment: 0.0,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    tocItems = ref.watch(bookTocProvider);
    _pruneExpandedKeys(tocItems);
    _visibleItems = _buildVisibleItems(tocItems);
    _fulfillPendingScrollIfPossible();
    final currentHref = widget.epubPlayerKey.currentState?.chapterHref ?? '';
    final currentPath = currentHref.isEmpty
        ? <TocItem>[]
        : (_findPath(tocItems, currentHref) ?? <TocItem>[]);

    if (currentHref.isNotEmpty &&
        currentHref != _lastAutoScrolledHref &&
        currentPath.isNotEmpty) {
      _lastAutoScrolledHref = currentHref;
      final target = currentPath.last;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        _ensureItemVisible(target);
      });
    }

    final selectedKeys = currentPath.map(_keyForItem).toSet();
    final currentState = widget.epubPlayerKey.currentState;
    final numbering = currentState?.isPdfDocument == true
        ? currentState!.pdfNumbering.value
        : null;
    final currentProgress = currentState == null
        ? ''
        : currentState.currentPdfPageLabel ??
            '${currentState.chapterCurrentPage} / ${currentState.chapterTotalPages}';

    var locatingButton = IconButton(
      icon: const Icon(Icons.my_location),
      onPressed: () {
        _scrollToCurrent(animated: true);
      },
    );

    return Column(children: [
      Align(alignment: Alignment.centerRight, child: locatingButton),
      Expanded(
        child: ScrollablePositionedList.builder(
          itemScrollController: _itemScrollController,
          itemPositionsListener: _itemPositionsListener,
          itemCount: _visibleItems.length,
          itemBuilder: (context, index) {
            final entry = _visibleItems[index];
            final tocItem = entry.item;
            final key = entry.key;
            final isSelected = selectedKeys.contains(key);
            final isCurrentLeaf =
                currentHref == tocItem.href && tocItem.subitems.isEmpty;

            return TocItemWidget(
              tocItem: tocItem,
              depth: entry.depth,
              label: tocItem.href.startsWith('pdf-page:') && numbering != null
                  ? ModuStrings.text(
                      context,
                      '第 ${numbering.labelAt(tocItem.startPage)} 页',
                      'Page ${numbering.labelAt(tocItem.startPage)}')
                  : _chapterLabel(tocItem),
              pageLabel: numbering?.hasLabels == true && tocItem.startPage > 0
                  ? numbering!.labelAt(tocItem.startPage)
                  : null,
              isExpanded: entry.isExpanded,
              isSelected: isSelected,
              showProgress: isCurrentLeaf,
              progressText: currentProgress,
              onToggle: tocItem.subitems.isEmpty
                  ? null
                  : () => _toggleExpanded(tocItem),
              onTap: () {
                if (tocItem.href.isEmpty) {
                  if (tocItem.subitems.isNotEmpty) _toggleExpanded(tocItem);
                  return;
                }
                widget.hideAppBarAndBottomBar(false);
                widget.epubPlayerKey.currentState!.goToHref(tocItem.href);
                widget.closeDrawer();
              },
            );
          },
        ),
      )
    ]);
  }
}

class TocItemWidget extends StatelessWidget {
  const TocItemWidget({
    super.key,
    required this.tocItem,
    this.label,
    this.pageLabel,
    required this.depth,
    required this.isExpanded,
    required this.isSelected,
    required this.showProgress,
    required this.progressText,
    required this.onToggle,
    required this.onTap,
  });

  final TocItem tocItem;
  final String? label, pageLabel;
  final int depth;
  final bool isExpanded;
  final bool isSelected;
  final bool showProgress;
  final String progressText;
  final VoidCallback? onToggle;
  final VoidCallback onTap;

  TextStyle _baseStyle(BuildContext context) => TextStyle(
        fontSize: 15,
        color: Theme.of(context).colorScheme.onSurface,
      );

  TextStyle _selectedStyle(BuildContext context) => TextStyle(
        fontSize: 16,
        color: Theme.of(context).colorScheme.primary,
        fontWeight: FontWeight.bold,
      );

  @override
  Widget build(BuildContext context) {
    final labelStyle =
        isSelected ? _selectedStyle(context) : _baseStyle(context);
    final percentageStyle =
        (isSelected ? _selectedStyle(context) : _baseStyle(context))
            .copyWith(fontSize: 14, fontWeight: FontWeight.w300);

    return Column(
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: showProgress ? 60 : 40),
          child: Padding(
            padding: EdgeInsets.only(left: depth == 0 ? 0 : depth * 40.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (tocItem.subitems.isNotEmpty)
                  IconButton(
                    padding: const EdgeInsets.all(0),
                    icon: Icon(
                      isExpanded ? Icons.expand_less : Icons.expand_more,
                      size: 32,
                    ),
                    onPressed: onToggle,
                  ),
                Expanded(
                  child: TextButton(
                    onPressed: onTap,
                    style: const ButtonStyle(
                      alignment: Alignment.centerLeft,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (label ?? tocItem.label).trim(),
                                style: labelStyle,
                              ),
                              if (showProgress)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10.0),
                                  child: Row(
                                    children: [
                                      const Icon(
                                          Icons.keyboard_arrow_right_rounded),
                                      const SizedBox(width: 10),
                                      Text(progressText),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Text(
                          pageLabel ?? tocItem.percentage,
                          style: percentageStyle,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Divider(
          indent: 10,
          endIndent: 20,
          thickness: 1,
          color: Colors.grey.withAlpha(110),
        ),
      ],
    );
  }
}

class _VisibleTocEntry {
  const _VisibleTocEntry({
    required this.item,
    required this.key,
    required this.depth,
    required this.isExpanded,
  });

  final TocItem item;
  final String key;
  final int depth;
  final bool isExpanded;
}
