import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:modu_reader/dao/search_repository.dart';
import 'package:modu_reader/models/search_note_group.dart';
import 'package:modu_reader/models/search_result_data.dart';
import 'package:modu_reader/providers/private_library.dart';

final searchRepositoryProvider = Provider<SearchRepository>((ref) {
  return const SearchRepository();
});

final searchQueryProvider = StateProvider.autoDispose<String>((ref) => '');

/// Which sources the shelf search queries. All three default to on. Notes
/// always cover excerpts, comments and chapter names; "settings" searches the
/// in-app settings labels (e.g. 关联微信读书 via "微信" or "关联").
class SearchScope {
  const SearchScope(
      {this.books = true, this.notes = true, this.settings = true});

  final bool books;
  final bool notes;
  final bool settings;

  bool get isEmpty => !books && !notes && !settings;

  SearchScope copyWith({bool? books, bool? notes, bool? settings}) =>
      SearchScope(
        books: books ?? this.books,
        notes: notes ?? this.notes,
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
  final (books, notes) = bookId == null
      ? ref.watch(searchScopeProvider.select((s) => (s.books, s.notes)))
      : (false, true);
  if (!books && !notes) return SearchResultData.empty;

  ref.watch(privateLibraryRevisionProvider);
  final repository = ref.watch(searchRepositoryProvider);
  final result = await repository.search(
    trimmed,
    bookId: bookId,
    includeBooks: books,
    includeNotes: notes,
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
