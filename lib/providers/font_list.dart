import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/main.dart';
import 'package:modu_reader/models/font_model.dart';
import 'package:modu_reader/service/installed_fonts.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'dart:io';

part 'font_list.g.dart';

@Riverpod(keepAlive: true)
class FontList extends _$FontList {
  @override
  Future<List<FontModel>> build() async {
    return await loadFonts();
  }

  Future<List<FontModel>> loadFonts() async {
    Directory fontDir = getFontDir();
    List<FontModel> fontList = [
      FontModel(
        label: L10n.of(navigatorKey.currentContext!).systemFont,
        name: 'system',
        path: '',
      ),
    ];

    final files = installedFontFiles(fontDir);
    for (int i = 0; i < files.length; i++) {
      File element = files[i];
      fontList.add(FontModel(
        label: installedFontDisplayName(element.uri.pathSegments.last),
        name: 'customFont$i',
        path: element.path.split(Platform.pathSeparator).last,
      ));
    }
    return fontList;
  }

  Future<void> refresh() async {
    state = AsyncData(await loadFonts());
  }
}
