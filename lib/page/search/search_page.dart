import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/search_note_group.dart';
import 'package:modu_reader/providers/search.dart';
import 'package:modu_reader/service/book.dart';
import 'package:modu_reader/service/ocr/document_reflow_store.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'package:modu_reader/utils/error_handler.dart';
import 'package:modu_reader/utils/settings_search/settings_search_index.dart';
import 'package:modu_reader/widgets/book_notes/book_note_tile.dart';
import 'package:modu_reader/widgets/bookshelf/book_item.dart';
import 'package:modu_reader/widgets/common/container/filled_container.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.notesOnly = false, this.bookId});

  static String shelfHint(BuildContext context) =>
      _searchHint(context, const SearchScope(), true);

  final bool notesOnly;
  final int? bookId;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
    _focusNode = FocusNode();
    _controller.addListener(() {
      setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(searchQueryProvider.notifier).state = '';
      // Shelf search starts with all four sources; note searches skip books
      // and settings, so the scope bar is not shown in that mode.
      final shelf = !widget.notesOnly && widget.bookId == null;
      ref.read(searchScopeProvider.notifier).state = SearchScope(
        books: shelf,
        notes: true,
        settings: shelf,
      );
      FocusScope.of(context).requestFocus(_focusNode);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      ref.read(searchQueryProvider.notifier).state = value;
    });
  }

  void _clearQuery() {
    _debounce?.cancel();
    _controller.clear();
    ref.read(searchQueryProvider.notifier).state = '';
  }

  @override
  Widget build(BuildContext context) {
    final query = ref.watch(searchQueryProvider);
    final asyncResult = ref.watch(searchResultProvider(widget.bookId));
    final scope = ref.watch(searchScopeProvider);
    // In-book search is always notes-only, so the shelf scope bar is hidden.
    final showScopeBar = !widget.notesOnly && widget.bookId == null;
    final hintText = _searchHint(context, scope, showScopeBar);

    var appBar = AppBar(
      forceMaterialTransparency: true,
      titleSpacing: 0,
      title: Padding(
        padding: const EdgeInsets.only(right: 8.0),
        child: TextField(
          controller: _controller,
          focusNode: _focusNode,
          decoration: InputDecoration(
            hintText: hintText,
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _controller.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: _clearQuery,
                  ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(32)),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          ),
          textInputAction: TextInputAction.search,
          onChanged: _onQueryChanged,
          onSubmitted: (value) {
            _debounce?.cancel();
            ref.read(searchQueryProvider.notifier).state = value;
          },
        ),
      ),
      bottom: showScopeBar
          ? PreferredSize(
              preferredSize: const Size.fromHeight(52),
              child: _SearchScopeBar(
                scope: scope,
                onChanged: (update) =>
                    ref.read(searchScopeProvider.notifier).update(update),
              ),
            )
          : null,
    );

    Widget results() {
      if (showScopeBar && scope.isEmpty) {
        return Center(
          child: Text(
            ModuStrings.text(
                context, '请至少选择一个搜索范围', 'Select at least one search scope'),
            key: const ValueKey('search-scope-empty'),
            textAlign: TextAlign.center,
          ),
        );
      }
      if (query.trim().isEmpty) {
        return Center(
          child: Text(
            L10n.of(context).startTypingToSearch,
          ),
        );
      }
      final showSettings = showScopeBar && scope.settings;
      final locale = Localizations.localeOf(context);
      final l10n = L10n.of(context);
      final entries = showSettings
          ? searchSettings(query,
              locale: locale,
              l10n: l10n,
              developer: Prefs().developerOptionsEnabled)
          : const <SettingsSearchEntry>[];

      return ListView.builder(
        key: ValueKey((query, scope)),
        padding: const EdgeInsets.all(16),
        itemCount: entries.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 24,
              children: [
                if (!showScopeBar ||
                    scope.books ||
                    scope.notes ||
                    scope.bookmarks)
                  asyncResult.when(
                    data: (result) => Column(spacing: 24, children: [
                      if (showScopeBar && scope.books)
                        _SearchResult(
                            id: 'books',
                            title: l10n.books,
                            empty: result.books.isEmpty,
                            child: _SearchBookResult(books: result.books)),
                      if (!showScopeBar || scope.notes)
                        _annotationSection(l10n, result.noteGroups,
                            split: showScopeBar && scope.bookmarks,
                            bookmarks: false),
                      if (showScopeBar && scope.bookmarks)
                        _annotationSection(l10n, result.noteGroups,
                            split: scope.notes, bookmarks: true),
                    ]),
                    loading: () => const Center(
                        child: EinkStaticIndicator(
                            child: CircularProgressIndicator())),
                    error: (error, stack) => showSettings
                        ? Center(child: Text(l10n.commonFailed))
                        : errorHandler(error),
                  ),
                if (showSettings) ...[
                  Text(l10n.navBarSettings,
                      key: const ValueKey('search-section-settings'),
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.bold)),
                  if (entries.isEmpty) Center(child: Text(l10n.nothingHere)),
                ],
              ],
            );
          }
          final entry = entries[index - 1];
          return ListTile(
            key: ValueKey('settings-result-${entry.id}'),
            leading: const Icon(Icons.settings_outlined),
            title: Text(entry.label(locale, l10n)),
            subtitle: entry.isCategory ? null : Text(entry.path(locale, l10n)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              settingsJumpNotifier.value = entry;
              final navigator = Navigator.of(context);
              if (navigator.canPop()) navigator.pop();
            },
          );
        },
      );
    }

    return Scaffold(appBar: appBar, body: results());
  }
}

