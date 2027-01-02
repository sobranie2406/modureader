import 'package:modu_reader/widgets/book_notes/bookmark_colors.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/providers/bookmark.dart';
import 'package:modu_reader/providers/search.dart';
import 'package:modu_reader/page/search/search_page.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'package:modu_reader/constants/note_annotations.dart';
import 'package:modu_reader/enums/hint_key.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/book_note.dart';
import 'package:modu_reader/dao/book_note.dart';
import 'package:modu_reader/models/book_notes_state.dart';
import 'package:modu_reader/page/reading_page.dart';
import 'package:modu_reader/providers/book_notes.dart';
import 'package:modu_reader/service/book.dart';
import 'package:modu_reader/service/ocr/document_reflow_store.dart';
import 'package:modu_reader/widgets/book_notes/book_note_tile.dart';
import 'package:modu_reader/widgets/book_share/excerpt_share_service.dart';
import 'package:modu_reader/widgets/delete_confirm.dart';
import 'package:modu_reader/widgets/hint/hint_banner.dart';
import 'package:modu_reader/widgets/tips/notes_tips.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:icons_plus/icons_plus.dart';
import 'package:sticky_headers/sticky_headers.dart';

class BookNotesList extends ConsumerWidget {
  const BookNotesList({
    super.key,
    required this.book,
    required this.reading,
    this.exportNotes,
  });

