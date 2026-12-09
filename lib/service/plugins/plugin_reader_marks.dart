/// Declarative marks a plugin overlays on the reading surface.
///
/// A plugin never receives the reader, the page DOM or any styling hook. It
/// publishes a table of character ranges, the host draws it inside its own
/// chrome, and pagination, font size, writing mode and re-layout all keep
/// working because ranges are measured in chapter characters — not pixels.
library;

import 'package:flutter/foundation.dart';

/// How the host should draw one mark. A plugin chooses the semantics, the host
/// owns the appearance: that is what keeps two plugins from fighting over the
/// same margin.
enum PluginMarkKind {
  /// A short label pinned to the reader chrome, e.g. "POV · Yui".
  badge,

  /// A faint rule drawn at the boundary the mark starts on.
  rule;

  static PluginMarkKind? parse(Object? raw) => switch (raw) {
        'badge' => PluginMarkKind.badge,
        'rule' => PluginMarkKind.rule,
        _ => null,
      };
}

/// One labelled character range inside a single chapter.
@immutable
class PluginMark {
  const PluginMark({
    required this.from,
    required this.to,
    required this.label,
    required this.kind,
  });

  /// Inclusive start offset into the chapter text, counted the same way
  /// [PluginMarkTable] consumers count it: JS string length of the chapter
  /// body text.
  final int from;

  /// Exclusive end offset. May equal [from] for a zero-width boundary rule.
  final int to;

  /// Localised label. The host picks the best match for the UI locale.
  final Map<String, String> label;

  final PluginMarkKind kind;

  bool contains(int offset) => offset >= from && offset < to;

  String resolveLabel(String? locale) {
    if (label.isEmpty) return '';
    final exact = locale == null ? null : label[locale];
    if (exact != null) return exact;
    final language = locale?.split(RegExp('[-_]')).first;
    if (language != null) {
      for (final entry in label.entries) {
        if (entry.key.split(RegExp('[-_]')).first == language) {
          return entry.value;
        }
      }
    }
    return label['en'] ?? label[''] ?? label.values.first;
  }
}

/// The table one plugin published for one chapter of one book.
@immutable
class PluginMarkTable {
  const PluginMarkTable({
    required this.pluginId,
    required this.bookId,
    required this.href,
    required this.revision,
    required this.marks,
    this.labelSize = defaultLabelSize,
    this.labelAlpha = defaultLabelAlpha,
  });

  /// Bounds the host accepts for the optional style hint. A plugin chooses
  /// within these; it cannot make the label shout or disappear.
  static const double minLabelSize = 10, maxLabelSize = 16;
  static const double minLabelAlpha = 0.3, maxLabelAlpha = 1.0;
  static const double defaultLabelSize = 11, defaultLabelAlpha = 0.85;

  final String pluginId;
  final int bookId;

  /// Chapter the ranges belong to. An empty href means "the current chapter",
  /// which the host resolves when the table is published.
  final String href;

  /// Position revision the plugin measured against. A table whose revision no
  /// longer matches the live position is discarded rather than drawn shifted.
  final String revision;

  final List<PluginMark> marks;

  /// Label size in logical pixels, clamped to the host's range.
  final double labelSize;

  /// Label opacity, clamped to the host's range.
  final double labelAlpha;

  /// The badge in force at [offset], or null when the offset falls in a gap.
  ///
  /// Overlapping badges resolve to the innermost (highest [PluginMark.from])
  /// so a nested range wins over the range that encloses it.
  PluginMark? badgeAt(int offset) {
    PluginMark? best;
    for (final mark in marks) {
      if (mark.kind != PluginMarkKind.badge || !mark.contains(offset)) continue;
      if (best == null || mark.from > best.from) best = mark;
    }
    return best;
  }

  /// Rules that start exactly at [offset] — the boundaries a page begins on.
  List<PluginMark> rulesAt(int offset) => [
        for (final mark in marks)
          if (mark.kind == PluginMarkKind.rule && mark.from == offset) mark,
      ];

  /// Whether [offset] sits at or after a rule boundary without being on the
  /// page where it starts. Used to keep the rule off every following page.
  bool startsRuleWithin(int from, int to) =>
      marks.any((mark) =>
          mark.kind == PluginMarkKind.rule && mark.from >= from && mark.from < to);
}

