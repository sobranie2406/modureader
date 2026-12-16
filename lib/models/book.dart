import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:modu_reader/service/book_local_sources.dart';
import 'package:modu_reader/enums/reading_status.dart';

class Book {
  int id;
  String title;
  String coverPath;
  String filePath;
  String lastReadPosition;
  double readingPercentage;
  String author;
  bool isDeleted;
  String? description;
  double rating;
  int groupId;
  String? md5;
  int currentRound;

  /// 书籍备注/书评（支持 Markdown，允许为空表示尚未填写）
  String review;

  /// 手动阅读状态覆盖值（跟随进度/搁置/弃读）。默认跟随进度；
  /// 与 [review] 一样是本地字段，不随书籍元数据同步，由专用 DAO 方法维护。
  ManualReadingStatus manualReadingStatus;
  DateTime createTime;
  DateTime updateTime;

  /// 最终阅读状态：手动搁置/弃读优先，否则按 [readingPercentage] 派生。
  ReadingStatus get readingStatus =>
      resolveReadingStatus(manualReadingStatus, readingPercentage);

  /// Derived from the synchronized position record; never written as metadata.
  final int? readingPositionClock;
  DateTime get lastReadTime => readingPositionClock == null
      ? updateTime
      : DateTime.fromMillisecondsSinceEpoch(readingPositionClock!);

  Book(
      {required this.id,
      required this.title,
      required this.coverPath,
      required this.filePath,
      required this.lastReadPosition,
      required this.readingPercentage,
      required this.author,
      required this.isDeleted,
      this.description,
      required this.rating,
      this.groupId = 0,
      this.md5,
      this.currentRound = 1,
      this.readingPositionClock,
      this.review = '',
      this.manualReadingStatus = ManualReadingStatus.followProgress,
      required this.createTime,
      required this.updateTime});

  factory Book.mock() {
    return Book(
      id: 1,
      title: 'Mock Book',
      coverPath: '',
      filePath: '',
      lastReadPosition: '',
      readingPercentage: 0.78,
      author: 'Anx',
      isDeleted: false,
      rating: 0,
      createTime: DateTime.now(),
      updateTime: DateTime.now(),
    );
  }

  String get coverFullPath {
    return getBasePath(coverPath);
  }

  String get fileFullPath {
    return BookSources.resolve(md5, filePath, documentPath) ??
        getBasePath(filePath);
  }

  bool get isRemovedLocally => BookSources.isRemoved(md5, filePath);

  bool get isLinked => BookSources.isLinked(md5, filePath);

  Map<String, Object?> toMap() {
    return {
      'title': title,
      'cover_path': coverPath,
      'file_path': filePath,
      'last_read_position': lastReadPosition,
      'reading_percentage': readingPercentage,
      'author': author,
      'is_deleted': isDeleted ? 1 : 0,
      'description': description,
      'rating': rating,
      'group_id': groupId,
      'file_md5': md5,
      // 注意：不写入 current_round、review 与 manual_reading_status，避免旧实例回写覆盖
      // 轮次号、书评与手动阅读状态（分别由 BookDao.updateCurrentRound /
      // updateReview / updateManualReadingStatus 维护）
      'create_time': createTime.toIso8601String(),
      'update_time': updateTime.toIso8601String(),
    };
  }

  Book copyWith({
    int? id,
    String? title,
    String? coverPath,
    String? filePath,
    String? lastReadPosition,
    double? readingPercentage,
    String? author,
    bool? isDeleted,
    String? description,
    double? rating,
    int? groupId,
    String? md5,
    int? currentRound,
    int? readingPositionClock,
    String? review,
    ManualReadingStatus? manualReadingStatus,
    DateTime? createTime,
    DateTime? updateTime,
  }) {
    return Book(
      id: id ?? this.id,
      title: title ?? this.title,
      coverPath: coverPath ?? this.coverPath,
      filePath: filePath ?? this.filePath,
      lastReadPosition: lastReadPosition ?? this.lastReadPosition,
      readingPercentage: readingPercentage ?? this.readingPercentage,
      author: author ?? this.author,
      isDeleted: isDeleted ?? this.isDeleted,
      description: description ?? this.description,
      rating: rating ?? this.rating,
      groupId: groupId ?? this.groupId,
      md5: md5 ?? this.md5,
      currentRound: currentRound ?? this.currentRound,
      readingPositionClock: readingPositionClock ?? this.readingPositionClock,
      review: review ?? this.review,
      manualReadingStatus: manualReadingStatus ?? this.manualReadingStatus,
      createTime: createTime ?? this.createTime,
      updateTime: updateTime ?? this.updateTime,
    );
  }

  factory Book.fromDb(Map<String, dynamic> map) {
    return Book(
      id: map['id'] as int,
      readingPositionClock: map['reading_position_clock'] as int?,
      title: map['title'] as String? ?? '',
      coverPath: map['cover_path'] as String? ?? '',
      filePath: map['file_path'] as String? ?? '',
      lastReadPosition: map['last_read_position'] as String? ?? '',
      readingPercentage: (map['reading_percentage'] as num?)?.toDouble() ?? 0.0,
      author: map['author'] as String? ?? '',
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
      description: map['description'] as String?,
      rating: (map['rating'] as num?)?.toDouble() ?? 0.0,
      groupId: map['group_id'] as int? ?? 0,
      md5: map['file_md5'] as String?,
      currentRound: map['current_round'] as int? ?? 1,
      review: map['review'] as String? ?? '',
      manualReadingStatus: parseManualReadingStatus(map['manual_reading_status']),
      createTime: DateTime.parse(map['create_time'] as String),
      updateTime: DateTime.parse(map['update_time'] as String),
    );
  }
}
