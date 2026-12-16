import 'dart:math' as math;

/// Session-only text. Preferences persist the interval, never the excerpt.
enum ReminderUnit {
  characters,
  perChapter,
  chapters;

  int get maxInterval => this == characters ? 1000000 : 20;
}

typedef ReadPage = ({
  int chapter,
  int page,
  int pages,
  String href,
  String title,
  String text,
  int offset
});

class ReadingReminder {
  ReadingReminder(this.unit, this.interval) : assert(interval > 0);

  final ReminderUnit unit;
  final int interval;
  ReadPage? _previous, _buffer, pending;
  int _count = 0;
  final _completed = <ReadPage>[];
  void _resetBuffer() {
    _buffer = null;
    _count = 0;
    _completed.clear();
  }

  final _furthest = <int, int>{};
  bool paused = false, deferred = false;

  void dismiss() {
    pending = null;
    deferred = false;
  }

  void interrupt() {
    _previous = null;
    _resetBuffer();
  }

  // Count a page only after the user advances from it. A seek, relayout or
  // repeated page must never pull unvisited content into a later question.
  void visit(ReadPage page, {required bool advanced}) {
    final prev = _previous;
    _previous = page;
    if (paused || pending != null || prev == null) return;
    final boundary = page.chapter == prev.chapter + 1 &&
        page.page == 1 &&
        prev.page == prev.pages;
    final adjacent = page.chapter == prev.chapter &&
        page.pages == prev.pages &&
        page.page == prev.page + 1;
    if (!advanced || !(adjacent || boundary)) {
      if (page.chapter != prev.chapter ||
          page.page != prev.page ||
          page.pages != prev.pages) {
        _resetBuffer();
      }
      return;
    }
    if (prev.page <= (_furthest[prev.chapter] ?? 0)) return;
    _furthest[prev.chapter] = prev.page;
    if (prev.text.trim().isNotEmpty) {
      final prior = _buffer;
      final combined =
          prior == null ? prev.text : '${prior.text}\n${prev.text}';
      // Reserve space for each chapter. A long final chapter must not
      // displace all the material from earlier chapters.
      final budget =
          unit == ReminderUnit.chapters ? 8000 ~/ interval - 1 : 8000;
      var start = math.max(0, combined.length - budget);
      if (start > 0 && (combined.codeUnitAt(start) & 0xfc00) == 0xdc00) start++;

      final text = combined.substring(start);
      _buffer = (
        chapter: prev.chapter,
        page: prev.page,
        pages: prev.pages,
        href: prev.href,
        title: prev.title,
        text: text,
        offset: math.max(0, prev.offset + prev.text.length - text.length)
      );
      if (unit == ReminderUnit.characters) {
        _count += prev.text.replaceAll(RegExp(r'\s+'), '').runes.length;
      }
    }
    if (boundary && unit == ReminderUnit.chapters) {
      if (_buffer case final page?) _completed.add(page);
      _buffer = null;
      if (++_count >= interval) {
        if (_completed.isNotEmpty) {
          final last = _completed.last;
          pending = _completed.length == 1
              ? last
              : (
                  chapter: last.chapter,
                  page: last.page,
                  pages: last.pages,
                  href: last.href,
                  title: _completed
                      .map((p) => p.title.isEmpty ? p.href : p.title)
                      .join(' / '),
                  text: _completed.map((p) => p.text).join('\n'),
                  offset: 0
                );
        }
        _resetBuffer();
      }
      return;
    }
    final due = unit == ReminderUnit.perChapter
        ? prev.page * interval ~/ prev.pages >
            (prev.page - 1) * interval ~/ prev.pages
        : _count >= interval;
    if (due && _buffer != null) {
      pending = _buffer;
      _resetBuffer();
    }
  }
}
