import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/service/plugins/plugin_reader_mark_store.dart';
import 'package:modu_reader/service/plugins/plugin_reader_marks.dart';

void main() {
  PluginMarkTable table({
    String pluginId = 'com.example.pov',
    int bookId = 7,
    String href = 'ch1.xhtml',
    String revision = '1',
    List<PluginMark> marks = const [],
  }) =>
      PluginMarkTable(
        pluginId: pluginId,
        bookId: bookId,
        href: href,
        revision: revision,
        marks: marks,
      );

  PluginMark mark(int from, int to,
          {String label = 'A', PluginMarkKind kind = PluginMarkKind.badge}) =>
      PluginMark(
        from: from,
        to: to,
        label: {'zh-CN': label, 'en': label},
        kind: kind,
      );

  group('mark table', () {
    test('badgeAt picks the range that contains the offset', () {
      final t = table(marks: [mark(0, 100, label: 'A'), mark(100, 200, label: 'B')]);
      expect(t.badgeAt(0)?.resolveLabel('zh-CN'), 'A');
      expect(t.badgeAt(99)?.resolveLabel('zh-CN'), 'A');
      expect(t.badgeAt(100)?.resolveLabel('zh-CN'), 'B');
      expect(t.badgeAt(200), isNull);
    });

    test('an enclosed range wins over the range around it', () {
      final t = table(marks: [
        mark(0, 500, label: '外层'),
        mark(120, 180, label: '内层'),
      ]);
      expect(t.badgeAt(150)?.resolveLabel('zh-CN'), '内层');
      expect(t.badgeAt(300)?.resolveLabel('zh-CN'), '外层');
    });

    test('a rule is a boundary, not a span', () {
      final t = table(marks: [mark(100, 100, kind: PluginMarkKind.rule)]);
      expect(t.rulesAt(100), hasLength(1));
      expect(t.rulesAt(101), isEmpty);
      // A boundary is not a badge, so it never occupies the header label.
      expect(t.badgeAt(100), isNull);
    });

    test('resolveLabel falls back through language then English', () {
      const m = PluginMark(from: 0, to: 10, kind: PluginMarkKind.badge, label: {
        'zh-CN': '角色甲',
        'en': 'Yui',
      });
      expect(m.resolveLabel('zh-CN'), '角色甲');
      expect(m.resolveLabel('zh-Hans'), '角色甲');
      expect(m.resolveLabel('fr'), 'Yui');
      expect(m.resolveLabel(null), 'Yui');
    });
  });

  group('validation', () {
    PluginMarkTable build(Object? href, Object? revision, Object? marks) =>
        PluginMarkTableBuilder(
          pluginId: 'com.example.pov',
          bookId: 7,
          fallbackHref: 'ch1.xhtml',
        ).build(href: href, revision: revision, marks: marks);

    Matcher rejected() =>
        throwsA(isA<PluginMarkError>().having((e) => e.code, 'code', 'result'));

    test('a valid table is accepted and sorted by start offset', () {
      final t = build('ch1.xhtml', '1', [
        {'from': 100, 'to': 200, 'kind': 'badge', 'label': {'en': 'B'}},
        {'from': 0, 'to': 100, 'kind': 'badge', 'label': {'en': 'A'}},
      ]);
      expect(t.marks.map((m) => m.from), [0, 100]);
    });

    test('a missing href falls back to the current chapter', () {
      final t = build(null, '1', [
        {'from': 0, 'to': 10, 'kind': 'badge', 'label': {'en': 'A'}},
      ]);
      expect(t.href, 'ch1.xhtml');
    });

    test('an inverted range is refused', () {
      expect(
          () => build('ch1', '1', [
                {'from': 50, 'to': 10, 'kind': 'badge', 'label': {'en': 'A'}},
              ]),
          rejected());
    });

    test('a negative offset is refused', () {
      expect(
          () => build('ch1', '1', [
                {'from': -1, 'to': 10, 'kind': 'badge', 'label': {'en': 'A'}},
              ]),
          rejected());
    });

    test('an unknown kind is refused rather than guessed', () {
      expect(
          () => build('ch1', '1', [
                {'from': 0, 'to': 10, 'kind': 'margin', 'label': {'en': 'A'}},
              ]),
          rejected());
    });

    test('an empty label is refused', () {
      expect(() => build('ch1', '1', [
            {'from': 0, 'to': 10, 'kind': 'badge', 'label': 'A'},
          ]),
          rejected());
    });

    test('a control character in a label is refused', () {
      expect(
          () => build('ch1', '1', [
                {
                  'from': 0,
                  'to': 10,
                  'kind': 'badge',
                  'label': {'en': 'A\u0000B'}
                },
              ]),
          rejected());
    });

    test('a missing revision is refused', () {
      expect(
          () => build('ch1', '', [
                {'from': 0, 'to': 10, 'kind': 'badge', 'label': {'en': 'A'}},
              ]),
          rejected());
    });

    test('too many marks is refused', () {
      final many = [
        for (var i = 0; i < PluginMarkLimits.maxMarksPerTable + 1; i++)
          {'from': i, 'to': i + 1, 'kind': 'badge', 'label': {'en': 'A'}},
      ];
      expect(() => build('ch1', '1', many), rejected());
    });
  });

  group('store', () {
    late PluginReaderMarkStore store;

    setUp(() {
      store = PluginReaderMarkStore()..bookId = 7;
    });

    test('a table for another book is ignored', () {
      store.publish(table(bookId: 9, marks: [mark(0, 100)]));
      expect(store.isEmpty, isTrue);
    });

    test('one plugin may publish several chapters', () {
      store.publish(table(href: 'ch1', marks: [mark(0, 100, label: 'A')]));
      store.publish(table(href: 'ch2', marks: [mark(0, 100, label: 'B')]));
      expect(store.tables, hasLength(2));
      expect(store.badge(href: 'ch2', offset: 10)?.mark.resolveLabel('en'), 'B');
    });

    test('retainChapter drops the chapters the reader left', () {
      store.publish(table(href: 'ch1', marks: [mark(0, 100)]));
      store.publish(table(href: 'ch2', marks: [mark(0, 100)]));
      store.retainChapter('ch2');
      expect(store.tables.map((t) => t.href), ['ch2']);
    });

    test('removing a plugin drops all of its chapters', () {
      store.publish(table(pluginId: 'a', href: 'ch1', marks: [mark(0, 100)]));
      store.publish(table(pluginId: 'a', href: 'ch2', marks: [mark(0, 100)]));
      store.publish(table(pluginId: 'b', href: 'ch2', marks: [mark(0, 100)]));
      store.removePlugin('a');
      expect(store.tables.map((t) => t.pluginId), ['b']);
    });

    test('older chapters are capped so memory stays bounded', () {
      for (var i = 0; i < 12; i++) {
        store.publish(table(href: 'ch$i', marks: [mark(0, 10)]));
      }
      expect(store.tables, hasLength(8));
      expect(store.tables.map((t) => t.href), isNot(contains('ch0')));
    });

    test('switching books clears every table', () {
      store.publish(table(marks: [mark(0, 100)]));
      store.bookId = 8;
      expect(store.isEmpty, isTrue);
    });

    test('a badge is bound to the chapter the reader is on', () {
      // Both chapters carry a badge at the same offset. Looking the chapter up
      // by whatever table happened to come first would put chapter 1's
      // narrator on chapter 2's text.
      store.publish(table(href: 'ch1', marks: [mark(0, 100, label: 'A')]));
      store.publish(table(href: 'ch2', marks: [mark(0, 100, label: 'B')]));
      expect(store.badge(href: 'ch1', offset: 10)?.mark.resolveLabel('en'), 'A');
      expect(store.badge(href: 'ch2', offset: 10)?.mark.resolveLabel('en'), 'B');
      expect(store.badge(href: 'ch3', offset: 10), isNull);
    });
  });
}
