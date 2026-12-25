import 'package:modu_reader/dao/base_dao.dart';
import 'package:modu_reader/service/private_library.dart';
import 'package:modu_reader/models/book_note.dart';

class NoteConflictException implements Exception {
  const NoteConflictException();
  static String message(bool chinese) => chinese
      ? '这条笔记已被更新或删除，未覆盖最新内容。草稿已保留，请复制草稿后重新打开笔记。'
      : 'This note was updated or deleted. The latest version was not overwritten. '
          'Your draft is kept here; copy it before reopening the note.';
  @override
  String toString() =>
      'This note changed or was deleted. Your draft was not saved.';
}

class BookNoteDao extends BaseDao {
  BookNoteDao();

  static const String table = 'tb_notes';

  static const textMarkTypes = ['highlight', 'underline', 'squiggly'];
  static const annotationTypes = [...textMarkTypes, 'bookmark'];

  /// Helper to build type filter SQL
  static String get _typeFilter =>
      "type IN ('${annotationTypes.join("', '")}')";

  static String get _textMarkFilter =>
      "type IN ('${textMarkTypes.join("', '")}')";

  Future<int> save(BookNote bookNote) async {
    if (bookNote.id != null) {
      await updateBookNoteById(bookNote);
      return bookNote.id!;
    }

    final duplicates = bookNote.type == 'bookmark'
        ? await _notesAt(bookNote.cfi, bookNote.bookId, "type = 'bookmark'")
        : await selectBookNoteByCfiAndBookId(bookNote.cfi, bookNote.bookId);
    if (duplicates.isNotEmpty) {
      final existing = duplicates.last;
      bookNote.id = existing.id;
      bookNote.readerNote ??= existing.readerNote;
      bookNote.createTime = existing.createTime;
      bookNote.inheritVersion(existing);
      await updateBookNoteById(bookNote);
      return bookNote.id!;
    }

    final id = await insert(table, bookNote.toMap());
    bookNote.id = id;
    bookNote.markPersisted(bookNote.toMap());
    return id;
  }

  // Selection tools must never edit a bookmark at the same location.
  Future<List<BookNote>> selectBookNoteByCfiAndBookId(String cfi, int bookId) =>
      _notesAt(cfi, bookId, _textMarkFilter);

  Future<List<BookNote>> _notesAt(String cfi, int bookId, String types) {
    return queryList(
      table,
      mapper: BookNote.fromDb,
      where: 'cfi = ? AND book_id = ? AND $types',
      whereArgs: [cfi, bookId],
      orderBy: 'update_time ASC',
    );
  }

  Future<List<BookNote>> selectBookNotesByBookId(int bookId) async {
    return queryList(
      table,
      mapper: BookNote.fromDb,
      where:
          'book_id = ? AND $_typeFilter AND ${PrivateLibrary.instance.bookIdPredicate()}',
      whereArgs: [bookId],
      orderBy: 'update_time DESC',
    );
  }

  Future<void> updateBookNoteById(BookNote bookNote) async {
    final saved = await transaction((txn) async {
      final baseline = bookNote.persistedValues;
      if (baseline == null || bookNote.id == null) {
        throw const NoteConflictException();
      }
      final rows =
          await txn.query(table, where: 'id = ?', whereArgs: [bookNote.id]);
      final values = bookNote.toMap();
      if (rows.length != 1 ||
          values.keys.any((key) => rows.single[key] != baseline[key])) {
        throw const NoteConflictException();
      }
      if (values.keys
          .where((k) => k != 'update_time')
          .every((key) => values[key] == rows.single[key])) {
        return rows.single;
      }
      values['update_time'] = DateTime.now().toIso8601String();
      await txn
          .update(table, values, where: 'id = ?', whereArgs: [bookNote.id]);
      return values;
    });
    bookNote.updateTime =
        DateTime.tryParse(saved['update_time'] as String? ?? '') ??
            bookNote.updateTime;
    bookNote.markPersisted(saved);
  }

  /// Replace connected highlights atomically. Recheck the renderer's snapshot
  /// under the write lock so an edited/deleted/commented note is never lost.
  Future<BookNote?> mergeQuickMarks({
    required int bookId,
    required String cfi,
    required String text,
    required String color,
    required List<({int id, String cfi, String text})> sources,
  }) async {
    if (sources.isEmpty ||
        sources.length > 128 ||
        sources.map((s) => s.id).toSet().length != sources.length) {
      return null;
    }
    return transaction((txn) async {
      final originals = <BookNote>[];
      for (final source in sources) {
        final rows = await txn.query(table,
            where: 'id = ? AND book_id = ?', whereArgs: [source.id, bookId]);
        if (rows.length != 1) return null;
        final note = BookNote.fromDb(rows.single);
        if (note.cfi != source.cfi ||
            note.content != source.text ||
            note.type != 'highlight' ||
            note.color.toLowerCase() != color.toLowerCase() ||
            (note.readerNote?.trim().isNotEmpty ?? false)) {
          return null;
        }
        originals.add(note);
      }
      final collisions = await txn.query(table,
          columns: ['id'],
          where: 'book_id = ? AND cfi = ? AND $_textMarkFilter',
          whereArgs: [bookId, cfi]);
      if (collisions.any((row) => !sources.any((s) => s.id == row['id']))) {
        return null;
      }
      final merged = originals.first;
      merged.cfi = cfi;
      merged.content = text;
      merged.updateTime = DateTime.now();
      await txn.update(table, merged.toMap(),
          where: 'id = ?', whereArgs: [merged.id]);
      for (final note in originals.skip(1)) {
        await txn.delete(table,
            where: 'id = ? AND book_id = ?', whereArgs: [note.id, bookId]);
      }
      return merged;
    });
  }

