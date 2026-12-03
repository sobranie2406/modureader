import 'dart:math' as math;

import 'document_text_geometry.dart';

typedef _Line = ({String text, DocumentTextRegion region, bool paragraph});

final _cjk = RegExp(r'[\u3040-\u30ff\u3400-\u9fff\uf900-\ufaff]');
final _folio = RegExp(
    r'^(?:[-–—－]?\s*[0-9０-９]{1,4}\s*[-–—－]?|第\s*[0-9０-９〇零一二三四五六七八九十百千]{1,6}\s*[頁页])$');
final _heading = RegExp(r'^[◎○●◇◆■□※].+');

double _median(Iterable<double> values) {
  final sorted = values.toList()..sort();
  return sorted[sorted.length ~/ 2];
}

/// Return a v4-compatible source with one line per paragraph. Offsets remain
/// tied to the original page rectangles, including when a folio is removed.
DocumentTextResult? verticalOcrParagraphs(
    String raw, List<DocumentTextRegion> regions,
    {bool fullPage = true}) {
  if (regions.length < 2) return null;
  final lines = <_Line>[];
  var end = 0;
  for (final r in [...regions]..sort((a, b) => a.start.compareTo(b.start))) {
    if (r.start < end) return null;
    final gap = raw.substring(end, r.start);
    final value = raw.substring(r.start, r.end);
    // Raw recognition is one box per line. Already joined sources, uncovered
    // words and ambiguous mappings must pass through without losing text.
    if (gap.trim().isNotEmpty ||
        (lines.isNotEmpty && !gap.contains('\n')) ||
        value.contains('\n') ||
        value.trim().isEmpty) {
      return null;
    }
    lines.add((
      text: value,
      region: r,
      paragraph: RegExp(r'\n[^\S\n]*\n').hasMatch(gap) ||
          RegExp(r'^\s{2,}').hasMatch(value)
    ));
    end = r.end;
  }
  if (raw.substring(end).trim().isNotEmpty) return null;

  final body = lines.where((l) {
    final r = l.region.rect;
    return r.height > r.width * 1.4 &&
        l.text.trim().runes.length >= 3 &&
        _cjk.hasMatch(l.text) &&
        !_folio.hasMatch(l.text.trim());
  }).toList();
  if (body.length < 2 ||
      body.length * 2 <
          lines.where((l) => !_folio.hasMatch(l.text.trim())).length) {
    return null;
  }
  final cell = _median(
      body.map((l) => l.region.rect.height / l.text.trim().runes.length));
  final top = body.map((l) => l.region.rect.y).reduce(math.min);
  final bottom =
      body.map((l) => l.region.rect.y + l.region.rect.height).reduce(math.max);
  if (fullPage) {
    lines.removeWhere((l) {
      final r = l.region.rect;
      return _folio.hasMatch(l.text.trim()) &&
          r.height < cell * 2.5 &&
          ((r.y > .85 && r.y > bottom + cell * .5) ||
              (r.y + r.height < .15 && r.y + r.height < top - cell * .5));
    });
  }

  // Measure adjacent fragments of a printed column together. Keep the OCR
  // reading order, also on pages with illustrations or stacked text blocks.
  final columns = <List<_Line>>[];
  for (final line in lines) {
    final r = line.region.rect;
    final prev = columns.lastOrNull?.last.region.rect;
    final sameColumn = prev != null &&
        ((r.x + r.width / 2) - (prev.x + prev.width / 2)).abs() <
            math.min(r.width, prev.width) * .5 &&
        r.y >= prev.y;
    if (!sameColumn) columns.add([]);
    columns.last.add(line);
  }
  if (columns.length < 2) return null;
  final starts = <int>{};
  final bodySet = body.toSet();
  final bodyColumns = [
    for (var i = 0; i < columns.length; i++)
      if (columns[i].any(bodySet.contains)) i
  ];
  if (bodyColumns.length < 2) return null;
  double columnTop(int i) => columns[i].first.region.rect.y;
  double columnBottom(int i) => columns[i]
      .map((l) => l.region.rect.y + l.region.rect.height)
      .reduce(math.max);
  final byTop = [...bodyColumns]
    ..sort((a, b) => columnTop(a).compareTo(columnTop(b)));
  final bands = <List<int>>[];
  for (final i in byTop) {
    if (bands.isEmpty ||
        columnTop(i) - columnTop(bands.last.last) > cell * 1.25) {
      bands.add([]);
    }
    bands.last.add(i);
  }
  for (final band in bands) {
    band.sort();
    final baseline = _median(band.map(columnTop));
    final deviation = _median(band.map((i) => (columnTop(i) - baseline).abs()));
    final lowerEdge = _median(band.map(columnBottom));
    for (var k = 0; k < band.length; k++) {
      final i = band[k], indent = columnTop(i) - baseline;
      if (k == 0 ||
          (indent > math.max(cell * .35, deviation * 3) && indent < cell * 2) ||
          lowerEdge - columnBottom(band[k - 1]) > 2.5 * cell) {
        starts.add(columns[i].first.region.start);
      }
    }
  }

  final text = StringBuffer();
  final mapped = <DocumentTextRegion>[];
  var previous = '';
  for (final line in lines) {
    final word = line.text.trim(), r = line.region;
    if (text.isNotEmpty) {
      if (starts.contains(r.start) ||
          line.paragraph ||
          _heading.hasMatch(word) ||
          _heading.hasMatch(previous)) {
        text.write('\n\n');
      } else if (RegExp(r'[A-Za-z0-9]$').hasMatch(previous) &&
          RegExp(r'^[A-Za-z0-9]').hasMatch(word)) {
        text.write(' ');
      }
    }
    final start = text.length;
    text.write(word);
    mapped.add(DocumentTextRegion(start, text.length, r.rect,
        bubble: r.bubble, tapToReveal: r.tapToReveal));
    previous = word;
  }
  final result = text.toString();
  if (result == raw || result.length > 1000000) return null;
  return DocumentTextResult(result, mapped);
}
