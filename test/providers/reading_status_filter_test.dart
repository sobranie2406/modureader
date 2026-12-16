import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/enums/reading_status.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/providers/book_filters.dart';

Book _book({
  double percentage = 0,
  ManualReadingStatus manual = ManualReadingStatus.followProgress,
}) =>
    Book.mock().copyWith(
      readingPercentage: percentage,
      manualReadingStatus: manual,
    );

void main() {
  group('reading status derivation', () {
    test('progress boundaries follow ≤2% / 2%–98% / ≥98%', () {
      expect(deriveReadingStatus(0), ReadingStatus.notStarted);
      expect(deriveReadingStatus(0.02), ReadingStatus.notStarted);
      expect(deriveReadingStatus(0.0201), ReadingStatus.reading);
      expect(deriveReadingStatus(0.5), ReadingStatus.reading);
      expect(deriveReadingStatus(0.9799), ReadingStatus.reading);
      expect(deriveReadingStatus(0.98), ReadingStatus.finished);
      expect(deriveReadingStatus(1), ReadingStatus.finished);
    });

    test('manual override wins over progress; followProgress falls back', () {
      expect(resolveReadingStatus(ManualReadingStatus.shelved, 0.99),
          ReadingStatus.shelved);
      expect(resolveReadingStatus(ManualReadingStatus.abandoned, 0),
          ReadingStatus.abandoned);
      expect(resolveReadingStatus(ManualReadingStatus.followProgress, 0.5),
          ReadingStatus.reading);
    });

    test('persisted strings parse strictly; empty/unknown fall back', () {
      expect(
          parseManualReadingStatus('auto'), ManualReadingStatus.followProgress);
      expect(parseManualReadingStatus('shelved'), ManualReadingStatus.shelved);
      expect(
          parseManualReadingStatus('abandoned'), ManualReadingStatus.abandoned);
      expect(
          parseManualReadingStatus(null), ManualReadingStatus.followProgress);
      expect(parseManualReadingStatus(''), ManualReadingStatus.followProgress);
      expect(parseManualReadingStatus('whatever'),
          ManualReadingStatus.followProgress);
      expect(parseManualReadingStatus(3), ManualReadingStatus.followProgress);
    });

    test('Book.readingStatus combines manual override and percentage', () {
      expect(_book(percentage: 0).readingStatus, ReadingStatus.notStarted);
      expect(_book(percentage: 0.5).readingStatus, ReadingStatus.reading);
      expect(_book(percentage: 0.99).readingStatus, ReadingStatus.finished);
      expect(
          _book(percentage: 0.5, manual: ManualReadingStatus.shelved)
              .readingStatus,
          ReadingStatus.shelved);
      expect(
          _book(percentage: 0.99, manual: ManualReadingStatus.abandoned)
              .readingStatus,
          ReadingStatus.abandoned);
    });
  });

  group('status filter chips selection', () {
    test('chip order is 未开始 → 正在读 → 已读完 → 搁置 → 弃读', () {
      expect(ReadingStatusFilter.values, [
        ReadingStatusFilter.notStarted,
        ReadingStatusFilter.reading,
        ReadingStatusFilter.finished,
        ReadingStatusFilter.shelved,
        ReadingStatusFilter.abandoned,
      ]);
    });

    test('default selection is empty and matches every book status', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final selection = container.read(readingStatusFilterNotifierProvider);
      expect(selection.isEmpty, isTrue);
      for (final percentage in [0.0, 0.5, 1.0]) {
        for (final manual in ManualReadingStatus.values) {
          expect(
              selection.matches(_book(percentage: percentage, manual: manual)),
              isTrue);
        }
      }
    });

    test('primary group is mutually exclusive single-select and toggles off',
        () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier =
          container.read(readingStatusFilterNotifierProvider.notifier);
      notifier.toggle(ReadingStatusFilter.notStarted);
      expect(container.read(readingStatusFilterNotifierProvider).primary,
          ReadingStatusFilter.notStarted);
      notifier.toggle(ReadingStatusFilter.reading);
      expect(container.read(readingStatusFilterNotifierProvider).primary,
          ReadingStatusFilter.reading);
      notifier.toggle(ReadingStatusFilter.finished);
      expect(container.read(readingStatusFilterNotifierProvider).primary,
          ReadingStatusFilter.finished);
      notifier.toggle(ReadingStatusFilter.finished);
      final cleared = container.read(readingStatusFilterNotifierProvider);
      expect(cleared.isEmpty, isTrue);
    });

    test('special group is mutually exclusive single-select and toggles off',
        () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier =
          container.read(readingStatusFilterNotifierProvider.notifier);
      notifier.toggle(ReadingStatusFilter.shelved);
      expect(container.read(readingStatusFilterNotifierProvider).special,
          ReadingStatusFilter.shelved);
      notifier.toggle(ReadingStatusFilter.abandoned);
      expect(container.read(readingStatusFilterNotifierProvider).special,
          ReadingStatusFilter.abandoned);
      notifier.toggle(ReadingStatusFilter.abandoned);
      expect(
          container.read(readingStatusFilterNotifierProvider).isEmpty, isTrue);
    });

    test('groups stack and each group keeps its own selection', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier =
          container.read(readingStatusFilterNotifierProvider.notifier);
      notifier.toggle(ReadingStatusFilter.reading);
      notifier.toggle(ReadingStatusFilter.shelved);
      var selection = container.read(readingStatusFilterNotifierProvider);
      expect(selection.primary, ReadingStatusFilter.reading);
      expect(selection.special, ReadingStatusFilter.shelved);
      // Changing the primary keeps the special selection.
      notifier.toggle(ReadingStatusFilter.finished);
      selection = container.read(readingStatusFilterNotifierProvider);
      expect(selection.primary, ReadingStatusFilter.finished);
      expect(selection.special, ReadingStatusFilter.shelved);
      // Changing the special keeps the primary selection.
      notifier.toggle(ReadingStatusFilter.abandoned);
      selection = container.read(readingStatusFilterNotifierProvider);
      expect(selection.primary, ReadingStatusFilter.finished);
      expect(selection.special, ReadingStatusFilter.abandoned);
      // Turning the primary off keeps the special selection.
      notifier.toggle(ReadingStatusFilter.finished);
      selection = container.read(readingStatusFilterNotifierProvider);
      expect(selection.primary, isNull);
      expect(selection.special, ReadingStatusFilter.abandoned);
      notifier.clear();
      expect(
          container.read(readingStatusFilterNotifierProvider).isEmpty, isTrue);
    });

    test('single group keeps final-status / manual-mark semantics', () {
      const primaryOnly = ReadingStatusSelection(
        primary: ReadingStatusFilter.reading,
      );
      expect(primaryOnly.matches(_book(percentage: 0.5)), isTrue);
      expect(primaryOnly.matches(_book(percentage: 0.0)), isFalse);
      expect(primaryOnly.matches(_book(percentage: 0.99)), isFalse);
      // 只选主状态时仍按最终状态：手动搁置/弃读优先，不归入「正在读」。
      expect(
          primaryOnly.matches(
              _book(percentage: 0.5, manual: ManualReadingStatus.shelved)),
          isFalse);
      expect(
          primaryOnly.matches(
              _book(percentage: 0.5, manual: ManualReadingStatus.abandoned)),
          isFalse);

      const specialOnly = ReadingStatusSelection(
        special: ReadingStatusFilter.abandoned,
      );
      expect(
          specialOnly.matches(
              _book(percentage: 0.99, manual: ManualReadingStatus.abandoned)),
          isTrue);
      expect(
          specialOnly.matches(
              _book(percentage: 0.5, manual: ManualReadingStatus.abandoned)),
          isTrue);
      expect(specialOnly.matches(_book(percentage: 0.5)), isFalse);
      expect(
          specialOnly.matches(
              _book(percentage: 0.5, manual: ManualReadingStatus.shelved)),
          isFalse);
    });

    test('stacked groups intersect progress-derived status and manual mark',
        () {
      const readingShelved = ReadingStatusSelection(
        primary: ReadingStatusFilter.reading,
        special: ReadingStatusFilter.shelved,
      );
      // 只有「进度派生=正在读」且「手动标记=搁置」同时满足才显示。
      expect(
          readingShelved.matches(
              _book(percentage: 0.5, manual: ManualReadingStatus.shelved)),
          isTrue);
      expect(readingShelved.matches(_book(percentage: 0.5)), isFalse,
          reason: '跟随进度的书没有搁置标记');
      expect(
          readingShelved.matches(
              _book(percentage: 0.5, manual: ManualReadingStatus.abandoned)),
          isFalse,
          reason: '手动标记是弃读，不是搁置');
      expect(
          readingShelved.matches(
              _book(percentage: 0.99, manual: ManualReadingStatus.shelved)),
          isFalse,
          reason: '99% 的进度派生状态是已读完，不是正在读');
      expect(
          readingShelved.matches(
              _book(percentage: 0.02, manual: ManualReadingStatus.shelved)),
          isFalse,
          reason: '2% 仍是未开始');
      expect(
          readingShelved.matches(
              _book(percentage: 0.0201, manual: ManualReadingStatus.shelved)),
          isTrue);

      const finishedShelved = ReadingStatusSelection(
        primary: ReadingStatusFilter.finished,
        special: ReadingStatusFilter.shelved,
      );
      expect(
          finishedShelved.matches(
              _book(percentage: 0.99, manual: ManualReadingStatus.shelved)),
          isTrue);
      // 已读完进度但手动弃读：不匹配 已读完+搁置，匹配 已读完+弃读。
      final finishedAbandoned =
          _book(percentage: 1.0, manual: ManualReadingStatus.abandoned);
      expect(finishedShelved.matches(finishedAbandoned), isFalse);
      expect(
          const ReadingStatusSelection(
            primary: ReadingStatusFilter.finished,
            special: ReadingStatusFilter.abandoned,
          ).matches(finishedAbandoned),
          isTrue);

      const notStartedAbandoned = ReadingStatusSelection(
        primary: ReadingStatusFilter.notStarted,
        special: ReadingStatusFilter.abandoned,
      );
      expect(
          notStartedAbandoned.matches(
              _book(percentage: 0.0, manual: ManualReadingStatus.abandoned)),
          isTrue);
      expect(notStartedAbandoned.matches(_book(percentage: 0.02)), isFalse);
    });
  });
}