  Future<BookNote> selectBookNoteById(int id) async {
    final note = await querySingle(
      table,
      mapper: BookNote.fromDb,
      where: 'id = ?',
      whereArgs: [id],
    );

    if (note == null) {
      throw StateError('Book note with id $id not found');
    }

    return note;
  }

  Future<List<Map<String, int>>> selectAllBookIdAndNotes() async {
    return rawQueryList(
      'SELECT book_id, COUNT(id) AS number_of_notes FROM $table WHERE $_typeFilter AND ${PrivateLibrary.instance.bookIdPredicate()} GROUP BY book_id ORDER BY number_of_notes DESC',
      mapper: (row) => <String, int>{
        'bookId': row['book_id'] as int? ?? 0,
        'numberOfNotes': row['number_of_notes'] as int? ?? 0,
      },
    ).then((rows) => rows.where((element) => element['bookId'] != 0).toList());
  }

  Future<Map<String, int>> selectNumberOfNotesAndBooks() async {
    final result = await rawQuerySingle(
      'SELECT COUNT(id) AS number_of_notes, COUNT(DISTINCT book_id) AS number_of_books FROM $table WHERE $_typeFilter AND ${PrivateLibrary.instance.bookIdPredicate()}',
      mapper: (row) => <String, int>{
        'numberOfNotes': row['number_of_notes'] as int? ?? 0,
        'numberOfBooks': row['number_of_books'] as int? ?? 0,
      },
    );

    return result ?? const {'numberOfNotes': 0, 'numberOfBooks': 0};
  }

  // Check the current row at deletion time, including notes added by sync.
  Future<bool> deletePlainMark(int bookId, int id, String cfi) async {
    final count = await delete(table,
        where: "book_id = ? AND id = ? AND cfi = ? AND "
            "type IN ('${textMarkTypes.join("', '")}') AND "
            "COALESCE(reader_note, '') = '' AND "
            "NOT EXISTS (SELECT 1 FROM $table WHERE book_id = ? AND cfi = ? "
            "AND id != ? AND $_textMarkFilter)",
        whereArgs: [bookId, id, cfi, bookId, cfi, id]);
    return count == 1;
  }

  Future<void> deleteBookNoteById(int id) async {
    await delete(
      table,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<BookNote>> searchBookNotes(String keyword) {
    final query = keyword.trim();
    if (query.isEmpty) {
      return Future.value(const []);
    }
    return searchBookNotesAdvanced(keyword: query, types: annotationTypes);
  }

  Future<List<BookNote>> searchBookNotesAdvanced({
    String? keyword,
    int? bookId,
    DateTime? from,
    DateTime? to,
    int? limit,
    List<String>? types,
  }) async {
    final where = <String>[PrivateLibrary.instance.bookIdPredicate()];
    final whereArgs = <Object?>[];
    final query = keyword?.trim();

    // Filter by types (defaults to annotation types if not specified)
    final filterTypes = types ?? annotationTypes;
    if (filterTypes.isNotEmpty) {
      where.add("type IN ('${filterTypes.join("', '")}')");
    }

    if (query != null && query.isNotEmpty) {
      where.add('(content LIKE ? OR reader_note LIKE ? OR chapter LIKE ?)');
      final pattern = '%$query%';
      whereArgs.addAll([pattern, pattern, pattern]);
    }

    if (bookId != null) {
      where.add('book_id = ?');
      whereArgs.add(bookId);
    }

    if (from != null) {
      where.add('update_time >= ?');
      whereArgs.add(from.toIso8601String());
    }

    if (to != null) {
      where.add('update_time <= ?');
      whereArgs.add(to.toIso8601String());
    }

    return queryList(
      table,
      mapper: BookNote.fromDb,
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: whereArgs.isEmpty ? null : whereArgs,
      orderBy: 'update_time DESC',
      limit: limit,
    );
  }

  Future<BookNote?> selectRandomNote() async {
    return rawQuerySingle(
      'SELECT * FROM $table WHERE $_typeFilter AND ${PrivateLibrary.instance.bookIdPredicate()} ORDER BY RANDOM() LIMIT 1',
      mapper: BookNote.fromDb,
    );
  }
}

final bookNoteDao = BookNoteDao();
