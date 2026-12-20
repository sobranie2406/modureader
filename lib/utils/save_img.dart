import 'dart:convert';

import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/main.dart';
import 'package:modu_reader/utils/image_content_type.dart';
import 'package:modu_reader/utils/platform_utils.dart';
import 'package:modu_reader/utils/save_file_to_download.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'package:modu_reader/utils/toast/common.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:saver_gallery/saver_gallery.dart';

class SaveImg {
  static const _androidGallery = MethodChannel('com.modu.reader/image_gallery');

  static Future<bool> requestStoragePer() async {
    await Permission.storage.request();
    PermissionStatus status = await Permission.storage.status;
    if (status == PermissionStatus.denied ||
        status == PermissionStatus.permanentlyDenied) {
      SmartDialog.show(
        useSystem: true,
        animationType: SmartAnimationType.centerFade_otherSlide,
        builder: (BuildContext context) {
          return AlertDialog(
            title: Text(L10n.of(context).storagePermissionDenied),
            content: Text(L10n.of(context).storagePermissionDenied),
            actions: [
              TextButton(
                onPressed: () async {
                  openAppSettings();
                },
                child: Text(L10n.of(context).gotoAuthorize),
              )
            ],
          );
        },
      );
      return false;
    } else {
      return true;
    }
  }

  static Future<bool> requestPhotoPer() async {
    await Permission.photos.request();
    PermissionStatus status = await Permission.photos.status;
    if (status == PermissionStatus.denied ||
        status == PermissionStatus.permanentlyDenied) {
      SmartDialog.show(
        useSystem: true,
        animationType: SmartAnimationType.centerFade_otherSlide,
        builder: (BuildContext context) {
          return AlertDialog(
            title: Text(L10n.of(context).commonAttention),
            content: Text(L10n.of(context).galleryPermissionDenied),
            actions: [
              TextButton(
                onPressed: () async {
                  openAppSettings();
                },
                child: Text(L10n.of(context).gotoAuthorize),
              )
            ],
          );
        },
      );
      return false;
    } else {
      return true;
    }
  }

  static Future<bool> saveImg(
    Uint8List img,
    String extension,
    String name,
  ) =>
      _saveWithFeedback('$name.$extension', () async {
        final result = await SaverGallery.saveImage(
          img,
          fileName: '$name.$extension',
          skipIfExists: false,
        );
        return result.isSuccess;
      });

  static Future<bool> _saveWithFeedback(
      String fileName, Future<bool> Function() save) async {
    final context = navigatorKey.currentContext;
    final l10n = context == null ? null : L10n.of(context);
    if (l10n != null) SmartDialog.showLoading(msg: l10n.commonSaving);
    var success = false;
    try {
      success = await save();
    } catch (err) {
      AnxLog.severe('Image save failed: $err');
    } finally {
      if (l10n != null) SmartDialog.dismiss(status: SmartStatus.loading);
    }
    if (context != null && context.mounted && l10n != null) {
      AnxToast.show(
          success ? '「$fileName」${l10n.commonSaved}' : l10n.commonFailed);
    }
    return success;
  }

  static Future<bool> androidImgSaver(
    Uint8List img,
    String extension,
    String name,
  ) async {
    // Android rejects .octet-stream even when the original JPEG displays fine.
    final detected = imageContentType(img);
    final type =
        switch ((detected ?? extension).toLowerCase().split('/').last) {
      'jpeg' || 'pjpeg' => 'jpg',
      'x-png' => 'png',
      'svg+xml' => 'svg',
      'x-icon' || 'vnd.microsoft.icon' => 'ico',
      final value => value,
    };
    final safeName = StringBuffer();
    var nameBytes = 0;
    final sanitized =
        name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f\x7f]'), '_');
    for (final rune in sanitized.runes.take(55)) {
      final character = String.fromCharCode(rune);
      nameBytes += utf8.encode(character).length;
      if (nameBytes > 104) break;
      safeName.write(character);
    }
    final timestamp = DateTime.now().microsecondsSinceEpoch;
    final fileName = '${safeName}_$timestamp.$type';
    try {
      final sdkInt = (await DeviceInfoPlugin().androidInfo).version.sdkInt;
      if (sdkInt < 29 && !await requestStoragePer()) return false;
    } catch (err) {
      AnxLog.severe('Image storage permission check failed: $err');
      final context = navigatorKey.currentContext;
      if (context != null && context.mounted) {
        AnxToast.show(L10n.of(context).commonFailed);
      }
      return false;
    }
    return _saveWithFeedback(fileName, () async {
      return await _androidGallery.invokeMethod<bool>('save', {
            'fileName': fileName,
            'image': img,
          }) ??
          false;
    });
  }

  // windows just save the image to the download path
  static Future<bool> windowsImgSaver(
    Uint8List img,
    String extension,
    String name,
  ) async {
    String? path = await saveFileToDownload(
      bytes: img,
      fileName: '$name.$extension',
      mimeType: 'image/$extension',
    );
    if (path == null) {
      return false;
    }
    AnxToast.show(
        '「$name.$extension」${L10n.of(navigatorKey.currentContext!).commonSaved}');
    return true;
  }

  static Future<bool> iosImgSaver(
    Uint8List img,
    String extension,
    String name,
  ) async {
    return await saveImg(img, extension, name);
  }

  static Future<bool> downloadImg(
    Uint8List img,
    String extension,
    String name,
  ) async {
    String picName =
        "Modu_${name}_${DateTime.now().toString().replaceAll(RegExp(r'[- :]'), '').split('.').first}";
    switch (AnxPlatform.type) {
      case AnxPlatformEnum.android:
        return await androidImgSaver(img, extension, 'Modu_$name');
      case AnxPlatformEnum.linux:
      case AnxPlatformEnum.windows:
      case AnxPlatformEnum.macos:
        return await windowsImgSaver(img, extension, picName);
      case AnxPlatformEnum.ohos:
      case AnxPlatformEnum.ios:
        return await iosImgSaver(img, extension, name);
    }
  }
}
