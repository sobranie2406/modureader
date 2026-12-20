import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/utils/save_img.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const deviceInfo = MethodChannel('dev.fluttercommunity.plus/device_info');
  const album = MethodChannel('com.modu.reader/image_gallery');
  const permissions = MethodChannel('flutter.baseflow.com/permissions/methods');
  const plugin = MethodChannel('saver_gallery');

  void androidVersion(int sdk) {
    messenger.setMockMethodCallHandler(
        deviceInfo,
        (_) async => {
              for (final key in [
                'board',
                'bootloader',
                'brand',
                'device',
                'display',
                'fingerprint',
                'hardware',
                'host',
                'id',
                'manufacturer',
                'model',
                'product',
                'tags',
                'type',
                'serialNumber',
              ])
                key: '',
              'isPhysicalDevice': false,
              'isLowRamDevice': false,
              'version': {
                'sdkInt': sdk,
                'codename': 'REL',
                'incremental': '',
                'release': '',
              },
            });
  }

  tearDown(() {
    for (final channel in [album, permissions, deviceInfo, plugin]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  test('Android sends original bytes and a safe name to its gallery writer',
      () async {
    androidVersion(35);
    final bytes = Uint8List.fromList([0x52, 0x49, 0x46, 0x46]);
    messenger.setMockMethodCallHandler(permissions, (_) async {
      fail('Modern Android gallery saves need no storage permission');
    });
    messenger.setMockMethodCallHandler(plugin, (_) async {
      fail('Android must not pass through the bitmap-reencoding plugin');
    });
    messenger.setMockMethodCallHandler(album, (call) async {
      expect(call.method, 'save');
      expect(call.arguments['fileName'], matches(r'^书_卷_一_\d+\.webp$'));
      expect(call.arguments['image'], bytes);
      return true;
    });
    expect(await SaveImg.androidImgSaver(bytes, 'WEBP', '书:卷/一'), isTrue);
  });

  test('Android saves the original EPUB bytes using the detected image type',
      () async {
    androidVersion(35);
    final images = {
      'jpg': [0xff, 0xd8, 0xff, 0xe1],
      'png': [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a],
      'gif': ascii.encode('GIF89a'),
      'webp': ascii.encode('RIFF1234WEBP'),
      'bmp': ascii.encode('BM'),
    };
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(album, (call) async {
      calls.add(call);
      return true;
    });
    for (final entry in images.entries) {
      final bytes = Uint8List.fromList(entry.value);
      for (final declared in ['octet-stream', 'png']) {
        expect(await SaveImg.androidImgSaver(bytes, declared, '书名'), isTrue);
        final args = calls.removeLast().arguments;
        expect(args['fileName'], endsWith('.${entry.key}'));
        expect(args['image'], bytes);
      }
    }
  });

  test('Android preserves the timestamp when truncating a long book title',
      () async {
    androidVersion(37);
    final names = <String>[];
    messenger.setMockMethodCallHandler(album, (call) async {
      names.add(call.arguments['fileName'] as String);
      return true;
    });
    final bytes = Uint8List.fromList([1]);
    final title = List.filled(60, '📖').join();

    expect(await SaveImg.androidImgSaver(bytes, 'png', 'Modu_$title'), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 2));
    expect(await SaveImg.androidImgSaver(bytes, 'png', 'Modu_$title'), isTrue);

    expect(names.toSet(), hasLength(2));
    for (final name in names) {
      expect(name, matches(RegExp(r'^Modu_📖+_\d+\.png$', unicode: true)));
      expect(utf8.encode(name).length, lessThanOrEqualTo(128));
    }
  });

  test('Android reports a gallery exception as a failed save and can retry',
      () async {
    androidVersion(29);
    final bytes = Uint8List.fromList([0xff, 0xd8]);
    var attempts = 0;
    messenger.setMockMethodCallHandler(album, (_) async {
      if (++attempts == 1) throw PlatformException(code: 'IMAGE_SAVE_FAILED');
      return true;
    });
    expect(await SaveImg.androidImgSaver(bytes, 'jpeg', 'Title'), isFalse);
    expect(await SaveImg.androidImgSaver(bytes, 'jpeg', 'Title'), isTrue);
  });

  test('Android 9 obtains storage permission before writing to Pictures',
      () async {
    androidVersion(28);
    final calls = <String>[];
    messenger.setMockMethodCallHandler(permissions, (call) async {
      calls.add(call.method);
      if (call.method == 'requestPermissions') {
        return {for (final permission in call.arguments as List) permission: 1};
      }
      return 1;
    });
    messenger.setMockMethodCallHandler(album, (_) async {
      calls.add('save');
      return true;
    });
    expect(
        await SaveImg.androidImgSaver(Uint8List.fromList([1]), 'png', 'Title'),
        isTrue);
    expect(calls, ['requestPermissions', 'checkPermissionStatus', 'save']);
  });
}
