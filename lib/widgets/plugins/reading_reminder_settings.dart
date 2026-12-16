import 'package:flutter/material.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/plugins/reading_reminder.dart';

enum ReminderChoice { start, save, pause, off }

typedef ReminderResult = ({
  ReminderChoice choice,
  ReminderUnit unit,
  int interval
});

Future<ReminderResult?> showReminderSettings(
    BuildContext context, String name, ReadingReminder? current) {
  return showDialog<ReminderResult>(
      context: context, builder: (_) => _Settings(name, current));
}

class _Settings extends StatefulWidget {
  const _Settings(this.name, this.current);
  final String name;
  final ReadingReminder? current;
  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  late var unit = widget.current?.unit ?? ReminderUnit.characters;
  late final count =
      TextEditingController(text: (widget.current?.interval ?? 200).toString());
  @override
  void dispose() {
    count.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String t(String zh, String en) => ModuStrings.text(context, zh, en);
    final n = int.tryParse(count.text.trim()) ?? 0;
    final valid = n > 0 && n <= unit.maxInterval;
    void choose(ReminderChoice choice) =>
        Navigator.pop(context, (choice: choice, unit: unit, interval: n));
    return AlertDialog(
        scrollable: true,
        title: Text(widget.name),
        content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t('仅对本书生效。翻页时提醒，点击开始后插件才能读取片段。',
                  'For this book only. Remind on page turns. Start to share the excerpt with the plugin.')),
              const SizedBox(height: 16),
              DropdownButton<ReminderUnit>(
                  isExpanded: true,
                  value: unit,
                  items: [
                    DropdownMenuItem(
                        value: ReminderUnit.characters,
                        child: Text(t('每 N 字', 'Every N characters'))),
                    DropdownMenuItem(
                        value: ReminderUnit.perChapter,
                        child: Text(t('每章 N 次', 'N times per chapter'))),
                    DropdownMenuItem(
                        value: ReminderUnit.chapters,
                        child: Text(t('每 N 章', 'Every N chapters'))),
                  ],
                  onChanged: (value) {
                    if (value == null || value == unit) return;
                    setState(() {
                      unit = value;
                      count.text =
                          value == ReminderUnit.characters ? '200' : '1';
                    });
                  }),
              TextField(
                  controller: count,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                      labelText: t('间隔或次数', 'Interval or count'),
                      errorText: valid ? null : '1 – ${unit.maxInterval}')),
              if (widget.current != null) ...[
                if (!widget.current!.paused)
                  TextButton(
                      onPressed: () => choose(ReminderChoice.pause),
                      child: Text(t('本次阅读暂停', 'Pause this session'))),
                TextButton(
                    onPressed: () => choose(ReminderChoice.off),
                    child: Text(t('关闭本书提醒', 'Disable for this book'))),
              ],
            ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(t('取消', 'Cancel'))),
          TextButton(
              onPressed: () => choose(ReminderChoice.start),
              child: Text(t('立即开始', 'Start now'))),
          FilledButton(
              onPressed: valid ? () => choose(ReminderChoice.save) : null,
              child: Text(t('开启并保存', 'Enable and save'))),
        ]);
  }
}
