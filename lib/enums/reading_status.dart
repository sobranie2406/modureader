/// 书籍的最终阅读状态（手动覆盖优先，否则按进度自动派生）。
enum ReadingStatus { notStarted, reading, finished, shelved, abandoned }

/// 每本书持久化的手动阅读状态覆盖值。
///
/// 默认（且“跟随进度”）为 [followProgress]；此时最终状态由
/// [readingPercentage] 自动派生。持久化字符串为枚举名（auto / shelved /
/// abandoned），为空时同样按 [followProgress] 处理。
enum ManualReadingStatus { followProgress, shelved, abandoned }

const double kNotStartedThreshold = 0.02;
const double kFinishedThreshold = 0.98;

/// 将持久化的字符串解析为手动状态；未知/空值一律回退为跟随进度。
ManualReadingStatus parseManualReadingStatus(Object? raw) {
  for (final value in ManualReadingStatus.values) {
    if (value.name == raw) return value;
  }
  return ManualReadingStatus.followProgress;
}

/// 按进度自动派生最终状态：≤2% 未开始，2%–98% 正在读，≥98% 已读完。
ReadingStatus deriveReadingStatus(double readingPercentage) {
  if (readingPercentage <= kNotStartedThreshold) {
    return ReadingStatus.notStarted;
  }
  if (readingPercentage >= kFinishedThreshold) {
    return ReadingStatus.finished;
  }
  return ReadingStatus.reading;
}

/// 最终状态判定：手动=搁置/弃读 优先；手动=跟随进度时按进度派生。
ReadingStatus resolveReadingStatus(
    ManualReadingStatus manual, double readingPercentage) {
  switch (manual) {
    case ManualReadingStatus.shelved:
      return ReadingStatus.shelved;
    case ManualReadingStatus.abandoned:
      return ReadingStatus.abandoned;
    case ManualReadingStatus.followProgress:
      return deriveReadingStatus(readingPercentage);
  }
}
