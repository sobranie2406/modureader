import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/theme_preset.dart';
import 'package:modu_reader/utils/platform_utils.dart';
import 'package:window_manager/window_manager.dart';

enum AppIcon {
  modu,
  green,
  ocean,
  purple,
  ink,
  sunset,
  pink;

  String get asset => 'assets/icon/modu-$name.png';
  ThemePreset get preset => builtInThemePresetById(name)!;

  static AppIcon forColor(int argb) {
    switch (builtInThemePresetForColor(argb)?.id) {
      case 'day':
      case 'night':
        return ocean;
      case 'dusk':
      case 'glare':
        return sunset;
    }
    // Platform launchers can only select bundled artwork.
    int distance(AppIcon icon) {
      final other = icon.preset.colorValue;
      int square(int shift) {
        final d = ((other >> shift) & 255) - ((argb >> shift) & 255);
        return d * d;
      }

      return square(16) + square(8) + square(0);
    }

    return values.reduce((a, b) => distance(a) <= distance(b) ? a : b);
  }
}

typedef IconChoice = ({AppIcon manual, bool follow});

class AppIcons {
  static const channel = MethodChannel('com.modu.reader/app_icon');
  static final instance = AppIcons();

  bool supported = !kIsWeb && !AnxPlatform.isIOS && !AnxPlatform.isOhos;
  bool _busy = false;
  bool _listening = false;
  AppIcon? _applied;
  Timer? _timer;
  int? _theme;

  IconChoice get choice {
    final stored = Prefs().prefs.getString(appIconChoiceKey) ?? '';
    final manual = AppIcon.values.asNameMap()[stored.split(':').last];
    return (manual: manual ?? AppIcon.modu, follow: stored.startsWith('auto:'));
  }

  AppIcon resolve(IconChoice selection) => selection.follow
      ? AppIcon.forColor(Prefs().themeColor.toARGB32())
      : selection.manual;

  Future<void> initialize() async {
    if (_listening) return;
    _listening = true;
    if (!kIsWeb && (AnxPlatform.isIOS || AnxPlatform.isOhos)) {
      try {
        supported = await channel.invokeMethod<bool>('supported') == true;
      } on Exception {
        supported = false;
      }
    }
    if (!_listening || !supported) return;
    if (!Prefs().prefs.containsKey(appIconChoiceKey)) {
      _applied = AppIcon.modu;
    }
    Prefs().addListener(_themeChanged);
    _themeChanged();
  }

  void dispose() {
    _listening = false;
    _theme = null;
    _timer?.cancel();
    Prefs().removeListener(_themeChanged);
  }

  void _themeChanged() {
    final color = Prefs().themeColor.toARGB32();
    if (_theme == color) return;
    _theme = color;
    _timer?.cancel();
    if (resolve(choice) != _applied) {
      _timer = Timer(const Duration(milliseconds: 400), refresh);
    }
  }

  Future<void> refresh() async {
    if (!supported ||
        _busy ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final icon = resolve(choice);
    if (icon == _applied) return;
    _busy = true;
    try {
      await _apply(icon);
    } on Exception catch (error) {
      debugPrint('App icon update failed: ${error.runtimeType}');
    } finally {
      _busy = false;
    }
    if (resolve(choice) != icon) await refresh();
  }

  Future<bool> save(IconChoice selection) async {
    if (!supported || _busy) return false;
    _busy = true;
    _timer?.cancel();
    final prefs = Prefs().prefs;
    final previous = prefs.getString(appIconChoiceKey);
    final raw = selection.follow
        ? 'auto:${selection.manual.name}'
        : selection.manual.name;
    try {
      await _apply(resolve(selection));
      if (!await prefs.setString(appIconChoiceKey, raw)) {
        throw PlatformException(code: 'icon_prefs');
      }
      Prefs().notifyExternalChange();
      return true;
    } on Exception catch (error) {
      debugPrint('App icon selection failed: ${error.runtimeType}');
      // SharedPreferences updates its cache before the platform write finishes.
      if (prefs.getString(appIconChoiceKey) != previous) {
        try {
          if (previous == null) {
            await prefs.remove(appIconChoiceKey);
          } else {
            await prefs.setString(appIconChoiceKey, previous);
          }
        } on Exception {
          debugPrint('Could not persist the previous icon choice');
        }
      }
      return false;
    } finally {
      _busy = false;
      unawaited(refresh());
    }
  }

  Future<void> _apply(AppIcon icon) async {
    if (_applied == icon) return;
    if (AnxPlatform.isWindows || AnxPlatform.isLinux) {
      await windowManager.setIcon(AnxPlatform.isWindows
          ? 'assets/icon/modu-${icon.name}.ico'
          : icon.asset);
    } else if (AnxPlatform.isMacOS) {
      final data =
          icon == AppIcon.modu ? null : await rootBundle.load(icon.asset);
      await channel.invokeMethod<void>('set',
          data?.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    } else {
      await channel.invokeMethod<void>('set', icon.name);
    }
    _applied = icon;
  }
}
