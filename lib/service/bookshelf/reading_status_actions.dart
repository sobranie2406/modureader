import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:modu_reader/dao/book.dart';
import 'package:modu_reader/enums/reading_status.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/providers/book_list.dart';
import 'package:modu_reader/utils/log/common.dart';

/// 持久化某本书的手动阅读状态并刷新书架列表。
/// 写入失败时抛出异常，由调用方提示用户；内存中的 [book] 不会被提前改写。
Future<void> persistManualReadingStatus(
  Book book,
  ManualReadingStatus status, {
  required Future<void> Function() refresh,
}) async {
  final count = await bookDao.updateManualReadingStatus(book.id, status);
  if (count != 1) throw StateError('Book ${book.id} not found');
  book.manualReadingStatus = status;
  await refresh();
}

/// 设置某本书的手动阅读状态（跟随进度/搁置/弃读），持久化后刷新书架列表。
Future<void> setManualReadingStatus(
  WidgetRef ref,
  Book book,
  ManualReadingStatus status,
) {
  return persistManualReadingStatus(
    book,
    status,
    refresh: () => _refreshBookList(ref),
  );
}

/// 用户继续阅读某本书（进入阅读页）时，自动清除其「搁置/弃读」覆盖，
/// 回到「跟随进度」。以数据库中的最新值为准（调用方可能持有较早的 Book
/// 实例）；清除失败只记录日志，不阻断进入阅读页。
Future<void> clearManualReadingStatus(
  Book book, {
  required Future<void> Function() refresh,
}) async {
  try {
    final stored = await bookDao.selectManualReadingStatus(book.id);
    if (stored == ManualReadingStatus.followProgress) {
      book.manualReadingStatus = stored;
      return;
    }
    await persistManualReadingStatus(book, ManualReadingStatus.followProgress,
        refresh: refresh);
  } catch (error) {
    AnxLog.warning('Could not clear manual reading status: $error');
  }
}

/// 继续阅读入口使用的版本：清除后刷新书架列表。
Future<void> clearManualReadingStatusOnContinueReading(
  WidgetRef ref,
  Book book,
) {
  return clearManualReadingStatus(
    book,
    refresh: () => _refreshBookList(ref),
  );
}

Future<void> _refreshBookList(WidgetRef ref) async {
  if (!ref.context.mounted) return;
  await ref.read(bookListProvider.notifier).refresh();
}
