import 'package:modu_reader/models/font_model.dart';
import 'package:modu_reader/service/installed_fonts.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final fontPreviewProvider =
    FutureProvider.autoDispose.family<String?, String>((ref, filename) async {
  try {
    return await loadInstalledFamily(filename);
  } catch (_) {
    return null;
  }
});

Widget fontPreviewBuilder(String? filename, Widget Function(String?) builder) {
  final device = FontModel.deviceFamily(filename);
  if (device != null) return builder(device);
  if (filename == null || !isLocalFontFilename(filename)) {
    return builder(null);
  }
  return Consumer(
      builder: (context, ref, _) =>
          builder(ref.watch(fontPreviewProvider(filename)).asData?.value));
}

class FontNamePreview extends StatelessWidget {
  const FontNamePreview(this.label, {super.key, this.filename});
  const FontNamePreview.installed(String this.filename, {super.key})
      : label = null;

  final String? label;
  final String? filename;

  @override
  Widget build(BuildContext context) {
    final displayName = label ?? installedFontDisplayName(filename!);
    return fontPreviewBuilder(
        filename,
        (family) => Text(displayName,
            style: family == null ? null : TextStyle(fontFamily: family)));
  }
}
