import 'package:modu_reader/dao/base_dao.dart';
import 'package:modu_reader/service/folder_import_collections.dart';
import 'package:modu_reader/service/private_library.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/narration_position.dart';
import 'package:modu_reader/enums/reading_status.dart';
import 'package:modu_reader/models/reading_position_snapshot.dart';
import 'package:sqflite/sqflite.dart';
import 'package:modu_reader/service/sync/row_sync_store.dart';
import 'package:modu_reader/service/sync/replaced_book_files.dart';
import 'package:modu_reader/service/sync/converted_book_checksum.dart';
import 'package:modu_reader/utils/reading_progress.dart';

class BookDao extends BaseDao {
  BookDao();

  static const String table = 'tb_books';

  Future<int> _createFolder(DatabaseExecutor db, String name, String now) =>
      db.insert('tb_groups', {
        'name': name,
        'parent_id': 0,
        'is_deleted': 0,
        'create_time': now,
        'update_time': now,
      });

  /// Create a folder and move its books atomically, or move into a live folder.
  /// Only membership changes: never write a stale Book snapshot over sync data.
  /// A groupId of zero moves the books back to the shelf root.
  Future<int> moveBooksToFolder(Iterable<int> bookIds,
      {int? groupId, String? newFolderName}) async {
    final ids = bookIds.toSet();
    final name = newFolderName?.trim();
    if (ids.isEmpty || ids.any((id) => id <= 0)) {
      throw ArgumentError('Select at least one book');
    }
    if ((groupId == null) == (newFolderName == null) ||
        (groupId != null && groupId < 0) ||
        (name != null && (name.isEmpty || name.length > 100))) {
      throw ArgumentError('Invalid folder destination');
    }
    return transaction((txn) async {
      // Per-ID checks avoid SQLite parameter limits on large selections.
      for (final id in ids) {
        final rows = await txn.query(table,
            columns: ['id'],
            where: 'id = ? AND is_deleted = 0',
            whereArgs: [id]);
        if (rows.isEmpty) throw StateError('Selected book no longer exists');
      }
      final now = DateTime.now().toIso8601String();
      final int target;
      if (groupId == 0) {
        target = 0;
      } else if (groupId != null) {
        final groups = await txn.query('tb_groups',
            columns: ['id'],
            where: 'id = ? AND is_deleted = 0',
            whereArgs: [groupId]);
        if (groups.isEmpty) throw StateError('Folder no longer exists');
        target = groupId;
      } else {
        target = await _createFolder(txn, name!, now);
      }
      for (final id in ids) {
        await txn.update(table, {'group_id': target, 'update_time': now},
            where: 'id = ? AND (group_id IS NULL OR group_id != ?)',
            whereArgs: [id, target]);
      }
      return target;
    });
  }

  Future<int> save(Book book) async {
    if (book.id != -1) {
      await updateBook(book);
      await setDeleted(book.id, book.isDeleted);
      return book.id;
    }
    return insert(table, book.toMap());
  }

  Future<int> insertBook(Book book,
      {String? sourceMd5,
      FolderImportCollections? collections,
      String? collectionName}) async {
    if (book.id != -1) return save(book);
    if (collections == null || collectionName == null) {
      if (sourceMd5 == null) return save(book);
      return transaction((txn) => ConvertedBookChecksum.insert(
          txn, book.toMap(),
          sourceMd5: sourceMd5));
    }
    final (id, groupId) = await transaction((txn) async {
      final hash = (sourceMd5 ?? book.md5)?.toLowerCase();
      if (hash != null &&
          (await txn.rawQuery(_bookByMd5Query, [hash, 'md5:$hash']))
              .isNotEmpty) {
        throw StateError('Book already exists');
      }
      final previousGroupId = collections.groupIds[collectionName];
      final groups = previousGroupId == null
          ? const []
          : await txn.query('tb_groups',
              columns: ['id'],
              where: 'id = ? AND is_deleted = 0',
              whereArgs: [previousGroupId]);
      final groupId = groups.isNotEmpty
          ? previousGroupId!
          : await _createFolder(
              txn, collectionName, DateTime.now().toIso8601String());
      final values = book.toMap()..['group_id'] = groupId;
      final id = sourceMd5 == null
          ? await txn.insert(table, values)
          : await ConvertedBookChecksum.insert(txn, values,
              sourceMd5: sourceMd5);
      return (id, groupId);
    });
    collections.groupIds[collectionName] = groupId;
    book.groupId = groupId;
    return id;
  }

