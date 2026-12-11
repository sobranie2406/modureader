import 'package:modu_reader/providers/private_library.dart';
import 'package:modu_reader/dao/search_repository.dart';
import 'package:modu_reader/models/search_note_group.dart';
import 'package:modu_reader/models/search_result_data.dart';
import 'package:modu_reader/utils/settings_search/settings_search_index.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final searchRepositoryProvider = Provider<SearchRepository>((ref) {
  return const SearchRepository();
});

final searchQueryProvider = StateProvider.autoDispose<String>((ref) => '');

/// Which sources the shelf search queries. All three default to on. Notes
/// always cover excerpts, comments and chapter names; "settings" searches the
/// in-app settings labels (e.g. 关联微信读书 via "微信" or "关联").
class SearchScope {
  const SearchScope({this.books = true, this.notes = true, this.settings = true});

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

/// Settings results are provided separately from [SearchResultData] so no
/// freezed code regeneration is required. The repository is still skipped
/// entirely when only settings are selected.
final settingsSearchResultProvider =
    Provider.autoDispose.family<List<SettingsSearchEntry>, String>((ref, query) {
  final scope = ref.watch(searchScopeProvider);
  if (!scope.settings) return const <SettingsSearchEntry>[];
  return searchSettings(query);
});

final searchResultProvider = FutureProvider.autoDispose
    .family<SearchResultData, int?>((ref, bookId) async {
  ref.watch(privateLibraryRevisionProvider);
  final query = ref.watch(searchQueryProvider);
  final repository = ref.watch(searchRepositoryProvider);
  final scope = ref.watch(searchScopeProvider);
  final trimmed = query.trim();

  if (trimmed.isEmpty) {
    return SearchResultData.empty;
  }

  // Searching inside one book only ever looks at its notes. The shelf scope
  // bar (including "settings") is hidden there, so force a notes-only scope.
  final effectiveScope = bookId != null
      ? const SearchScope(books: false, settings: false)
      : scope;
  if (effectiveScope.isEmpty ||
      (!effectiveScope.books && !effectiveScope.notes)) {
    return SearchResultData.empty;
  }

  final result = await repository.search(
    trimmed,
    bookId: bookId,
    includeBooks: effectiveScope.books,
    includeNotes: effectiveScope.notes,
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