  final Book book;
  final bool reading;
  final void Function(BuildContext context, Book book, {List<BookNote>? notes})?
      exportNotes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notesAsync = ref.watch(bookNotesControllerProvider(book));
    return notesAsync.when(
      data: (state) => _buildContent(context, ref, state),
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(
            child: EinkStaticIndicator(child: CircularProgressIndicator())),
      ),
      error: (error, stack) => Padding(
        padding: const EdgeInsets.all(16),
        child: Text('Error: $error'),
      ),
    );
  }

  Widget _buildContent(
      BuildContext context, WidgetRef ref, BookNotesState state) {
    return Column(
      children: [
        StickyHeader(
          header: _header(context, ref, state),
          content: state.visibleNotes.isEmpty
              ? const Column(
                  children: [
                    Divider(),
                    NotesTips(),
                  ],
                )
              : Column(
                  children: [
                    HintBanner(
                      icon: const Icon(Icons.info_outline),
                      hintKey: HintKey.bookNotesOperations,
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Text(L10n.of(context).bookNotesOperationsHint),
                    ),
                    ...state.visibleNotes.map(
                      (bookNote) => _slidableNote(
                        context,
                        ref,
                        bookNote,
                        _bookNoteItem(context, ref, state, bookNote),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _header(BuildContext context, WidgetRef ref, BookNotesState state) {
    final notifier = ref.read(bookNotesControllerProvider(book).notifier);
    final buttonColor = Theme.of(context).colorScheme.primary;
    if (state.isSelecting) {
      final allSelected =
          state.selectedNoteIds.length == state.visibleNotes.length &&
              state.visibleNotes.isNotEmpty;
      return Row(
        children: [
          IconButton(
            onPressed: () {
              if (allSelected) {
                notifier.clearSelection();
              } else {
                notifier.selectAllVisible();
              }
            },
            icon: Icon(
              allSelected ? EvaIcons.checkmark_circle : Icons.circle_outlined,
              color: buttonColor,
            ),
          ),
          const Spacer(),
          DeleteConfirm(
            delete: () async {
              final notesToDelete = List<BookNote>.from(state.selectedNotes);
              await notifier.deleteNotes(notesToDelete);
              if (reading) {
                final player = epubPlayerKey.currentState;
                if (player != null) {
                  for (final note in notesToDelete) {
                    if (note.cfi.isNotEmpty) {
                      player.removeAnnotation(note.cfi,
                          bookmark: note.type == 'bookmark');
                    }
                  }
                }
              }
            },
            deleteIcon: Icon(EvaIcons.trash_2, color: buttonColor),
            confirmIcon: const Icon(EvaIcons.close_circle, color: Colors.red),
          ),
          if (!reading && exportNotes != null)
            IconButton(
              onPressed: () {
                final selected = notifier.notesForExport(selectedOnly: true);
                exportNotes!.call(context, book, notes: selected);
              },
              icon: Icon(Icons.ios_share, color: buttonColor),
            ),
        ],
      );
    }

    return Row(
      children: [
        IconButton(
          tooltip: Localizations.localeOf(context).languageCode == 'zh'
              ? '搜索本书笔记'
              : 'Search notes in this book',
          icon: const Icon(Icons.search),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => SearchPage(notesOnly: true, bookId: book.id))),
        ),
        const Spacer(),
        IconButton(
          onPressed: () => _showFilterSheet(context, ref),
          icon: Icon(
            state.showAllNotes ? EvaIcons.funnel_outline : EvaIcons.funnel,
          ),
        ),
      ],
    );
  }

  void _showFilterSheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      sheetAnimationStyle: AppMotion.style,
      context: context,
      builder: (context) {
        return Consumer(
          builder: (context, ref, _) {
            final asyncState = ref.watch(bookNotesControllerProvider(book));
            return asyncState.when(
              data: (state) => Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _sortButton(
                          context: context,
                          label: L10n.of(context).notesPageSortTime,
                          field: NotesSortField.createdTime,
                          current: state.viewSortMode,
                          onPressed: () => ref
                              .read(bookNotesControllerProvider(book).notifier)
                              .toggleViewSort(NotesSortField.createdTime),
                        ),
                        _sortButton(
                          context: context,
                          label: L10n.of(context).notesPageSortChapter,
                          field: NotesSortField.cfi,
                          current: state.viewSortMode,
                          onPressed: () => ref
                              .read(bookNotesControllerProvider(book).notifier)
                              .toggleViewSort(NotesSortField.cfi),
                        ),
                        const Spacer(),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => ref
                                .read(
                                  bookNotesControllerProvider(book).notifier,
                                )
                                .toggleShowBookmarks(),
                            icon: Icon(
                              state.showBookmarks
                                  ? EvaIcons.bookmark
                                  : EvaIcons.bookmark_outline,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            label: Text(L10n.of(context).noteListShowBookmark),
                          ),
                        ),
                      ],
                    ),
                    for (final type in notesType)
                      _filterRow(context, ref, state, type),
                    const Divider(),
                    Row(
                      children: [
                        ElevatedButton(
                          onPressed: () => ref
                              .read(bookNotesControllerProvider(book).notifier)
                              .resetFilters(),
                          child: Text(L10n.of(context).notesPageFilterReset),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor:
                                  Theme.of(context).colorScheme.primary,
                              foregroundColor:
                                  Theme.of(context).colorScheme.onPrimary,
                            ),
                            onPressed: Navigator.of(context).pop,
                            child: Text(L10n.of(context).notesPageViewAllNNotes(
                                state.visibleNotes.length)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              loading: () => const SizedBox(
                height: 160,
                child: Center(
                    child: EinkStaticIndicator(
                        child: CircularProgressIndicator())),
              ),
              error: (error, stack) => Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Error: $error'),
              ),
            );
          },
        );
      },
    );
  }

  Widget _sortButton({
    required BuildContext context,
    required String label,
    required NotesSortField field,
    required NotesSortMode current,
    required VoidCallback onPressed,
  }) {
    final isActive = current.field == field;

    final buttonChild = Row(
      children: [
        Text(label),
        if (isActive)
          Icon(
            current.direction == SortDirection.asc
                ? EvaIcons.arrow_up
                : EvaIcons.arrow_down,
          ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: isActive
          ? FilledButton(onPressed: onPressed, child: buttonChild)
          : OutlinedButton(onPressed: onPressed, child: buttonChild),
    );
  }

  Widget _filterRow(
    BuildContext context,
    WidgetRef ref,
    BookNotesState state,
    NoteTypeOption type,
  ) {
    final notifier = ref.read(bookNotesControllerProvider(book).notifier);

    Widget colorButton(String color) {
      final key = '${type.type}#$color';
      final selected = state.enabledTypeColors.contains(key);
      return IconButton(
        onPressed: () => notifier.toggleTypeColor(type.type, color),
        icon: Icon(
          selected ? EvaIcons.checkmark_circle_2 : Icons.circle,
          color: Color(int.parse('0x99$color')),
        ),
        iconSize: 35,
      );
    }

    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Row(
        children: [
          IconButton(
            onPressed: () => notifier.toggleTypeColors(type.type),
            icon: Icon(type.icon),
          ),
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.end,
              children: [for (final color in notesColors) colorButton(color)],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bookNoteItem(
    BuildContext context,
    WidgetRef ref,
    BookNotesState state,
    BookNote bookNote,
  ) {
    final notifier = ref.read(bookNotesControllerProvider(book).notifier);
    return BookNoteTile(
      note: bookNote,
      onViewOriginal: state.isSelecting
          ? null
          : () {
              final anchor = DocumentReflowAnchor.parse(bookNote.cfi);
              if (anchor == null) return;
              if (reading) {
                epubPlayerKey.currentState?.goToCfi(anchor.originalReference);
              } else {
                pushToReadingPage(ref, context, book,
                    cfi: anchor.originalReference);
              }
            },
      onTap: () {
        if (state.isSelecting) {
          notifier.toggleSelection(bookNote);
        } else {
          if (reading) {
            epubPlayerKey.currentState?.goToCfi(bookNote.cfi);
          } else {
            pushToReadingPage(ref, context, book, cfi: bookNote.cfi);
          }
        }
      },
      onLongPress: () {
        notifier.toggleSelection(bookNote);
      },
      trailing: state.isSelecting
          ? IconButton(
              onPressed: () => notifier.toggleSelection(bookNote),
              icon: Icon(
                state.selectedNoteIds.contains(bookNote.id)
                    ? EvaIcons.checkmark_circle
                    : Icons.circle_outlined,
                color: Theme.of(context).colorScheme.primary,
              ),
            )
          : null,
    );
  }

  Widget _slidableNote(
    BuildContext context,
    WidgetRef ref,
    BookNote bookNote,
    Widget child,
  ) {
    return Slidable(
      key: ValueKey(bookNote.id),
      startActionPane: _actionPane(context, ref, bookNote),
      endActionPane: _actionPane(context, ref, bookNote),
      child: child,
    );
  }

  ActionPane _actionPane(
      BuildContext context, WidgetRef ref, BookNote bookNote) {
    return ActionPane(
      motion: const StretchMotion(),
      children: [
        SlidableAction(
          onPressed: (context) {
            ExcerptShareService.showShareExcerpt(
              context: context,
              bookTitle: book.title,
              author: book.author,
              excerpt: bookNote.content,
              chapter: bookNote.chapter,
            );
          },
          icon: Icons.share,
          label: L10n.of(context).readingPageShareShare,
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        ),
        SlidableAction(
          onPressed: (context) => editBookNote(context, ref, book, bookNote),
          icon: Icons.edit,
          label: L10n.of(context).commonEdit,
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        ),
      ],
    );
  }

  static void bookmarkSaved(
      BuildContext context, WidgetRef ref, Book book, BookNote note,
      {required bool edit}) {
    ref.invalidate(bookNotesControllerProvider(book));
    ref.invalidate(searchResultProvider);
    void open() {
      if (context.mounted) editBookNote(context, ref, book, note);
    }

    final messenger = ScaffoldMessenger.of(context);
    messenger.removeCurrentSnackBar();
    if (edit) {
      open();
    } else {
      messenger.showSnackBar(SnackBar(
        content: Text(ModuStrings.text(context, '已添加书签', 'Bookmark added')),
        // SnackBar defaults to persist: true whenever it has an action, which
        // left this bar on screen until the user swiped it away. Dismiss it
        // automatically five seconds after it appears; tapping 编辑 still works.
        duration: const Duration(seconds: 5),
        persist: false,
        action:
            SnackBarAction(label: L10n.of(context).commonEdit, onPressed: open),
      ));
    }
  }

  static void editBookNote(
      BuildContext context, WidgetRef ref, Book book, BookNote bookNote) {
    final bookmark = bookNote.type == 'bookmark';
    String currentType = bookNote.type;
    String currentColor = bookNote.color;
    String? currentNote = bookNote.readerNote;
    String currentContent = bookNote.content;
    bool isEditingContent = false;

    final noteController = TextEditingController(text: currentNote);
    final contentController = TextEditingController(text: currentContent);

    showDialog(
      animationStyle: AppMotion.style,
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: bookmark ? Text(L10n.of(context).readingBookmark) : null,
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 8, bottom: 16),
                      child: isEditingContent
                          ? TextField(
                              controller: contentController,
                              decoration: InputDecoration(
                                border: const OutlineInputBorder(),
                                hintText:
                                    L10n.of(context).contextMenuAddNoteTips,
                              ),
                              maxLines: 3,
                            )
                          : GestureDetector(
                              onTap: () {
                                setState(() {
                                  isEditingContent = true;
                                });
                              },
                              child: Text(
                                bookNote.content,
                                maxLines: bookmark ? 3 : null,
                                overflow:
                                    bookmark ? TextOverflow.ellipsis : null,
                                style: const TextStyle(
                                  fontSize: 16,
                                ),
                              ),
                            ),
                    ),
                    if (bookmark)
                      BookmarkColors(
                          value: currentColor,
                          onChanged: (color) =>
                              setState(() => currentColor = color))
                    else
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            Row(
                              children: notesType.map((type) {
                                return IconButton(
                                  icon: Icon(
                                    type.icon,
                                    color: currentType == type.type
                                        ? Theme.of(context).colorScheme.primary
                                        : Colors.grey,
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      currentType = type.type;
                                    });
                                  },
                                );
                              }).toList(),
                            ),
                            Row(
                              children: notesColors.map((color) {
                                return IconButton(
                                  icon: Icon(
                                    currentColor == color
                                        ? EvaIcons.checkmark_circle_2
                                        : Icons.circle,
                                    color: Color(int.parse('0x99$color')),
                                    size: 30,
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      currentColor = color;
                                    });
                                  },
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: TextField(
                        controller: noteController,
                        autofocus: bookmark,
                        decoration: InputDecoration(
                          border: const OutlineInputBorder(),
                          hintText: L10n.of(context).contextMenuAddNoteTips,
                        ),
                        maxLines: 3,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(L10n.of(context).commonCancel),
                ),
                TextButton(
                  onPressed: () async {
                    final updatedNote = BookNote(
                      id: bookNote.id,
                      bookId: bookNote.bookId,
                      content: contentController.text.trim(),
                      cfi: bookNote.cfi,
                      chapter: bookNote.chapter,
                      type: currentType,
                      color: currentColor,
                      readerNote: noteController.text.trim(),
                      createTime: bookNote.createTime,
                      updateTime: DateTime.now(),
                    )..inheritVersion(bookNote);
                    try {
                      if (bookmark) {
                        await bookNoteDao.updateBookNoteById(updatedNote);
                        if (!context.mounted) return;
                        final container =
                            ProviderScope.containerOf(context, listen: false);
                        container.invalidate(bookmarkProvider(book.id));
                        container.invalidate(bookNotesControllerProvider(book));
                        container.invalidate(searchResultProvider);
                      } else {
                        await ref
                            .read(bookNotesControllerProvider(book).notifier)
                            .updateNote(updatedNote);
                      }
                      if (context.mounted) Navigator.of(context).pop();
                    } on NoteConflictException {
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text(NoteConflictException.message(
                              Localizations.localeOf(context).languageCode ==
                                  'zh'))));
                    }
                  },
                  child: Text(L10n.of(context).commonSave),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
