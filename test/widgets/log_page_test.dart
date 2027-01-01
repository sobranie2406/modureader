import 'dart:io';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/page/settings_page/subpage/log_page.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'package:modu_reader/utils/platform_utils.dart';
import 'package:modu_reader/service/tts/media_diagnostics.dart';
import 'package:modu_reader/service/feedback/detailed_runtime_log.dart';
import 'package:logging/logging.dart';
import 'package:modu_reader/utils/toast/common.dart';
import 'package:modu_reader/widgets/common/app_scroll_behavior.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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
  @override
  Future<String?> getDownloadsPath() async => path;
}

class _Picker extends FilePicker {
  String? output;
  bool fail = false;
  int calls = 0;
  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    calls++;
    if (fail) throw PlatformException(code: 'export_failed');
    return output;
  }
}

void main() {
  FilePicker.platform = _Picker();
  late Directory directory;
  late PathProviderPlatform oldPaths;
  late FilePicker oldPicker;
  late _Picker picker;
  late File log;
  const text = 'WARNING^*^2026-10-11 21:19:47^*^测试日志\n';

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    directory = await Directory.systemTemp.createTemp('modu-log-page-');
    oldPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(directory.path);
    oldPicker = FilePicker.platform;
    picker = _Picker();
    FilePicker.platform = picker;
    log = await File('${directory.path}/modu.log').writeAsString(text);
    AnxLog.logFile = log;
    DetailedRuntimeLog.clear();
    DetailedRuntimeLog.record(LogRecord(
        Level.INFO,
        'TTS media diagnostic: {"source":"android","event":"state","state":3,"canPause":true,"title":"PRIVATE BOOK"}',
        'test'));
  });
  tearDown(() async {
    AnxToast.fToast.removeCustomToast();
    AnxToast.fToast.removeQueuedCustomToasts();
    PathProviderPlatform.instance = oldPaths;
    FilePicker.platform = oldPicker;
    try {
      await directory.delete(recursive: true);
    } catch (_) {
      // Windows may briefly keep a handle on freshly exported log files;
      // the OS temp cleanup removes the directory later.
    }
  });

  Future<void> waitForLog(WidgetTester tester, String message,
      {bool visible = true}) async {
    await tester.runAsync(() async {
      for (var i = 0; i < 150; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
        if (find.text(message).evaluate().isNotEmpty == visible) return;
      }
    });
    expect(find.text(message), visible ? findsOneWidget : findsNothing);
  }

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      scrollBehavior: const AppScrollBehavior(),
      locale: const Locale('zh'),
      supportedLocales: L10n.supportedLocales,
      localizationsDelegates: L10n.localizationsDelegates,
      home: const LogPage(),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('分享日志').hitTestable(), findsOneWidget);
    expect(find.text('导出日志').hitTestable(), findsOneWidget);
    expect(find.text('格式化日志文本').hitTestable(), findsOneWidget);
    expect(find.text('清空日志').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  }

  if (AnxPlatform.type != AnxPlatformEnum.windows) {
    for (final outcome in ['success', 'cancel', 'error']) {
      testWidgets('log menu $outcome preserves original and stays on page',
          (tester) async {
        picker.output =
            outcome == 'success' ? '${directory.path}/export.txt' : null;
        picker.fail = outcome == 'error';
        await open(tester);
        await tester.runAsync(() async {
          await tester.tap(find.text('导出日志'));
          await tester.pumpAndSettle();
          // Let real filesystem IO complete outside the widget test's fake clock.
          for (var i = 0; i < 150; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
            await tester.pump(const Duration(milliseconds: 50));
            if (outcome == 'success'
                ? find.textContaining('保存成功').evaluate().isNotEmpty
                : picker.calls > 0) {
              break;
            }
          }
        });
        await tester.pumpAndSettle();
        expect(picker.calls, 1);
        expect(find.byType(LogPage), findsOneWidget);
        expect(log.readAsStringSync(), text);
        if (outcome == 'success') {
          final exported = File(picker.output!).readAsStringSync();
          if (MediaDiagnostics.enabled) {
            expect(exported, contains('"canPause":true'));
            expect(exported, isNot(contains('PRIVATE BOOK')));
            expect(exported, isNot(contains(text)));
          } else {
            expect(exported, endsWith(text));
          }
          expect(exported, contains('Current export environment'));
          expect(exported, contains('Modu version:'));
          expect(exported, contains('Device environment:'));
          expect(find.textContaining('保存成功'), findsOneWidget);
        } else if (outcome == 'error') {
          expect(find.textContaining('日志导出失败'), findsOneWidget);
        } else {
          expect(find.textContaining('保存成功'), findsNothing);
          expect(find.textContaining('saved null'), findsNothing);
        }
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
      });
    }
  }

  testWidgets('clear remains operable without popping the log page',
      (tester) async {
    await open(tester);
    await waitForLog(tester, '测试日志');
    await tester.tap(find.text('清空日志'));
    await tester.pumpAndSettle();
    await waitForLog(tester, '测试日志', visible: false);
    expect(find.byType(LogPage), findsOneWidget);
    expect(log.readAsStringSync(), isEmpty);
    expect(find.text('测试日志'), findsNothing);
    expect(picker.calls, 0);
  });

  testWidgets(
      'share sends only current-session diagnostics and preserves the raw log',
      (tester) async {
    DetailedRuntimeLog.record(LogRecord(
        Level.WARNING,
        'HTTP webdav_sync PUT HTTPS failed -> 405 (42 ms): badResponse',
        'Modu'));
    DetailedRuntimeLog.record(LogRecord(Level.INFO,
        'https://private.example/FAKE_PATH_TOKEN/PrivateTitle.epub', 'Modu'));
    File? shared;
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      scrollBehavior: const AppScrollBehavior(),
      locale: const Locale('zh'),
      supportedLocales: L10n.supportedLocales,
      localizationsDelegates: L10n.localizationsDelegates,
      home: LogPage(shareFileOverride: (file) async {
        shared = file;
      }),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('分享日志'));
      await tester.pump();
      for (var i = 0; i < 150 && shared == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump(const Duration(milliseconds: 20));
      }
    });
    await tester.pumpAndSettle();
    expect(shared, isNotNull);
    final content = shared!.readAsStringSync();
    expect(content, contains('Current export environment'));
    expect(content, contains('Modu version:'));
    expect(content, contains('"canPause":true'));
    expect(content, contains('"httpStatus":405'));
    expect(content, contains('"httpMethod":"PUT"'));
    for (final secret in [
      text,
      'PRIVATE BOOK',
      'private.example',
      'FAKE_PATH_TOKEN',
      'PrivateTitle.epub'
    ]) {
      expect(content, isNot(contains(secret)));
    }
    expect(log.readAsStringSync(), text);
    expect(find.byType(LogPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('format switch localizes display and defaults to on',
      (tester) async {
    const raw =
        'WARNING^*^2026-10-11 21:19:47^*^[Sync already in progress, skipping]\n';
    log.writeAsStringSync(raw);
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      scrollBehavior: const AppScrollBehavior(),
      locale: const Locale('zh'),
      supportedLocales: L10n.supportedLocales,
      localizationsDelegates: L10n.localizationsDelegates,
      home: const LogPage(),
    ));
    await tester.pumpAndSettle();
    await waitForLog(tester, '同步已在进行中，已跳过');
    // Default on: the page shows the localized description.
    expect(find.text('同步已在进行中，已跳过'), findsOneWidget);
    expect(find.text('[Sync already in progress, skipping]'), findsNothing);
    expect(Prefs().logFormatEnabled, isTrue);

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('格式化日志文本').hitTestable(), findsOneWidget);
    await tester.tap(find.text('格式化日志文本'));
    await tester.pumpAndSettle();
    expect(Prefs().logFormatEnabled, isFalse);
    expect(find.text('[Sync already in progress, skipping]'), findsOneWidget);
    expect(find.text('同步已在进行中，已跳过'), findsNothing);

    // Turning the display format off must never alter the stored raw log.
    expect(log.readAsStringSync(), raw);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('格式化日志文本'));
    await tester.pumpAndSettle();
    expect(Prefs().logFormatEnabled, isTrue);
    expect(find.text('同步已在进行中，已跳过'), findsOneWidget);
    Prefs().logFormatEnabled = true;
  });

  testWidgets('export stays raw even when formatted display is enabled',
      (tester) async {
    const raw =
        'WARNING^*^2026-10-11 21:19:47^*^[Sync already in progress, skipping]\n';
    log.writeAsStringSync(raw);
    picker.output = '${directory.path}/export.txt';
    await open(tester);
    await tester.runAsync(() async {
      await tester.tap(find.text('导出日志'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 150; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump(const Duration(milliseconds: 50));
        if (AnxPlatform.type == AnxPlatformEnum.windows) {
          if (Directory(directory.path).listSync().whereType<File>().any((f) =>
              f.path
                  .split(Platform.pathSeparator)
                  .last
                  .startsWith('Modu-Log-') &&
              f.lengthSync() > 0)) {
            break;
          }
        } else if (picker.output != null &&
            File(picker.output!).existsSync() &&
            File(picker.output!).lengthSync() > 0) {
          break;
        }
      }
    });
    await tester.pumpAndSettle();
    if (!MediaDiagnostics.enabled) {
      final File exportedFile;
      if (AnxPlatform.type == AnxPlatformEnum.windows) {
        exportedFile = Directory(directory.path)
            .listSync()
            .whereType<File>()
            .firstWhere((f) => f.path
                .split(Platform.pathSeparator)
                .last
                .startsWith('Modu-Log-'));
      } else {
        exportedFile = File(picker.output!);
      }
      final exported = exportedFile.readAsStringSync();
      expect(exported, contains('Sync already in progress, skipping'));
      expect(exported, isNot(contains('同步已在进行中，已跳过')));
    }
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });
}
