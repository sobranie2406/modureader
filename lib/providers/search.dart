import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:modu_reader/dao/search_repository.dart';
import 'package:modu_reader/models/search_note_group.dart';
import 'package:modu_reader/models/search_result_data.dart';
import 'package:modu_reader/providers/private_library.dart';

final searchRepositoryProvider = Provider<SearchRepository>((ref) {
  return const SearchRepository();
});

final searchQueryProvider = StateProvider.autoDispose<String>((ref) => '');

/// Default notes include bookmarks. The bookmark chip narrows the search
/// to just those rows, without changing per-book note searches.
class SearchScope {
  const SearchScope(
      {this.books = true,
      this.notes = true,
      this.settings = true,
      this.bookmarksOnly = false});

  final bool books;
  final bool notes;
  final bool settings;
  final bool bookmarksOnly;

  bool get isEmpty => !books && !notes && !settings;

  SearchScope copyWith({bool? books, bool? notes, bool? settings}) =>
      SearchScope(
        books: books ?? this.books,
        notes: notes ?? (this.notes && !bookmarksOnly),
        settings: settings ?? this.settings,
      );
}

final searchScopeProvider =
    StateProvider.autoDispose<SearchScope>((ref) => const SearchScope());

final searchResultProvider = FutureProvider.autoDispose
    .family<SearchResultData, int?>((ref, bookId) async {
  final trimmed = ref.watch(searchQueryProvider).trim();
  if (trimmed.isEmpty) return SearchResultData.empty;

  // Settings are local. Toggling that filter must not rerun the library query.
  final (books, notes, bookmarksOnly) = bookId == null
      ? ref.watch(searchScopeProvider
          .select((s) => (s.books, s.notes, s.bookmarksOnly)))
      : (false, true, false);
  if (!books && !notes) return SearchResultData.empty;

  ref.watch(privateLibraryRevisionProvider);
  final repository = ref.watch(searchRepositoryProvider);
  final result = await repository.search(
    trimmed,
    bookId: bookId,
    includeBooks: books,
    includeNotes: notes,
    bookmarksOnly: bookmarksOnly,
  );
  final noteGroups = result.noteGroups
      .map(
        (entry) => SearchNoteGroup(
          book: entry.book,
          notes: entry.notes,
        ),
      )
      .toList(growable: false);

  return SearchResultData(
    books: result.books,
    noteGroups: noteGroups,
  );
});
