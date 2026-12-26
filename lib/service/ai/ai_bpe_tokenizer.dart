import 'dart:convert';

/// Minimal byte-level BPE tokenizer for `.tiktoken` vocabulary files.
///
/// The file format is one vocabulary entry per line: `<base64 token bytes> <rank>`,
/// the same format used by tiktoken vocabularies. Pre-tokenization follows the
/// cl100k-style pattern; [encoding] is kept as vocabulary metadata for plugins.
class AiBpeTokenizer {
  AiBpeTokenizer._(this._ranks);

  /// Token bytes (as a latin1 string) to merge rank.
  final Map<String, int> _ranks;

  static final RegExp _preToken = RegExp(
    r"'(?:s|t|re|ve|m|ll|d)|[^\r\n\p{L}\p{N}]?\p{L}+|\p{N}{1,3}| ?[^\s\p{L}\p{N}]+[\r\n]*|\s*[\r\n]+|\s+(?!\S)|\s+",
    caseSensitive: false,
    unicode: true,
  );

  /// Parses the textual tiktoken vocabulary format. Malformed lines are skipped.
  factory AiBpeTokenizer.parseTiktoken(String content,
      {String encoding = 'cl100k'}) {
    final ranks = <String, int>{};
    for (final rawLine in content.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final space = line.indexOf(' ');
      if (space <= 0) continue;
      final rank = int.tryParse(line.substring(space + 1).trim());
      if (rank == null) continue;
      try {
        final bytes = base64.decode(line.substring(0, space));
        if (bytes.isEmpty) continue;
        ranks[String.fromCharCodes(bytes)] = rank;
      } on FormatException {
        continue;
      }
    }
    return AiBpeTokenizer._(ranks);
  }

  /// Number of vocabulary entries (merges + single bytes).
  int get vocabularySize => _ranks.length;

  /// Counts tokens for [text].
  int count(String text) {
    if (text.isEmpty) return 0;
    var total = 0;
    for (final match in _preToken.allMatches(text)) {
      final piece = match[0];
      if (piece == null || piece.isEmpty) continue;
      total += _encodePiece(piece);
    }
    return total;
  }

  int _encodePiece(String piece) {
    final bytes = utf8.encode(piece);
    if (bytes.isEmpty) return 0;
    // Keep the quadratic merge loop bounded on long runs. Splitting a very
    // long piece can differ from an exact encoding by a few boundary tokens.
    const chunk = 96;
    var count = 0;
    for (var offset = 0; offset < bytes.length; offset += chunk) {
      final end = offset + chunk < bytes.length ? offset + chunk : bytes.length;
      count += _encodeBytes(bytes, offset, end);
    }
    return count;
  }

  int _encodeBytes(List<int> bytes, int start, int end) {
    final tokens = <String>[
      for (var i = start; i < end; i++) String.fromCharCode(bytes[i]),
    ];
    while (tokens.length >= 2) {
      var bestRank = -1;
      var bestIndex = -1;
      for (var i = 0; i < tokens.length - 1; i++) {
        final rank = _ranks[tokens[i] + tokens[i + 1]];
        if (rank != null && (bestRank < 0 || rank < bestRank)) {
          bestRank = rank;
          bestIndex = i;
        }
      }
      if (bestIndex < 0) break;
      tokens.replaceRange(
          bestIndex, bestIndex + 2, [tokens[bestIndex] + tokens[bestIndex + 1]]);
    }
    return tokens.length;
  }
}
