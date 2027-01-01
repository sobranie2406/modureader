import 'dart:convert';

import 'package:modu_reader/models/book_style.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('simulated bold defaults off, including legacy styles', () {
    expect(BookStyle().simulateBold, isFalse);
    final legacy = BookStyle(fontWeight: 600).toMap()..remove('simulateBold');
    final restored = BookStyle.fromJson(jsonEncode(legacy));
    expect(restored.simulateBold, isFalse);
    expect(restored.fontWeight, 600);
  });

  test('simulated bold persists in maps, JSON and copies', () {
    final style = BookStyle(fontWeight: 640, simulateBold: true);
    expect(style.toMap()['simulateBold'], isTrue);
    expect(jsonDecode(style.toJson())['simulateBold'], isTrue);
    expect(BookStyle.fromJson(style.toJson()).simulateBold, isTrue);
    expect(style.copyWith(fontSize: 1.6).simulateBold, isTrue);
    expect(style.copyWith(simulateBold: false).simulateBold, isFalse);
    expect(style.copyWith(simulateBold: false).fontWeight, 640);
  });

  test('invalid imported simulated bold settings are rejected', () {
    for (final invalid in ['true', 1, [], {}]) {
      final data = {...BookStyle().toMap(), 'simulateBold': invalid};
      expect(() => BookStyle.fromJson(jsonEncode(data)), throwsFormatException);
    }
  });

  test('heading spacing defaults, persists and falls back when invalid', () {
    expect(BookStyle().headingSpacing, 0.5);
    final style = BookStyle(headingSpacing: 1.2);
    expect(style.toMap()['headingSpacing'], 1.2);
    expect(jsonDecode(style.toJson())['headingSpacing'], 1.2);
    expect(BookStyle.fromJson(style.toJson()).headingSpacing, 1.2);
    expect(style.copyWith(fontSize: 1.6).headingSpacing, 1.2);
    expect(style.copyWith(headingSpacing: 0).headingSpacing, 0);
    final legacy = BookStyle().toMap()..remove('headingSpacing');
    expect(BookStyle.fromJson(jsonEncode(legacy)).headingSpacing, 0.5);
    for (final invalid in [-0.1, 2.1, 'NaN', 'bad', true]) {
      final data = {...BookStyle().toMap(), 'headingSpacing': invalid};
      expect(BookStyle.fromJson(jsonEncode(data)).headingSpacing, 0.5);
    }
  });
}
