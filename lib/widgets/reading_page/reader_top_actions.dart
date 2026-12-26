import 'package:modu_reader/widgets/settings/setting_help_title.dart';
import 'dart:convert';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'package:modu_reader/widgets/reading_page/classical_translation_icon.dart';
import 'package:flutter/material.dart';

enum ReaderTopAction {
  quickMark,
  ai,
  translation,
  classical,
  search,
  bookmark,
  copy,
  details,
  gallery;

  String label(BuildContext context) => ModuStrings.text(
      context,
      [
        '快速标记',
        'AI 对话',
        '阅读翻译',
        '文言文翻译',
        '搜索',
        '书签',
        '复制章节',
        '书籍详情',
        '全书图片'
      ][index],
      [
        'Quick mark',
        'AI chat',
        'Reader translation',
        'Classical Chinese',
        'Search',
        'Bookmark',
        'Copy chapter',
        'Book details',
        'All images'
      ][index]);
  Widget get icon => this == classical
      ? const ClassicalTranslationIcon()
      : Icon([
          Icons.draw_outlined,
          Icons.auto_awesome,
          Icons.translate_outlined,
          Icons.translate,
          Icons.search,
          Icons.bookmark_border,
          Icons.copy,
          Icons.info_outline,
          Icons.photo_library_outlined
        ][index]);
}

class ReaderTopActionsConfig {
  ReaderTopActionsConfig({required this.order, required this.hidden});
  factory ReaderTopActionsConfig.parse(String json) {
    try {
      final map = jsonDecode(json) as Map;
      final names = map['order'] is List ? map['order'] as List : const [];
      final hidden = map['hidden'] is List ? map['hidden'] as List : const [];
      return ReaderTopActionsConfig(
          order: {
            for (final name in names)
              ...ReaderTopAction.values.where((a) => a.name == name),
            ...ReaderTopAction.values,
          }.toList(),
          hidden: ReaderTopAction.values
              .where((a) => hidden.contains(a.name))
              .toSet());
    } catch (_) {
      return ReaderTopActionsConfig(
          order: ReaderTopAction.values.toList(), hidden: {});
    }
  }
  final List<ReaderTopAction> order;
  final Set<ReaderTopAction> hidden;
  List<ReaderTopAction> visible(Iterable<ReaderTopAction> available) =>
      order.where((a) => !hidden.contains(a) && available.contains(a)).toList();
  String encode() => jsonEncode({
        'order': order.map((a) => a.name).toList(),
        'hidden': hidden.map((a) => a.name).toList()
      });
}

class ReaderTopActions extends StatelessWidget {
  const ReaderTopActions(
      {super.key,
      required this.readerWidth,
      required this.buttons,
      required this.actions,
      this.extraItems,
      this.extraChanges});
  final double readerWidth;
  final Map<ReaderTopAction, Widget> buttons;
  final Map<ReaderTopAction, VoidCallback?> actions;
  final List<PopupMenuEntry<ReaderTopAction>> Function(BuildContext)?
      extraItems;
  final Listenable? extraChanges;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Listenable.merge([Prefs(), extraChanges]),
      builder: (context, _) {
        final visible = ReaderTopActionsConfig.parse(Prefs().readerToolbar)
            .visible(buttons.keys);
        final extras = extraItems?.call(context) ?? const [];
        final capacity = (readerWidth * .4 / kMinInteractiveDimension).floor();
        final hasMore = visible.length > capacity || extras.isNotEmpty;
        final directCount =
            hasMore ? (capacity - 1).clamp(0, visible.length) : visible.length;
        return Row(mainAxisSize: MainAxisSize.min, children: [
          for (final action in visible.take(directCount))
            SizedBox.square(
                dimension: kMinInteractiveDimension, child: buttons[action]!),
          if (hasMore)
            SizedBox.square(
                dimension: kMinInteractiveDimension,
                child: PopupMenuButton<ReaderTopAction>(
                  key: const ValueKey('reader-top-more'),
                  tooltip: ModuStrings.text(context, '更多', 'More'),
                  icon: const Icon(Icons.more_vert),
                  clipBehavior: Clip.antiAlias,
                  popUpAnimationStyle: AppMotion.style,
                  onSelected: (action) => actions[action]?.call(),
                  itemBuilder: (_) => [
                    for (final action in visible.skip(directCount))
                      PopupMenuItem(
                          value: action,
                          enabled: actions[action] != null,
                          child: Row(children: [
                            action.icon,
                            const SizedBox(width: 12),
                            Flexible(child: Text(action.label(context)))
                          ])),
                    if (extras.isNotEmpty && visible.length > directCount)
                      const PopupMenuDivider(),
                    ...extras,
                  ],
                )),
        ]);
      });
}

class ReaderTopActionsSettings extends StatefulWidget {
  const ReaderTopActionsSettings({super.key});
  @override
  State<ReaderTopActionsSettings> createState() =>
      _ReaderTopActionsSettingsState();
}

class _ReaderTopActionsSettingsState extends State<ReaderTopActionsSettings> {
  late ReaderTopActionsConfig config =
      ReaderTopActionsConfig.parse(Prefs().readerToolbar);
  void save() {
    Prefs().readerToolbar = config.encode();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SettingHelp(
            title: Text(ModuStrings.text(context, "排列按钮", "Arrange buttons")),
            description: Text(ModuStrings.text(context, "拖动手柄排序，放不下的按钮收进“更多”。",
                "Drag the handles to reorder. Extra buttons appear in More."))),
        ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: config.order.length,
            onReorderItem: (oldIndex, newIndex) {
              config.order.insert(newIndex, config.order.removeAt(oldIndex));
              save();
            },
            itemBuilder: (context, index) {
              final action = config.order[index];
              return ListTile(
                  key: ValueKey(action),
                  leading: action.icon,
                  title: Text(action.label(context)),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Switch(
                        value: !config.hidden.contains(action),
                        onChanged: (value) {
                          value
                              ? config.hidden.remove(action)
                              : config.hidden.add(action);
                          save();
                        }),
                    ReorderableDragStartListener(
                        index: index,
                        child: const Padding(
                            padding: EdgeInsets.all(12),
                            child: Icon(Icons.drag_handle))),
                  ]));
            }),
      ]);
}
