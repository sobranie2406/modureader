/// Vertical alignment of the detailed reading data column in the wide
/// two-column book detail layout. Stored by [code] in preferences.
enum BookDetailReadingDataAlignment {
  top('top'),
  center('center'),
  bottom('bottom');

  const BookDetailReadingDataAlignment(this.code);

  final String code;

  static BookDetailReadingDataAlignment fromCode(String? code) {
    return BookDetailReadingDataAlignment.values.firstWhere(
        (e) => e.code == code,
        orElse: () => BookDetailReadingDataAlignment.center);
  }
}
