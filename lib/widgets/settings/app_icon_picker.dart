import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:flutter/material.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/app_icons.dart';
import 'package:modu_reader/utils/platform_utils.dart';
import 'package:modu_reader/widgets/settings/settings_tile.dart';

String _name(BuildContext context, AppIcon icon) => icon == AppIcon.green
    ? ModuStrings.text(context, '墨绿', 'Emerald')
    : icon.preset.label(Localizations.localeOf(context));

String _hint(BuildContext context) => switch (AnxPlatform.type) {
      AnxPlatformEnum.ios => ModuStrings.text(context, '更换主屏幕图标时，iOS 会显示系统提示。',
          'iOS shows an alert when the Home Screen icon changes.'),
      AnxPlatformEnum.android => ModuStrings.text(
          context,
          '桌面刷新可能需要几秒。部分桌面会重排图标。',
          'Your launcher may take a moment to refresh or reposition the icon.'),
      AnxPlatformEnum.macos => ModuStrings.text(context, '仅更改运行时的 Dock 图标。',
          'Changes the Dock icon while the app is running.'),
      AnxPlatformEnum.windows || AnxPlatformEnum.linux => ModuStrings.text(
          context,
          '仅更改窗口图标，桌面快捷方式保留默认图标。',
          'Changes the window icon. Shortcuts keep the default icon.'),
      AnxPlatformEnum.ohos => ModuStrings.text(
          context, '更改本机桌面图标。', 'Changes the home screen icon on this device.'),
    };

class AppIconTile extends AbstractSettingsTile {
  const AppIconTile({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Prefs(),
      builder: (context, _) {
        final icons = AppIcons.instance;
        final current = icons.resolve(icons.choice);
        return SettingsTile.navigation(
          title: Text(ModuStrings.text(context, '应用图标', 'App icon')),
          leading: Image.asset(current.asset, width: 32, height: 32),
          value: Text(icons.choice.follow
              ? ModuStrings.text(context, '跟随主题', 'Follow theme')
              : _name(context, current)),
          onPressed: (context) => showDialog<void>(
              context: context, builder: (_) => const AppIconPicker()),
        );
      });
}

class AppIconPicker extends StatefulWidget {
  const AppIconPicker({super.key});

  @override
  State<AppIconPicker> createState() => _AppIconPickerState();
}

class _AppIconPickerState extends State<AppIconPicker> {
  final icons = AppIcons.instance;
  late IconChoice choice = icons.choice;
  bool saving = false;
  bool failed = false;

  Future<void> _save() async {
    setState(() => saving = true);
    final ok = await icons.save(choice);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() {
        saving = false;
        failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final current = icons.resolve(choice);
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: Text(ModuStrings.text(context, '应用图标', 'App icon')),
      content: SizedBox(
        width: 372,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SwitchListTile.adaptive(
            key: const ValueKey('app-icon-follow'),
            contentPadding: EdgeInsets.zero,
            title: Text(ModuStrings.text(context, '跟随主题', 'Follow theme')),
            subtitle: Text(ModuStrings.text(context, '按主题色匹配，手动选择会关闭跟随。',
                'Matches the theme color. Picking an icon turns this off.')),
            value: choice.follow,
            onChanged: saving
                ? null
                : (value) => setState(() {
                      choice = (manual: choice.manual, follow: value);
                    }),
          ),
          const SizedBox(height: 12),
          Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final icon in AppIcon.values)
                  Semantics(
                    selected: current == icon,
                    button: true,
                    child: Material(
                      color: current == icon
                          ? colors.secondaryContainer
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(14),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: ValueKey('app-icon-${icon.name}'),
                        onTap: saving
                            ? null
                            : () => setState(() {
                                  choice = (manual: icon, follow: false);
                                }),
                        child: SizedBox(
                          width:
                              MediaQuery.sizeOf(context).width < 380 ? 74 : 86,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Column(children: [
                              Stack(children: [
                                Image.asset(icon.asset, width: 54, height: 54),
                                if (current == icon)
                                  PositionedDirectional(
                                      end: 0,
                                      bottom: 0,
                                      child: CircleAvatar(
                                          radius: 10,
                                          backgroundColor: colors.primary,
                                          child: Icon(Icons.check,
                                              color: colors.onPrimary,
                                              size: 16))),
                              ]),
                              const SizedBox(height: 4),
                              Text(_name(context, icon),
                                  textAlign: TextAlign.center,
                                  style:
                                      Theme.of(context).textTheme.labelMedium),
                            ]),
                          ),
                        ),
                      ),
                    ),
                  ),
              ]),
          const SizedBox(height: 14),
          Text(_hint(context), style: Theme.of(context).textTheme.bodySmall),
          if (failed)
            Text(
                ModuStrings.text(context, '图标未能更换，请稍后重试。',
                    'Could not change the icon. Try again later.'),
                style: TextStyle(color: colors.error)),
        ]),
      ),
      actions: [
        TextButton(
            onPressed: saving ? null : () => Navigator.pop(context),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel)),
        FilledButton(
            key: const ValueKey('app-icon-apply'),
            onPressed: saving ? null : _save,
            child: Text(ModuStrings.text(context, '应用', 'Apply'))),
      ],
    );
  }
}