  Future<void> updateBook(Book book) async {
    book.updateTime = DateTime.now();
    final values = book.toMap()
      ..remove('last_read_position')
      ..remove('reading_percentage')
      ..remove('is_deleted');
    await transaction((txn) async {
      final previous =
          await txn.query(table, where: 'id = ?', whereArgs: [book.id]);
      if (previous.length == 1) {
        await ReplacedBookFiles.record(txn, previous.single, book.filePath);
      }
      await txn.update(table, values, where: 'id = ?', whereArgs: [book.id]);
    });
  }

  /// Explicit external metadata adoption must never rewrite ratings, reviews,
  /// rounds or progress from an older detail-page snapshot.
  Future<void> updateExternalMetadata(int bookId,
      {String? coverPath, String? description}) async {
    if (coverPath == null && description == null) return;
    final changed = await update(
        table,
        {
          if (coverPath != null) 'cover_path': coverPath,
          if (description != null) 'description': description,
          'update_time': DateTime.now().toIso8601String(),
        },
        where: 'id = ? AND is_deleted = 0',
        whereArgs: [bookId]);
    if (changed != 1) throw StateError('Book no longer available');
  }

  Future<ReadingPositionSnapshot> readReadingPosition(int bookId) =>
      transaction((txn) => _readPosition(txn, bookId));

  Future<ReadingPositionSnapshot> _readPosition(
      Transaction txn, int bookId) async {
    final rows = await txn.rawQuery('''SELECT b.last_read_position,
      b.reading_percentage, b.is_deleted, r.clock, r.revision, r.narration
      FROM tb_books b JOIN $syncRecordsTable r
      ON r.kind='position' AND r.local_id=b.id WHERE b.id=?''', [bookId]);
    if (rows.length != 1) throw StateError('Reading position unavailable');
    final row = rows.single;
    return ReadingPositionSnapshot(
      row['last_read_position'] as String? ?? '',
      normalizeReadingProgress(row['reading_percentage'] as num?),
      '${row['clock']}:${row['revision']}',
      updatedAtMs: row['clock'] as int?,
      deleted: row['is_deleted'] == 1,
      narration: NarrationPosition.decode(row['narration']),
    );
  }

