import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/providers/sync.dart';
import 'package:modu_reader/utils/webdav/test_webdav.dart';
import 'package:modu_reader/widgets/settings/settings_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

int _connectionCheck = 0;

AbstractSettingsTile webdavSwitch(
    BuildContext context, Function setState, WidgetRef ref) {
  return SettingsTile.switchTile(
    key: const ValueKey('sync-cloud-enable'),
    leading: const Icon(Icons.cached),
    initialValue: Prefs().webdavStatus,
    onToggle: (bool value) async {
      final check = ++_connectionCheck;
      setState(() {
        Prefs().saveWebdavStatus(value);
      });
      if (value) {
        bool result = await testEnableWebdav();
        if (check != _connectionCheck || !Prefs().webdavStatus) return;
        if (!result) {
          Prefs().saveWebdavStatus(false);
          if (context.mounted) setState(() {});
        } else if (context.mounted) {
          Sync().init();
          chooseDirection(ref);
        }
      }
    },
    title: Text(ModuStrings.text(context, '开启云端同步', 'Enable cloud sync')),
  );
}
