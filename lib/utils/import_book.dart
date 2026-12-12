import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:modu_reader/utils/get_path/get_base_path.dart';

Future<String> saveImageToLocal(String imageFile, String name) async {
  final header =
      RegExp(r'^data:image/([a-zA-Z0-9.+-]+);base64,').firstMatch(imageFile);
  if (header == null) throw const FormatException('封面格式无效');
  final bytes = base64.decode(imageFile.substring(header.end));
  final codec = await ui.instantiateImageCodec(bytes,
      targetWidth: 64, allowUpscaling: false);
  try {
    final frame = await codec.getNextFrame();
    frame.image.dispose();
  } finally {
    codec.dispose();
  }
  final relative = '$name.${header[1]}';
  final target = File(getBasePath(relative));
  await target.parent.create(recursive: true);
  final work = await target.parent.createTemp('.modu-cover-');
  try {
    final staged =
        await File('${work.path}/image').writeAsBytes(bytes, flush: true);
    await staged.rename(target.path);
    return relative;
  } finally {
    await work.delete(recursive: true);
  }
}

/// One deadline covers both native view startup and the JS response.
Future<T> waitForImportMetadata<T>(
    Future<void> Function() start, Future<T> result,
    {Duration timeout = const Duration(seconds: 45)}) async {
  final values =
      await Future.wait<dynamic>([Future.sync(start), result], eagerError: true)
          .timeout(timeout);
  return values.last as T;
}