/// Limits the host enforces on a published table.
///
/// Bounded on purpose: a table is drawn on every page turn, so it has to stay
/// cheap to scan and small enough to hold in memory for a whole book.
abstract final class PluginMarkLimits {
  static const int maxMarksPerTable = 500;
  static const int maxTablesPerPlugin = 400;
  static const int maxLabelCharacters = 60;
  static const int maxHrefCharacters = 512;
  static const int maxRevisionCharacters = 32;
  static const int maxKindVariants = 4;
}

/// Validates one mark table before the host keeps it.
class PluginMarkTableBuilder {
  PluginMarkTableBuilder({
    required this.pluginId,
    required this.bookId,
    required this.fallbackHref,
  });

  final String pluginId;
  final int bookId;
  final String fallbackHref;

  static const int _maxChapterChars = 2000000;

  PluginMarkTable build({
    required Object? href,
    required Object? revision,
    required Object? marks,
    Object? style,
  }) {
    if (marks is! List || marks.length > PluginMarkLimits.maxMarksPerTable) {
      throw const PluginMarkError('result');
    }
    final rawHref = href ?? fallbackHref;
    if (rawHref is! String ||
        rawHref.length > PluginMarkLimits.maxHrefCharacters) {
      throw const PluginMarkError('result');
    }
    if (revision is! String ||
        revision.isEmpty ||
        revision.length > PluginMarkLimits.maxRevisionCharacters) {
      throw const PluginMarkError('result');
    }
    final parsed = <PluginMark>[];
    for (final raw in marks) {
      if (raw is! Map) throw const PluginMarkError('result');
      final from = raw['from'], to = raw['to'];
      if (from is! int || to is! int || from < 0 || to < from) {
        throw const PluginMarkError('result');
      }
      if (to > _maxChapterChars) throw const PluginMarkError('result');
      final kind = PluginMarkKind.parse(raw['kind'] ?? 'badge');
      if (kind == null) throw const PluginMarkError('result');
      final label = raw['label'];
      if (label is! Map || label.length > PluginMarkLimits.maxKindVariants * 4) {
        throw const PluginMarkError('result');
      }
      final resolved = <String, String>{};
      var widest = 0;
      for (final entry in label.entries) {
        final key = entry.key, value = entry.value;
        if (key is! String || key.length > 16) {
          throw const PluginMarkError('result');
        }
        if (value is! String ||
            value.trim().isEmpty ||
            value.runes.length > PluginMarkLimits.maxLabelCharacters ||
            value.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
          throw const PluginMarkError('result');
        }
        widest = widest > value.runes.length ? widest : value.runes.length;
        resolved[key] = value.trim();
      }
      if (resolved.isEmpty) throw const PluginMarkError('result');
      parsed.add(PluginMark(
        from: from,
        to: to,
        label: Map.unmodifiable(resolved),
        kind: kind,
      ));
    }
    parsed.sort((a, b) => a.from.compareTo(b.from));
    // An optional appearance hint, clamped rather than refused: a plugin asking
    // for 40px gets the largest allowed label instead of an install failure.
    var labelSize = PluginMarkTable.defaultLabelSize;
    var labelAlpha = PluginMarkTable.defaultLabelAlpha;
    if (style != null) {
      if (style is! Map) throw const PluginMarkError('result');
      final size = style['size'], alpha = style['alpha'];
      if (size != null) {
        if (size is! num || !size.isFinite) {
          throw const PluginMarkError('result');
        }
        labelSize = size.toDouble().clamp(
            PluginMarkTable.minLabelSize, PluginMarkTable.maxLabelSize);
      }
      if (alpha != null) {
        if (alpha is! num || !alpha.isFinite) {
          throw const PluginMarkError('result');
        }
        labelAlpha = alpha.toDouble().clamp(
            PluginMarkTable.minLabelAlpha, PluginMarkTable.maxLabelAlpha);
      }
    }
    return PluginMarkTable(
      pluginId: pluginId,
      bookId: bookId,
      href: rawHref,
      revision: revision,
      marks: List.unmodifiable(parsed),
      labelSize: labelSize,
      labelAlpha: labelAlpha,
    );
  }
}

/// Stable failure code carried out of mark validation.
class PluginMarkError implements Exception {
  const PluginMarkError(this.code);
  final String code;

  @override
  String toString() => 'PluginMarkError($code)';
}
