import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/service/plugins/plugin_host_api.dart';
import 'package:modu_reader/service/plugins/plugin_reader_marks.dart';
import 'package:modu_reader/service/plugins/plugin_script_engine.dart';
import 'package:modu_reader/service/plugins/plugin_script_runtime.dart'
    show PluginScriptFailure;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:integration_test/integration_test.dart';
import 'package:modu_reader/utils/webView/webview_environment_boot.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// End-to-end proof that the marks API works against the **real** plugin
/// engine, not a test double.
///
/// This exists because of a concrete failure: every unit test supplies a fully
/// populated PluginHostServices, so a bug where the bridge passed an empty
/// service set stayed green across hundreds of tests and only a real run found
/// it. Here the script really executes in a Blob Worker inside WebView2, really
/// calls modu.books.segments through the real Dart host, really sends mark
/// ranges back, and the ranges it measured must land on the text the reader
/// reported.
///
/// Run:
///   flutter test integration_test/plugin_marks_e2e_test.dart -d windows
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a real plugin measures and publishes perspective marks',
      (tester) async {
    if (!Platform.isWindows) {
      fail('This end-to-end check runs on Windows only.');
    }
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();

    final root = await Directory.systemTemp.createTemp('modu-marks-e2e-');
    WebViewPluginScriptEngine? engine;
    try {
      expect(await WebViewEnvironment.getAvailableVersion(), isNotNull,
          reason: 'WebView2 runtime must be installed');
      WebViewEnvironmentBoot.instance.debugSetEnvironment(
          await WebViewEnvironment.create(
              settings: WebViewEnvironmentSettings(
                  userDataFolder: '${root.path}/webview')));

      // The fixture is exactly the shape this API exists for: a perspective
      // divider in the middle of a chapter.
      const chapter = '这是正文第一段，用于验证偏移。\n'
          '这是正文第二段，后面跟着视角分隔行。\n'
          '◆ 角色甲 ◆\n'
          '这是分隔行之后的正文。';

      final dividerAt = chapter.indexOf('◆ 角色甲 ◆');
      final readerAt = chapter.indexOf('这是分隔行之后');

      final published = <PluginMarkTable>[];
      final calls = <String>[];
      final api = PluginHostApi(
        pluginId: 'com.modu.pov-e2e',
        services: PluginHostServices(
          reader: PluginReaderSnapshot(
            book: Book.mock().copyWith(id: 1),
            chapter: 'chapter',
            segments: ({String? href, int from = 0, required int maxCharacters}) async =>
                PluginChapterSegments(
              href: 'ch1.xhtml',
              text: chapter,
              // The offset the reader reports for its live position.
              characterOffset: readerAt,
              truncated: false,
            ),
            publishMarks: published.add,
          ),
        ),
        storageRoot: Directory('${root.path}/data'),
      );

      // Probe the Dart host directly first. If this fails, the bridge and the
      // worker are innocent and the fault is in the host API's own guards.
      for (final probe in <String, Map<String, dynamic>>{
        'books.segments': <String, dynamic>{},
        'reader.publishMarks': <String, dynamic>{
          'href': 'ch1.xhtml',
          'revision': 'seg-1',
          'marks': [
            {
              'from': dividerAt,
              'to': chapter.length,
              'kind': 'badge',
              'label': {'zh-CN': '视角 · 角色甲', 'en': 'Character A'},
            }
          ],
        },
      }.entries) {
        try {
          await api.call(probe.key, probe.value);
          debugPrint('HOST PROBE OK ${probe.key}');
        } on PluginScriptFailure catch (failure) {
          debugPrint('HOST PROBE FAILED ${probe.key} code=${failure.code} '
              'stage=${failure.stage} detail=${failure.detail}');
          rethrow;
        }
      }

      // The probes above are a pre-check only; their table must not be counted
      // as the one the real worker publishes.
      published.clear();

      engine = WebViewPluginScriptEngine(captureDiagnostics: true);

      // The script is exactly what a real package entry would be: read the
      // chapter, find dividers, publish ranges.
      const source = r'''
var segments = await modu.books.segments({ maxCharacters: 12000 });
var text = segments.text || "";
var re = /^(?:◆|◇)[ 	◆◇]*(.{1,24}?)[ 	◆◇]*$/gm;
var cuts = [], m;
while ((m = re.exec(text)) !== null) {
  cuts.push({ at: m.index, name: m[1] });
  if (cuts.length >= 50) break;
}
var marks = [];
for (var i = 0; i < cuts.length; i++) {
  var to = i + 1 < cuts.length ? cuts[i + 1].at : text.length;
  marks.push({
    from: cuts[i].at, to: to, kind: "badge",
    label: { "zh-CN": "视角 · " + cuts[i].name, "en": cuts[i].name }
  });
}
var result = cuts.length
  ? await modu.reader.publishMarks({
      href: segments.href, revision: "seg-" + text.length, marks: marks })
  : { marks: 0 };
return {
  title: "pov",
  text: JSON.stringify({
    offset: segments.characterOffset,
    cuts: cuts.length,
    first: cuts.length ? cuts[0].name : null,
    startedAt: cuts.length ? cuts[0].at : -1,
    published: result.marks
  })
};
''';

      final result = await engine
          .execute(source, const {
            'settings': <String, Object?>{},
            'actionId': 'mark',
            'selection': '',
            'locale': 'zh-CN',
          }, onCall: (method, arguments) async {
        calls.add(method);
        try {
          final value = await api.call(method, arguments);
          debugPrint('WORKER CALL OK $method args=$arguments');
          return value;
        } on PluginScriptFailure catch (failure) {
          debugPrint('WORKER CALL FAILED $method code=${failure.code} '
              'stage=${failure.stage} detail=${failure.detail} '
              'args=$arguments');
          rethrow;
        }
      }).timeout(const Duration(seconds: 90));

      final text = result['text'] as String? ?? '';
      expect(text, isNotEmpty, reason: 'the script must produce a report');
      final report = jsonDecode(text) as Map<String, dynamic>;
      debugPrint('MARKS E2E REPORT $report  calls=$calls');

      // The worker really talked to the Dart host over the bridge.
      expect(calls, contains('books.segments'));
      expect(calls, contains('reader.publishMarks'));

      // The divider was found at its true offset in the chapter text.
      expect(report['cuts'], 1, reason: 'exactly one divider in the fixture');
      expect(report['first'], '角色甲');
      expect(report['startedAt'], dividerAt);
      expect(report['offset'], readerAt);
      expect(report['published'], 1);

      // The host kept the table and answers a lookup at the live position.
      expect(published, hasLength(1));
      final table = published.single;
      expect(table.href, 'ch1.xhtml');
      expect(table.badgeAt(readerAt)?.resolveLabel('zh-CN'), '视角 · 角色甲');
      // Before the divider the badge is a gap, so nothing is drawn there.
      expect(table.badgeAt(0), isNull);

      final diagnostics = engine.consoleLines;
      if (diagnostics.isNotEmpty) debugPrint('PLUGIN CONSOLE: $diagnostics');
      debugPrint('PLUGIN MARKS E2E PASS');
    } finally {
      await engine?.dispose().timeout(const Duration(seconds: 20),
          onTimeout: () {});
      WebViewEnvironmentBoot.instance.debugSetEnvironment(null);
      try {
        await root.delete(recursive: true);
      } catch (_) {
        // WebView2 may hold cache files briefly; the OS temp dir is disposable.
      }
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
