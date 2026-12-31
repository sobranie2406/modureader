import 'package:flutter/material.dart';

class BookDetailTypography {
  // The bundled Source Han Serif subset covers only 3,500 common Han characters.
  static const _serifFallback = <String>[
    'Source Han Serif SC',
    'Noto Serif CJK SC',
    'Noto Serif SC',
    'Songti SC',
    'STSong',
    'SimSun',
    'Noto Serif CJK TC',
    'Songti TC',
    'PMingLiU',
    'SimSun-ExtB',
    'serif',
  ];

  static TextStyle title(BuildContext context) => TextStyle(
        fontSize: 24,
        fontFamily: 'SourceHanSerif',
        fontFamilyFallback: _serifFallback,
        fontWeight: FontWeight.bold,
        color: Theme.of(context).textTheme.bodyLarge!.color,
      );

  static TextStyle author(BuildContext context) => TextStyle(
        fontSize: 15,
        fontFamily: 'SourceHanSerif',
        fontFamilyFallback: _serifFallback,
        color: Theme.of(context).textTheme.bodyLarge!.color,
      );
}
