import 'dart:convert';
import 'dart:io';
import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:modu_reader/models/custom_css_profile.dart';
import 'package:modu_reader/service/book_local_sources.dart';
import 'package:modu_reader/service/ocr/document_reflow_store.dart';
import 'package:modu_reader/service/read_only_book_file.dart';
import 'package:modu_reader/service/remote_library/s3_library.dart';
import 'package:modu_reader/service/remote_library/ftp_connection.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

const backupDirectories = {
  'file',
  'cover',
  'font',
  'bgimg',
  'databases',
  'ai',
  DocumentReflowStore.folder
};
const backupPrefsFiles = {'modu_shared_prefs.json', 'anx_shared_prefs.json'};

/// Validate the entire archive before extracting any entry. No links, path
/// traversal, absolute paths, unknown roots, or unbounded expansion.
void validateBackupArchive(Archive archive) {
  if (archive.length > 100000) throw const FormatException('备份文件数量超限');
  var bytes = 0;
  for (final entry in archive) {
    final name = entry.name.replaceAll('\\', '/');
    final parts = name.split('/');
    bytes += entry.size;
    if (bytes > 20 * 1024 * 1024 * 1024 ||
        entry.isSymbolicLink ||
        p.posix.isAbsolute(name) ||
        name.contains(':') ||
        (parts.first == DocumentReflowStore.folder &&
            !RegExp(r'^document-reflow-v1/[0-9a-f]{64}/book\.json$')
                .hasMatch(name)) ||
        parts.any((part) => part == '..' || part == '.') ||
        !(backupDirectories.contains(parts.first) ||
            backupPrefsFiles.contains(name))) {
      throw const FormatException('备份包含不安全的路径、链接、未知文件或超大内容');
    }
  }
  if (!archive.any(
      (entry) => entry.name == 'databases/app_database.db' && entry.isFile)) {
    throw const FormatException('备份缺少书库数据库，未修改现有数据');
  }
}

Future<Map<String, dynamic>?> readBackupPreferences(Directory source) async {
  for (final name in backupPrefsFiles) {
    final file = File(p.join(source.path, name));
    if (!await file.exists()) continue;
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('备份设置格式无效');
    }
    return decoded;
  }
  return null;
}

typedef BackupBook = ({String path, String? hash, String? key, String? cover});

