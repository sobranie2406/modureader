import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/service/read_only_book_file.dart';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/dao/book.dart';
import 'package:modu_reader/models/import_file_check.dart';
import 'package:modu_reader/models/md5_calculating_result.dart';
import 'package:modu_reader/models/md5_statistics.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'package:crypto/crypto.dart';

class MD5Service {
  static Future<String?> calculateFileMd5(String filePath) async {
    try {
      final file = readOnlyBookFile(filePath);
      if (!await file.exists()) {
        return null;
      }

      final digest = await md5.bind(file.openRead()).first;
      return digest.toString();
    } catch (e) {
      AnxLog.severe('Error calculating MD5 for $filePath: $e');
      return null;
    }
  }

  static Future<Book?> checkDuplicateByMd5(String md5) async {
    return await bookDao.getBookByMd5(md5);
  }

  static Future<MD5CalculationResult> batchCalculateMd5(List<Book> books,
      {Function(int current, int total, String currentFile)?
          onProgress}) async {
    int calculated = 0;
    int skipped = 0;
    int failed = 0;
    List<String> missingFiles = [];

    for (int i = 0; i < books.length; i++) {
      final book = books[i];

      onProgress?.call(i + 1, books.length, book.title);

      if (!await File(book.fileFullPath).exists()) {
        missingFiles.add(book.title);
        skipped++;
        continue;
      }

      final md5 = await calculateFileMd5(book.fileFullPath);
      if (md5 != null) {
        await bookDao.updateBookMd5(book.id, md5);
        calculated++;
      } else {
        failed++;
      }
    }

    return MD5CalculationResult(
      totalBooks: books.length,
      calculated: calculated,
      skipped: skipped,
      failed: failed,
      missingFiles: missingFiles,
    );
  }

  static Future<MD5Statistics> getMd5Statistics() async {
    final allBooks = await bookDao.selectNotDeleteBooks();
    final booksWithoutMd5 = await bookDao.getBooksWithoutMd5();

    int localFilesCount = 0;
    int localFilesWithoutMd5 = 0;

    for (final book in allBooks) {
      if (await File(book.fileFullPath).exists()) {
        localFilesCount++;
        if (book.md5 == null || book.md5!.isEmpty) {
          localFilesWithoutMd5++;
        }
      }
    }

    return MD5Statistics(
      totalBooks: allBooks.length,
      booksWithMd5: allBooks.length - booksWithoutMd5.length,
      booksWithoutMd5: booksWithoutMd5.length,
      localFilesCount: localFilesCount,
      localFilesWithoutMd5: localFilesWithoutMd5,
    );
  }

  static Future<String> importDigest(String path) async {
    final watch = Stopwatch()..start();
    final value = await compute(_digest, path);
    AnxLog.info('Import checksum: ${watch.elapsedMilliseconds} ms');
    return value;
  }

  static Future<String> _digest(String path) async {
    final bytes =
        readOnlyBookFile(path).openRead().timeout(const Duration(minutes: 1));
    return (await md5.bind(bytes).first).toString();
  }

  static Future<List<ImportFileCheck>> checkImportFiles(
      List<String> filePaths) async {
    List<ImportFileCheck> results = [];

    for (final filePath in filePaths) {
      try {
        final file = File(filePath);
        final before = await file.stat();
        final md5 = await importDigest(filePath);
        if (!ImportFileCheck.unchanged(before, await file.stat())) {
          throw const FileSystemException('文件校验期间内容已更改');
        }
        final duplicateBook = await checkDuplicateByMd5(md5);
        results.add(ImportFileCheck(
          filePath: filePath,
          verifiedStat: before,
          md5: md5,
          isDuplicate: duplicateBook != null &&
              !duplicateBook.isDeleted &&
              (!Prefs().readingDataOnly ||
                  await File(duplicateBook.fileFullPath).exists()),
          duplicateBook: duplicateBook,
        ));
      } on Exception catch (error) {
        // One unavailable file must not bypass duplicate checks for the batch.
        AnxLog.warning('Import check failed: ${error.runtimeType}');
        results.add(
            ImportFileCheck(filePath: filePath, md5: null, isDuplicate: false));
      }
    }

    return results;
  }
}
