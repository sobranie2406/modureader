import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationDocumentsPath() async => path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
  @override
  Future<String?> getTemporaryPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late File file;
  late PathProviderPlatform oldPaths;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    dir = await Directory.systemTemp.createTemp('modu-log-writer-');
    file = File('${dir.path}/modu.log');
    oldPaths = PathProviderPlatform.instance;
  });

  tearDown(() async {
    await AnxLog.flush();
    AnxLog.logFile = null;
    PathProviderPlatform.instance = oldPaths;
    await dir.delete(recursive: true);
  });

  test('startup records are buffered until the log file is ready', () async {
    AnxLog.logFile = null;
    AnxLog.bootstrap();
    AnxLog.info('Early startup record');
    expect(file.existsSync(), isFalse);
    PathProviderPlatform.instance = _Paths(dir.path);
    await AnxLog.init();
    expect(file.readAsStringSync(), contains('Early startup record'));
  });

  test('newline structure survives writing and parsing', () async {
    AnxLog.logFile = file..writeAsStringSync('');
    AnxLog.bootstrap();
    AnxLog.severe('Upload failed\nsecond line', StateError('boom'));
    await AnxLog.flush();
    final line =
        file.readAsLinesSync().firstWhere((l) => l.contains('Upload failed'));
    expect(line, isNot(contains('\n')));
    final parsed = AnxLog.parse(line);
    expect(parsed.level, Level.SEVERE);
    expect(parsed.message, contains('Upload failed\nsecond line'));
    expect(parsed.message, contains('Bad state: boom'));
  });

  test('a write failure does not drop later logging', () async {
    AnxLog.bootstrap();
    AnxLog.logFile = File('${dir.path}/missing/dir/modu.log');
    expect(() => AnxLog.info('cannot be written'), returnsNormally);
    await AnxLog.flush();
    AnxLog.logFile = file..writeAsStringSync('');
    AnxLog.info('written after recovery');
    await AnxLog.flush();
    expect(file.readAsStringSync(), contains('cannot be written'));
    expect(file.readAsStringSync(), contains('written after recovery'));
  });

  test('bootstrap installs the listener only once', () async {
    AnxLog.logFile = file..writeAsStringSync('');
    AnxLog.bootstrap();
    AnxLog.bootstrap();
    AnxLog.info('single record');
    await AnxLog.flush();
    expect(
        file.readAsLinesSync().where((l) => l.contains('single record')).length,
        1);
  });

  test('preserves Windows paths, literal escapes, separators and real newlines',
      () {
    const msg = r'C:\reader\notes\novel.epub ^*^ \n' '\r\nsecond line';
    final encoded = AnxLog.formatRecord(LogRecord(Level.INFO, msg, 'test'));
    expect(encoded, isNot(contains('\n')));
    expect(AnxLog.parse(encoded).message, '[$msg]');
    expect(
        AnxLog.parse(r'INFO^*^ 2026-12-31 12:00:00^*^ [C:\reader\notes]')
            .message,
        r'[C:\reader\notes]');
  });

  test('writes a burst asynchronously in order and clears pending writes',
      () async {
    AnxLog.bootstrap();
    AnxLog.logFile = file..writeAsStringSync('');
    for (var i = 0; i < 30; i++) {
      AnxLog.info('Batch $i');
    }
    expect(file.lengthSync(), 0);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final lines = file.readAsLinesSync();
    expect(lines, hasLength(30));
    expect(lines.last, endsWith('[Batch 29]'));
    AnxLog.info('stale record');
    final first = AnxLog.flush();
    final clear = AnxLog.clear();
    AnxLog.info('after clear');
    await Future.wait([first, clear, AnxLog.flush()]);
    expect(file.readAsLinesSync().single, endsWith('[after clear]'));
  });

  test('rotates a large log on a record boundary and keeps the recent tail',
      () async {
    AnxLog.bootstrap();
    AnxLog.logFile = file;
    file.writeAsStringSync(
        'old\n${"字" * (AnxLog.maxFileBytes ~/ 3)}\nrecent\n');
    AnxLog.info('more');
    await AnxLog.flush();
    expect(file.lengthSync(), lessThanOrEqualTo(AnxLog.maxFileBytes));
    expect(file.readAsLinesSync().first, 'recent');
    expect(file.readAsLinesSync().last, endsWith('[more]'));
    expect(File('${file.path}.rotate').existsSync(), isFalse);
  });
}
