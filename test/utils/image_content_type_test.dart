import 'dart:convert';
import 'dart:typed_data';

import 'package:modu_reader/utils/image_content_type.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('detects common image encodings by magic bytes', () {
    expect(
        imageContentType(Uint8List.fromList(
            [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])),
        'image/png');
    expect(imageContentType(Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0])),
        'image/jpeg');
    expect(imageContentType(Uint8List.fromList([0x47, 0x49, 0x46, 0x38])),
        'image/gif');
    expect(
        imageContentType(Uint8List.fromList(
            ascii.encode('RIFF') + [0, 0, 0, 0] + ascii.encode('WEBP'))),
        'image/webp');
    expect(imageContentType(Uint8List.fromList([0x42, 0x4d])), 'image/bmp');
  });

  test('detects AVIF still and sequence brands', () {
    Uint8List header(String major, String compatible, {int size = 20}) =>
        Uint8List.fromList([
          0,
          0,
          0,
          size,
          ...ascii.encode('ftyp$major'),
          0,
          0,
          0,
          0,
          ...ascii.encode(compatible)
        ]);
    expect(imageContentType(header('avif', 'mif1')), 'image/avif');
    expect(imageContentType(header('avis', 'msf1')), 'image/avif');
    expect(imageContentType(header('mif1', 'avif')), 'image/avif');
    expect(imageContentType(header('mif1', 'avif', size: 16)), isNull);
    expect(imageContentType(header('avif', 'mif1', size: 24)), isNull);
    expect(imageContentType(header('heic', 'mif1')), isNull);
    expect(
        imageContentType(Uint8List.fromList(ascii.encode('RIFF0000ftypavif'))),
        isNull);
  });

  test('unknown or truncated bytes are rejected', () {
    expect(imageContentType(Uint8List.fromList([1, 2, 3])), isNull);
    expect(imageContentType(Uint8List(0)), isNull);
  });
}
