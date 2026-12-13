import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/service/app_icons.dart';
import 'package:modu_reader/utils/settings_search/settings_search_index.dart';
import 'package:modu_reader/widgets/settings/app_icon_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  const windows = MethodChannel('window_manager');
  final calls = <MethodCall>[];
  bool reject = false;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    calls.clear();
    reject = false;
    Future<Object?> handle(MethodCall call) async {
      if (call.method == 'supported') return true;
      calls.add(call);
      if (reject) throw PlatformException(code: 'unavailable');
      return null;
    }

    messenger.setMockMethodCallHandler(AppIcons.channel, handle);
    messenger.setMockMethodCallHandler(windows, handle);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(AppIcons.channel, null);
    messenger.setMockMethodCallHandler(windows, null);
  });

  test('Android icon has a transparent gap between MODU and the book', () {
    final file =
        File('android/app/src/main/res/mipmap-nodpi/ic_launcher_artwork.webp');
    final art = img.decodeWebP(file.readAsBytesSync())!;
    num alpha(double x, double y) =>
        art.getPixel((art.width * x).floor(), (art.height * y).floor()).a;
    expect(alpha(.5, .4), lessThan(16));
    expect(alpha(.4, .6), greaterThan(240));
  });

  test('Apple icons fill the iOS tile and respect the macOS icon grid', () {
    for (final icon in AppIcon.values) {
      final primary = icon == AppIcon.modu;
      final name = primary
          ? 'AppIcon'
          : 'Modu${icon.name[0].toUpperCase()}${icon.name.substring(1)}';
      final ios = img.decodePng(
          File('ios/Runner/Assets.xcassets/$name.appiconset/Modu-AppIcon.png')
              .readAsBytesSync())!;
      expect(ios.width, 1024);
      expect(ios.height, 1024);
      expect(ios.hasAlpha, isFalse);
      // A second rounded tile creates a sharp change near the top edge.
      final edge = ios.getPixel(512, 0);
      final inside = ios.getPixel(512, 60);
      for (var channel = 0; channel < 3; channel++) {
        expect((edge[channel] - inside[channel]).abs(), lessThan(25),
            reason: name);
      }
      final asset = primary
          ? 'AppIcon.appiconset/1024-mac.png'
          : '$name.imageset/$name.png';
      final mac = img.decodePng(
          File('macos/Runner/Assets.xcassets/$asset').readAsBytesSync())!;
      // Full-size artwork makes macOS add a second background.
      final inset = (mac.width * 100 / 1024).round();
      final mid = mac.height ~/ 2;
      expect(mac.getPixel(inset - 1, mid).a, 0, reason: name);
      expect(mac.getPixel(inset + 1, mid).a, 255, reason: name);
      expect(mac.getPixel(mac.width - inset, mid).a, 0, reason: name);
    }
  });

  test('each palette and scene resolves to an installed icon', () {
    for (final icon in AppIcon.values) {
      expect(AppIcon.forColor(icon.preset.colorValue), icon);
    }
    expect(AppIcon.forColor(0xff2e86ab), AppIcon.ocean);
    expect(AppIcon.forColor(0xff3b4a6b), AppIcon.ocean);
    expect(AppIcon.forColor(0xff8a6200), AppIcon.sunset);
    expect(AppIcon.forColor(0xffb4633a), AppIcon.sunset);
    expect(AppIcon.forColor(0xff2f70b1), AppIcon.ocean);
  });

  testWidgets(
      'off by default, follows only color changes and remembers the manual icon',
      (tester) async {
    final icons = AppIcons();
    await icons.initialize();
    addTearDown(icons.dispose);
    expect(icons.choice, (manual: AppIcon.modu, follow: false));
    await Prefs().saveThemeToPrefs(AppIcon.ocean.preset.colorValue);
    await tester.pump(const Duration(seconds: 1));
    expect(calls, isEmpty);
    expect(await icons.save((manual: AppIcon.pink, follow: false)), isTrue);
    expect(await icons.save((manual: AppIcon.pink, follow: true)), isTrue);
    expect(icons.resolve(icons.choice), AppIcon.ocean);
    expect(calls, hasLength(2));
    await Prefs().saveThemeToPrefs(AppIcon.green.preset.colorValue);
    await Prefs().saveThemeToPrefs(AppIcon.purple.preset.colorValue);
    Prefs().notifyExternalChange();
    await tester.pump(const Duration(seconds: 1));
    expect(calls, hasLength(3));
    expect(icons.resolve(icons.choice), AppIcon.purple);
    expect(
        await icons.save((manual: icons.choice.manual, follow: false)), isTrue);
    expect(icons.resolve(icons.choice), AppIcon.pink);
    expect(calls, hasLength(4));
    await icons.refresh();
    expect(calls, hasLength(4));
    expect(
        await Prefs().buildPrefsBackupMap(), isNot(contains(appIconChoiceKey)));
    await Prefs().applyPrefsBackupMap({
      appIconChoiceKey: {'type': 'string', 'value': 'auto:ocean'}
    });
    final reopened = AppIcons();
    await reopened.initialize();
    addTearDown(reopened.dispose);
    await tester.pump(const Duration(seconds: 1));
    expect(reopened.choice, (manual: AppIcon.pink, follow: false));
    expect(calls, hasLength(5));
  });

  testWidgets(
      'unsupported systems hide search and rejected changes preserve the last icon',
      (tester) async {
    final icons = AppIcons.instance;
    final original = icons.supported;
    addTearDown(() => icons.supported = original);
    icons.supported = false;
    expect(
        searchSettings('手动选择图标').map((e) => e.id), isNot(contains('app-icon')));
    expect(await icons.save((manual: AppIcon.ink, follow: false)), isFalse);
    expect(calls, isEmpty);
    icons.supported = true;
    expect(searchSettings('跟随主题').map((e) => e.id), contains('app-icon'));
    final controller = AppIcons();
    await controller.initialize();
    addTearDown(controller.dispose);
    reject = true;
    expect(
        await controller.save((manual: AppIcon.ink, follow: false)), isFalse);
    expect(controller.choice.manual, AppIcon.modu);
    expect(calls, hasLength(1));
  });

  testWidgets(
      'preview is reversible and manual selection leaves auto mode on a narrow phone',
      (tester) async {
    tester.view.physicalSize = const Size(320, 630);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await AppIcons.instance.initialize();
    addTearDown(AppIcons.instance.dispose);
    await tester
        .pumpWidget(const MaterialApp(home: Scaffold(body: AppIconTile())));
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.byType(AppIconTile));
    await tap(find.byKey(const ValueKey('app-icon-follow')));
    await tap(find.byKey(const ValueKey('app-icon-ink')));
    expect(
        tester
            .widget<SwitchListTile>(
                find.byKey(const ValueKey('app-icon-follow')))
            .value,
        isFalse);
    expect(calls, isEmpty);
    await tap(find.text('Cancel'));
    expect(calls, isEmpty);
    await tap(find.byType(AppIconTile));
    await tap(find.byKey(const ValueKey('app-icon-pink')));
    await tap(find.byKey(const ValueKey('app-icon-apply')));
    expect(AppIcons.instance.choice, (manual: AppIcon.pink, follow: false));
    expect(find.text(AppIcon.pink.preset.nameEn), findsOneWidget);
    expect(calls, hasLength(1));
  });
}
