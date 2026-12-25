import 'package:modu_reader/utils/app_motion.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/book_note.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/widgets/book_notes/book_notes_list.dart';
import 'package:modu_reader/widgets/book_notes/bookmark_colors.dart';
import 'package:modu_reader/providers/bookmark.dart';
import 'package:modu_reader/utils/error_handler.dart';
import 'package:modu_reader/widgets/common/container/filled_container.dart';
import 'package:modu_reader/widgets/delete_confirm.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class BookmarkWidget extends ConsumerStatefulWidget {
  const BookmarkWidget({
    super.key,
    required this.book,
    required this.onNavigate,
  });

  final Book book;
  final ValueChanged<String> onNavigate;

  @override
  ConsumerState<BookmarkWidget> createState() => _BookmarkWidgetState();
}

class _BookmarkWidgetState extends ConsumerState<BookmarkWidget> {
  String query = '';
  String color = '';

  @override
  Widget build(BuildContext context) {
    final bookId = widget.book.id;

    final bookmarkList = ref.watch(BookmarkProvider(bookId));
    return bookmarkList.when(
      data: (bookmarks) {
        if (bookmarks.isEmpty) {
          return Center(
            child: Column(
              children: [
                Text(
                  L10n.of(context).noBookmarks,
                  style: Theme.of(context).textTheme.titleLarge!.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                SizedBox(height: 16.0),
                Text(L10n.of(context).noBookmarksTip),
              ],
            ),
          );
        }
        final results = bookmarks
            .where((b) =>
                (color.isEmpty || b.color == color) &&
                (query.isEmpty ||
                    [b.content, b.chapter, b.readerNote ?? '']
                        .any((value) => value.toLowerCase().contains(query))))
            .toList();
        return Column(children: [
          TextField(
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: ModuStrings.text(context, '搜索本书书签、备注或章节',
                  'Search bookmarks, notes or chapters'),
            ),
            onChanged: (value) =>
                setState(() => query = value.trim().toLowerCase()),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: BookmarkColors(
                filter: true,
                value: color,
                onChanged: (value) => setState(() => color = value)),
          ),
          Expanded(
              child: results.isEmpty
                  ? Center(
                      child: Text(ModuStrings.text(
                          context, '没有匹配的书签', 'No matching bookmarks')))
                  : ListView.builder(
                      itemCount: results.length,
                      itemBuilder: (context, index) {
                        final bookmark = results[index];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8.0),
                          child: BookmarkItem(
                            key: ValueKey(bookmark.id),
                            bookmark: bookmark,
                            onTap: widget.onNavigate,
                            onEdit: () => BookNotesList.editBookNote(
                                context, ref, widget.book, bookmark),
                            onDelete: (id) => ref
                                .read(bookmarkProvider(bookId).notifier)
                                .removeBookmark(id: id),
                          ),
                        );
                      },
                    )),
        ]);
      },
      error: (error, stackTrace) {
        return errorHandler(error, stack: stackTrace);
      },
      loading: () {
        return const Center(
          child: EinkStaticIndicator(child: CircularProgressIndicator()),
        );
      },
    );
  }
}

class BookmarkItem extends StatelessWidget {
  const BookmarkItem({
    super.key,
    required this.bookmark,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  final BookNote bookmark;
  final VoidCallback onEdit;
  final Function(String) onTap;
  final Function(int) onDelete;
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => onTap(bookmark.cfi),
      onLongPress: onEdit,
      child: FilledContainer(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (bookmark.color.isEmpty)
                Icon(Icons.bookmark_outline,
                    color: Theme.of(context).colorScheme.onSurfaceVariant)
              else
                Stack(children: [
                  Icon(Icons.bookmark,
                      color:
                          Color(int.parse('FF${bookmark.color}', radix: 16))),
                  Icon(Icons.bookmark_outline,
                      color: Theme.of(context).colorScheme.outline)
                ]),
              const SizedBox(width: 6),
              Expanded(
                  child: Text(bookmark.content,
                      style: const TextStyle(fontSize: 16))),
            ]),
            if (bookmark.readerNote?.trim().isNotEmpty == true)
              Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(bookmark.readerNote!)),
            const Divider(height: 2),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(bookmark.chapter,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          )),
                      if (bookmark.bookmarkPercentage case final percentage?)
                        Text('${(percentage * 100).toStringAsFixed(2)}%',
                            style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            )),
                    ],
                  ),
                ),
                IconButton(
                    tooltip: L10n.of(context).commonEdit,
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined)),
                DeleteConfirm(
                  delete: () {
                    onDelete(bookmark.id!);
                  },
                )
              ],
            ),
          ],
        ),
      ),
    );
  }
}
