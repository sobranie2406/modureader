class TocItem {
  final String id;
  final String href;
  final String label;
  final int level;
  final int startPage;
  final double startPercentage;
  final List<TocItem> subitems;

  TocItem(
      {required this.id,
      required this.href,
      required this.label,
      required this.subitems,
      required this.level,
      required this.startPage,
      required this.startPercentage});

  get percentage => '${(startPercentage * 100).toStringAsFixed(2)}%';

  factory TocItem.fromJson(Map<String, dynamic> json) {
    return TocItem(
      id: json['id'].toString(),
      href: json['href']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
      startPage: (json['startPage'] as num?)?.toInt() ?? 0,
      startPercentage: (json['startPercentage'] ?? 0.0).toDouble(),
      level: json['level'] ?? 0,
      subitems: json['subitems'] == null
          ? []
          : (json['subitems'] as List)
              .whereType<Map>()
              .map((i) => TocItem.fromJson(Map<String, dynamic>.from(i)))
              .toList(),
    );
  }
}
