part of 'bangumi_api.dart';

/// Extended Bangumi operations: personal write actions, OAuth identity, the
/// user's collection list, episodes, long reviews and related entries. All
/// responses are whitelisted before they leave this file; nothing here logs or
/// stores credentials.

const int bangumiMaxReviewPageSize = 20;
const int bangumiMaxCollectionsPageSize = 50;
const int bangumiMaxEpisodesPageSize = 200;

bool bangumiTokenValid(String token) =>
    token.length >= 8 &&
    token.length <= 256 &&
    RegExp(r'^[\x21-\x7E]+$').hasMatch(token);

Map<String, dynamic> bangumiMe(Object? raw) {
  if (raw is! Map<String, dynamic>) {
    throw const BangumiException('invalidResponse');
  }
  final id = raw['id'];
  final username = _line(raw['username'], 100);
  if (id is! int || id <= 0 || id > 2147483647 || username.isEmpty) {
    throw const BangumiException('invalidResponse');
  }
  final nickname = _line(raw['nickname'], 100);
  return {
    'id': id,
    'username': username,
    'nickname': nickname.isEmpty ? username : nickname,
  };
}

/// Whitelists one row of `GET /v0/users/{username}/collections`.
Map<String, dynamic>? bangumiCollectionItem(Object? raw,
    {BangumiEndpoints endpoints = const BangumiEndpoints()}) {
  if (raw is! Map) return null;
  final subjectId = raw['subject_id'];
  final type = raw['type'];
  if (subjectId is! int ||
      subjectId <= 0 ||
      subjectId > 2147483647 ||
      type is! int ||
      type < 1 ||
      type > 5) {
    return null;
  }
  final rawRate = raw['rate'];
  final rate =
      rawRate is num && rawRate.isFinite && rawRate >= 0 && rawRate <= 10
          ? rawRate.toInt()
          : 0;
  final subject = bangumiMap(raw['subject']);
  var title = _line(subject['name_cn'], 300);
  if (title.isEmpty) title = _line(subject['name'], 300);
  final result = <String, dynamic>{
    'subject_id': subjectId,
    'type': type,
    'rate': rate,
    'comment': _commentText(raw['comment'], 2000),
    'private': raw['private'] == true,
    'title': title,
  };
  final ep = _nonNegative(raw['ep_status']);
  if (ep != null && ep > 0) result['ep_status'] = ep;
  final vol = _nonNegative(raw['vol_status']);
  if (vol != null && vol > 0) result['vol_status'] = vol;
  final updated = raw['updated_at'];
  if (updated is String && updated.isNotEmpty && updated.length <= 64) {
    result['updated_at'] = updated;
  }
  final cover = _coverFrom(subject['images'], endpoints: endpoints);
  if (cover != null) result['cover'] = cover;
  final rawScore = subject['score'];
  if (rawScore is num && rawScore.isFinite && rawScore >= 0 && rawScore <= 10) {
    result['score'] = rawScore;
  }
  final rank = _nonNegative(subject['rank']);
  if (rank != null && rank > 0) result['rank'] = rank;
  final eps = _nonNegative(subject['eps']);
  if (eps != null && eps > 0) result['eps'] = eps;
  final volumes = _nonNegative(subject['volumes']);
  if (volumes != null && volumes > 0) result['volumes'] = volumes;
  final date = _line(subject['date'], 30);
  if (date.isNotEmpty) result['date'] = date;
  return result;
}

String? _coverFrom(Object? images,
    {BangumiEndpoints endpoints = const BangumiEndpoints()}) {
  if (images is! Map) return null;
  for (final size in ['large', 'common', 'medium', 'small', 'grid']) {
    final uri = bangumiImageUri(images[size], endpoints: endpoints);
    if (uri != null) return uri.toString();
  }
  return null;
}

class BangumiCollectionListPage {
  const BangumiCollectionListPage({
    required this.items,
    required this.total,
    required this.nextOffset,
    required this.hasMore,
  });
  final List<Map<String, dynamic>> items;
  final int total, nextOffset;
  final bool hasMore;
}

class BangumiReviewsPage {
  const BangumiReviewsPage({
    required this.items,
    required this.total,
    required this.nextOffset,
    required this.hasMore,
  });
  final List<Map<String, dynamic>> items;
  final int total, nextOffset;
  final bool hasMore;
}

class BangumiEpisodePage {
  const BangumiEpisodePage({
    required this.items,
    required this.total,
    required this.nextOffset,
    required this.hasMore,
  });
  final List<Map<String, dynamic>> items;
  final int total, nextOffset;
  final bool hasMore;
}

/// Whitelists one long review summary from `next.bgm.tv/p1/subjects/{id}/reviews`.
Map<String, dynamic>? bangumiReviewSummary(Object? raw) {
  if (raw is! Map) return null;
  final id = raw['id'];
  if (id is! int || id <= 0 || id > 2147483647) return null;
  final entry = bangumiMap(raw['entry']);
  final entryId = entry['id'];
  if (entryId is! int || entryId <= 0 || entryId > 2147483647) return null;
  if (entry['public'] == false) return null;
  final title = _line(entry['title'], 200);
  final summary = _commentText(entry['summary'], 1000);
  if (title.isEmpty && summary.isEmpty) return null;
  final rawUser = raw['user'];
  var name = '';
  if (rawUser is Map) {
    name = _line(rawUser['nickname'], 60);
    if (name.isEmpty) name = _line(rawUser['username'], 60);
  }
  final result = <String, dynamic>{
    'id': id,
    'entry_id': entryId,
    'title': title,
    'summary': summary,
    'user': name,
  };
  final replies = _nonNegative(entry['replies']);
  if (replies != null && replies > 0) result['replies'] = replies;
  final created = entry['createdAt'];
  if (created is num && created >= 1 && created <= 8640000000000) {
    result['createdAt'] = created.toInt();
  }
  final updated = entry['updatedAt'];
  if (updated is num && updated >= 1 && updated <= 8640000000000) {
    result['updatedAt'] = updated.toInt();
  }
  return result;
}

