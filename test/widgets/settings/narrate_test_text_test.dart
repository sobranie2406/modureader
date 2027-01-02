import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/page/settings_page/narrate.dart';

void main() {
  test('TTS voice test field defaults to the Chinese Modu welcome text', () {
    expect(
      kDefaultTtsTestText,
      '欢迎来到默读 Modu Reader。在这里整理书库、专注阅读，用 OCR、标注、翻译、听书和 AI，读懂每一本书。',
    );
    expect(kDefaultTtsTestText, isNot(contains('Hello, this is a test.')));
  });
}