class _SearchResult extends ConsumerWidget {
  const _SearchResult({
    required this.id,
    required this.title,
    required this.child,
    required this.empty,
  });

  /// Stable section id for tests and semantics; the label is localized.
  final String id;
  final String title;
  final Widget child;
  final bool empty;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          key: ValueKey('search-section-$id'),
          style: Theme.of(context)
              .textTheme
              .titleLarge!
              .copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        FilledContainer(
          width: double.infinity,
          padding: const EdgeInsets.all(12.0),
          child: empty
              ? Center(
                  child: Text(
                    L10n.of(context).nothingHere,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                )
              : child,
        ),
      ],
    );
  }
}

class _SearchBookResult extends ConsumerWidget {
  const _SearchBookResult({required this.books});

  final List<Book> books;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isMany = books.length > 6;
    final manyFactor = isMany ? 2 : 1;

    final coverWidth = Prefs().bookCoverWidth / 1.5;
    final tileHeight = coverWidth * 2.1 + 55;
    final booksSectionHeight = tileHeight * manyFactor + 32;

    return SizedBox(
      height: booksSectionHeight,
      child: GridView.builder(
        scrollDirection: Axis.horizontal,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: manyFactor,
          mainAxisSpacing: 16,
          crossAxisSpacing: 16,
          childAspectRatio: 2.1 / 1,
        ),
        itemBuilder: (context, index) {
          final book = books[index];
          return BookItem(book: book);
        },
        itemCount: books.length,
        physics: AppMotion.disabled
            ? const EinkScrollPhysics()
            : const BouncingScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 8),
      ),
    );
  }
}

Widget _annotationSection(L10n l10n, List<SearchNoteGroup> groups,
    {required bool split, required bool bookmarks}) {
  // Only a combined shelf query needs partitioning. In-book searches stay mixed.
  if (split) {
    groups = groups
        .map((group) => group.copyWith(
              notes: group.notes
                  .where((note) => (note.type == 'bookmark') == bookmarks)
                  .toList(),
            ))
        .where((group) => group.notes.isNotEmpty)
        .toList();
  }
  return _SearchResult(
    id: bookmarks ? 'bookmarks' : 'notes',
    title: bookmarks ? l10n.readingBookmark : l10n.notes,
    empty: groups.isEmpty,
    child: _SearchNoteResult(group: groups),
  );
}

