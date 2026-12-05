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
      expect(call.arguments, {'fileName': '书_卷_一.webp', 'image': bytes});
      return true;
    });
    expect(await SaveImg.androidImgSaver(bytes, 'WEBP', '书:卷/一'), isTrue);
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
