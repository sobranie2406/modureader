class BookNote {
  static final _rgb = RegExp(r'^[0-9a-fA-F]{6}$');
  int? id;
  int bookId;
  String content;
  String cfi;
  String chapter;
  String type;
  String color;
  double? bookmarkPercentage;
  String? readerNote;
  DateTime? createTime;
  DateTime updateTime;
  // Local optimistic-write baseline, deliberately excluded from serialization.
  Map<String, Object?>? persistedValues;

  void inheritVersion(BookNote source) {
    if (type == 'bookmark') bookmarkPercentage = source.bookmarkPercentage;
    persistedValues = source.persistedValues == null
        ? null
        : Map.unmodifiable(source.persistedValues!);
  }

  void markPersisted(Map<String, Object?> values) {
    persistedValues = Map.unmodifiable(values);
  }

  void setId(int id) {
    this.id = id;
  }

  BookNote({
    this.id,
    required this.bookId,
    required this.content,
    required this.cfi,
    required this.chapter,
    required this.type,
    required this.color,
    this.bookmarkPercentage,
    this.readerNote,
    this.createTime,
    required this.updateTime,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'book_id': bookId,
      'content': content,
      'cfi': cfi,
      'chapter': chapter,
      'type': type,
      // The sync schema stores bookmark progress in color. Keep legacy
      // numeric values readable and append an optional RGB tag.
      'color': type == 'bookmark' && bookmarkPercentage != null
          ? color.isEmpty
              ? bookmarkPercentage.toString()
              : '$bookmarkPercentage#$color'
          : color,
      'reader_note': readerNote,
      'create_time': createTime?.toIso8601String(),
      'update_time': updateTime.toIso8601String(),
    };
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'note': content,
      'value': cfi,
      'type': type,
      'color': color.isEmpty ? '#000000' : '#$color',
      'hasReaderNote': readerNote?.trim().isNotEmpty ?? false,
    };
  }

  factory BookNote.fromDb(Map<String, dynamic> map) {
    final createTimeString = map['create_time'] as String?;
    final updateTimeString = map['update_time'] as String?;

    final note = BookNote(
      id: map['id'] as int?,
      bookId: map['book_id'] as int,
      content: map['content'] as String? ?? '',
      cfi: map['cfi'] as String? ?? '',
      chapter: map['chapter'] as String? ?? '',
      type: map['type'] as String? ?? '',
      color: map['color'] as String? ?? '',
      readerNote: map['reader_note'] as String?,
      createTime:
          createTimeString != null ? DateTime.tryParse(createTimeString) : null,
      updateTime: updateTimeString != null
          ? DateTime.parse(updateTimeString)
          : DateTime.now(),
    );
    if (note.type == 'bookmark') {
      final parts = note.color.split('#');
      // Old notes edited via the notes screen may contain RGB only.
      final value = double.tryParse(parts.first);
      if (!_rgb.hasMatch(parts.first) &&
          value != null &&
          value >= 0 &&
          value <= 1) {
        note.bookmarkPercentage = value;
      }
      note.color = _rgb.hasMatch(parts.last) ? parts.last.toUpperCase() : '';
    }
    note.markPersisted(map);
    return note;
  }
}
