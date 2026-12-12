import 'package:modu_reader/widgets/settings/setting_help_title.dart';
import 'package:modu_reader/widgets/common/color_picker_sheet.dart';
import 'package:modu_reader/models/text_color.dart';
import 'package:modu_reader/service/installed_fonts.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:modu_reader/widgets/settings/font_name_preview.dart';
import '../reader_menu_appearance.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import '../reader_menu_group.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/enums/convert_chinese_mode.dart';
import 'package:modu_reader/enums/reading_info.dart';
import 'package:modu_reader/enums/translation_mode.dart';
import 'package:modu_reader/enums/writing_mode.dart';
import 'package:modu_reader/enums/code_highlight_theme.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/reading_info.dart';
import 'package:modu_reader/page/reading_page.dart';
import 'package:modu_reader/page/settings_page/subpage/font_management.dart';
import 'package:modu_reader/widgets/common/anx_segmented_button.dart';
import 'package:flutter/material.dart';
import 'package:icons_plus/icons_plus.dart';
import 'reader_setting_availability.dart';

class ReadingMoreSettings extends StatefulWidget {
  const ReadingMoreSettings(
      {super.key,
      this.documentMode = false,
      this.bookKey,
      this.readerMenu = false});
  final bool documentMode;
  final String? bookKey;
  final bool readerMenu;

  @override
  State<ReadingMoreSettings> createState() => _ReadingMoreSettingsState();
}

class _ReadingMoreSettingsState extends State<ReadingMoreSettings> {
  Prefs get _stylePrefs => Prefs.forReading(widget.bookKey);
  final isReading =
      epubPlayerKey.currentState != null && epubPlayerKey.currentState!.mounted;

