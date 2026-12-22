import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/page/settings_page/narrate.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'ttsService': 'openai',
      'onlineTtsConfig_openai': '{"key":"old-test-key"}',
    });
    await Prefs().initPrefs();
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      locale: Locale('en'),
      home: Scaffold(body: NarrateSettings()),
    )));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('selecting DeepSeek WebSocket preserves HTTP and OpenAI settings',
      (tester) async {
    await Prefs().saveOnlineTtsConfig('deepseek', {'key': 'http-only'});
    await Prefs().saveOnlineTtsConfig('xiaomi', {'voice': 'original-mimo'});
    await Prefs().saveOnlineTtsConfig('edge', {'voice': 'original-edge'});
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.ryanheise.audio_session'), (_) async => null);
    await open(tester);
    final menu = find.byKey(const ValueKey('tts-service-openai'));
    await tester.ensureVisible(menu);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('DeepSeek · WebSocket').last);
    await tester.pumpAndSettle();
    expect(Prefs().ttsService, 'deepseekWs');
    expect(find.text('wss://api.deepseek.com/v1/tools/tts'), findsOneWidget);
    final key = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'API Key');
    expect(tester.widget<TextField>(key).controller!.text, isEmpty);
    await tester.ensureVisible(key);
    await tester.enterText(key, 'ws-only');
    await tester.pumpAndSettle();
    await tap(tester, 'Save settings');
    expect(find.text('Speech settings saved'), findsOneWidget);
    expect(Prefs().getOnlineTtsConfig('deepseekWs')['key'], 'ws-only');
    expect(Prefs().getOnlineTtsConfig('deepseek')['key'], 'http-only');
    expect(Prefs().getOnlineTtsConfig('openai')['key'], 'old-test-key');
    expect(Prefs().getOnlineTtsConfig('xiaomi')['voice'], 'original-mimo');
    expect(Prefs().getOnlineTtsConfig('edge')['voice'], 'original-edge');
    expect(tester.takeException(), isNull);
  });
}