/// Whitelists one full blog entry (a long review) from `next.bgm.tv/p1/blogs/{id}`.
Map<String, dynamic> bangumiBlog(Object? raw) {
  if (raw is! Map<String, dynamic>) {
    throw const BangumiException('invalidResponse');
  }
  final id = raw['id'];
  if (id is! int || id <= 0 || id > 2147483647) {
    throw const BangumiException('invalidResponse');
  }
  if (raw['public'] == false) throw const BangumiException('notFound');
  final title = _line(raw['title'], 200);
  var content = raw['content'] is String ? raw['content'] as String : '';
  content = content.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
  if (content.length > 60000) content = content.substring(0, 60000);
  final rawUser = raw['user'];
  var name = '';
  if (rawUser is Map) {
    name = _line(rawUser['nickname'], 60);
    if (name.isEmpty) name = _line(rawUser['username'], 60);
  }
  final result = <String, dynamic>{
    'id': id,
    'title': title,
    'content': content,
    'user': name,
  };
  final replies = _nonNegative(raw['replies']);
  if (replies != null && replies > 0) result['replies'] = replies;
  final created = raw['createdAt'];
  if (created is num && created >= 1 && created <= 8640000000000) {
    result['createdAt'] = created.toInt();
  }
  return result;
}

Map<String, dynamic> bangumiEpisode(Object? raw, int subjectId) {
  if (raw is! Map<String, dynamic>) {
    throw const BangumiException('invalidResponse');
  }
  final id = raw['id'];
  if (id is! int || id <= 0 || id > 2147483647) {
    throw const BangumiException('invalidResponse');
  }
  if (raw['subject_id'] != null && raw['subject_id'] != subjectId) {
    throw const BangumiException('invalidResponse');
  }
  final rawType = raw['type'];
  final rawSort = raw['sort'];
  final rawEp = raw['ep'];
  return {
    'id': id,
    'type': rawType is num && rawType.isFinite ? rawType.toInt() : 0,
    'name': _line(raw['name'], 200),
    'name_cn': _line(raw['name_cn'], 200),
    'sort': rawSort is num && rawSort.isFinite ? rawSort.toDouble() : 0.0,
    'ep': rawEp is num && rawEp.isFinite ? rawEp.toDouble() : 0.0,
    'airdate': _line(raw['airdate'], 30),
  };
}

List<Map<String, dynamic>> bangumiRelatedSubjects(Object? raw,
    {BangumiEndpoints endpoints = const BangumiEndpoints()}) {
  if (raw is! List) throw const BangumiException('invalidResponse');
  final items = <Map<String, dynamic>>[];
  for (final entry in raw.take(60)) {
    if (entry is! Map) continue;
    final id = entry['id'];
    final type = entry['type'];
    if (id is! int || id <= 0 || type is! int) continue;
    final name = _line(entry['name'], 300);
    final nameCn = _line(entry['name_cn'], 300);
    if (name.isEmpty && nameCn.isEmpty) continue;
    final item = <String, dynamic>{
      'id': id,
      'type': type,
      'name': name,
      'name_cn': nameCn,
      'relation': _line(entry['relation'], 60),
    };
    final cover = _coverFrom(entry['images'], endpoints: endpoints);
    if (cover != null) item['cover'] = cover;
    items.add(item);
  }
  return items;
}

List<Map<String, dynamic>> bangumiRelatedPersons(Object? raw) {
  if (raw is! List) throw const BangumiException('invalidResponse');
  final items = <Map<String, dynamic>>[];
  for (final entry in raw.take(60)) {
    if (entry is! Map) continue;
    final id = entry['id'];
    if (id is! int || id <= 0) continue;
    final name = _line(entry['name'], 200);
    if (name.isEmpty) continue;
    final careers = <String>[];
    if (entry['career'] is List) {
      for (final career in (entry['career'] as List).take(6)) {
        final text = _line(career, 40);
        if (text.isNotEmpty) careers.add(text);
      }
    }
    items.add({
      'id': id,
      'name': name,
      'relation': _line(entry['relation'], 60),
      'career': careers,
    });
  }
  return items;
}

List<Map<String, dynamic>> bangumiRelatedCharacters(Object? raw) {
  if (raw is! List) throw const BangumiException('invalidResponse');
  final items = <Map<String, dynamic>>[];
  for (final entry in raw.take(60)) {
    if (entry is! Map) continue;
    final id = entry['id'];
    if (id is! int || id <= 0) continue;
    final name = _line(entry['name'], 200);
    if (name.isEmpty) continue;
    final actors = <String>[];
    if (entry['actors'] is List) {
      for (final actor in (entry['actors'] as List).take(6)) {
        if (actor is Map) {
          final actorName = _line(actor['name'], 100);
          if (actorName.isNotEmpty) actors.add(actorName);
        }
      }
    }
    items.add({
      'id': id,
      'name': name,
      'relation': _line(entry['relation'], 60),
      'actors': actors,
    });
  }
  return items;
}