  @override
  Widget build(BuildContext context) {
    Widget convertChinese() {
      const iconStyle = TextStyle(fontSize: 16, fontWeight: FontWeight.bold);
      return StatefulBuilder(
        key: const ValueKey('reading-convert'),
        builder: (context, setState) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SettingHelp(
                title: Text(L10n.of(context).readingPageConvertChinese,
                    style: Theme.of(context).textTheme.titleMedium),
                description:
                    Text(L10n.of(context).readingPageConvertChineseTips),
              ),
              Row(
                children: [
                  Expanded(
                    child: AnxSegmentedButton<ConvertChineseMode>(
                      segments: [
                        SegmentButtonItem(
                          label: L10n.of(context).readingPageOriginal,
                          value: ConvertChineseMode.none,
                          icon: const Text("原", style: iconStyle),
                        ),
                        SegmentButtonItem(
                          label: L10n.of(context).readingPageSimplified,
                          value: ConvertChineseMode.t2s,
                          icon: const Text("简", style: iconStyle),
                        ),
                        SegmentButtonItem(
                          label: L10n.of(context).readingPageTraditional,
                          value: ConvertChineseMode.s2t,
                          icon: const Text("繁", style: iconStyle),
                        ),
                      ],
                      selected: {_stylePrefs.readingRules.convertChineseMode},
                      onSelectionChanged: (value) {
                        setState(() {
                          _stylePrefs.readingRules = _stylePrefs.readingRules
                              .copyWith(convertChineseMode: value.first);
                          epubPlayerKey.currentState
                              ?.changeReadingRules(_stylePrefs.readingRules);
                        });
                      },
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      );
    }

    // Widget bionicReading() {
    //   return StatefulBuilder(
    //     builder: (context, setState) => ListTile(
    //       contentPadding: EdgeInsets.zero,
    //       title: Text(L10n.of(context).readingPageBionicReading,
    //           style: Theme.of(context).textTheme.titleMedium),
    //       subtitle: GestureDetector(
    //         child: Text(
    //           textAlign: TextAlign.start,
    //           L10n.of(context).readingPageBionicReadingTips,
    //           style: const TextStyle(
    //             fontSize: 12,
    //             color: Color(0xFF666666),
    //             decoration: TextDecoration.underline,
    //           ),
    //         ),
    //       ),
    //       trailing: Switch(
    //         value: Prefs().readingRules.bionicReading,
    //         onChanged: (value) {
    //           setState(() {
    //             Prefs().readingRules =
    //                 Prefs().readingRules.copyWith(bionicReading: value);
    //             epubPlayerKey.currentState?
    //                 .changeReadingRules(Prefs().readingRules);
    //           });
    //         },
    //       ),
    //     ),
    //   );
    // }

    Widget columnCount() {
      return StatefulBuilder(
        key: const ValueKey('reading-columns'),
        builder: (context, setState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(L10n.of(context).readingPageColumnCount,
                style: Theme.of(context).textTheme.titleMedium),
            Row(
              children: [
                Expanded(
                  child: AnxSegmentedButton<int>(
                    segments: [
                      SegmentButtonItem(
                        label: L10n.of(context).readingPageAuto,
                        value: 0,
                        icon: const Icon(Icons.auto_awesome),
                      ),
                      SegmentButtonItem(
                        label: L10n.of(context).readingPageSingle,
                        value: 1,
                        icon: const Icon(EvaIcons.book),
                      ),
                      SegmentButtonItem(
                        label: L10n.of(context).readingPageDouble,
                        value: 2,
                        icon: const Icon(EvaIcons.book_open),
                      ),
                    ],
                    selected: {_stylePrefs.bookStyle.maxColumnCount},
                    onSelectionChanged: (value) {
                      setState(() {
                        final newBookStyle = _stylePrefs.bookStyle
                            .copyWith(maxColumnCount: value.first);
                        _stylePrefs.saveBookStyleToPrefs(newBookStyle);
                        epubPlayerKey.currentState?.changeStyle(newBookStyle);
                      });
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    Widget columnThreshold() {
      return StatefulBuilder(
        key: const ValueKey('reading-threshold'),
        builder: (context, setState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                    child: Text(L10n.of(context).readingPageColumnThreshold,
                        style: Theme.of(context).textTheme.titleMedium)),
                if (_stylePrefs.bookStyle.maxColumnCount == 0)
                  SettingHelpButton(
                      description:
                          Text(L10n.of(context).readingPageColumnThresholdTip)),
                const SizedBox(width: 8),
                Text(
                  '${_stylePrefs.bookStyle.columnThreshold.toInt()}px',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            Slider(
              value: _stylePrefs.bookStyle.columnThreshold,
              min: 400,
              max: 1200,
              divisions: 40,
              label: '${_stylePrefs.bookStyle.columnThreshold.toInt()}px',
              onChanged: _stylePrefs.bookStyle.maxColumnCount == 0
                  ? (value) {
                      setState(() {
                        final newBookStyle = _stylePrefs.bookStyle
                            .copyWith(columnThreshold: value);
                        _stylePrefs.saveBookStyleToPrefs(newBookStyle);
                        epubPlayerKey.currentState?.changeStyle(newBookStyle);
                      });
                    }
                  : null,
            ),
          ],
        ),
      );
    }

    Widget writingMode() {
      final player = widget.bookKey == null ? null : epubPlayerKey.currentState;
      Widget controls(BuildContext context, Widget? child) => Column(
            key: const ValueKey('reading-direction'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(L10n.of(context).readingPageWritingDirection,
                  style: Theme.of(context).textTheme.titleMedium),
              Row(
                children: [
                  Expanded(
                    child: AnxSegmentedButton<WritingModeEnum>(
                      segments: [
                        SegmentButtonItem(
                          label:
                              L10n.of(context).readingPageWritingDirectionAuto,
                          value: WritingModeEnum.auto,
                          icon: const Icon(EvaIcons.activity_outline),
                        ),
                        SegmentButtonItem(
                          label: L10n.of(context)
                              .readingPageWritingDirectionVertical,
                          value: WritingModeEnum.verticalRl,
                          icon: const Icon(Bootstrap.arrows_vertical),
                        ),
                        SegmentButtonItem(
                          label: L10n.of(context)
                              .readingPageWritingDirectionHorizontal,
                          value: WritingModeEnum.horizontalTb,
                          icon: const Icon(Bootstrap.arrows),
                        ),
                      ],
                      selected: {_stylePrefs.writingMode},
                      onSelectionChanged: (value) {
                        setState(() {
                          final newBookStyle =
                              _stylePrefs.bookStyle.copyWith(maxColumnCount: 1);
                          _stylePrefs.saveBookStyleToPrefs(newBookStyle);
                          _stylePrefs.writingMode = value.first;
                          epubPlayerKey.currentState?.changeStyle(newBookStyle);
                        });
                      },
                    ),
                  ),
                ],
              ),
              if (_stylePrefs.writingMode.isVertical ||
                  (_stylePrefs.writingMode == WritingModeEnum.auto &&
                      player?.writingMode.isVertical == true)) ...[
                SwitchListTile.adaptive(
                  key: const ValueKey('vertical-red-frame'),
                  contentPadding: EdgeInsets.zero,
                  title: SettingHelpTitle(
                      title: ModuStrings.text(
                          context, '竖排红色边框', 'Red frame for vertical reading'),
                      description: ModuStrings.text(
                          context,
                          '自定义排版时，正文栏距由行距控制。章节名在右侧，剩余页数和全书位置在左侧。',
                          'With reader styles, line height sets the spacing between ruled columns. The chapter is on the right and reading progress is on the left.')),
                  value: _stylePrefs.verticalRedFrame,
                  onChanged: (value) {
                    setState(() => _stylePrefs.verticalRedFrame = value);
                    epubPlayerKey.currentState?.changeReadingInfo();
                  },
                ),
              ],
              SwitchListTile.adaptive(
                key: const ValueKey('ignore-blank-paragraphs'),
                contentPadding: EdgeInsets.zero,
                title: Text(ModuStrings.text(
                    context, '忽略空白段落', 'Ignore blank paragraphs')),
                value: _stylePrefs.ignoreBlankParagraphs,
                onChanged: (value) {
                  setState(() => _stylePrefs.ignoreBlankParagraphs = value);
                  epubPlayerKey.currentState
                      ?.changeStyle(_stylePrefs.bookStyle);
                },
              ),
            ],
          );
      if (player == null) return controls(context, null);
      return ListenableBuilder(
          listenable: player.readingProgress, builder: controls);
    }

    Widget translationMode() {
      return StatefulBuilder(
        builder: (context, setState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Flexible(
                  child: Text(L10n.of(context).translationMode,
                      style: Theme.of(context).textTheme.titleMedium)),
              if (!isReading)
                SettingHelpButton(
                    description:
                        Text(L10n.of(context).readingPageTranslationModeTip)),
            ]),
            Row(
              children: [
                Expanded(
                  child: AnxSegmentedButton<TranslationModeEnum>(
                    enabled: isReading,
                    segments: [
                      SegmentButtonItem(
                        label: L10n.of(context).readingPageOriginal,
                        value: TranslationModeEnum.off,
                        icon: const Icon(Icons.translate_outlined),
                      ),
                      SegmentButtonItem(
                        label: L10n.of(context).translationOnly,
                        value: TranslationModeEnum.translationOnly,
                        icon: const Icon(Icons.g_translate),
                      ),
                      SegmentButtonItem(
                        label: L10n.of(context).bilingual,
                        value: TranslationModeEnum.bilingual,
                        icon: const Icon(Icons.compare),
                      ),
                    ],
                    selected: {
                      epubPlayerKey.currentState != null
                          ? Prefs().getBookTranslationMode(
                              epubPlayerKey.currentState!.widget.book.id)
                          : TranslationModeEnum.off
                    },
                    onSelectionChanged: (value) {
                      setState(() {
                        final currentBookId =
                            epubPlayerKey.currentState!.widget.book.id;
                        final newMode = value.first;

                        Prefs().setBookTranslationMode(currentBookId, newMode);

                        epubPlayerKey.currentState?.setTranslationMode(newMode);
                      });
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    Widget buildInfoDropdown(
      BuildContext context,
      String label,
      ReadingInfoEnum currentValue,
      Function(ReadingInfoEnum) onChanged,
    ) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          DropdownButton<ReadingInfoEnum>(
            isDense: true,
            isExpanded: true,
            value: currentValue,
            onChanged: (value) {
              if (value != null) {
                onChanged(value);
              }
            },
            underline: Container(),
            dropdownColor: ReaderMenuAppearance.translucent(context)
                ? ReaderMenuAppearance.background(
                    context, Theme.of(context).colorScheme.surfaceContainer)
                : Theme.of(context).colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(8),
            items: ReadingInfoEnum.values.map((info) {
              return DropdownMenuItem<ReadingInfoEnum>(
                value: info,
                child: Text(
                  info.getL10n(context),
                  overflow: TextOverflow.ellipsis,
                ),
              );
            }).toList(),
          ),
        ],
      );
    }

    Widget readingInfo() {
      return StatefulBuilder(
        builder: (context, setState) {
          void updateReadingInfo(ReadingInfoModel info) {
            _stylePrefs.readingInfo = info;
            epubPlayerKey.currentState?.changeReadingInfo();
          }

          Widget buildSettingSlider({
            required String label,
            required double value,
            required double min,
            required double max,
            required int divisions,
            required ValueChanged<double> onChanged,
          }) {
            return Row(
              children: [
                SizedBox(
                  width: 96,
                  child: Text(label),
                ),
                Expanded(
                  child: Slider(
                    value: value,
                    min: min,
                    max: max,
                    divisions: divisions,
                    label: value.toStringAsFixed(0),
                    onChanged: (newValue) {
                      setState(() {
                        onChanged(newValue);
                        epubPlayerKey.currentState?.changeReadingInfo();
                      });
                    },
                  ),
                ),
              ],
            );
          }

          Widget buildSectionSettings({
            required String anchor,
            required String title,
            required String verticalMarginLabel,
            required ReadingInfoSectionModel section,
            required ValueChanged<ReadingInfoSectionModel> onChanged,
          }) {
            return Column(
              key: ValueKey(anchor),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(
                      child: Text(title,
                          style: Theme.of(context).textTheme.titleMedium)),
                  TextButton.icon(
                    key: ValueKey('reading-info-reset-$title'),
                    icon: const Icon(Icons.restore, size: 18),
                    label: Text(
                        ModuStrings.text(context, '恢复默认', 'Restore default')),
                    onPressed: () async {
                      if (!await confirmColorReset(
                              context,
                              ModuStrings.text(context, "恢复默认字体、字号、颜色和不透明度？",
                                  "Reset the font, size, color and opacity?")) ||
                          !context.mounted) {
                        return;
                      }
                      setState(() => onChanged(section.copyWith(
                          font: '', fontSize: 10, color: '', opacity: null)));
                    },
                  ),
                ]),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: buildInfoDropdown(
                        context,
                        L10n.of(context).readingPageLeft,
                        section.left,
                        (value) {
                          setState(() {
                            onChanged(section.copyWith(left: value));
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: buildInfoDropdown(
                        context,
                        L10n.of(context).readingPageCenter,
                        section.center,
                        (value) {
                          setState(() {
                            onChanged(section.copyWith(center: value));
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: buildInfoDropdown(
                        context,
                        L10n.of(context).readingPageRight,
                        section.right,
                        (value) {
                          setState(() {
                            onChanged(section.copyWith(right: value));
                          });
                        },
                      ),
                    ),
                  ],
                ),
                buildSettingSlider(
                  label: verticalMarginLabel,
                  value: section.verticalMargin,
                  min: 0,
                  max: 80,
                  divisions: 40,
                  onChanged: (value) =>
                      onChanged(section.copyWith(verticalMargin: value)),
                ),
                buildSettingSlider(
                  label: L10n.of(context).readingPageLeftMargin,
                  value: section.leftMargin,
                  min: 0,
                  max: 80,
                  divisions: 40,
                  onChanged: (value) =>
                      onChanged(section.copyWith(leftMargin: value)),
                ),
                buildSettingSlider(
                  label: L10n.of(context).readingPageRightMargin,
                  value: section.rightMargin,
                  min: 0,
                  max: 80,
                  divisions: 40,
                  onChanged: (value) =>
                      onChanged(section.copyWith(rightMargin: value)),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(ModuStrings.text(context, '字体', 'Font')),
                  subtitle: FontNamePreview(
                      section.font.isEmpty
                          ? ModuStrings.text(context, '跟随正文', 'Follow body')
                          : section.font == 'system'
                              ? L10n.of(context).systemFont
                              : installedFontDisplayName(section.font),
                      filename: section.font),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final fonts = installedFontFiles(getFontDir());
                    final choices = <String, String>{
                      '': ModuStrings.text(context, '跟随正文', 'Follow body'),
                      'system': L10n.of(context).systemFont,
                      for (final file in fonts)
                        file.uri.pathSegments.last: installedFontDisplayName(
                            file.uri.pathSegments.last),
                    };
                    Widget dialog(BuildContext dialogContext) => SimpleDialog(
                          title: Text(
                              '$title · ${ModuStrings.text(context, '字体', 'Font')}'),
                          children: [
                            for (final entry in choices.entries)
                              SimpleDialogOption(
                                onPressed: () =>
                                    Navigator.pop(dialogContext, entry.key),
                                child: Row(children: [
                                  Expanded(
                                      child: FontNamePreview(entry.value,
                                          filename: entry.key)),
                                  if (section.font == entry.key)
                                    const Icon(Icons.check),
                                ]),
                              ),
                          ],
                        );
                    final font = isReading
                        ? await showReaderDialog<String>(
                            context: context, builder: dialog)
                        : await showDialog<String>(
                            context: context, builder: dialog);
                    if (font != null && context.mounted) {
                      setState(() => onChanged(section.copyWith(font: font)));
                    }
                  },
                ),
                ListTile(
                  key: ValueKey('reading-info-color-$title'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(ModuStrings.text(context, '字体颜色', 'Font colour')),
                  subtitle: Text(
                      section.color.isEmpty || !validTextColor(section.color)
                          ? ModuStrings.text(context, '跟随正文', 'Follow body')
                          : section.color.toUpperCase()),
                  trailing: CircleAvatar(
                      radius: 12,
                      backgroundColor: section
                          .textColor(Theme.of(context).colorScheme.onSurface)
                          .withAlpha(255)),
                  onTap: () async {
                    final color = await showRgbColorPicker(
                        context: context,
                        initialColor: section
                            .textColor(Theme.of(context).colorScheme.onSurface)
                            .withAlpha(255),
                        allowAlpha: false);
                    if (color == null || !context.mounted) {
                      return;
                    }
                    setState(() => onChanged(section.copyWith(
                        color:
                            '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase()}')));
                  },
                ),
                buildSettingSlider(
                  label: ModuStrings.text(context, '不透明度 (%)', 'Opacity (%)'),
                  value: section.textColor(Colors.black).a * 100,
                  min: 0,
                  max: 100,
                  divisions: 100,
                  onChanged: (value) =>
                      onChanged(section.copyWith(opacity: value / 100)),
                ),
                buildSettingSlider(
                  label: L10n.of(context).readingPageFontSize,
                  value: section.fontSize,
                  min: 8,
                  max: 24,
                  divisions: 16,
                  onChanged: (value) =>
                      onChanged(section.copyWith(fontSize: value)),
                ),
              ],
            );
          }

          final readingInfo = _stylePrefs.readingInfo;

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              buildSectionSettings(
                anchor: 'reading-header',
                title: L10n.of(context).readingPageHeaderSettings,
                verticalMarginLabel: L10n.of(context).readingPageTopMargin,
                section: readingInfo.header,
                onChanged: (section) {
                  updateReadingInfo(readingInfo.copyWith(header: section));
                },
              ),
              const Divider(),
              buildSectionSettings(
                anchor: 'reading-footer',
                title: L10n.of(context).readingPageFooterSettings,
                verticalMarginLabel: L10n.of(context).readingPageBottomMargin,
                section: readingInfo.footer,
                onChanged: (section) {
                  updateReadingInfo(readingInfo.copyWith(footer: section));
                },
              ),
            ],
          );
        },
      );
    }

    Widget manageFonts() => ListTile(
          key: const ValueKey('font-management'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.font_download_outlined),
          title: Text(ModuStrings.text(context, '字体管理', 'Font management')),
          trailing: const Icon(Icons.arrow_forward_ios),
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const FontManagementPage())),
        );

    /// 每日打卡：当天（跨书累计）阅读满 N 分钟才算完成打卡。
    /// 0 分钟即旧行为「打开书籍即打卡」。
    Widget dailyCheckIn() {
      return ListenableBuilder(
        key: const ValueKey('daily-check-in'),
        listenable: Prefs(),
        builder: (context, _) {
          final minutes = Prefs().dailyCheckInMinutes;
          final valueLabel = minutes == 0
              ? L10n.of(context).settingsDailyCheckInOff
              : L10n.of(context).settingsDailyCheckInMinutes('$minutes');
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                      child: Text(
                    L10n.of(context).settingsDailyCheckInSection,
                    style: Theme.of(context).textTheme.titleMedium,
                  )),
                  SettingHelpButton(
                      description:
                          Text(L10n.of(context).settingsDailyCheckInTip)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      valueLabel,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
              Slider(
                allowedInteraction: SliderInteraction.slideThumb,
                value: minutes.toDouble(),
                min: 0,
                max: 120,
                divisions: 24,
                label: valueLabel,
                onChanged: (value) {
                  Prefs().dailyCheckInMinutes = value.round();
                },
              ),
            ],
          );
        },
      );
    }

    Widget showLastReadingTime() {
      return ListenableBuilder(
        key: const ValueKey('last-reading-time'),
        listenable: Prefs(),
        builder: (context, _) {
          return ListTile(
            contentPadding: EdgeInsets.zero,
            title: SettingHelpTitle(
              title: ModuStrings.text(
                  context, '显示最后阅读时间', 'Show last reading time'),
              description: ModuStrings.text(
                  context,
                  '开启后，书籍数据详情页会显示每天最后一次阅读的结束时间。',
                  'Show the latest session end time for each day on the book detail page.'),
            ),
            trailing: Switch(
              value: _stylePrefs.showLastReadingTime,
              onChanged: (value) => _stylePrefs.showLastReadingTime = value,
            ),
          );
        },
      );
    }

    Widget codeHighlightTheme() {
      return StatefulBuilder(
        key: const ValueKey('reading-code-highlight'),
        builder: (context, setState) {
          final lightThemes = [
            CodeHighlightThemeEnum.defaultTheme,
            CodeHighlightThemeEnum.github,
            CodeHighlightThemeEnum.oneLight,
            CodeHighlightThemeEnum.materialLight,
          ];

          final darkThemes = [
            CodeHighlightThemeEnum.vsDark,
            CodeHighlightThemeEnum.oneDark,
            CodeHighlightThemeEnum.dracula,
            CodeHighlightThemeEnum.materialDark,
            CodeHighlightThemeEnum.nord,
            CodeHighlightThemeEnum.nightOwl,
            CodeHighlightThemeEnum.solarizedDark,
            CodeHighlightThemeEnum.atomDark,
          ];

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(L10n.of(context).codeHighlightTheme,
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              // Quick toggle: Off / Light / Dark
              Row(
                children: [
                  Expanded(
                    child: AnxSegmentedButton<String>(
                      segments: [
                        SegmentButtonItem(
                          label: L10n.of(context).codeHighlightOff,
                          value: 'off',
                          icon: const Icon(Icons.code_off),
                        ),
                        SegmentButtonItem(
                          label: L10n.of(context).codeHighlightLight,
                          value: 'light',
                          icon: const Icon(Icons.light_mode),
                        ),
                        SegmentButtonItem(
                          label: L10n.of(context).codeHighlightDark,
                          value: 'dark',
                          icon: const Icon(Icons.dark_mode),
                        ),
                      ],
                      selected: {
                        _stylePrefs.codeHighlightTheme ==
                                CodeHighlightThemeEnum.off
                            ? 'off'
                            : _stylePrefs.codeHighlightTheme.isLight
                                ? 'light'
                                : 'dark'
                      },
                      onSelectionChanged: (value) {
                        setState(() {
                          if (value.first == 'off') {
                            _stylePrefs.codeHighlightTheme =
                                CodeHighlightThemeEnum.off;
                          } else if (value.first == 'light') {
                            _stylePrefs.codeHighlightTheme =
                                CodeHighlightThemeEnum.defaultTheme;
                          } else {
                            _stylePrefs.codeHighlightTheme =
                                CodeHighlightThemeEnum.vsDark;
                          }
                          epubPlayerKey.currentState?.changeStyle(null);
                        });
                      },
                    ),
                  ),
                ],
              ),
              // Detailed theme selection (only show if not off)
              if (_stylePrefs.codeHighlightTheme !=
                  CodeHighlightThemeEnum.off) ...[
                const SizedBox(height: 16),
                // Light themes section
                if (_stylePrefs.codeHighlightTheme.isLight) ...[
                  Text(L10n.of(context).codeHighlightLightThemes,
                      style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: lightThemes.map((theme) {
                      final isSelected =
                          _stylePrefs.codeHighlightTheme == theme;
                      return ChoiceChip(
                        label: Text(theme.displayName),
                        selected: isSelected,
                        onSelected: (selected) {
                          if (selected) {
                            setState(() {
                              _stylePrefs.codeHighlightTheme = theme;
                              epubPlayerKey.currentState?.changeStyle(null);
                            });
                          }
                        },
                      );
                    }).toList(),
                  ),
                ],
                // Dark themes section
                if (_stylePrefs.codeHighlightTheme.isDark) ...[
                  Text(L10n.of(context).codeHighlightDarkThemes,
                      style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: darkThemes.map((theme) {
                      final isSelected =
                          _stylePrefs.codeHighlightTheme == theme;
                      return ChoiceChip(
                        label: Text(theme.displayName),
                        selected: isSelected,
                        onSelected: (selected) {
                          if (selected) {
                            setState(() {
                              _stylePrefs.codeHighlightTheme = theme;
                              epubPlayerKey.currentState?.changeStyle(null);
                            });
                          }
                        },
                      );
                    }).toList(),
                  ),
                ],
              ],
            ],
          );
        },
      );
    }

    if (!widget.readerMenu) {
      return Container(
        padding: const EdgeInsets.all(18),
        child: Column(children: [
          manageFonts(),
          const Divider(height: 20),
          dailyCheckIn(),
          const Divider(height: 20),
          showLastReadingTime(),
          const Divider(height: 20),
          ReaderSettingAvailability(
            enabled: !widget.documentMode,
            child: Column(children: [
              writingMode(),
              translationMode(),
              columnCount(),
              columnThreshold(),
              convertChinese(),
              const Divider(height: 15),
              codeHighlightTheme(),
              const Divider(height: 15),
              readingInfo(),
            ]),
          ),
        ]),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ReaderMenuGroup(
              padding: const EdgeInsets.all(12), child: manageFonts()),
          if (!_stylePrefs.usesBookReadingStyle)
            ReaderMenuGroup(
                padding: const EdgeInsets.all(12), child: dailyCheckIn()),
          ReaderMenuGroup(
              padding: const EdgeInsets.all(12), child: showLastReadingTime()),
          ReaderSettingAvailability(
              enabled: !widget.documentMode,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ReaderMenuGroup(
                      padding: const EdgeInsets.all(12),
                      child: Column(children: [
                        writingMode(),
                        columnCount(),
                        columnThreshold(),
                        convertChinese(),
                      ]),
                    ),
                    ReaderMenuGroup(
                        padding: const EdgeInsets.all(12),
                        child: codeHighlightTheme()),
                    ReaderMenuGroup(
                        padding: const EdgeInsets.all(12),
                        child: readingInfo()),
                  ])),
          // const Divider(height: 8),
          // bionicReading(),
        ],
      ),
    );
  }
}