class _SearchNoteResult extends ConsumerWidget {
  const _SearchNoteResult({required this.group});

  final List<SearchNoteGroup> group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(spacing: 18, children: [
      ...group.map((item) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.book.title,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              SizedBox(height: 4),
              FilledContainer(
                  radius: 16,
                  color: Theme.of(context).scaffoldBackgroundColor,
                  child: Column(
                    children: [
                      ...item.notes.map(
                        (note) => Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: BookNoteTile(
                            backgroundColor:
                                Theme.of(context).scaffoldBackgroundColor,
                            note: note,
                            margin: EdgeInsets.zero,
                            onViewOriginal: () {
                              final anchor =
                                  DocumentReflowAnchor.parse(note.cfi);
                              if (anchor == null) return;
                              pushToReadingPage(ref, context, item.book,
                                  cfi: anchor.originalReference);
                            },
                            onTap: () {
                              pushToReadingPage(ref, context, item.book,
                                  cfi: note.cfi);
                            },
                          ),
                        ),
                      ),
                    ],
                  )),
            ],
          ))
    ]);
  }
}

class _SearchScopeBar extends StatelessWidget {
  const _SearchScopeBar({required this.scope, required this.onChanged});

  final SearchScope scope;
  final ValueChanged<SearchScope Function(SearchScope)> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Row(
          children: [
            FilterChip(
              key: const ValueKey('search-scope-books'),
              selected: scope.books,
              label: Text(l10n.books),
              onSelected: (value) =>
                  onChanged((current) => current.copyWith(books: value)),
            ),
            const SizedBox(width: 8),
            FilterChip(
              key: const ValueKey('search-scope-notes'),
              selected: scope.notes,
              label: Text(l10n.notes),
              onSelected: (value) =>
                  onChanged((current) => current.copyWith(notes: value)),
            ),
            const SizedBox(width: 8),
            FilterChip(
              key: const ValueKey('search-scope-bookmarks'),
              selected: scope.bookmarks,
              label: Text(l10n.readingBookmark),
              onSelected: (value) =>
                  onChanged((current) => current.copyWith(bookmarks: value)),
            ),
            const SizedBox(width: 8),
            FilterChip(
              key: const ValueKey('search-scope-settings'),
              selected: scope.settings,
              label: Text(L10n.of(context).navBarSettings),
              onSelected: (value) =>
                  onChanged((current) => current.copyWith(settings: value)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Hint follows the selected sources so the field never promises books while
/// only notes are being searched.
String _searchHint(BuildContext context, SearchScope scope, bool showScopeBar) {
  String noteHint() => ModuStrings.text(
      context, '搜索笔记：摘录、批注、章节', 'Search notes: excerpts, comments, chapters');
  if (!showScopeBar) return noteHint();
  if (scope.isEmpty) {
    return ModuStrings.text(context, '请选择搜索范围', 'Select a search scope');
  }
  final l10n = L10n.of(context);
  final labels = [
    if (scope.books) l10n.books,
    if (scope.notes) l10n.notes,
    if (scope.bookmarks) l10n.readingBookmark,
    if (scope.settings) l10n.navBarSettings,
  ];
  if (labels.length == 1) {
    if (scope.books) {
      return ModuStrings.text(context, '搜索书名、作者', 'Search titles and authors');
    }
    if (scope.notes) return noteHint();
    if (scope.bookmarks) {
      return ModuStrings.text(
          context, '搜索书签、备注或章节', 'Search bookmarks, notes or chapters');
    }
    return ModuStrings.text(context, '搜索设置项：关联微信读书、主题、同步…',
        'Search settings: WeRead, theme, sync…');
  }
  return switch (Localizations.localeOf(context).languageCode) {
    'zh' => '${l10n.contextMenuSearch}${labels.join("、")}',
    _ => '${l10n.contextMenuSearch} · ${labels.join(" · ")}',
  };
}
