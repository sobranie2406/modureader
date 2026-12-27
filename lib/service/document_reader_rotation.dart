import 'package:flutter/services.dart';
import 'package:modu_reader/utils/platform_utils.dart';

/// Optional system orientation lock, independent of the document transform.
class DocumentReaderRotation {
  static bool get supported => AnxPlatform.isAndroid || AnxPlatform.isOhos;
  int _angle = 0;
  bool _closed = false;
  Future<void> _pending = Future.value();
  Future<void> set(int angle) {
    final operation = _pending.then((_) async {
      if (!supported || _closed || angle == _angle) return;
      if (![0, 90, 180, 270].contains(angle)) {
        throw ArgumentError('Invalid rotation');
      }
      await SystemChrome.setPreferredOrientations(angle == 0
          ? []
          : [
              {
                90: DeviceOrientation.landscapeLeft,
                180: DeviceOrientation.portraitDown,
                270: DeviceOrientation.landscapeRight
              }[angle]!,
            ]);
      _angle = angle;
    });
    _pending = operation.catchError((_) {});
    return operation;
  }

  Future<void> close() async {
    _closed = true;
    await _pending;
    if (_angle != 0) {
      await SystemChrome.setPreferredOrientations([]);
    }
  }
}
