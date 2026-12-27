import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/models/pdf_reading_view.dart';
import 'package:modu_reader/service/document_reader_rotation.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('desktop never resizes the window or requests a system rotation',
      () async {
    final calls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in [
      const MethodChannel('window_manager'),
      SystemChannels.platform
    ]) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }
    final rotation = DocumentReaderRotation();
    for (final angle in [90, 180, 270, 0]) {
      await rotation.set(angle);
    }
    await rotation.close();
    expect(calls, isEmpty);
  });

  test('legacy screen direction migrates once and stays separate from pages',
      () {
    final old = {'zoom': 1, 'fit': 'screen', 'rotation': 90};
    final desktop = PdfReadingView.fromJson(old);
    expect(desktop.rotation, 90);
    expect(desktop.screenRotation, 0);
    final mobile = PdfReadingView.fromJson(old, legacyScreenRotation: true);
    expect(mobile.rotation, 0);
    expect(mobile.screenRotation, 90);
    for (final screen in [0, 90, 180, 270]) {
      final saved = mobile.copyWith(rotation: 270, screenRotation: screen);
      final restored =
          PdfReadingView.fromJson(saved.toJson(), legacyScreenRotation: true);
      expect(restored.rotation, 270);
      expect(restored.screenRotation, screen);
    }
    for (final invalid in [-90, 45, 360, '90']) {
      expect(() => PdfReadingView.fromJson({...old, 'screenRotation': invalid}),
          throwsFormatException);
    }
  });
}
