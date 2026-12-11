import 'package:modu_reader/utils/app_motion.dart';
import 'package:modu_reader/main.dart';
import 'package:modu_reader/widgets/settings/settings_section.dart';
import 'package:flutter/material.dart';
import 'package:modu_reader/widgets/common/container/filled_container.dart';

Widget settingsTitle({
  required Icon icon,
  required String title,
  required bool isMobile,
  required int id,
  required int selectedIndex,
  required Function setDetail,
  required Widget subPage,
  required List<String> subtitle,
}) {
  BuildContext context = navigatorKey.currentContext!;
  return FilledContainer(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: ListTile(
        key: ValueKey('settings-category-$id'),
        leading: icon,
        title: Text(title),
        trailing: const Icon(Icons.chevron_right),
        selected: !isMobile && selectedIndex == id,
        subtitle: Text(subtitle.join(' • ').replaceAll(' · ', ' • ')),
        onTap: () {
          if (!isMobile) {
            setDetail(subPage, id);
            return;
          }
          Navigator.push(
            context,
            MotionCupertinoPageRoute(builder: (context) => subPage),
          );
        },
      ));
}

Widget settingsSections({
  required List<AbstractSettingsSection> sections,
}) {
  // return SettingsList(sections: sections);
  return ListView.builder(
    itemCount: sections.length,
    itemBuilder: (context, index) {
      return sections[index];
    },
  );
}
