/// 静读天下 / 月读 `.po` 进度串。
///
/// 真实样例（来自月读源码测试）：
///   `1700000200000*4@0#4826:45.7%`
///   `1590486119266*21@0#4826:11.1%`
///   `1700000123000*4:45.7%`
///
/// 格式：`<毫秒时间戳>*<章号>[@<分卷>#<章内字符偏移>]:<百分比>%`
/// 固定版式（PDF/DJVU/CBZ…）没有字符偏移，`章号` 位置放页码。
/// 百分比只用于展示；静读天下跳转认的是 `#` 后面的字符偏移。
class MoonplusProgress {
 const MoonplusProgress({
    required this.updatedAtMs,
    required this.chapterIndex,
    this.volume = 0,
    this.offset,
    required this.fraction,
  });

  final int updatedAtMs;
  final int chapterIndex;
  final int volume;
  final int? offset;
  final double fraction;

  DateTime get updatedAt =>
      DateTime.fromMillisecondsSinceEpoch(updatedAtMs, isUtc: true);

  bool get hasOffset => offset != null;

  Map<String, Object?> toJson() => {
        'updatedAtMs': updatedAtMs,
        'chapterIndex': chapterIndex,
        'volume': volume,
        'offset': offset,
        'fraction': fraction,
      };
}

abstract final class MoonplusProgressCodec {
  // 同时兼容旧版 `{秒}*...` 花括号写法与省略 `@卷#偏移` 的短写法。
  static final RegExp _pattern = RegExp(
      r'^\s*\{?\s*(\d+)\s*\}?\s*\*\s*(-?\d+)\s*(?:@\s*(-?\d+)\s*#\s*(-?\d+)\s*)?:\s*([0-9]+(?:\.[0-9]+)?)\s*%\s*$');

  static MoonplusProgress? tryDecode(String raw) {
    final match = _pattern.firstMatch(raw);
    if (match == null) return null;
    var timestamp = int.tryParse(match.group(1)!) ?? 0;
    // 月读写毫秒；旧版可能只有秒。
    if (timestamp > 1000000000000) timestamp = (timestamp / 1000).floor();
    final chapter = int.tryParse(match.group(2)!) ?? 0;
    final volume = match.group(3) == null
        ? 0
        : int.tryParse(match.group(3)!) ?? 0;
    final offset =
        match.group(4) == null ? null : int.tryParse(match.group(4)!);
    final percent = double.tryParse(match.group(5)!) ?? 0;
    return MoonplusProgress(
      updatedAtMs: timestamp * 1000,
      chapterIndex: chapter,
      volume: volume,
      offset: offset,
      fraction: (percent.clamp(0, 100) as num) / 100,
    );
  }

  static String encode(MoonplusProgress value) {
    final percent = (value.fraction * 100).clamp(0, 100);
    final offset = value.offset;
    if (offset == null) {
      return '${value.updatedAtMs}*${value.chapterIndex}:'
          '${percent.toStringAsFixed(1)}%';
    }
    return '${value.updatedAtMs}*${value.chapterIndex}@${value.volume}#$offset:'
        '${percent.toStringAsFixed(1)}%';
  }
}
