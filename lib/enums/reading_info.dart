import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:flutter/material.dart';

enum ReadingInfoEnum {
  none,
  chapterTitle,
  chapterProgress,
  chapterPageProgress,
  bookProgress,
  bookPageProgress,
  battery,
  time,
  batteryAndTime,
}

extension ReadingInfoL10n on ReadingInfoEnum {
  String getL10n(BuildContext context) {
    switch (this) {
      case ReadingInfoEnum.none:
        return L10n.of(context).commonNone;
      case ReadingInfoEnum.chapterTitle:
        return L10n.of(context).readingPageReadingInfoChapterTitle;
      case ReadingInfoEnum.battery:
        return L10n.of(context).readingPageReadingInfoBattery;
      case ReadingInfoEnum.time:
        return L10n.of(context).readingPageReadingInfoTime;
      case ReadingInfoEnum.batteryAndTime:
        return L10n.of(context).readingPageReadingInfoBatteryAndTime;
      case ReadingInfoEnum.chapterProgress:
        return L10n.of(context).readingPageReadingInfoChapterProgress;
      case ReadingInfoEnum.chapterPageProgress:
        return L10n.of(context).readingPageReadingInfoChapterPageProgress;
      case ReadingInfoEnum.bookProgress:
        return L10n.of(context).readingPageReadingInfoBookProgress;
      case ReadingInfoEnum.bookPageProgress:
        return ModuStrings.text(context, '全书页码', 'Pages in this book');
    }
  }
}

extension ReadingInfoEnumJson on ReadingInfoEnum {
  String toJson() {
    return name;
  }

  static ReadingInfoEnum fromJson(String json) {
    return ReadingInfoEnum.values.firstWhere((e) => e.name == json);
  }
}
