enum PdfPageNumberStyle {
  decimal('1, 2, 3'),
  letters('a, b, c'),
  roman('i, ii, iii');

  const PdfPageNumberStyle(this.example);
  final String example;

  String format(int number) {
    switch (this) {
      case decimal:
        return '$number';
      case letters:
        var result = '';
        while (number > 0) {
          number--;
          result = String.fromCharCode(97 + number % 26) + result;
          number ~/= 26;
        }
        return result;
      case roman:
        const digits = [
          (1000, 'm'),
          (900, 'cm'),
          (500, 'd'),
          (400, 'cd'),
          (100, 'c'),
          (90, 'xc'),
          (50, 'l'),
          (40, 'xl'),
          (10, 'x'),
          (9, 'ix'),
          (5, 'v'),
          (4, 'iv'),
          (1, 'i'),
        ];
        final result = StringBuffer();
        for (final (value, symbol) in digits) {
          result.write(symbol * (number ~/ value));
          number %= value;
        }
        return result.toString();
    }
  }
}

class PdfPageBreak {
  const PdfPageBreak(this.page, this.style, [this.start = 1]);

  /// One-based physical PDF page. Reader navigation and anchors keep this basis.
  final int page;
  final PdfPageNumberStyle style;
  final int start;

  Map<String, dynamic> toJson() =>
      {'page': page, 'style': style.name, 'start': start};

  static List<PdfPageBreak>? read(Object? json, int total) {
    if (json is! List) return null;
    final result = <PdfPageBreak>[];
    final pages = <int>{};
    for (final item in json) {
      if (item is! Map) return null;
      final page = item['page'];
      final start = item['start'];
      final style = PdfPageNumberStyle.values
          .where((style) => style.name == item['style'])
          .firstOrNull;
      if (page is! int ||
          page < 1 ||
          page > total ||
          !pages.add(page) ||
          start is! int ||
          start < 1 ||
          start > 99999 ||
          style == null) {
        return null;
      }
      result.add(PdfPageBreak(page, style, start));
    }
    result.sort((a, b) => a.page.compareTo(b.page));
    for (var i = 0; i < result.length; i++) {
      final entry = result[i];
      final end = i + 1 < result.length ? result[i + 1].page : total + 1;
      if (entry.style == PdfPageNumberStyle.roman &&
          entry.start + end - entry.page - 1 > 3999) {
        return null;
      }
    }
    return List.unmodifiable(result);
  }
}

class PdfPageNumbering {
  const PdfPageNumbering({this.breaks = const [], this.embedded = const []});

  final List<PdfPageBreak> breaks;
  final List<String> embedded;
  bool get hasLabels => breaks.isNotEmpty || embedded.isNotEmpty;

  factory PdfPageNumbering.automatic(Map<String, dynamic> data, int total) {
    final labels = data['labels'];
    if (labels is List &&
        labels.length == total &&
        labels.every((s) => s is String)) {
      return PdfPageNumbering(embedded: List<String>.unmodifiable(labels));
    }
    final contents = data['contentsStart'];
    final body = data['bodyStart'];
    if (contents is! int ||
        body is! int ||
        contents < 1 ||
        body <= contents ||
        body > total ||
        body - contents > 3999) {
      return const PdfPageNumbering();
    }
    return PdfPageNumbering(
        breaks: List.unmodifiable([
      if (contents > 1) const PdfPageBreak(1, PdfPageNumberStyle.letters),
      PdfPageBreak(contents, PdfPageNumberStyle.roman),
      PdfPageBreak(body, PdfPageNumberStyle.decimal),
    ]));
  }

  String labelAt(int page) {
    if (page >= 1 && page <= embedded.length && embedded[page - 1].isNotEmpty) {
      return embedded[page - 1];
    }
    for (final entry in breaks.reversed) {
      if (entry.page <= page) {
        return entry.style.format(entry.start + page - entry.page);
      }
    }
    return '$page';
  }

  List<int> findPages(String input, int total) {
    final value = input.trim();
    if (value.isEmpty) return const [];
    if (!hasLabels) {
      final page = int.tryParse(value);
      return page != null && page >= 1 && page <= total ? [page] : const [];
    }
    final exact = <int>[];
    final folded = <int>[];
    final lower = value.toLowerCase();
    for (var page = 1; page <= total; page++) {
      final label = labelAt(page);
      if (label == value) {
        exact.add(page);
      } else if (label.toLowerCase() == lower) {
        folded.add(page);
      }
    }
    return exact.isEmpty ? folded : exact;
  }
}
