import 'dart:convert';

import 'package:modu_reader/providers/tts_providers.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/tts_role_config.dart';
import 'package:modu_reader/widgets/settings/tts_role_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    await L10n.delegate.load(const Locale('zh'));
    await L10n.delegate.load(const Locale('en'));
  });

  Widget app(String locale, {int? bookId}) {
    final container = ProviderContainer(overrides: [
      ttsVoicesProvider.overrideWith((ref) async => const []),
    ]);
    addTearDown(container.dispose);
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: Locale(locale),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
            body: SingleChildScrollView(
          child: TtsRoleSettingsSection(bookId: bookId),
        )),
      ),
    );
  }

  for (final locale in ['zh', 'en']) {
    testWidgets('$locale: the system engine keeps the switch off',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Prefs().ttsService = 'system';
      await tester.pumpWidget(app(locale));
      await tester.pumpAndSettle();
      final toggle = find.byKey(const ValueKey('tts-role-enabled'));
      await tester.ensureVisible(toggle);
      expect(toggle, findsOneWidget);
      expect(tester.takeException(), isNull);
      // Voices are only offered once an online service can switch voices.
      expect(find.byKey(const ValueKey('tts-role-dialogue')), findsNothing);
    });
  }

  testWidgets('an online service enables the role switch', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Prefs().ttsService = 'edge';
    await Prefs().saveTtsRoleConfig(const TtsRoleConfig(
      enabled: true,
      narrationVoice: 'narrator',
      dialogueVoice: 'dialogue',
    ));
    await tester.pumpWidget(app('zh'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tts-role-narration')), findsOneWidget);
    expect(find.byKey(const ValueKey('tts-role-dialogue')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the switch follows a service change without leaving the page',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Prefs().ttsService = 'system';
    await tester.pumpWidget(app('zh'));
    await tester.pumpAndSettle();

    final toggle = find.byKey(const ValueKey('tts-role-enabled'));
    await tester.ensureVisible(toggle);
    // Disabled engine: tapping must not enable the feature.
    await tester.tap(toggle, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(Prefs().ttsRoleConfig.enabled, isFalse);

    // Switching to an online engine must re-enable it right away.
    Prefs().ttsService = 'edge';
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(Prefs().ttsRoleConfig.enabled, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a book can restore a global voice after overriding it',
      (tester) async {
    Prefs().ttsService = 'edge';
    await Prefs().saveTtsRoleConfig(const TtsRoleConfig(
        enabled: true,
        narrationVoice: 'global-narration',
        dialogueVoice: 'global-dialogue'));
    await Prefs().saveTtsRoleBookOverride(
        7, const TtsRoleBookOverride(enabled: true, dialogueVoice: 'custom'));
    await tester.pumpWidget(app('zh', bookId: 7));
    await tester.pumpAndSettle();
    final tile = find.byKey(const ValueKey('tts-role-book-dialogue'));
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    await tester.tap(find.text('跟随全局设置'));
    await tester.pumpAndSettle();
    expect(Prefs().ttsRoleBookOverride(7).dialogueVoice, isNull);
    expect(Prefs().ttsRoleConfigForBook(7).dialogueVoice, 'global-dialogue');
  });

  testWidgets('the per-book block appears only for a concrete book',
      (tester) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Prefs().ttsService = 'edge';
    await Prefs().saveTtsRoleConfig(const TtsRoleConfig(
      enabled: true,
      narrationVoice: 'narrator',
      dialogueVoice: 'dialogue',
    ));

    await tester.pumpWidget(app('zh'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tts-role-book-enabled')), findsNothing);

    await tester.pumpWidget(app('zh', bookId: 7));
    await tester.pumpAndSettle();
    final bookToggle = find.byKey(const ValueKey('tts-role-book-enabled'));
    await tester.ensureVisible(bookToggle);
    expect(bookToggle, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('per-role speeds are editable and persist', (tester) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Prefs().ttsService = 'edge';
    await Prefs().saveTtsRoleConfig(const TtsRoleConfig(
      enabled: true,
      narrationVoice: 'narrator',
      dialogueVoice: 'dialogue',
    ));

    await tester.pumpWidget(app('zh'));
    await tester.pumpAndSettle();
    final dialogueRate = find.byKey(const ValueKey('tts-role-dialogue-rate'));
    await tester.ensureVisible(dialogueRate);
    expect(dialogueRate, findsOneWidget);

    await tester.tap(dialogueRate);
    await tester.pumpAndSettle();
    final slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChanged!(1.2);
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();

    expect(Prefs().ttsRoleConfig.dialogueRate, closeTo(1.2, .001));
    expect(Prefs().ttsRoleConfig.narrationRate, 1.0);
    expect(find.text('×1.20'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'the AI preprocess character textbox shows only when enabled and persists',
      (tester) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Prefs().ttsService = 'edge';
    await Prefs().saveTtsRoleConfig(const TtsRoleConfig(
      enabled: true,
      narrationVoice: 'narrator',
      dialogueVoice: 'dialogue',
    ));

    await tester.pumpWidget(app('zh'));
    await tester.pumpAndSettle();
    final fieldKey = const ValueKey('tts-role-ai-preprocess-max-chars');
    // Toggle is off: no textbox.
    expect(find.byKey(fieldKey), findsNothing);

    final toggleTile = find.byKey(const ValueKey('tts-role-ai-preprocess'));
    await tester.ensureVisible(toggleTile);
    final toggle =
        find.descendant(of: toggleTile, matching: find.byType(Switch));
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    // Toggle on: textbox appears, seeded with the 6000 default.
    expect(find.byKey(fieldKey), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byKey(fieldKey)).controller!.text,
      '6000',
    );

    // Edit and commit with the keyboard, then verify persistence + clamping.
    await tester.enterText(find.byKey(fieldKey), '15000');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(Prefs().ttsRoleConfig.aiPreprocessMaxChars, 15000);

    // Turning the switch off hides the textbox again.
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.byKey(fieldKey), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dedicated AI provider switch shows the picker and persists',
      (tester) async {
    tester.view.physicalSize = const Size(360, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      'aiProviders': jsonEncode([
        {
          'id': 'prep-ai',
          'title': 'Preprocess AI',
          'url': 'https://prep.example/v1',
          'protocol': 'openai',
          'enabled': true,
          'apiKeys': [
            {'id': 'k1', 'key': 'sk-test', 'enabled': true},
          ],
          'model': 'prep-model',
        },
        {
          'id': 'other-ai',
          'title': 'Other AI',
          'url': 'https://other.example/v1',
          'protocol': 'openai',
          'apiKeys': [
            {'id': 'k2', 'key': 'sk-test', 'enabled': true},
          ],
          'model': 'other-model',
        },
      ]),
    });
    await Prefs().initPrefs();
    Prefs().ttsService = 'edge';
    await Prefs().saveTtsRoleConfig(const TtsRoleConfig(
      enabled: true,
      narrationVoice: 'narrator',
      dialogueVoice: 'dialogue',
      aiPreprocess: true,
    ));

    await tester.pumpWidget(app('zh'));
    await tester.pumpAndSettle();

    // Provider switch is hidden until preprocessing is on (it is on now).
    final providerTile =
        find.byKey(const ValueKey('tts-role-ai-preprocess-provider-enabled'));
    await tester.ensureVisible(providerTile);
    expect(providerTile, findsOneWidget);
    // Picker tile hidden while the switch is off.
    expect(find.byKey(const ValueKey('tts-role-ai-preprocess-provider')),
        findsNothing);

    await tester
        .tap(find.descendant(of: providerTile, matching: find.byType(Switch)));
    await tester.pumpAndSettle();
    // Enabling auto-picks the first configured provider and shows the picker.
    expect(find.byKey(const ValueKey('tts-role-ai-preprocess-provider')),
        findsOneWidget);
    expect(Prefs().ttsRoleConfig.aiPreprocessProviderEnabled, isTrue);
    expect(Prefs().ttsRoleConfig.aiPreprocessProviderId, 'prep-ai');

    final picker =
        find.byKey(const ValueKey('tts-role-ai-preprocess-provider'));
    await tester.ensureVisible(picker);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other AI'));
    await tester.pumpAndSettle();
    expect(Prefs().ttsRoleConfig.aiPreprocessProviderId, 'other-ai');
    expect(find.text('Other AI · other-model'), findsOneWidget);

    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('使用默认'));
    await tester.pumpAndSettle();
    expect(Prefs().ttsRoleConfig.aiPreprocessProviderEnabled, isFalse);
    expect(Prefs().ttsRoleConfig.aiPreprocessProviderId, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('role speed dialog fits landscape and cancel keeps the rate',
      (tester) async {
    tester.view.physicalSize = const Size(800, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Prefs().ttsService = 'edge';
    await Prefs().saveTtsRoleConfig(
        const TtsRoleConfig(enabled: true, dialogueRate: 1.2));
    await tester.pumpWidget(app('zh'));
    await tester.pumpAndSettle();
    final title = find.text('对话语速');
    await tester.ensureVisible(title);
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    tester.widget<Slider>(find.byType(Slider)).onChanged!(1.5);
    await tester.pump();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(Prefs().ttsRoleConfig.dialogueRate, 1.2);
    await tester.tap(title);
    await tester.pumpAndSettle();
    await tester.tap(find.text('重置'));
    await tester.pumpAndSettle();
    expect(Prefs().ttsRoleConfig.dialogueRate, 1);
    expect(tester.takeException(), isNull);
  });
}
