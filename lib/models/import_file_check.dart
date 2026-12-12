import 'dart:io';
import 'package:modu_reader/models/book.dart';

class ImportFileCheck {
  final String filePath;
  final FileStat? verifiedStat;

  static bool unchanged(FileStat before, FileStat after) =>
      before.type == FileSystemEntityType.file &&
      after.type == before.type &&
      before.size == after.size &&
      before.modified == after.modified &&
      before.changed == after.changed;

  Future<String?> stagedDigest(File file) async {
    final before = verifiedStat;
    if (file.path != filePath) return null;
    if (md5 == null) {
      throw const FileSystemException('无法校验待导入文件，请重新选择');
    }
    if (before == null) return null;
    if (!unchanged(before, await file.stat())) {
      throw const FileSystemException('待导入文件已更改，请重新选择');
    }
    return md5;
  }

  final String? md5;
  final bool isDuplicate;
  final Book? duplicateBook;
  final bool isRestore;
  final Book? restoreBook;

  ImportFileCheck({
    required this.filePath,
    this.verifiedStat,
    required this.md5,
    required this.isDuplicate,
    this.duplicateBook,
    this.isRestore = false,
    this.restoreBook,
  });
}
