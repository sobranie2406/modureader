import 'package:modu_reader/dao/book.dart';
import 'package:modu_reader/dao/book_note.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/book_note.dart';
import 'package:modu_reader/models/search_note_group.dart';
import 'package:modu_reader/models/search_result_data.dart';

class SearchRepository {
  const SearchRepository();

  /// Callers without a separate bookmark filter (e.g. plugins) keep the
  /// original behavior of including bookmarks only when notes are enabled.
  Future<SearchResultData> search(
    String keyword, {
    int? bookId,
    DateTime? from,
    DateTime? to,
    int? limit,
    bool includeBooks = true,
    bool includeNotes = true,
    bool? includeBookmarks,
  }) async {
    final query = keyword.trim();
    final bookmarks = includeBookmarks ?? includeNotes;
    if (query.isEmpty || (!includeBooks && !includeNotes && !bookmarks)) {
      return SearchResultData.empty;
    }

    final books =
        includeBooks ? await bookDao.searchBooks(query) : const <Book>[];
    if (!includeNotes && !bookmarks) {
      return SearchResultData(
          books: books, noteGroups: const <SearchNoteGroup>[]);
    }
    final notes = await bookNoteDao.searchBookNotesAdvanced(
      keyword: query,
      types: [
        if (includeNotes) ...BookNoteDao.textMarkTypes,
        if (bookmarks) 'bookmark',
      ],
      bookId: bookId,
      from: from,
      to: to,
      limit: limit,
    );

    if (notes.isEmpty) {
      return SearchResultData(
          books: books, noteGroups: const <SearchNoteGroup>[]);
    }

    final notesByBookId = <int, List<BookNote>>{};
    for (final note in notes) {
      notesByBookId.putIfAbsent(note.bookId, () => []).add(note);
    }

    final relatedBookIds = notesByBookId.keys.toList(growable: false);
    final relatedBooks =
        await bookDao.selectBooksByIds(relatedBookIds, visibleOnly: true);
    final relatedBookMap = {
      for (final book in relatedBooks) book.id: book,
    };

    final seenBookIds = <int>{};
    final noteGroups = <SearchNoteGroup>[];
    for (final note in notes) {
      final bookId = note.bookId;
      if (!seenBookIds.add(bookId)) {
        continue;
      }

      final book = relatedBookMap[bookId];
      if (book == null) {
        continue;
      }

      final groupNotes = List<BookNote>.from(notesByBookId[bookId] ?? const []);
      noteGroups.add(
        SearchNoteGroup(
          book: book,
          notes: groupNotes,
        ),
      );
    }

    return SearchResultData(books: books, noteGroups: noteGroups);
  }
}
