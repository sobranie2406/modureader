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
  // ISO BMFF file type box: size, ftyp, major brand, minor version, brands.
  if (bytes.length >= 16 && startsWith('ftyp'.codeUnits, 4)) {
    final size = ByteData.sublistView(bytes).getUint32(0);
    if (size < 16 || size > bytes.length || size % 4 != 0) return null;
    for (var i = 8; i < size; i += 4) {
      if (i == 12) continue;
      if (startsWith('avif'.codeUnits, i) || startsWith('avis'.codeUnits, i)) {
        return 'image/avif';
      }
    }
  }
  return null;
}