  /// Only explicit reading actions call this. A stale page cannot overwrite a
  /// position imported by sync, even if the old page is saved later in time.
  Future<ReadingPositionSnapshot?> updateReadingPosition(
      int bookId, String position, double percentage,
      {required String expectedRevision, NarrationPosition? narration}) async {
    return transaction((txn) async {
      final current = await _readPosition(txn, bookId);
      if (current.deleted || current.revision != expectedRevision) return null;
      final normalized = normalizeReadingProgress(percentage);
      if (narration != null) NarrationPosition.decode(narration.encode());
      final narrationChanged = narration != null &&
          narration.encode() != current.narration?.encode();
      if (current.position == position && current.percentage == normalized) {
        if (!narrationChanged) return current;
        await RowSyncStore.touchPosition(txn, bookId);
      }
      await txn.update(
          table,
          {
            'last_read_position': position,
            'reading_percentage': normalized,
            'update_time': DateTime.now().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [bookId]);
      // The position trigger already records the actual change, exactly once.
      if (narrationChanged) {
        await txn.update(syncRecordsTable, {'narration': narration.encode()},
            where: "kind='position' AND local_id=?", whereArgs: [bookId]);
      }
      return _readPosition(txn, bookId);
    });
  }

  /// 多刷功能专用：重置阅读进度与位置（完成一轮后从开头开始下一刷）。
  ///
  /// 只写 tb_books 的 position 字段；position 同步触发器会把这次变化
  /// 记成一次同步事件，因此不需要额外触碰 modu_sync_records。
  Future<void> resetReadingPosition(int bookId, {double percentage = 0}) {
    return update(
      table,
      {
        'last_read_position': '',
        'reading_percentage': normalizeReadingProgress(percentage),
        'update_time': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [bookId],
    );
  }

  Future<Book> deleteFromShelf(Book book) async {
    final now = DateTime.now();
    final count = await update(
        table,
        {
          'is_deleted': 1,
          'update_time': now.toIso8601String(),
        },
        where:
            'id = ? AND is_deleted = 0 AND file_path = ? AND file_md5 IS ? AND COALESCE(cover_path,?) = ?',
        whereArgs: [book.id, book.filePath, book.md5, '', book.coverPath]);
    if (count != 1) throw StateError('Book changed during deletion');
    return book.copyWith(isDeleted: true, updateTime: now);
  }

  Future<bool> stillDeleted(Book book, String asset) async {
    final rows =
        await rawQueryList('''SELECT 1 FROM tb_books WHERE id = ? AND is_deleted = 1
          AND update_time = ? AND file_path = ? AND file_md5 IS ?
          AND NOT EXISTS (SELECT 1 FROM tb_books WHERE is_deleted = 0
            AND (file_path = ? OR cover_path = ? OR file_md5 = ?))''',
            arguments: [
          book.id,
          book.updateTime.toIso8601String(),
          book.filePath,
          book.md5,
          asset,
          asset,
          book.md5
        ],
            mapper: (_) => true);
    return rows.isNotEmpty;
  }

  Future<void> setDeleted(int bookId, bool deleted) async {
    await update(
        table,
        {
          'is_deleted': deleted ? 1 : 0,
          'update_time': DateTime.now().toIso8601String()
        },
        where: 'id = ?',
        whereArgs: [bookId]);
  }

  Future<List<Book>> selectBooks(
      {bool includeDeleted = true, bool visibleOnly = false}) {
    return queryList(
      table,
      mapper: Book.fromDb,
      where: !visibleOnly
          ? (includeDeleted ? null : 'is_deleted = 0')
          : '${includeDeleted ? '1' : 'is_deleted = 0'} AND (${PrivateLibrary.instance.bookPredicate()})',
      orderBy: 'update_time DESC',
    );
  }

  Future<List<Book>> selectNotDeleteBooks({bool visibleOnly = false}) {
    return rawQueryList('''SELECT b.*, p.clock AS reading_position_clock
      FROM tb_books b LEFT JOIN $syncRecordsTable p
      ON p.kind='position' AND p.local_id=b.id AND p.deleted=0
      WHERE b.is_deleted=0 ${visibleOnly ? 'AND ${PrivateLibrary.instance.bookPredicate('b')}' : ''} ORDER BY b.update_time DESC''',
        mapper: Book.fromDb);
  }

  Future<Book> selectBookById(int id) async {
    final book = await querySingle(
      table,
      mapper: Book.fromDb,
      where: 'id = ?',
      whereArgs: [id],
    );

    if (book == null) {
      throw StateError('Book with id $id not found');
    }
    return book;
  }

  Future<List<String>> getCurrentBooks() async {
    final books = await selectNotDeleteBooks();
    return books.map((book) => book.filePath).toList(growable: false);
  }

  Future<List<String>> getCurrentCover() async {
    final books = await selectNotDeleteBooks();
    return books.map((book) => book.coverPath).toList(growable: false);
  }

  Future<List<Book>> selectAllBooks() {
    return selectBooks();
  }

  // Converted books retain their source identity while file_md5 checks the
  // actual EPUB. The same import must still find the original shelf entry.
  static const _bookByMd5Query = '''SELECT b.* FROM tb_books b
      LEFT JOIN $syncRecordsTable r ON r.kind='book' AND r.local_id=b.id
      WHERE lower(b.file_md5)=? OR r.sync_id=?
      ORDER BY b.is_deleted ASC, b.id ASC LIMIT 1''';

  Future<Book?> getBookByMd5(String md5) {
    return rawQuerySingle(_bookByMd5Query,
        arguments: [md5.toLowerCase(), 'md5:${md5.toLowerCase()}'],
        mapper: Book.fromDb);
  }

  Future<List<Book>> searchBooks(String keyword) async {
    final query = keyword.trim();
    if (query.isEmpty) {
      return const [];
    }

    return queryList(
      table,
      mapper: Book.fromDb,
      where:
          'is_deleted = 0 AND (${PrivateLibrary.instance.bookPredicate()}) AND (title LIKE ? OR author LIKE ?)',
      whereArgs: ['%$query%', '%$query%'],
      orderBy: 'update_time DESC',
    );
  }

  Future<List<Book>> selectBooksByIds(List<int> ids,
      {bool includeDeleted = false, bool visibleOnly = false}) async {
    if (ids.isEmpty) {
      return const [];
    }

    final placeholders = List.filled(ids.length, '?').join(',');
    return rawQueryList(
      'SELECT * FROM $table WHERE ${includeDeleted ? '' : 'is_deleted = 0 AND '}${visibleOnly ? '(${PrivateLibrary.instance.bookPredicate()}) AND ' : ''}id IN ($placeholders)',
      arguments: ids,
      mapper: Book.fromDb,
    );
  }

  Future<void> updateBookMd5(int bookId, String md5) {
    return update(
      table,
      {
        'file_md5': md5,
        'update_time': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [bookId],
    );
  }

  Future<List<Book>> getBooksWithoutMd5() {
    return queryList(
      table,
      mapper: Book.fromDb,
      where: "is_deleted = 0 AND (file_md5 IS NULL OR file_md5 = '')",
      orderBy: 'update_time DESC',
    );
  }

  /// 仅更新轮次号（多刷功能专用）。
  /// 单独维护可避免其他代码路径用较早加载的 Book 实例整行覆盖，
  /// 导致轮次号被回退。
  Future<void> updateCurrentRound(int bookId, int round) {
    return update(
      table,
      {
        'current_round': round,
        'update_time': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [bookId],
    );
  }

  /// 仅更新书籍备注/书评（支持 Markdown；传入空字符串即清空）。
  /// 同样单独维护，避免被较早加载的 Book 实例整行覆盖。
  Future<void> updateReview(int bookId, String? review) {
    return update(
      table,
      {
        'review': review ?? '',
        'update_time': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [bookId],
    );
  }

  /// 仅更新手动阅读状态（跟随进度/搁置/弃读）。
  /// 单独维护，避免被较早加载的 Book 实例整行覆盖（同 current_round/review）。
  /// 返回实际更新的行数。
  Future<int> updateManualReadingStatus(
      int bookId, ManualReadingStatus status) {
    return update(
      table,
      {
        'manual_reading_status': status.name,
        'update_time': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [bookId],
    );
  }

  /// 读取手动阅读状态（字段为空/未知时返回跟随进度）。
  Future<ManualReadingStatus> selectManualReadingStatus(int bookId) async {
    final value = await rawQuerySingle<String>(
      'SELECT manual_reading_status FROM $table WHERE id = ?',
      arguments: [bookId],
      mapper: (row) => row['manual_reading_status'] as String? ?? '',
    );
    return parseManualReadingStatus(value);
  }

  /// 读取书籍备注/书评（未填写或字段为空时返回空字符串）
  Future<String> selectReview(int bookId) async {
    final value = await rawQuerySingle<String>(
      'SELECT review FROM $table WHERE id = ?',
      arguments: [bookId],
      mapper: (row) => row['review'] as String? ?? '',
    );
    return value ?? '';
  }
}

final bookDao = BookDao();
