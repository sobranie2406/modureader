import 'package:modu_reader/widgets/reading_page/more_settings/auto_scroll_tile.dart';
import 'package:modu_reader/widgets/settings/setting_help_title.dart';
import 'package:modu_reader/utils/platform_utils.dart';
import '../reader_menu_group.dart';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/enums/page_turn_mode.dart';
import 'package:modu_reader/enums/page_turning_type.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/page/reading_page.dart';
import 'package:modu_reader/page/settings_page/reader_shortcuts.dart';
import 'package:modu_reader/utils/ui/status_bar.dart';
import 'package:modu_reader/widgets/common/anx_segmented_button.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/page_turning/diagram.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/page_turning/page_turn_dropdown.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/page_turning/types_and_icons.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/tap_only_page_turn_tile.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/long_press_selection_tile.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/scroll_page_percent_tile.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/scroll_auto_align_tile.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/continuous_scroll_tile.dart';
import 'package:flutter/material.dart';
import 'reader_setting_availability.dart';

class OtherSettings extends StatefulWidget {
  const OtherSettings(
      {super.key,
      this.showKeyboardShortcuts = false,
      this.documentMode = false,
      this.bookKey,
      this.readerMenu = false});
  final bool documentMode;
  final String? bookKey;
  final bool readerMenu;

  final bool showKeyboardShortcuts;

  @override
  State<OtherSettings> createState() => _OtherSettingsState();
}

class _OtherSettingsState extends State<OtherSettings> {
  Prefs get _stylePrefs => Prefs.forReading(widget.bookKey);
  @override
  Widget build(BuildContext context) {
    Widget ebookOnly(Widget child) =>
        ReaderSettingAvailability(enabled: !widget.documentMode, child: child);
    Widget screenTimeout() {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(
          L10n.of(context).readingPageScreenTimeout,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        leadingAndTrailingTextStyle: TextStyle(
          fontSize: 16,
          color: Theme.of(context).textTheme.bodyLarge!.color,
        ),
        subtitle: Row(
          children: [
            Text(L10n.of(context).commonMinutes(Prefs().awakeTime)),
            Expanded(
              child: Slider(
                  min: 0,
                  max: 60,
                  label: Prefs().awakeTime.toString(),
                  value: Prefs().awakeTime.toDouble(),
                  onChangeEnd: (value) => setState(() {
                        readingPageKey.currentState
                            ?.setAwakeTimer(value.toInt());
                      }),
                  onChanged: (value) => setState(() {
                        Prefs().awakeTime = value.toInt();
                      })),
            ),
          ],
        ),
      );
    }

    ListTile fullScreen() {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        trailing: Switch(
            value: AnxPlatform.isDesktop
                ? Prefs().readerFullscreen
                : Prefs().hideStatusBar,
            onChanged: (bool? value) => setState(() {
                  if (AnxPlatform.isDesktop) {
                    Prefs().saveReaderFullscreen(value!);
                    readingPageKey.currentState?.setReaderFullscreen(value);
                    return;
                  }
                  Prefs().saveHideStatusBar(value!);
                  if (value) {
                    hideStatusBar();
                  } else {
                    showStatusBar();
                  }
                })),
        title: Text(L10n.of(context).readingPageFullScreen),
      );
    }

