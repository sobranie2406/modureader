import 'package:modu_reader/enums/reading_status.dart';
import 'package:modu_reader/models/book.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'book_filters.g.dart';

/// 书架筛选 chip 对应的五个最终状态，声明顺序即 chip 显示顺序：
/// 未开始 → 正在读 → 已读完 → 搁置 → 弃读。
enum ReadingStatusFilter { notStarted, reading, finished, shelved, abandoned }

extension ReadingStatusFilterX on ReadingStatusFilter {
  /// 特殊状态组（搁置/弃读）；其余三项为主状态组。
  bool get isSpecial =>
      this == ReadingStatusFilter.shelved ||
      this == ReadingStatusFilter.abandoned;

  ReadingStatus get readingStatus => switch (this) {
        ReadingStatusFilter.notStarted => ReadingStatus.notStarted,
        ReadingStatusFilter.reading => ReadingStatus.reading,
        ReadingStatusFilter.finished => ReadingStatus.finished,
        ReadingStatusFilter.shelved => ReadingStatus.shelved,
        ReadingStatusFilter.abandoned => ReadingStatus.abandoned,
      };

  /// 特殊状态组对应的手动覆盖值；主状态组没有手动覆盖值。
  ManualReadingStatus? get manualReadingStatus => switch (this) {
        ReadingStatusFilter.shelved => ManualReadingStatus.shelved,
        ReadingStatusFilter.abandoned => ManualReadingStatus.abandoned,
        ReadingStatusFilter.notStarted ||
        ReadingStatusFilter.reading ||
        ReadingStatusFilter.finished =>
          null,
      };
}

/// 状态筛选选择：主状态组（未开始/正在读/已读完）互斥单选，
/// 特殊状态组（搁置/弃读）互斥单选，两组可同时各选一项。
///
/// 匹配语义：
/// - 两组都未选：显示全部；
/// - 只选主状态组：按书籍的最终状态匹配（手动覆盖优先，因此只选「正在读」
///   不会包含被手动标记为搁置/弃读的书）；
/// - 只选特殊状态组：按书籍的手动标记匹配（搁置/弃读）；
/// - 两组同时选中：取交集——书籍的「进度派生状态」等于所选主状态，并且
///   「手动标记」等于所选特殊状态。例如「正在读 + 搁置」显示进度在
///   2%–98% 且被手动标记为搁置的书。
///
/// 最终状态是五选一的单值（手动搁置的书最终状态是搁置而不是正在读），
/// 所以两组叠加的交集必须分别按进度派生状态与手动标记两个维度判定。
class ReadingStatusSelection {
  const ReadingStatusSelection({this.primary, this.special});

  static const ReadingStatusSelection none = ReadingStatusSelection();

  /// 主状态组当前选中项（未开始/正在读/已读完），未选为 null。
  final ReadingStatusFilter? primary;

  /// 特殊状态组当前选中项（搁置/弃读），未选为 null。
  final ReadingStatusFilter? special;

  bool get isEmpty => primary == null && special == null;

  bool isSelected(ReadingStatusFilter filter) =>
      filter.isSpecial ? special == filter : primary == filter;

  /// 判断书籍是否通过当前筛选；未选任何状态时恒为 true。
  bool matches(Book book) {
    if (isEmpty) return true;
    final primary = this.primary;
    final special = this.special;
    if (primary != null) {
      if (special != null) {
        // 叠加取交集：进度派生状态 AND 手动标记。
        return deriveReadingStatus(book.readingPercentage) ==
                primary.readingStatus &&
            book.manualReadingStatus == special.manualReadingStatus;
      }
      // 只选主状态：按最终状态（手动搁置/弃读优先于进度派生）。
      return book.readingStatus == primary.readingStatus;
    }
    // 只选特殊状态：按手动标记。
    return book.manualReadingStatus == special!.manualReadingStatus;
  }

  @override
  bool operator ==(Object other) =>
      other is ReadingStatusSelection &&
      other.primary == primary &&
      other.special == special;

  @override
  int get hashCode => Object.hash(primary, special);
}

@riverpod
class ReadingStatusFilterNotifier extends _$ReadingStatusFilterNotifier {
  @override
  ReadingStatusSelection build() => ReadingStatusSelection.none;

  /// 点击一个 chip：同组内已选中项互斥切换（再点当前项取消），另一组保持不变。
  void toggle(ReadingStatusFilter status) {
    if (status.isSpecial) {
      state = ReadingStatusSelection(
        primary: state.primary,
        special: state.special == status ? null : status,
      );
    } else {
      state = ReadingStatusSelection(
        primary: state.primary == status ? null : status,
        special: state.special,
      );
    }
  }

  void clear() {
    state = ReadingStatusSelection.none;
  }
}
