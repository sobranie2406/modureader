import 'dart:typed_data';

/// EPUB blobs can have a generic or incorrect MIME type. Inspect only the header.
String? imageContentType(Uint8List bytes) {
  bool startsWith(List<int> signature, [int offset = 0]) {
    if (bytes.length < offset + signature.length) return false;
    for (var i = 0; i < signature.length; i++) {
      if (bytes[offset + i] != signature[i]) return false;
    }
    return true;
  }

  if (startsWith([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])) {
    return 'image/png';
  }
  if (startsWith([0xff, 0xd8, 0xff])) return 'image/jpeg';
  if (startsWith([0x47, 0x49, 0x46, 0x38])) return 'image/gif';
  if (startsWith([0x52, 0x49, 0x46, 0x46]) &&
      startsWith([0x57, 0x45, 0x42, 0x50], 8)) {
    return 'image/webp';
  }
  if (startsWith([0x42, 0x4d])) return 'image/bmp';
  if (startsWith([0x52, 0x49, 0x46, 0x46]) &&
      startsWith([0x66, 0x74, 0x79, 0x70], 8) &&
      (startsWith([0x61, 0x76, 0x69, 0x66], 12) ||
          startsWith([0x61, 0x76, 0x69, 0x73], 12))) {
    return 'image/avif';
  }
  return null;
}
