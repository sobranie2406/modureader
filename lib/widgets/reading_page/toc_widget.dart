import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/page/book_player/epub_player.dart';
import 'package:modu_reader/widgets/reading_page/widgets/book_toc.dart';
import 'package:modu_reader/widgets/reading_page/widgets/bookmark.dart';
import 'package:flutter/material.dart';
import 'package:modu_reader/l10n/modu_strings.dart';

import 'pdf_pages.dart';
import 'reader_menu_group.dart';

class TocWidget extends StatefulWidget {
  const TocWidget({
    super.key,
    required this.epubPlayerKey,
    required this.hideAppBarAndBottomBar,
    required this.closeDrawer,
    this.isPdf = false,
  });

  final GlobalKey<EpubPlayerState> epubPlayerKey;
  final Function hideAppBarAndBottomBar;
  final VoidCallback closeDrawer;
  final bool isPdf;

  @override
  State<TocWidget> createState() => _TocWidgetState();
}

class _TocWidgetState extends State<TocWidget>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: widget.isPdf ? 3 : 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        TabBar(
          controller: _tabController,
          tabs: [
            if (widget.isPdf)
              Tab(text: ModuStrings.text(context, '缩略图', 'Pages')),
            Tab(text: L10n.of(context).readingContents),
            Tab(text: L10n.of(context).readingBookmark),
          ],
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: ReaderMenuGroup(
                margin: EdgeInsets.zero,
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    if (widget.isPdf)
                      if (widget.epubPlayerKey.currentState case final player?)
                        PdfPages(
                            player: player,
                            onNavigate: () {
                              widget.hideAppBarAndBottomBar(false);
                              widget.closeDrawer();
                            })
                      else
                        const SizedBox.shrink(),
                    buildBookToc(),
                    buildBookmarkList(),
                  ],
                )),
          ),
        ),
      ],
    );
  }

  Widget buildBookmarkList() {
    final player = widget.epubPlayerKey.currentState;
    if (player == null) return const SizedBox.shrink();
    return BookmarkWidget(
      book: player.book,
      onNavigate: (cfi) {
        player.goToCfi(cfi);
        widget.hideAppBarAndBottomBar(false);
        widget.closeDrawer();
      },
    );
  }

  BookToc buildBookToc() {
    return BookToc(
      epubPlayerKey: widget.epubPlayerKey,
      hideAppBarAndBottomBar: widget.hideAppBarAndBottomBar,
      closeDrawer: widget.closeDrawer,
    );
  }
}
