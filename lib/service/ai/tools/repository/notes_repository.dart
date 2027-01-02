import 'package:modu_reader/service/private_library.dart';
import 'package:modu_reader/dao/book.dart';
import 'package:modu_reader/dao/book_note.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/book_note.dart';

class NoteSearchResult {
  NoteSearchResult({
    required this.book,
    required this.note,
  });

  final Book book;
  final BookNote note;

  Map<String, dynamic> toMap() {
    if (!PrivateLibrary.instance.canRead(book)) {
      throw StateError('Book unavailable');
    }
    final snippet = _buildSnippet();
    return {
      'bookId': book.id,
      'bookTitle': book.title,
      'author': book.author,
      'noteId': note.id,
      'type': note.type,
      'chapter': note.chapter,
      'snippet': snippet,
      'content': note.content,
      'readerNote': note.readerNote,
      'bookmarkPercentage': note.bookmarkPercentage,
      'cfi': note.cfi,
      'createdAt': note.createTime?.toIso8601String(),
      'updatedAt': note.updateTime.toIso8601String(),
    };
  }

  String _buildSnippet() {
    final readerNote = note.readerNote?.trim();
    if (readerNote != null && readerNote.isNotEmpty) {
      return readerNote;
    }
    final content = note.content.trim();
    if (content.length > 160) {
      return '${content.substring(0, 157)}…';
    }
    return content;
  }
}

class NotesRepository {
  const NotesRepository();

  Future<List<NoteSearchResult>> searchNotes({
    String? keyword,
    int? bookId,
    DateTime? from,
    DateTime? to,
    int limit = 10,
  }) async {
    final query = keyword?.trim();

    final notes = await bookNoteDao.searchBookNotesAdvanced(
      keyword: query,
      bookId: bookId,
      from: from,
      to: to,
      limit: limit,
    );

    if (notes.isEmpty) {
      return const [];
    }

    final bookIds = notes.map((note) => note.bookId).toSet().toList();
    final books = await bookDao.selectBooksByIds(bookIds, visibleOnly: true);
    final bookMap = {for (final book in books) book.id: book};

    final results = <NoteSearchResult>[];
    for (final note in notes) {
      final book = bookMap[note.bookId];
      if (book == null) {
        continue;
      }
      results.add(NoteSearchResult(book: book, note: note));
      if (results.length >= limit) {
        break;
      }
    }

    return results;
  }
}
