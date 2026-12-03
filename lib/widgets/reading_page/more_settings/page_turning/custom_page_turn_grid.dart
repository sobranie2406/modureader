import 'package:flutter/material.dart';
import 'package:modu_reader/enums/page_turning_type.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/l10n/modu_strings.dart';

class CustomPageTurnGrid extends StatelessWidget {
  const CustomPageTurnGrid({
    super.key,
    required this.actions,
    required this.onChanged,
  }) : assert(actions.length == 9);

  final List<PageTurningType> actions;
  final void Function(int region, PageTurningType action) onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final options = {
      PageTurningType.prev: (
        label: l10n.pageTurnActionPrev,
        icon: Icons.arrow_back,
        tint: Colors.blue
      ),
      PageTurningType.menu: (
        label: l10n.pageTurnActionMenu,
        icon: Icons.menu,
        tint: Colors.green
      ),
      PageTurningType.next: (
        label: l10n.pageTurnActionNext,
        icon: Icons.arrow_forward,
        tint: Colors.red
      ),
      PageTurningType.contents: (
        label: ModuStrings.text(context, '打开目录', 'Open contents'),
        icon: Icons.menu_book_outlined,
        tint: Colors.deepPurple
      ),
      PageTurningType.none: (
        label: l10n.pageTurnActionNone,
        icon: Icons.block,
        tint: Colors.grey
      ),
    };

    Color fill(PageTurningType action) =>
        Color.alphaBlend(options[action]!.tint.withAlpha(100), colors.surface);

    Widget badge(PageTurningType action) => Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
              color: fill(action), borderRadius: BorderRadius.circular(4)),
          child: Icon(options[action]!.icon, size: 16, color: colors.onSurface),
        );

    Widget cell(int row, int column) {
      final index = row * 3 + column;
      final action = actions[index];
      final option = options[action]!;
      final position = ModuStrings.text(context,
          '第 ${row + 1} 行第 ${column + 1} 列', '(${row + 1}, ${column + 1})');
      return AspectRatio(
        aspectRatio: 1,
        child: Padding(
          padding: const EdgeInsets.all(.5),
          child: Material(
            color: fill(action),
            child: PopupMenuButton<PageTurningType>(
              tooltip: '$position · ${option.label}',
              position: PopupMenuPosition.under,
              onSelected: (value) {
                if (value != action) onChanged(index, value);
              },
              itemBuilder: (_) => [
                for (final entry in options.entries)
                  PopupMenuItem(
                    value: entry.key,
                    child: Semantics(
                      selected: entry.key == action,
                      child: Row(
                        children: [
                          badge(entry.key),
                          const SizedBox(width: 8),
                          Flexible(child: Text(entry.value.label)),
                          if (entry.key == action) ...[
                            const SizedBox(width: 8),
                            Icon(Icons.check, size: 18, color: colors.primary),
                          ],
                        ],
                      ),
                    ),
                  ),
              ],
              child: Center(
                  child: Icon(option.icon, size: 24, color: colors.onSurface)),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: SizedBox(
            width: 210,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Table(
                // Reader hit testing numbers physical regions from the top left.
                textDirection: TextDirection.ltr,
                children: [
                  for (var row = 0; row < 3; row++)
                    TableRow(children: [
                      for (var col = 0; col < 3; col++) cell(row, col)
                    ]),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          runSpacing: 6,
          children: [
            for (final entry in options.entries)
              if (actions.contains(entry.key))
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    badge(entry.key),
                    const SizedBox(width: 4),
                    Flexible(
                        child: Text(entry.value.label,
                            style: theme.textTheme.labelSmall)),
                  ],
                ),
          ],
        ),
      ],
    );
  }
}
