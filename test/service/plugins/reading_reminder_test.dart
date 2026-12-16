import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:modu_reader/widgets/plugins/reading_reminder_settings.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/plugin_manifest.dart';
import 'package:modu_reader/models/plugin_state.dart';
import 'package:modu_reader/service/plugins/plugin_host.dart';
import 'package:modu_reader/service/plugins/plugin_paths.dart';
import 'package:modu_reader/service/plugins/reading_reminder.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:modu_reader/service/plugins/plugin_developer_session.dart';
import 'package:modu_reader/service/plugins/plugin_packer.dart';

ReadPage page(int number, {int chapter = 1, int pages = 4, String? text}) => (
      chapter: chapter,
      page: number,
      pages: pages,
      href: 'ch$chapter',
      title: '第$chapter章',
      text: text ?? '正文$number',
      offset: (number - 1) * 3
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
      'only adjacent forward moves contribute, with no preview or repeated prompts',
      () {
    final tracker = ReadingReminder(ReminderUnit.characters, 5);
    tracker.visit(page(1), advanced: false);
    tracker.visit(page(2), advanced: true);
    expect(tracker.pending, isNull);
    tracker.visit(page(3, text: '未来'), advanced: true);
    expect(tracker.pending?.text, '正文1\n正文2');
    tracker.deferred = true;
    tracker.visit(page(4), advanced: true);
    expect(tracker.pending?.text, '正文1\n正文2');
    tracker.dismiss();
    tracker.visit(page(1), advanced: false);
    tracker.visit(page(2), advanced: true);
    tracker.visit(page(3), advanced: true);
    expect(tracker.pending, isNull);
    tracker.visit(page(1, chapter: 4), advanced: true);
    expect(tracker.pending, isNull);
  });
  test('per chapter and multi chapter boundaries ignore blank pages and pause',
      () {
    final tracker = ReadingReminder(ReminderUnit.perChapter, 2);
    for (final p in [1, 2, 3]) {
      tracker.visit(page(p), advanced: true);
    }
    expect(tracker.pending?.page, 2);
    tracker.dismiss();
    tracker.paused = true;
    tracker.visit(page(4), advanced: true);
    expect(tracker.pending, isNull);
    final grouped = ReadingReminder(ReminderUnit.chapters, 2);
    for (int i = 1; i <= 3; i++) {
      grouped.visit(page(1, chapter: i, pages: 1, text: '章节$i'),
          advanced: true);
      if (i < 3) expect(grouped.pending, isNull);
    }
    expect(grouped.pending?.text, '章节1\n章节2');
    final blank = ReadingReminder(ReminderUnit.characters, 1);
    blank.visit(page(1, text: '  \n '), advanced: false);
    blank.visit(page(2), advanced: true);
    expect(blank.pending, isNull);
  });
  test('long chapters share a bounded cross-chapter excerpt', () {
    final tracker = ReadingReminder(ReminderUnit.chapters, 2);
    for (int i = 1; i <= 3; i++) {
      tracker.visit(page(1, chapter: i, pages: 1, text: i.toString() * 8000),
          advanced: true);
    }
    expect(tracker.pending!.text.length, lessThanOrEqualTo(8000));
    expect(tracker.pending!.text, startsWith('1'));
    expect(tracker.pending!.text, endsWith('2'));
    expect(tracker.pending!.text, isNot(contains('3')));
  });
  testWidgets(
      'reminders require opt in, validate intervals and support pausing',
      (tester) async {
    ReminderResult? result;
    ReadingReminder? current;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () async {
                      result =
                          await showReminderSettings(context, 'Quiz', current);
                    },
                    child: const Text('Open'))))));
    Future<void> open() async {
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    await open();
    expect(find.text('200'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '0');
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull);
    await tester.enterText(find.byType(TextField), '500');
    await tester.pump();
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(result?.choice, ReminderChoice.save);
    expect(result?.interval, 500);
    current = ReadingReminder(result!.unit, result!.interval);
    await open();
    expect(find.text('500'), findsOneWidget);
    await tester.tap(find.text('Pause this session'));
    await tester.pumpAndSettle();
    expect(result?.choice, ReminderChoice.pause);
  });
  final source = Directory('docs/reading-quiz/package');
  final files = {
    for (final f in source.listSync().whereType<File>())
      f.uri.pathSegments.last: f.readAsStringSync()
  };
  test('reminders require book content and cannot opt into automatic execution',
      () {
    final manifest = PluginManifest.parse(files['manifest.json']!);
    final actions =
        manifest.contributions.whereType<ScriptActionContribution>();
    expect(actions.where((a) => a.readingReminder).single.id, 'quiz');
    for (final mode in ['selection', 'auto', 'missing']) {
      final json = jsonDecode(files['manifest.json']!);
      final item = json['contributes'][0];
      if (mode == 'selection') {
        item['surface'] = 'selection';
        item.remove('formats');
      }
      if (mode == 'auto') item['enabledSetting'] = 'auto';
      if (mode == 'missing') json['capabilities'].remove('book:content');
      expect(() => PluginManifest.parse(jsonEncode(json)),
          throwsA(isA<PluginInstallError>()));
    }
  });
  test(
      '1.3.16 developer session checks package digest without granting official trust',
      () async {
    SharedPreferences.setMockInitialValues(
        {'experimentalPluginsEnabled': true});
    await Prefs().initPrefs();
    await Prefs().savePluginState(PluginState.empty);
    await Prefs().savePluginPermissions({});
    final temp = await Directory.systemTemp.createTemp('modu_quiz_');
    final host = PluginHost(
        paths: PluginPaths(rootPath: '${temp.path}/plugins'),
        appVersionResolver: () async => '1.3.16');
    addTearDown(() async {
      host.dispose();
      await temp.delete(recursive: true);
    });
    await host.initialize();
    final session = PluginDeveloperSession(
        officialHost: host, cacheDirectory: () async => temp);
    addTearDown(session.dispose);
    await session.setEnabled(true);
    final packed = await PluginPacker.pack(source);
    final packagePath = Platform.environment['MODU_QUIZ_PACKAGE'];
    final file = packagePath != null
        ? File(packagePath)
        : await File('${temp.path}/quiz.moduplugin').writeAsBytes(packed.bytes);
    final preview = await session.preview(file);
    final result = await session.install(file, expectedSha256: preview.sha256);
    expect(result.record.status, PluginStatus.enabled);
    expect(session.host!.grantedPermissions(result.record.id), isEmpty);
    expect(host.byId(result.record.id), isNull);
    await session.host!.uninstall(result.record.id);
    await session.setEnabled(false);
  });
}
