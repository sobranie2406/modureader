import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/models/import_file_check.dart';
import 'package:modu_reader/service/md5_service.dart';
import 'package:modu_reader/utils/import_book.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  setUp(() async {
    final previous = documentPath;
    root = await Directory.systemTemp.createTemp('modu-import-');
    documentPath = root.path;
    addTearDown(() async {
      documentPath = previous;
      await root.delete(recursive: true);
    });
  });
  test('missing cover directory and invalid replacements keep a valid image',
      () async {
    final data =
        'data:image/png;base64,${base64Encode(await File('assets/icon/modu-modu.png').readAsBytes())}';
    final path = await saveImageToLocal(data, 'cover/test');
    final file = File(getBasePath(path));
    final original = await file.readAsBytes();
    for (final bad in ['**', 'dGVzdA==']) {
      await expectLater(
          saveImageToLocal('data:image/png;base64,$bad', 'cover/test'),
          throwsA(anything));
      expect(await file.readAsBytes(), original);
    }
    expect(await file.parent.list().length, 1);
    await File(getBasePath('conflict')).create();
    await expectLater(saveImageToLocal(data, 'conflict/test'),
        throwsA(isA<FileSystemException>()));
  });
  test('an unavailable file fails only its own import check', () async {
    final paths = ['${root.path}/missing.pdf', '${root.path}/unavailable.epub'];
    final checks = await MD5Service.checkImportFiles(paths);
    expect(checks.map((c) => c.filePath), paths);
    for (final check in checks) {
      await expectLater(check.stagedDigest(File(check.filePath)),
          throwsA(isA<FileSystemException>()));
    }
  });
  test('a checksum is tied to an unchanged staged copy', () async {
    final file = await File('${root.path}/input.pdf').writeAsString('abc');
    final check = ImportFileCheck(
        filePath: file.path,
        md5: await MD5Service.importDigest(file.path),
        isDuplicate: false,
        verifiedStat: await file.stat());
    expect(await check.stagedDigest(file), '900150983cd24fb0d6963f7d28e17f72');
    expect(
        await check.stagedDigest(File('${root.path}/different.pdf')), isNull);
    await file.writeAsString('replaced');
    await expectLater(
        check.stagedDigest(file), throwsA(isA<FileSystemException>()));
  });
  test(
      'metadata deadline includes stuck startup and response, with early errors',
      () async {
    final start = Completer<void>();
    final result = Completer<int>();
    const timeout = Duration(milliseconds: 20);
    await expectLater(
        waitForImportMetadata(() => start.future, Future.value(1),
            timeout: timeout),
        throwsA(isA<TimeoutException>()));
    await expectLater(
        waitForImportMetadata(() async {}, result.future, timeout: timeout),
        throwsA(isA<TimeoutException>()));
    await expectLater(
        waitForImportMetadata(
            () => start.future, Future<int>.error(FormatException()),
            timeout: timeout),
        throwsFormatException);
    start.complete();
    result.complete(2);
    expect(await waitForImportMetadata(() => start.future, result.future), 2);
  });
}