/// Use the filtered snapshot as the file list. Local locators never go into the ZIP.
Future<List<BackupBook>> readBackupBooks(File snapshot,
    {DatabaseFactory? factory, int? maxSchemaVersion}) async {
  final db = await (factory ?? databaseFactory).openDatabase(
    snapshot.path,
    options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
  );
  try {
    final version = await db.getVersion();
    if (maxSchemaVersion != null && version > maxSchemaVersion) {
      throw const FormatException('备份由更新版本的默读创建，请先升级应用');
    }
    final check = await db.rawQuery('PRAGMA quick_check');
    if (check.length != 1 || check.single.values.single != 'ok') {
      throw const FormatException('备份数据库损坏');
    }
    final tables =
        (await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table'"))
            .map((row) => row['name'])
            .toSet();
    if (!tables.containsAll({
      'tb_books',
      'tb_notes',
      'tb_reading_time',
      'tb_themes',
      'tb_groups'
    })) {
      throw const FormatException('不是兼容的默读书库数据库');
    }
    final books = <BackupBook>[];
    for (final row in await db.query('tb_books')) {
      for (final column in ['file_path', 'cover_path']) {
        final value = row[column];
        if (value == null || value == '') continue;
        final prefix = column == 'file_path' ? 'file/' : 'cover/';
        if (value is! String ||
            !value.startsWith(prefix) ||
            value.contains('\\') ||
            value
                .split('/')
                .any((part) => part.isEmpty || part == '..' || part == '.') ||
            value.contains(RegExp(r'[\x00-\x1f]')) ||
            value.contains(':')) {
          throw const FormatException('备份数据库包含不安全的书籍路径');
        }
      }
      if (row['is_deleted'] == 1) continue;
      final bookPath = row['file_path'];
      if (bookPath is! String || bookPath.split('/').length != 2) {
        throw const FormatException('备份缺少有效书籍路径');
      }
      final id = row['id'];
      final created = DateTime.tryParse(row['create_time']?.toString() ?? '');
      books.add((
        path: bookPath,
        hash: row['file_md5'] as String?,
        key: id is int && created != null ? bookStorageKey(id, created) : null,
        cover: row['cover_path'] as String?
      ));
    }
    return books;
  } finally {
    await db.close();
  }
}

Future<void> _verifyBook(File file, BackupBook book) async {
  if (!await file.exists() || await file.length() == 0) {
    throw FormatException('缺少书籍文件或内容为空（${book.path}），请重新关联或下载后再导出。');
  }
  final expected = book.hash;
  if (expected != null &&
      RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(expected) &&
      (await md5.bind(file.openRead()).first).toString() !=
          expected.toLowerCase()) {
    throw FormatException('书籍文件校验失败（${book.path}），请核对原文件并重新导出。');
  }
}

Future<void> _verifyRestore((String, List<BackupBook>) data) async {
  final (root, books) = data;
  for (final book in books) {
    await _verifyBook(File(p.join(root, book.path)), book);
    final key = book.key;
    if (key != null) {
      final file = File(
          p.join(root, DocumentReflowStore.relativePath(key), 'book.json'));
      if (await file.exists()) {
        await DocumentReflowStore(key, directory: Directory(root))
            .syncSnapshot();
      }
    }
  }
}

Future<List<BackupBook>> validateBackupDatabase(Directory source,
    {DatabaseFactory? factory, int? maxSchemaVersion}) async {
  final books = await readBackupBooks(
      File(p.join(source.path, 'databases', 'app_database.db')),
      factory: factory,
      maxSchemaVersion: maxSchemaVersion);
  await compute(_verifyRestore, (source.path, books));
  return books;
}

typedef BackupInput = ({BackupBook book, String source, bool linked});

Future<List<BackupInput>> resolveBackupInputs(
    List<BackupBook> books, String library,
    {Set<String>? allowed}) async {
  if (BookSources.store == null) throw StateError('无法读取本机书籍来源');
  final inputs = <BackupInput>[];
  final missing = <String>[];
  for (final book in books) {
    if (allowed != null && !allowed.contains(book.path)) {
      throw const FormatException('书籍文件与私密书籍共用，请核对后再导出。');
    }
    final source = BookSources.resolve(book.hash, book.path, library) ??
        p.join(library, book.path);
    if (BookSources.isRemoved(book.hash, book.path) ||
        !await File(source).exists()) {
      missing.add(p.basename(book.path));
      continue;
    }
    inputs.add((
      book: book,
      source: source,
      linked: BookSources.isLinked(book.hash, book.path)
    ));
  }
  if (missing.isNotEmpty) {
    throw FormatException(
        '有 ${missing.length} 本书缺少文件，请重新关联或下载后再导出。\n${missing.join('\n')}');
  }
  return inputs;
}

Future<bool> regularBackupFile(String root, String relative) async {
  var current = root;
  final parts = relative.split('/');
  for (var i = 0; i < parts.length; i++) {
    current = p.join(current, parts[i]);
    if (await FileSystemEntity.type(current, followLinks: false) !=
        (i == parts.length - 1
            ? FileSystemEntityType.file
            : FileSystemEntityType.directory)) {
      return false;
    }
  }
  return true;
}

Future<void> writeBackupBooks(ZipFileEncoder encoder, List<BackupInput> inputs,
    String library, String support, String tempPath) async {
  final added = <String>{};
  for (final input in inputs) {
    final book = input.book;
    Directory? work;
    try {
      var file = File(input.source);
      if (input.linked) {
        // A linked file may only be readable through its granted descriptor.
        work = await Directory(tempPath).createTemp('modu-export-');
        file = await readOnlyBookFile(input.source)
            .copy(p.join(work.path, 'book'));
      } else {
        final relative =
            p.relative(file.path, from: library).replaceAll('\\', '/');
        if (!relative.startsWith('file/') ||
            relative.split('/').length != 2 ||
            !await regularBackupFile(library, relative)) {
          throw FormatException('书籍文件不可用（${book.path}）');
        }
      }
      await _verifyBook(file, book);
      if (added.add(book.path)) await encoder.addFile(file, book.path);
    } finally {
      await work?.delete(recursive: true);
    }
    if (book.key != null) {
      final relative =
          '${DocumentReflowStore.relativePath(book.key!)}/book.json';
      if (added.add(relative) && await regularBackupFile(support, relative)) {
        await DocumentReflowStore(book.key!, directory: Directory(support))
            .syncSnapshot();
        await encoder.addFile(File(p.join(support, relative)), relative);
      }
    }
  }
}

/// Stage in each target's own filesystem, then swap. Retain recovery copies on
/// success; roll back in reverse order on an exception. Not a power-loss-atomic
/// cross-directory transaction.
class BackupDirectoryTransaction {
  final _staged = <Directory, Directory>{};
  final _saved = <Directory, Directory>{};
  final _installed = <Directory>[];
  final _work = <Directory>[];

  Future<void> stage(Directory source, Map<String, Directory> targets) async {
    for (final entry in targets.entries) {
      if (!backupDirectories.contains(entry.key)) {
        throw ArgumentError('Unknown backup directory');
      }
      if (entry.key == DocumentReflowStore.folder) {
        throw ArgumentError('Stage only the restored OCR books');
      }
      await _stage(Directory(p.join(source.path, entry.key)), entry.value);
    }
  }

  Future<void> stageReflow(
      Directory source, Directory support, List<BackupBook> books) async {
    for (final book in books) {
      if (book.key == null) continue;
      final relative = DocumentReflowStore.relativePath(book.key!);
      if (!await regularBackupFile(source.path, '$relative/book.json')) {
        continue;
      }
      await _stage(Directory(p.join(source.path, relative)),
          Directory(p.join(support.path, relative)));
    }
  }

  Future<void> _stage(Directory incoming, Directory target) async {
    if (!await incoming.exists()) return;
    await target.parent.create(recursive: true);
    final work = await target.parent
        .createTemp('.modu-restore-${p.basename(target.path)}-');
    _work.add(work);
    final staging = Directory(p.join(work.path, 'incoming'));
    await _copy(incoming, staging);
    _staged[target] = staging;
  }

  Future<void> commit({required Future<void> Function() applySettings}) async {
    try {
      for (final entry in _staged.entries) {
        if (await entry.key.exists()) {
          final saved = Directory(p.join(entry.value.parent.path, 'previous'));
          await entry.key.rename(saved.path);
          _saved[entry.key] = saved;
        }
        await entry.value.rename(entry.key.path);
        _installed.add(entry.key);
      }
      await applySettings();
    } catch (_) {
      await rollback();
      rethrow;
    }
  }

  Future<void> rollback() async {
    for (final target in _installed.reversed) {
      // Preserve the failed replacement for diagnosis, never delete the backup.
      final staged = _staged[target]!;
      if (await target.exists()) {
        await target.rename(p.join(staged.parent.path, 'failed'));
      }
    }
    _installed.clear();
    for (final entry in _saved.entries.toList().reversed) {
      if (await entry.value.exists()) await entry.value.rename(entry.key.path);
    }
    _saved.clear();
  }

  List<String> get recoveryPaths => _saved.values.map((d) => d.path).toList();

  /// Remove only unused incoming copies created by this transaction. Keep
  /// previous/failed replacements for recovery, including after a failed swap.
  Future<void> cleanStaging() async {
    for (final work in _work) {
      final incoming = Directory(p.join(work.path, 'incoming'));
      if (await incoming.exists()) await incoming.delete(recursive: true);
      if (await work.exists() && await work.list().isEmpty) await work.delete();
    }
  }

  Future<void> _copy(Directory source, Directory target) async {
    await target.create(recursive: true);
    await for (final entity in source.list(followLinks: false)) {
      final destination = p.join(target.path, p.basename(entity.path));
      if (entity is File) {
        await entity.copy(destination);
      } else if (entity is Directory) {
        await _copy(entity, Directory(destination));
      } else {
        throw const FormatException('备份不能包含链接');
      }
    }
  }
}

/// Conservative default: credentials can be embedded in arbitrary provider
/// headers/endpoints, so omit the entire credential-bearing setting container.
Map<String, dynamic> withoutBackupCredentials(Map<String, dynamic> backup) => {
      for (final entry in backup.entries)
        // A backend choice without its connection must not redirect an
        // existing WebDAV/S3 account when importing a credential-free backup.
        if (!isCredentialPreference(entry.key) && entry.key != 'syncProtocol')
          entry.key: entry.value,
    };

bool isCredentialPreference(String key) =>
    {
      'aiProviders',
      'privateLibrary_v1',
      'vectorModelConfig',
      'webdavInfo',
      's3Info',
      'ftpInfo',
      'sftpInfo',
      'remoteLibraryConnection',
      FtpConnectionStore.key,
      S3LibraryStore.key,
      'syncAiSettingsEncryptionPassword',
      'syncAiSettingsToWebdav'
    }.contains(key) ||
    ['aiConfig_', 'onlineTtsConfig_', 'translateServiceConfig_']
        .any(key.startsWith) ||
    RegExp(r'(apikey|api_key|secret|password|authorization|accessToken|refreshToken|(^|_)token($|_))',
            caseSensitive: false)
        .hasMatch(key);

void validatePreferencesBackup(Map<String, dynamic>? backup) {
  if (backup == null) return;
  if (backup['__prefsBackupVersion'] != 1) {
    throw const FormatException('不支持的备份设置版本');
  }
  for (final entry in backup.entries) {
    if (entry.key == '__prefsBackupVersion') continue;
    final data = entry.value;
    if (data is! Map) throw const FormatException('备份设置条目无效');
    final value = data['value'];
    final valid = switch (data['type']) {
      'bool' => value is bool,
      'int' => value is int,
      'double' => value is num && value.isFinite,
      'string' => value is String,
      'stringList' => value is List && value.every((item) => item is String),
      _ => false,
    };
    if (!valid) throw const FormatException('备份设置类型无效');
  }
}
