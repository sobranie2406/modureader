import 'package:flutter/material.dart';
import 'package:modu_reader/l10n/modu_strings.dart';

class BookmarkColors extends StatelessWidget {
  const BookmarkColors(
      {super.key,
      required this.value,
      required this.onChanged,
      this.filter = false});

  final String value;
  final ValueChanged<String> onChanged;
  final bool filter;

  @override
  Widget build(BuildContext context) {
    const colors = {
      'FF0000': ('红色', 'Red'),
      'FF8C00': ('橙色', 'Orange'),
      'FFD700': ('黄色', 'Yellow'),
      '00FF00': ('绿色', 'Green'),
      '66CCFF': ('蓝色', 'Blue'),
      'EB3BFF': ('紫色', 'Purple'),
      '000000': ('黑色', 'Black'),
      'E85D91': ('粉色', 'Pink'),
      '00897B': ('青色', 'Teal'),
      '6C63D9': ('靛色', 'Indigo'),
      'A66C3D': ('棕色', 'Brown')
    };
    return Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
      ChoiceChip(
        label: Text(filter
            ? ModuStrings.text(context, '全部', 'All')
            : ModuStrings.text(context, '无颜色', 'No color')),
        selected: value.isEmpty,
        onSelected: (_) => onChanged(''),
      ),
      for (final MapEntry(key: rgb, value: (zh, en)) in colors.entries)
        IconButton(
          tooltip: ModuStrings.text(context, zh, en),
          isSelected: value == rgb,
          onPressed: () => onChanged(value == rgb ? '' : rgb),
          icon: DecoratedBox(
            decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Color(int.parse('FF$rgb', radix: 16)),
                border:
                    Border.all(color: Theme.of(context).colorScheme.outline)),
            child: SizedBox.square(
                dimension: 26,
                child: value == rgb
                    ? Icon(Icons.check,
                        size: 20,
                        color: ThemeData.estimateBrightnessForColor(
                                    Color(int.parse('FF$rgb', radix: 16))) ==
                                Brightness.dark
                            ? Colors.white
                            : Colors.black)
                    : null),
          ),
        ),
    ]);
  }
}