    Widget pageTurningControl() {
      int currentType = Prefs().pageTurningType;
      ScrollController scrollController = ScrollController();
      PageTurnMode currentMode = PageTurnMode.fromCode(Prefs().pageTurnMode);

      return StatefulBuilder(builder: (
        BuildContext context,
        void Function(void Function()) setState,
      ) {
        void onTap(int index) {
          setState(() {
            Prefs().pageTurningType = index;
            currentType = index;
          });
        }

        void onModeChanged(Set<PageTurnMode> selected) {
          setState(() {
            currentMode = selected.first;
            Prefs().pageTurnMode = selected.first.code;
          });
        }

        void onCustomConfigChanged(int index, PageTurningType type) {
          List<int> config = Prefs().customPageTurnConfig;
          config[index] = type.index;
          Prefs().customPageTurnConfig = config;
        }

        return ListTile(
          contentPadding: EdgeInsets.zero,
          title: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                L10n.of(context).readingPagePageTurningMethod,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const Spacer(),
              AnxSegmentedButton<PageTurnMode>(
                segments: [
                  SegmentButtonItem(
                    value: PageTurnMode.simple,
                    label: L10n.of(context).pageTurnModeSimple,
                  ),
                  SegmentButtonItem(
                    value: PageTurnMode.custom,
                    label: L10n.of(context).pageTurnModeCustom,
                  ),
                ],
                selected: {currentMode},
                onSelectionChanged: onModeChanged,
              ),
            ],
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 12),
              if (currentMode == PageTurnMode.simple) ...[
                SizedBox(
                  height: 120,
                  child: ListView.builder(
                    controller: scrollController,
                    itemCount: pageTurningTypes.length,
                    shrinkWrap: true,
                    scrollDirection: Axis.horizontal,
                    itemBuilder: (context, index) {
                      return Padding(
                        padding: const EdgeInsets.all(8.0),
                        child: getPageTurningDiagram(
                          context,
                          pageTurningTypes[index],
                          pageTurningIcons[index],
                          currentType == index,
                          () {
                            onTap(index);
                          },
                        ),
                      );
                    },
                  ),
                ),
              ] else ...[
                Text(
                  L10n.of(context).customPageTurnConfig,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 8),
                Column(
                  children: [
                    for (int row = 0; row < 3; row++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8.0),
                        child: Row(
                          children: [
                            for (int col = 0; col < 3; col++)
                              Expanded(
                                child: Padding(
                                  padding: EdgeInsets.only(
                                    right: col < 2 ? 8.0 : 0,
                                  ),
                                  child: Builder(
                                    builder: (context) {
                                      int index = row * 3 + col;
                                      List<int> config =
                                          Prefs().customPageTurnConfig;
                                      return PageTurnDropdown(
                                        value: PageTurningType
                                            .values[config[index]],
                                        onChanged: (type) {
                                          if (type != null) {
                                            setState(() {
                                              onCustomConfigChanged(
                                                  index, type);
                                            });
                                          }
                                        },
                                      );
                                    },
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        );
      });
    }

    Widget autoTranslateSelection() {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        trailing: Switch(
          value: Prefs().autoTranslateSelection,
          onChanged: (bool value) => setState(() {
            Prefs().autoTranslateSelection = value;
          }),
        ),
        title: Text(L10n.of(context).readingPageAutoTranslateSelection),
      );
    }

    Widget autoMarkSelection() {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        trailing: Switch(
          value: Prefs().autoMarkSelection,
          onChanged: (bool value) => setState(() {
            Prefs().autoMarkSelection = value;
          }),
        ),
        title: SettingHelpTitle(
            title: L10n.of(context).readingPageAutoMarkSelection,
            description: L10n.of(context).readingPageAutoMarkSelectionTips),
      );
    }

    ListTile autoAdjustReadingTheme() {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: SettingHelpTitle(
            title: L10n.of(context).readingPageAutoAdjustReadingTheme,
            description:
                L10n.of(context).readingPageAutoAdjustReadingThemeTips),
        trailing: Switch(
          value: _stylePrefs.autoAdjustReadingTheme,
          onChanged: (bool value) => setState(() {
            if (!_stylePrefs.usesBookReadingStyle) {
              Prefs().readingNightMode = false;
            }
            _stylePrefs.autoAdjustReadingTheme = value;
            epubPlayerKey.currentState?.refreshReadingTheme();
          }),
        ),
      );
    }

    ListTile keyboardTurnPage() {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: AnxPlatform.isIOS
            ? SettingHelpTitle(
                title: L10n.of(context).readingPageVolumeKeyTurnPage,
                description: ModuStrings.text(context, "音量加翻上一页，音量减翻下一页。",
                    "Volume up turns back; volume down turns forward."))
            : Text(L10n.of(context).readingPageVolumeKeyTurnPage),
        trailing: Switch(
          value: Prefs().volumeKeyTurnPage,
          onChanged: (bool value) => setState(() {
            Prefs().volumeKeyTurnPage = value;
          }),
        ),
      );
    }

    ListTile swapPageTurnArea() {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: SettingHelpTitle(
            title: L10n.of(context).readingPageSwapPageTurnArea,
            description: L10n.of(context).readingPageSwapPageTurnAreaTips),
        trailing: Switch(
          value: Prefs().swapPageTurnArea,
          onChanged: (bool value) => setState(() {
            Prefs().swapPageTurnArea = value;
          }),
        ),
      );
    }

    ListTile showMenuOnHover() {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: SettingHelpTitle(
            title: L10n.of(context).readingPageShowMenuOnHover,
            description: L10n.of(context).readingPageShowMenuOnHoverTips),
        trailing: Switch(
          value: Prefs().showMenuOnHover,
          onChanged: (bool value) => setState(() {
            Prefs().showMenuOnHover = value;
          }),
        ),
      );
    }

