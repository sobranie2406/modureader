import 'package:modu_reader/dao/database.dart';
import 'package:modu_reader/models/bookmark.dart';
import 'package:modu_reader/page/reading_page.dart';
import 'package:modu_reader/models/book_note.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'bookmark.g.dart';

@Riverpod(keepAlive: true)
class Bookmark extends _$Bookmark {
  @override
  Future<List<BookNote>> build(int bookId) async {
    final db = await DBHelper().database;
    final maps = await db.query('tb_notes',
        where: 'type = ? AND book_id = ?', whereArgs: ['bookmark', bookId]);
    return maps.map(BookNote.fromDb).toList()
      ..sort((a, b) =>
          (a.bookmarkPercentage ?? 0).compareTo(b.bookmarkPercentage ?? 0));
  }

  void refreshBookmarks() {
    ref.invalidateSelf();
  }

  Future<BookNote> addBookmark(BookmarkModel bookmark) async {
    final db = await DBHelper().database;
    final saved = await db.transaction((txn) async {
      final existing = await txn.query('tb_notes',
          where: 'type = ? AND book_id = ? AND cfi = ?',
          whereArgs: ['bookmark', bookId, bookmark.cfi],
          limit: 1);
      if (existing.isNotEmpty) return BookNote.fromDb(existing.first);
      final values = bookmark.toMap();
      values['id'] = await txn.insert('tb_notes', values);
      return BookNote.fromDb(values);
    });
    ref.invalidateSelf();
    return saved;
  }

  Future<void> removeBookmark({int? id, String? cfi}) async {
    assert((id == null) != (cfi == null));
    final db = await DBHelper().database;
    final removed = await db.delete('tb_notes',
        where:
            "book_id = ? AND type = 'bookmark' AND ${id == null ? 'cfi' : 'id'} = ?",
        whereArgs: [bookId, id ?? cfi]);
    if (removed == 0) return;
    final value =
        cfi ?? state.valueOrNull?.where((b) => b.id == id).firstOrNull?.cfi;
    ref.invalidateSelf();
    // A CFI-only removal already came from the renderer.
    if (id != null && value != null) {
      await epubPlayerKey.currentState?.removeAnnotation(value, bookmark: true);
    }
  }
}
