import 'dart:io';

import 'package:modu_reader/enums/bgimg_alignment.dart';
import 'package:modu_reader/enums/bgimg_type.dart';
import 'package:modu_reader/models/bgimg.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:modu_reader/utils/image_content_type.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'dart:ui' as ui;

part 'bgimg.g.dart';

final bgimgTimestampProvider =
    StateProvider<int>((ref) => DateTime.now().millisecondsSinceEpoch);

@Riverpod(keepAlive: true)
class Bgimg extends _$Bgimg {
  static const assetsImgPrefix = 'assets/images/bgimg/';

  @override
  List<BgimgModel> build() {
    final localImg = listLocal();

    return [
      BgimgModel(
          type: BgimgType.none, path: 'none', alignment: BgimgAlignment.center),
      ...localImg,
      // Built-in assets pairing: bg1+bg6, bg2+bg5, bg3+bg4
      BgimgModel(
          type: BgimgType.assets,
          path: '${assetsImgPrefix}bg1.jpg',
          nightPath: '${assetsImgPrefix}bg6.jpg',
          alignment: BgimgAlignment.bottom),
      BgimgModel(
          type: BgimgType.assets,
          path: '${assetsImgPrefix}bg2.jpg',
          nightPath: '${assetsImgPrefix}bg5.jpg',
          alignment: BgimgAlignment.center),
      BgimgModel(
          type: BgimgType.assets,
          path: '${assetsImgPrefix}bg3.jpg',
          nightPath: '${assetsImgPrefix}bg4.jpg',
          alignment: BgimgAlignment.center),
    ];
  }

  List<BgimgModel> listLocal() {
    final bgimgDir = getBgimgDir();
    if (!bgimgDir.existsSync()) {
      return [];
    }

    final files = bgimgDir.listSync().whereType<File>().toList();
    final fileNames =
        files.map((e) => e.path.split(Platform.pathSeparator).last).toList();

    // Filter out images with _night suffix, they will be used as paired images
    final dayImages = fileNames.where((name) => !_isNightImage(name)).toList();

    return dayImages.map((dayName) {
      final nightName = _getNightImageName(dayName);
      final hasNight = fileNames.contains(nightName);

      return BgimgModel(
        type: BgimgType.localFile,
        path: dayName,
        nightPath: hasNight ? nightName : null,
        alignment: BgimgAlignment.center,
      );
    }).toList();
  }

  /// Check if it is a night image (with _night suffix)
  bool _isNightImage(String fileName) {
    final nameWithoutExt = fileName.split('.').first;
    return nameWithoutExt.endsWith('_night');
  }

  /// Generate corresponding night image name based on day image name
  String _getNightImageName(String dayName) {
    final parts = dayName.split('.');
    if (parts.length < 2) return '${dayName}_night';
    final ext = parts.last;
    final nameWithoutExt = parts.sublist(0, parts.length - 1).join('.');
    return '${nameWithoutExt}_night.$ext';
  }

  void deleteBgimg(BgimgModel bgimgModel) {
    final bgimgDir = getBgimgDir();
    final path = bgimgDir.path + Platform.pathSeparator + bgimgModel.path;
    if (File(path).existsSync()) {
      File(path).deleteSync();
    }
    // Also delete night image
    if (bgimgModel.nightPath != null) {
      final nightPath =
          bgimgDir.path + Platform.pathSeparator + bgimgModel.nightPath!;
      if (File(nightPath).existsSync()) {
        File(nightPath).deleteSync();
      }
    }
    ref.invalidateSelf();
  }

  Future<bool?> importImg() => _pickBackground();
  Future<bool?> importNightImg(String dayImagePath) =>
      _pickBackground(dayImagePath);

  // Cancellation is distinct from a file that failed validation or copying.
  Future<bool?> _pickBackground([String? dayImagePath]) async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.image);
      if (result == null || result.files.isEmpty) return null;
      final path = result.files.single.path;
      if (path == null || path.isEmpty) return false;
      final bytes = await File(path).readAsBytes();
      final ext = switch (imageContentType(bytes)) {
        'image/jpeg' => 'jpg',
        'image/png' => 'png',
        'image/webp' => 'webp',
        'image/gif' => 'gif',
        'image/bmp' => 'bmp',
        'image/avif' => 'avif',
        _ => null,
      };
      if (ext == null) return false;
      final codec = await ui.instantiateImageCodec(bytes,
          targetWidth: 128, allowUpscaling: false);
      try {
        final frame = await codec.getNextFrame();
        frame.image.dispose();
      } finally {
        codec.dispose();
      }
      final name = dayImagePath == null
          ? '${DateTime.now().millisecondsSinceEpoch}.$ext'
          : _getNightImageName(dayImagePath);
      await File('${getBgimgDir().path}${Platform.pathSeparator}$name')
          .writeAsBytes(bytes);
      ref.invalidateSelf();
      return true;
    } catch (error) {
      AnxLog.info('Bgimg: Import failed: ${error.runtimeType}');
      return false;
    }
  }

  /// Delete night version of specified day image
  void removeNightImg(String dayImagePath) {
    final nightName = _getNightImageName(dayImagePath);
    final nightPath =
        '${getBgimgDir().path}${Platform.pathSeparator}$nightName';
    if (File(nightPath).existsSync()) {
      File(nightPath).deleteSync();
      ref.invalidateSelf();
    }
  }

  /// Swap day and night images (by renaming files)
  void swapBgimg(BgimgModel bgimgModel) {
    if (bgimgModel.nightPath == null) return;

    final bgimgDir = getBgimgDir().path;
    final dayPath = bgimgDir + Platform.pathSeparator + bgimgModel.path;
    final nightPath = bgimgDir + Platform.pathSeparator + bgimgModel.nightPath!;

    final dayFile = File(dayPath);
    final nightFile = File(nightPath);

    if (dayFile.existsSync() && nightFile.existsSync()) {
      final tempPath = '$dayPath.temp';
      dayFile.renameSync(tempPath);
      nightFile.renameSync(dayPath);
      File(tempPath).renameSync(nightPath);

      ref.read(bgimgTimestampProvider.notifier).state =
          DateTime.now().millisecondsSinceEpoch;
      ref.invalidateSelf();
    }
  }
}