    Widget group(List<Widget> children) {
      final content = Column(children: children);
      return widget.readerMenu
          ? ReaderMenuGroup(padding: const EdgeInsets.all(12), child: content)
          : content;
    }

    return Container(
      padding: EdgeInsets.symmetric(
          horizontal: widget.readerMenu ? 9 : 8, vertical: 8),
      child: Column(
        crossAxisAlignment: widget.readerMenu
            ? CrossAxisAlignment.stretch
            : CrossAxisAlignment.center,
        children: [
          group([
            fullScreen(),
            if (AnxPlatform.isAndroid || AnxPlatform.isIOS) keyboardTurnPage(),
            // if (PageTurnMode.fromCode(Prefs().pageTurnMode) ==
            //     PageTurnMode.simple)
            ebookOnly(swapPageTurnArea()),
            ebookOnly(showMenuOnHover()),
            autoAdjustReadingTheme(),
            ebookOnly(autoTranslateSelection()),
            ebookOnly(autoMarkSelection()),
          ]),
          group([
            LongPressSelectionTile(
              value: Prefs().longPressSelectParagraph,
              onChanged: (value) {
                setState(() => Prefs().longPressSelectParagraph = value);
                if (!widget.documentMode) {
                  epubPlayerKey.currentState?.changeStyle(null);
                }
              },
            ),
            screenTimeout(),
            ebookOnly(pageTurningControl()),
            if (widget.showKeyboardShortcuts)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: SettingHelpTitle(
                    title: ModuStrings.text(
                        context, '自定义按键', 'Keyboard shortcuts'),
                    description: ModuStrings.text(
                        context,
                        '翻页、菜单和朗读控制 · 支持多个按键',
                        'Pages, menu and narration · multiple bindings')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const ReaderShortcutsSettings())),
              ),
          ]),
          group([
            if (!widget.documentMode) AutoScrollTile(bookKey: widget.bookKey),
            ebookOnly(ContinuousScrollTile(
                bookKey: widget.bookKey,
                onChanged: (value) {
                  epubPlayerKey.currentState?.changeContinuousScroll(value);
                })),
            ebookOnly(ScrollPagePercentTile(
                bookKey: widget.bookKey,
                onChanged: (value) {
                  epubPlayerKey.currentState?.changeScrollPagePercent(value);
                })),
            ebookOnly(ScrollAutoAlignTile(
                bookKey: widget.bookKey,
                onChanged: (value) {
                  epubPlayerKey.currentState?.changeScrollAutoAlign(value);
                })),
            ebookOnly(TapOnlyPageTurnTile(
              value: Prefs().tapOnlyPageTurn,
              onChanged: (value) {
                setState(() => Prefs().tapOnlyPageTurn = value);
                epubPlayerKey.currentState?.changeStyle(null);
              },
            )),
          ]),
        ],
      ),
    );
  }
}
