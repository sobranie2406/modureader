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

  test('newline structure survives writing and parsing', () {
    AnxLog.logFile = file..writeAsStringSync('');
    AnxLog.bootstrap();
    AnxLog.severe('Upload failed\nsecond line', StateError('boom'));
    final line =
        file.readAsLinesSync().firstWhere((l) => l.contains('Upload failed'));
    expect(line, isNot(contains('\n')));
    final parsed = AnxLog.parse(line);
    expect(parsed.level, Level.SEVERE);
    expect(parsed.message, contains('Upload failed\nsecond line'));
    expect(parsed.message, contains('Bad state: boom'));
  });

  test('a write failure does not drop later logging', () {
    AnxLog.bootstrap();
    AnxLog.logFile = File('${dir.path}/missing/dir/modu.log');
    expect(() => AnxLog.info('cannot be written'), returnsNormally);
    AnxLog.logFile = file..writeAsStringSync('');
    AnxLog.info('written after recovery');
    expect(file.readAsStringSync(), contains('written after recovery'));
  });

  test('bootstrap installs the listener only once', () {
    AnxLog.logFile = file..writeAsStringSync('');
    AnxLog.bootstrap();
    AnxLog.bootstrap();
    AnxLog.info('single record');
    expect(
        file.readAsLinesSync().where((l) => l.contains('single record')).length,
        1);
  });
}
