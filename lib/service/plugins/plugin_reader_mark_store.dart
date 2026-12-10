/// Holds the mark tables plugins published for the book the reader has open.
///
/// The store is deliberately dumb: it keeps validated tables, answers "what is
/// in force at this offset", and drops everything the moment the owning plugin
/// stops being runnable or the reader leaves the book. Nothing here is written
/// to the database — plugin marks must never appear in the user's notes.
library;

import 'package:flutter/foundation.dart';
import 'package:modu_reader/service/plugins/plugin_reader_marks.dart';

class PluginReaderMarkStore extends ChangeNotifier {
  PluginReaderMarkStore();

  /// Process-wide store the reading view draws from.
  ///
  /// A single instance is enough: only one book is open at a time, and
  /// [bookId] switching clears the tables that belonged to the previous one.
  static final PluginReaderMarkStore instance = PluginReaderMarkStore();

  /// Keyed by plugin and chapter: one plugin may publish several chapters of
  /// the same book, and both halves are needed to look a mark up.
  final Map<String, PluginMarkTable> _tables = <String, PluginMarkTable>{};

  int _bookId = 0;

  /// Book the tables belong to. Setting a different book clears them, because a
  /// table measured against one book's chapter offsets is meaningless in
  /// another.
  int get bookId => _bookId;

  set bookId(int value) {
    if (_bookId == value) return;
    _bookId = value;
    if (_tables.isEmpty) return;
    _tables.clear();
    notifyListeners();
  }

  List<PluginMarkTable> get tables => List.unmodifiable(_tables.values);

  bool get isEmpty => _tables.isEmpty;

  int get markCount =>
      _tables.values.fold(0, (total, table) => total + table.marks.length);

  static String _key(String pluginId, String href) => '$pluginId\u0000$href';

  /// Keeps a table published by [pluginId] for its chapter.
  ///
  /// Older chapters of the same plugin are kept for a while on purpose: a
  /// chapter change briefly has no table yet, and dropping the previous one
  /// immediately made the badge vanish until the new run finished. Memory stays
  /// bounded by keeping only the most recent [_maxChaptersPerPlugin] chapters.
  void publish(PluginMarkTable table) {
    if (table.bookId != _bookId) return;
    final key = _key(table.pluginId, table.href);
    _tables.remove(key);
    if (table.marks.isNotEmpty) _tables[key] = table;
    final owned = [
      for (final key in _tables.keys)
        if (key.startsWith('${table.pluginId}\u0000')) key,
    ];
    final excess = owned.length - _maxChaptersPerPlugin;
    if (excess > 0) {
      for (final key in owned.take(excess)) {
        _tables.remove(key);
      }
    }
    notifyListeners();
  }

  static const int _maxChaptersPerPlugin = 8;

  /// Drops one plugin's tables — disable, uninstall or reload.
  void removePlugin(String pluginId) {
    final prefix = '$pluginId\u0000';
    final stale = _tables.keys
        .where((key) => key.startsWith(prefix))
        .toList(growable: false);
    if (stale.isEmpty) return;
    for (final key in stale) {
      _tables.remove(key);
    }
    notifyListeners();
  }

  /// Drops tables for chapters other than [href].
  ///
  /// Called when the reader moves to a new chapter: a table for a chapter the
  /// user has left is dead weight, and keeping it risks drawing its labels over
  /// the new chapter's text.
  void retainChapter(String href) {
    final stale = [
      for (final entry in _tables.entries)
        if (entry.value.href != href) entry.key,
    ];
    if (stale.isEmpty) return;
    for (final key in stale) {
      _tables.remove(key);
    }
    notifyListeners();
  }

  /// Clears everything, e.g. when the reader closes the book.
  void clear() {
    if (_tables.isEmpty) return;
    _tables.clear();
    notifyListeners();
  }

  /// The badge shown at [offset] of [href].
  ///
  /// The first plugin with a badge wins, so marks from several plugins never
  /// stack into an unreadable pile.
  ({PluginMark mark, PluginMarkTable table})? badge({
    required String href,
    required int offset,
  }) {
    for (final table in _tables.values) {
      if (table.href != href) continue;
      final mark = table.badgeAt(offset);
      if (mark != null) return (mark: mark, table: table);
    }
    return null;
  }
}
