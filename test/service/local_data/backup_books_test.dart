import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:modu_reader/models/custom_css_profile.dart';
import 'package:modu_reader/service/ocr/document_reflow_store.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/page/settings_page/sync.dart';
import 'package:modu_reader/service/book_local_sources.dart';
import 'package:modu_reader/service/book_source_actions.dart';
import 'package:modu_reader/service/local_data/backup_safety.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  for (final mode in ['owned', 'linked', 'copied', 'removed']) {
    test('backup round trip $mode', () async {
      final root = await Directory.systemTemp.createTemp('modu-review-');
      final originalPath = documentPath;
      addTearDown(() async {
        documentPath = originalPath;
        await BookSources.initialize(Directory('${root.path}/reset'));
        await root.delete(recursive: true);
      });
      final doc = await Directory('${root.path}/doc').create();
      await Directory('${doc.path}/file').create();
      documentPath = doc.path;
      final file =
          await File('${root.path}/test.pdf').writeAsString('test bytes');
      final book = Book.mock().copyWith(
          filePath: 'file/book.pdf',
          md5: md5.convert(await file.readAsBytes()).toString());
      await BookSources.initialize(doc);
      if (mode == 'linked' || mode == 'copied') {
        await BookSources.store!
            .save(book.md5, book.filePath, kind: 'linked', locator: file.path);
        if (mode == 'copied') await copyLinkedBookToLibrary(book);
      } else {
        await file.copy('${doc.path}/file/book.pdf');
        await BookSources.store!.save(book.md5, book.filePath,
            kind: 'internal', locator: book.filePath);
        if (mode == 'removed') await removeBookFromDevice(book);
      }
      final db = await databaseFactoryFfi.openDatabase('${root.path}/src.db');
      await db.execute(
          'CREATE TABLE tb_books(id INTEGER,create_time TEXT,file_path TEXT, cover_path TEXT, is_deleted INTEGER, file_md5 TEXT)');
      for (final t in [
        'tb_notes',
        'tb_reading_time',
        'tb_themes',
        'tb_groups'
      ]) {
        await db.execute('CREATE TABLE $t(id INTEGER)');
      }
      await db.insert('tb_books', {
        'id': book.id,
        'create_time': book.createTime.toIso8601String(),
        'file_path': book.filePath,
        'cover_path': '',
        'is_deleted': 0,
        'file_md5': book.md5
      });
      await db.close();

      final manifest =
          await readBackupBooks(File(db.path), factory: databaseFactoryFfi);
      Future<String> export() async {
        final inputs = await resolveBackupInputs(manifest, doc.path);
        final prefs = await File('${root.path}/modu_shared_prefs.json')
            .writeAsString('{}');
        return compute(createZipFile, <String, dynamic>{
          'books': inputs,
          'supportPath': root.path,
          'snapshotPath': db.path,
          'documentPath': doc.path,
          'tempPath': root.path,
          'prefsBackupFilePath': prefs.path,
        });
      }

      if (mode == 'removed') {
        await expectLater(
            export(),
            throwsA(isA<FormatException>().having(
                (e) => e.message, 'missing file', contains('book.pdf'))));
        return;
      }
      final key = customCssBookKey(book);
      final store = DocumentReflowStore(key, directory: root);
      final original = await store.save(
          DocumentReflowPage(page: 0, ocr: true, rawText: 'Original text'), '');
      await store.saveEdit(original, 'Corrected text');
      await DocumentReflowStore('private', directory: root).save(original, '');
      final zip = await export();
      final stage = await Directory('${root.path}/out').create();
      await extractZipFile({'zipFilePath': zip, 'destinationPath': stage.path});
      final verified =
          await validateBackupDatabase(stage, factory: databaseFactoryFfi);
      expect(await File('${stage.path}/book_sources.json').exists(), false);
      expect((await Directory('${stage.path}/file').list().toList()).length, 1);
      expect(await DocumentReflowStore('private', directory: stage).read(0, ''),
          isNull);
      await removeBookFromDevice(book);
      await BookSources.store!
          .save(null, 'file/other', kind: 'linked', locator: file.path);
      final t = BackupDirectoryTransaction();
      final support = Directory('${root.path}/new-support');
      await t.stageReflow(stage, support, verified);
      await t.stage(stage, {'file': Directory('${doc.path}/file')});
      await t.commit(
          applySettings: () => BookSources.store!.restoreInternal({
                for (final b in verified)
                  BookLocalSources.identity(b.hash, b.path): b.path,
              }));
      await BookSources.initialize(doc);
      expect(book.isRemovedLocally, false);
      expect(await File(book.fileFullPath).readAsString(), 'test bytes');
      expect(BookSources.store!.read(null, 'file/other')?['kind'], 'linked');
      expect(
          (await DocumentReflowStore(key, directory: support).read(0, ''))
              ?.text,
          'Corrected text');
      for (final broken in ['', 'test']) {
        await File('${stage.path}/file/book.pdf').writeAsString(broken);
        await expectLater(
            validateBackupDatabase(stage, factory: databaseFactoryFfi),
            throwsFormatException);
        await File(book.fileFullPath).writeAsString(broken);
        await expectLater(export(), throwsFormatException);
      }
    });
  }
}
