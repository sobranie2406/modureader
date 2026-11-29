/// 阅读位置格式互转：KOReader 用 XPointer，默读用 CFI（epub.js / foliate）。
///
/// 两边的定位都是「spine 文档 + 元素层级 + 字符偏移」，所以可以按结构互转：
///   KOReader: /body/DocFragment[7]/body/div/p[3]/text().12
///   默读    : epubcfi(/6/14!/4/2/6/1:12)
///
/// `DocFragment[n]` 对应 spine 里第 n 个文档，CFI 中该层步长为 `2n`；
/// `!` 之后第一步是 body（固定 /4），后续每层是「元素子节点序号 × 2」。
class KosyncPosition {
  KosyncPosition._();

  static final RegExp _xpointer = RegExp(r'^/body/DocFragment\[(\d+)\](.*)$');
  static final RegExp _cfi = RegExp(r'^epubcfi\((.*)\)$');
  static final RegExp _segment = RegExp(r'^([A-Za-z_][\w.-]*)(?:\[(\d+)\])?$');
  static final RegExp _textNode = RegExp(r'^text\(\)(?:\[(\d+)\])?\.(\d+)$');
  static final RegExp _dottedSeg = RegExp(r'^([A-Za-z_][\w.-]*)(?:\[(\d+)\])?\.(\d+)$');

  /// XPointer → CFI。仅做结构换算，不需要打开书籍。
  static String? xpointerToCfi(String xpointer) {
    final match = _xpointer.firstMatch(xpointer.trim());
    if (match == null) return null;
    final fragment = int.tryParse(match.group(1) ?? '');
    if (fragment == null || fragment < 1) return null;
    final segments = match
        .group(2)!
        .split('/')
        .where((segment) => segment.isNotEmpty)
        .toList();
    final buffer = StringBuffer('/6/${2 * fragment}!/4');
    int? offset;
    for (var i = 0; i < segments.length; i++) {
      var segment = segments[i];
      final textMatch = _textNode.firstMatch(segment);
      if (textMatch != null) {
        offset = int.parse(textMatch.group(2)!);
        break;
      }
      final dotted = _dottedSeg.firstMatch(segment);
      if (dotted != null) {
        offset = int.parse(dotted.group(3)!);
        final index = dotted.group(2);
        segment = index == null
            ? dotted.group(1)!
            : '${dotted.group(1)}[$index]';
      }
      final parsed = _segment.firstMatch(segment);
      if (parsed == null) return null;
      final name = parsed.group(1)!.toLowerCase();
      final index = int.parse(parsed.group(2) ?? '1');
      if (i == 0) {
        if (name != 'body') return null;
        continue;
      }
      buffer.write('/${2 * index}');
    }
    if (offset != null) buffer.write(':$offset');
    return 'epubcfi($buffer)';
  }

  /// CFI → XPointer。XPointer 需要元素名，[names] 是 body 之后每一层的标签名
  /// （由 [EpubSpine.namesFor] 从 EPUB 里解析）；缺失时返回 null，调用方退回百分比。
  static String? cfiToXpointer(String cfi, List<String>? names) {
    final match = _cfi.firstMatch(cfi.trim());
    if (match == null) return null;
    final inner = match.group(1)!;
    final bang = inner.indexOf('!');
    if (bang < 0) return null;
    final head = inner.substring(0, bang);
    var tail = inner.substring(bang + 1);

    final headSteps = head.split('/').where((s) => s.isNotEmpty).toList();
    if (headSteps.length < 2) return null;
    final itemref = int.tryParse(headSteps[1]);
    if (itemref == null) return null;
    final fragment = itemref ~/ 2;
    if (fragment < 1) return null;

    int? offset;
    final offsetMatch = RegExp(r':(\d+)$').firstMatch(tail);
    if (offsetMatch != null) {
      offset = int.parse(offsetMatch.group(1)!);
      tail = tail.substring(0, offsetMatch.start);
    }

    final parts = tail.split('/').where((s) => s.isNotEmpty).toList();
    final buffer = StringBuffer('/body/DocFragment[$fragment]/body');
    var depth = 0;
    for (final part in parts) {
      final step = int.tryParse(part);
      if (step == null) return null;
      final index = step ~/ 2;
      if (depth == 0) {
        if (index != 2) return null; // 必须是 body
      } else {
        final name = (names != null && depth - 1 < names.length)
            ? names[depth - 1]
            : null;
        if (name == null || name.isEmpty) return null;
        buffer.write('/$name[$index]');
      }
      depth++;
    }
    if (offset != null) buffer.write('/text().$offset');
    return buffer.toString();
  }

  /// 取 CFI 里的 spine 序号（1 起）。
  static int? spineIndex(String cfi) {
    final match = _cfi.firstMatch(cfi.trim());
    if (match == null) return null;
    final inner = match.group(1)!;
    final bang = inner.indexOf('!');
    if (bang < 0) return null;
    final headSteps =
        inner.substring(0, bang).split('/').where((s) => s.isNotEmpty).toList();
    if (headSteps.length < 2) return null;
    final itemref = int.tryParse(headSteps[1]);
    if (itemref == null) return null;
    return itemref ~/ 2;
  }

  /// 取 CFI 在 `!` 之后的元素层级序号（每层是「元素序号」，已除以 2）。
  static List<int> depthSteps(String cfi) {
    final match = _cfi.firstMatch(cfi.trim());
    if (match == null) return const [];
    final inner = match.group(1)!;
    final bang = inner.indexOf('!');
    if (bang < 0) return const [];
    var tail = inner.substring(bang + 1);
    tail = tail.replaceFirst(RegExp(r':\d+$'), '');
    final steps = <int>[];
    for (final part in tail.split('/')) {
      if (part.isEmpty) continue;
      final value = int.tryParse(part);
      if (value == null) continue;
      steps.add(value ~/ 2);
    }
    return steps;
  }
}
