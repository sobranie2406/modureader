import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:modu_reader/service/network/http_log.dart';
import 'package:modu_reader/utils/app_version.dart';

part 'bangumi_api_more.dart';

/// Sanitized failures from Bangumi. Messages never carry response bodies,
/// request headers or credentials.
class BangumiException implements Exception {
  const BangumiException(this.code);
  final String code;
  @override
  String toString() => 'Bangumi: $code';
}

const String bangumiApiHost = 'api.bgm.tv';
const String bangumiNextApiHost = 'next.bgm.tv';
const String bangumiOAuthBase = 'https://bgm.tv';
const Set<String> _imageHosts = {'lain.bgm.tv', 'bgm.tv'};

/// Validates and normalizes an optional user-supplied HTTPS base address.
/// Empty input means "use the official address" and returns null. Only
/// `https://host[:port][/path]` is accepted: no credentials, query, fragment,
/// whitespace or dot path segments. User-supplied relays are never bundled;
/// they only take effect when the user configures them locally.
String? normalizeBangumiBase(String? raw) {
  final value = (raw ?? '').trim();
  if (value.isEmpty) return null;
  if (value.length > 512 || RegExp(r'[\s\\\x00-\x1F\x7F]').hasMatch(value)) {
    throw const FormatException('Invalid Bangumi base address');
  }
  final schemeEnd = value.indexOf('://');
  if (schemeEnd >= 0) {
    final pathStart = value.indexOf('/', schemeEnd + 3);
    if (pathStart >= 0) {
      for (final segment in value.substring(pathStart).split('/')) {
        final String decoded;
        try {
          decoded = Uri.decodeComponent(segment);
        } catch (_) {
          throw const FormatException('Invalid Bangumi base address');
        }
        if (decoded == '.' || decoded == '..') {
          throw const FormatException('Invalid Bangumi base address');
        }
      }
    }
  }
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme.toLowerCase() != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    throw const FormatException('Invalid Bangumi base address');
  }
  if (uri.hasPort && (uri.port <= 0 || uri.port > 65535)) {
    throw const FormatException('Invalid Bangumi base address');
  }
  var path = uri.path;
  while (path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  return uri.replace(scheme: 'https', path: path).toString();
}

/// Base addresses for Bangumi's three hosts. Defaults are always the official
/// hosts; a user may point one or more at a self-hosted reverse proxy. Invalid
/// stored values silently fall back to the official host, never to a mirror.
class BangumiEndpoints {
  const BangumiEndpoints({
    this.apiBase = officialApiBase,
    this.nextBase = officialNextBase,
    this.coverBase = officialCoverBase,
  });

  static const officialApiBase = 'https://api.bgm.tv';
  static const officialNextBase = 'https://next.bgm.tv';
  static const officialCoverBase = 'https://lain.bgm.tv';

  final String apiBase, nextBase, coverBase;

  factory BangumiEndpoints.fromStored(
      {String? apiBase, String? nextBase, String? coverBase}) {
    String safe(String? raw, String fallback) {
      try {
        return normalizeBangumiBase(raw) ?? fallback;
      } on FormatException {
        return fallback;
      }
    }

    return BangumiEndpoints(
      apiBase: safe(apiBase, officialApiBase),
      nextBase: safe(nextBase, officialNextBase),
      coverBase: safe(coverBase, officialCoverBase),
    );
  }

  bool get hasCustom =>
      apiBase != officialApiBase ||
      nextBase != officialNextBase ||
      coverBase != officialCoverBase;
  bool get customApi => apiBase != officialApiBase;
  bool get customNext => nextBase != officialNextBase;
  bool get customCover => coverBase != officialCoverBase;
  String get apiHost => Uri.parse(apiBase).host;
  String get nextHost => Uri.parse(nextBase).host;
  String get coverHost => Uri.parse(coverBase).host;

  Uri apiUri(String path, [Map<String, String>? query]) =>
      _join(apiBase, path, query);
  Uri nextUri(String path, [Map<String, String>? query]) =>
      _join(nextBase, path, query);

  static Uri _join(String base, String path, Map<String, String>? query) {
    final uri = Uri.parse(base);
    return uri.replace(path: '${uri.path}$path', queryParameters: query);
  }
}

/// Bounds for the cached public comment section so one book's sidecar stays
/// comfortably below [BangumiData.maxBytes] even with the public info section.
const int bangumiMaxCachedComments = 200;
const int bangumiMaxCommentLength = 400;
const int bangumiDefaultCommentPageSize = 20;
const int bangumiMaxCommentPageSize = 50;

String bangumiText(Object? value) => value is String ? value.trim() : '';
Map<String, dynamic> bangumiMap(Object? value) =>
    value is Map<String, dynamic> ? value : <String, dynamic>{};

const String _wsPattern = '\\s+';

/// Only HTTPS image links served by Bangumi's own hosts (or the user's
/// configured cover relay) are accepted. Relays are normalized to a canonical
/// official URL for portable caches and rewritten again only at download time.
Uri? bangumiImageUri(Object? value,
    {BangumiEndpoints endpoints = const BangumiEndpoints()}) {
  final raw = bangumiText(value);
  if (raw.isEmpty) return null;
  final uri = Uri.tryParse(raw);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment) {
    return null;
  }
  final host = uri.host.toLowerCase();
  final port = uri.hasPort ? uri.port : 443;
  if (endpoints.customCover) {
    final base = Uri.parse(endpoints.coverBase);
    final basePort = base.hasPort ? base.port : 443;
    if (host == base.host.toLowerCase() &&
        port == basePort &&
        uri.path.length > base.path.length &&
        uri.path.startsWith(base.path)) {
      final suffix = uri.path.substring(base.path.length);
      return Uri(
        scheme: 'https',
        host: 'lain.bgm.tv',
        path: suffix,
        query: uri.hasQuery ? uri.query : null,
      );
    }
  }
  final official = _imageHosts.contains(host) || host.endsWith('.bgm.tv');
  if (!official || port != 443) return null;
  return uri;
}

/// Maps a canonical cover URL to the actual download URL for [endpoints]. The
/// configured cover relay receives only the public path and query.
Uri? bangumiCoverRequestUri(String url, BangumiEndpoints endpoints) {
  final canonical = bangumiImageUri(url, endpoints: endpoints);
  if (canonical == null) return null;
  if (!endpoints.customCover) return canonical;
  final base = Uri.parse(endpoints.coverBase);
  return base.replace(
    path: '${base.path}${canonical.path}',
    query: canonical.hasQuery ? canonical.query : null,
  );
}

int? _nonNegative(Object? value) {
  if (value is! num || !value.isFinite || value < 0) return null;
  return value.toInt();
}

String _line(Object? value, int max) {
  if (value is! String) return '';
  final text = value.trim().replaceAll(RegExp(_wsPattern), ' ');
  return text.length > max ? text.substring(0, max) : text;
}

String _summary(Object? value) {
  if (value is! String) return '';
  var text = value
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll(RegExp('[\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F\\x7F]'), '')
      .trim();
  if (text.length > 12000) text = text.substring(0, 12000);
  return text;
}

List<Map<String, String>> _infobox(Object? value) {
  if (value is! List) return const [];
  final entries = <Map<String, String>>[];
  for (final raw in value.take(40)) {
    if (raw is! Map) continue;
    final key = _line(raw['key'], 100);
    if (key.isEmpty) continue;
    final rawValue = raw['value'];
    final parts = <String>[];
    if (rawValue is String) {
      final text = rawValue.trim().replaceAll(RegExp(_wsPattern), ' ');
      if (text.isNotEmpty) parts.add(text);
    } else if (rawValue is List) {
      for (final item in rawValue) {
        final text = item is Map ? _line(item['v'], 300) : _line(item, 300);
        if (text.isNotEmpty) parts.add(text);
      }
    }
    if (parts.isEmpty) continue;
    final joined = parts.join(' / ');
    entries.add({
      'key': key,
      'value': joined.length > 500 ? joined.substring(0, 500) : joined,
    });
  }
  return entries;
}

List<Map<String, dynamic>> _tags(Object? value) {
  if (value is! List) return const [];
  final tags = <Map<String, dynamic>>[];
  for (final raw in value.take(30)) {
    if (raw is! Map) continue;
    final name = _line(raw['name'], 100);
    if (name.isEmpty) continue;
    tags.add({'name': name, 'count': _nonNegative(raw['count']) ?? 0});
  }
  return tags;
}

Map<String, dynamic>? _rating(Object? value) {
  if (value is! Map) return null;
  final rating = <String, dynamic>{};
  final rank = _nonNegative(value['rank']);
  if (rank != null && value.containsKey('rank')) rating['rank'] = rank;
  final total = _nonNegative(value['total']);
  if (total != null && value.containsKey('total')) rating['total'] = total;
  final rawCount = value['count'];
  if (rawCount is Map) {
    final counts = <String, int>{};
    for (var i = 1; i <= 10; i++) {
      final count = _nonNegative(rawCount['$i']);
      if (count != null) counts['$i'] = count;
    }
    if (counts.isNotEmpty) rating['count'] = counts;
  }
  final rawScore = value['score'];
  if (rawScore is num && rawScore.isFinite && rawScore >= 0 && rawScore <= 10) {
    rating['score'] = rawScore;
  }
  return rating.isEmpty ? null : rating;
}

/// Whitelists public book fields for display and the portable cache. Accepts
/// both API responses and its own output, so cache reads never rescale values.
Map<String, dynamic> bangumiInfo(Object? raw,
    {BangumiEndpoints endpoints = const BangumiEndpoints()}) {
  if (raw is! Map<String, dynamic>) {
    throw const BangumiException('invalidResponse');
  }
  final id = raw['id'];
  if (id is! int || id <= 0 || id > 2147483647 || raw['type'] != 1) {
    throw const BangumiException('invalidResponse');
  }
  final name = _line(raw['name'], 300);
  final nameCn = _line(raw['name_cn'], 300);
  if (name.isEmpty && nameCn.isEmpty) {
    throw const BangumiException('invalidResponse');
  }
  final result = <String, dynamic>{
    'id': id,
    'type': 1,
    'name': name,
    'name_cn': nameCn,
    'platform': _line(raw['platform'], 60),
    'date': _line(raw['date'], 30),
    'summary': _summary(raw['summary']),
  };
  String? cover;
  final direct = raw['cover'];
  if (direct is String) {
    cover = bangumiImageUri(direct, endpoints: endpoints)?.toString();
  }
  if (cover == null && raw['images'] is Map) {
    final images = raw['images'] as Map;
    for (final size in ['large', 'common', 'medium', 'small', 'grid']) {
      final uri = bangumiImageUri(images[size], endpoints: endpoints);
      if (uri != null) {
        cover = uri.toString();
        break;
      }
    }
  }
  if (cover != null) result['cover'] = cover;
  final rating = _rating(raw['rating']);
  if (rating != null) result['rating'] = rating;
  final tags = _tags(raw['tags']);
  if (tags.isNotEmpty) result['tags'] = tags;
  final infobox = _infobox(raw['infobox']);
  if (infobox.isNotEmpty) result['infobox'] = infobox;
  final eps = _nonNegative(raw['eps']);
  if (eps != null && eps > 0) result['eps'] = eps;
  final volumes = _nonNegative(raw['volumes']);
  if (volumes != null && volumes > 0) result['volumes'] = volumes;
  return result;
}

String bangumiTitle(Map<String, dynamic> info) {
  final cn = bangumiText(info['name_cn']);
  return cn.isNotEmpty ? cn : bangumiText(info['name']);
}

/// First infobox value for [key], or an empty string.
String bangumiInfoboxValue(Map<String, dynamic> info, String key) {
  for (final raw in (info['infobox'] as List? ?? const [])) {
    if (raw is Map && raw['key'] == key) return raw['value'] as String? ?? '';
  }
  return '';
}

class BangumiSearchPage {
  const BangumiSearchPage({
    required this.books,
    required this.total,
    required this.limit,
    required this.nextOffset,
    required this.hasMore,
  });
  final List<Map<String, dynamic>> books;
  final int total, limit, nextOffset;
  final bool hasMore;
}

class BangumiCommentsPage {
  const BangumiCommentsPage({
    required this.comments,
    required this.total,
    required this.nextOffset,
    required this.hasMore,
  });
  final List<Map<String, dynamic>> comments;
  final int total, nextOffset;
  final bool hasMore;
}

String _commentText(Object? value, int max) {
  if (value is! String) return '';
  final text = value
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll(RegExp('[\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F\\x7F]'), '')
      .trim();
  return text.length > max ? text.substring(0, max) : text;
}

/// Whitelists one public short comment (吐槽/短评). Returns null when the row
/// cannot be shown; malformed rows are skipped without failing the page.
Map<String, dynamic>? bangumiComment(Object? raw) {
  if (raw is! Map) return null;
  final id = raw['id'];
  if (id is! int || id <= 0 || id > 2147483647) return null;
  final comment = _commentText(raw['comment'], bangumiMaxCommentLength);
  if (comment.isEmpty) return null;
  final rawUser = raw['user'];
  var name = '';
  if (rawUser is Map) {
    name = _line(rawUser['nickname'], 60);
    if (name.isEmpty) name = _line(rawUser['username'], 60);
  } else {
    // Already-normalized cached comments carry the display name as a string.
    name = _line(rawUser, 60);
  }
  final result = <String, dynamic>{
    'id': id,
    'user': name,
    'comment': comment,
  };
  final rate = raw['rate'];
  if (rate is num && rate.isFinite && rate > 0 && rate <= 10) {
    result['rate'] = rate.toInt();
  }
  final updated = raw['updatedAt'];
  // The review UI converts epoch seconds to a Dart DateTime.
  if (updated is num && updated >= 1 && updated <= 8640000000000) {
    result['updatedAt'] = updated.toInt();
  }
  return result;
}

/// Normalizes the cached comment section. Unlike API page parsing this is
/// strict: a cached section either round-trips unchanged or is rejected.
Map<String, dynamic> bangumiCommentsData(Object? raw) {
  if (raw is! Map<String, dynamic>) {
    throw const BangumiException('invalidResponse');
  }
  final total = raw['total'], nextOffset = raw['nextOffset'];
  final hasMore = raw['hasMore'], rawItems = raw['items'];
  if (total is! int ||
      total < 0 ||
      nextOffset is! int ||
      nextOffset < 0 ||
      hasMore is! bool ||
      rawItems is! List ||
      rawItems.length > bangumiMaxCachedComments) {
    throw const BangumiException('invalidResponse');
  }
  final items = <Map<String, dynamic>>[];
  for (final item in rawItems) {
    final comment = bangumiComment(item);
    if (comment == null) throw const BangumiException('invalidResponse');
    items.add(comment);
  }
  return {
    'total': total,
    'nextOffset': nextOffset,
    'hasMore': hasMore && items.length < bangumiMaxCachedComments,
    'items': items,
  };
}

Map<String, dynamic> bangumiEmptyComments() => {
      'total': 0,
      'nextOffset': 0,
      'hasMore': false,
      'items': <Map<String, dynamic>>[],
    };

/// Whitelists the authenticated user's own collection state. Never persisted
/// or synced: it is personal data fetched on demand with the local PAT.
Map<String, dynamic> bangumiCollection(Object? raw, int subjectId) {
  if (raw is! Map<String, dynamic> || raw['subject_id'] != subjectId) {
    throw const BangumiException('invalidResponse');
  }
  final type = raw['type'];
  if (type is! int || type < 1 || type > 5) {
    throw const BangumiException('invalidResponse');
  }
  final rawRate = raw['rate'];
  final rate =
      rawRate is num && rawRate.isFinite && rawRate >= 0 && rawRate <= 10
          ? rawRate.toInt()
          : 0;
  final result = <String, dynamic>{
    'subject_id': subjectId,
    'type': type,
    'rate': rate,
    'comment': _commentText(raw['comment'], 2000),
  };
  final epStatus = _nonNegative(raw['ep_status']);
  if (epStatus != null) result['ep_status'] = epStatus;
  final volStatus = _nonNegative(raw['vol_status']);
  if (volStatus != null) result['vol_status'] = volStatus;
  if (raw['private'] == true) result['private'] = true;
  final updated = raw['updated_at'];
  if (updated is String && updated.isNotEmpty && updated.length <= 64) {
    result['updated_at'] = updated;
  }
  return result;
}

/// Public, read-only Bangumi API client. Uses the application's HTTP client so
/// AnxHttpProxyOverrides applies the user's in-app proxy settings.
class BangumiApi {
  BangumiApi({
    http.Client? client,
    this.userAgent = 'ModuReader (https://github.com/sobranie2406/modureader)',
    this.endpoints = const BangumiEndpoints(),
  }) : _client = loggedHttpClient('bangumi_api', inner: client);

  final http.Client _client;
  final String userAgent;
  final BangumiEndpoints endpoints;
  static const maxSearchBytes = 2 * 1024 * 1024;
  static const maxSubjectBytes = 1024 * 1024;
  static const maxCommentsBytes = 1024 * 1024;
  static const maxCoverBytes = 5 * 1024 * 1024;
  static const maxKeywordLength = 200;

  void close() => _client.close();

  Future<Uint8List> _bytes(http.BaseRequest request, int limit) async {
    try {
      return await (() async {
        request.followRedirects = false;
        final response = await _client.send(request);
        final status = response.statusCode;
        if (status == 401 || status == 403) {
          throw const BangumiException('unauthorized');
        }
        if (status == 404) throw const BangumiException('notFound');
        if (status == 429) throw const BangumiException('rateLimited');
        if (status == 413) throw const BangumiException('tooLarge');
        if (status != 200) throw const BangumiException('network');
        if ((response.contentLength ?? 0) > limit) {
          throw const BangumiException('tooLarge');
        }
        final out = BytesBuilder(copy: false);
        await for (final chunk in response.stream) {
          if (out.length + chunk.length > limit) {
            throw const BangumiException('tooLarge');
          }
          out.add(chunk);
        }
        return out.takeBytes();
      })()
          .timeout(const Duration(seconds: 20));
    } on BangumiException {
      rethrow;
    } on TimeoutException {
      throw const BangumiException('network');
    } on Exception {
      // Raw network errors may include hosts or headers; only stable codes cross.
      throw const BangumiException('network');
    }
  }

  Future<Map<String, dynamic>> _json(
      http.BaseRequest request, int limit) async {
    final bytes = await _bytes(request, limit);
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map<String, dynamic>) {
        throw const BangumiException('invalidResponse');
      }
      return decoded;
    } on BangumiException {
      rethrow;
    } catch (_) {
      throw const BangumiException('invalidResponse');
    }
  }

  /// Searches books only (type 1); animation, characters and staff are omitted.
  Future<BangumiSearchPage> searchBooks(String keyword,
      {int offset = 0, int limit = 10}) async {
    final query = keyword.trim();
    if (query.isEmpty ||
        query.length > maxKeywordLength ||
        offset < 0 ||
        limit < 1 ||
        limit > 30) {
      throw const BangumiException('invalidQuery');
    }
    final request = http.Request(
        'POST',
        endpoints.apiUri('/v0/search/subjects', {
          'limit': '$limit',
          'offset': '$offset',
        }))
      ..headers.addAll({
        'Accept': 'application/json',
        'Content-Type': 'application/json; charset=utf-8',
        'User-Agent': userAgent,
      })
      ..body = jsonEncode({
        'keyword': query,
        'filter': {
          'type': [1],
          'nsfw': false,
        },
      });
    final data = await _json(request, maxSearchBytes);
    final rows = data['data'];
    final total = _nonNegative(data['total']);
    if (rows is! List || total == null) {
      throw const BangumiException('invalidResponse');
    }
    final books = <Map<String, dynamic>>[];
    for (final raw in rows) {
      if (raw is! Map<String, dynamic> || raw['type'] != 1) continue;
      try {
        books.add(bangumiInfo(raw, endpoints: endpoints));
      } on BangumiException {
        // One malformed entry must not discard the remaining candidates.
      }
    }
    final nextOffset = offset + rows.length;
    return BangumiSearchPage(
      books: books,
      total: total,
      limit: _nonNegative(data['limit']) ?? limit,
      nextOffset: nextOffset,
      hasMore: rows.isNotEmpty && nextOffset < total,
    );
  }

  Future<Map<String, dynamic>> info(int id) async {
    if (id <= 0) throw const BangumiException('invalidQuery');
    final request = http.Request('GET', endpoints.apiUri('/v0/subjects/$id'))
      ..headers.addAll({
        'Accept': 'application/json',
        'User-Agent': userAgent,
      });
    final result = bangumiInfo(await _json(request, maxSubjectBytes),
        endpoints: endpoints);
    if (result['id'] != id) {
      throw const BangumiException('invalidResponse');
    }
    return result;
  }

  /// Public short comments from Bangumi's next API. Offset is the server's
  /// row offset (0-based); `total` counts all rows, not pages.
  Future<BangumiCommentsPage> comments(int subjectId,
      {int offset = 0, int limit = bangumiDefaultCommentPageSize}) async {
    if (subjectId <= 0 ||
        subjectId > 2147483647 ||
        offset < 0 ||
        offset > 1000000 ||
        limit < 1 ||
        limit > bangumiMaxCommentPageSize) {
      throw const BangumiException('invalidQuery');
    }
    final request = http.Request(
      'GET',
      endpoints.nextUri('/p1/subjects/$subjectId/comments', {
        'limit': '$limit',
        'offset': '$offset',
      }),
    )..headers.addAll({
        'Accept': 'application/json',
        'User-Agent': userAgent,
      });
    final data = await _json(request, maxCommentsBytes);
    final rows = data['data'];
    final total = _nonNegative(data['total']);
    if (rows is! List || total == null) {
      throw const BangumiException('invalidResponse');
    }
    final comments = <Map<String, dynamic>>[];
    final seen = <int>{};
    for (final raw in rows) {
      final comment = bangumiComment(raw);
      if (comment != null && seen.add(comment['id'] as int)) {
        comments.add(comment);
      }
    }
    final nextOffset = offset + rows.length;
    return BangumiCommentsPage(
      comments: comments,
      total: total,
      nextOffset: nextOffset,
      hasMore: rows.isNotEmpty && nextOffset < total,
    );
  }

  /// Reads the authenticated user's collection state. Returns null when the
  /// subject is not collected (HTTP 404). The PAT is only sent to the configured API
  /// and is never included in exceptions, messages or caches.
  Future<Map<String, dynamic>?> myCollection(
      int subjectId, String accessToken) async {
    final token = accessToken.trim();
    if (token.length < 8 ||
        token.length > 256 ||
        !RegExp(r'^[\x21-\x7E]+$').hasMatch(token)) {
      throw const BangumiException('invalidToken');
    }
    if (subjectId <= 0 || subjectId > 2147483647) {
      throw const BangumiException('invalidQuery');
    }
    // `/v0/users/-/collections/{id}` (GET) answers 404 even for collected
    // subjects, so read the current username first and use the explicit path.
    final profile = await me(token);
    final username = profile['username'] as String;
    final request = http.Request(
        'GET',
        endpoints.apiUri(
            '/v0/users/${Uri.encodeComponent(username)}/collections/$subjectId'))
      ..headers.addAll({
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
        'User-Agent': userAgent,
      });
    try {
      final data = await _json(request, maxSubjectBytes);
      return bangumiCollection(data, subjectId);
    } on BangumiException catch (e) {
      if (e.code == 'notFound') return null;
      rethrow;
    }
  }

  /// Public cover download. Only declared Bangumi image hosts are contacted
  /// and no credential is ever attached to an image request.
  Future<Uint8List> cover(String url) async {
    final uri = bangumiCoverRequestUri(url, endpoints);
    if (uri == null) throw const BangumiException('invalidResponse');
    final request = http.Request('GET', uri)
      ..headers.addAll({'User-Agent': userAgent});
    return _bytes(request, maxCoverBytes);
  }

  String _token(String accessToken) {
    final token = accessToken.trim();
    if (!bangumiTokenValid(token)) {
      throw const BangumiException('invalidToken');
    }
    return token;
  }

  void _checkSubject(int subjectId) {
    if (subjectId <= 0 || subjectId > 2147483647) {
      throw const BangumiException('invalidQuery');
    }
  }

  http.Request _authed(String method, Uri uri, String token, {Object? body}) {
    final request = http.Request(method, uri)
      ..headers.addAll({
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
        'User-Agent': userAgent,
      });
    if (body != null) {
      // Bangumi's write endpoints require the exact media type
      // `application/json` (a charset parameter yields 415).
      request.headers['Content-Type'] = 'application/json';
      request.bodyBytes = utf8.encode(jsonEncode(body));
    }
    return request;
  }

  /// Sends a request expecting either a JSON body or an empty 204 answer.
  Future<Map<String, dynamic>> _sendJson(http.Request request, int limit,
      {bool emptyAllowed = false}) async {
    try {
      request.followRedirects = false;
      final response = await _client.send(request);
      final status = response.statusCode;
      if (status == 401 || status == 403) {
        throw const BangumiException('unauthorized');
      }
      if (status == 404) throw const BangumiException('notFound');
      if (status == 429) throw const BangumiException('rateLimited');
      if (status == 413) throw const BangumiException('tooLarge');
      if (status == 400 || status == 415 || status == 422) {
        throw const BangumiException('invalidRequest');
      }
      // Bangumi answers write requests with 202 Accepted and an empty body.
      if (emptyAllowed &&
          (status == 200 || status == 201 || status == 202 || status == 204)) {
        await response.stream.drain<void>();
        return const {};
      }
      if (status != 200) throw const BangumiException('network');
      final out = BytesBuilder(copy: false);
      await for (final chunk in response.stream) {
        if (out.length + chunk.length > limit) {
          throw const BangumiException('tooLarge');
        }
        out.add(chunk);
      }
      final decoded = jsonDecode(utf8.decode(out.takeBytes()));
      if (decoded is! Map<String, dynamic>) {
        throw const BangumiException('invalidResponse');
      }
      return decoded;
    } on BangumiException {
      rethrow;
    } on TimeoutException {
      throw const BangumiException('network');
    } on Exception {
      throw const BangumiException('network');
    }
  }

  /// Returns the signed-in Bangumi user for the given token.
  Future<Map<String, dynamic>> me(String accessToken) async {
    final token = _token(accessToken);
    final data = await _sendJson(
        _authed('GET', endpoints.apiUri('/v0/me'), token),
        BangumiApi.maxSubjectBytes);
    return bangumiMe(data);
  }

  /// Reads the authenticated user's collection list (books by default).
  Future<BangumiCollectionListPage> myCollections(String accessToken,
      {int subjectType = 1, int? type, int offset = 0, int limit = 20}) async {
    final token = _token(accessToken);
    if (offset < 0 ||
        limit < 1 ||
        limit > bangumiMaxCollectionsPageSize ||
        (type != null && (type < 1 || type > 5))) {
      throw const BangumiException('invalidQuery');
    }
    final query = <String, String>{
      'subject_type': '$subjectType',
      'limit': '$limit',
      'offset': '$offset',
      if (type != null) 'type': '$type',
    };
    // The list endpoint needs a concrete username; `-` is not accepted there.
    final username = (await me(token))['username'] as String;
    final data = await _sendJson(
        _authed(
            'GET',
            endpoints.apiUri(
                '/v0/users/${Uri.encodeComponent(username)}/collections',
                query),
            token),
        BangumiApi.maxSearchBytes);
    final rows = data['data'];
    final total = _nonNegative(data['total']);
    if (rows is! List || total == null) {
      throw const BangumiException('invalidResponse');
    }
    final items = <Map<String, dynamic>>[];
    for (final raw in rows) {
      final item = bangumiCollectionItem(raw, endpoints: endpoints);
      if (item != null) items.add(item);
    }
    final nextOffset = offset + rows.length;
    return BangumiCollectionListPage(
      items: items,
      total: total,
      nextOffset: nextOffset,
      hasMore: rows.isNotEmpty && nextOffset < total,
    );
  }

  /// Creates or modifies the authenticated user's collection for one subject.
  /// [payload] accepts only whitelisted fields: type, rate, comment, private,
  /// ep_status, vol_status and tags. Sending an empty map is rejected.
  Future<void> saveCollection(
      int subjectId, String accessToken, Map<String, dynamic> payload,
      {bool create = false}) async {
    final token = _token(accessToken);
    _checkSubject(subjectId);
    final body = <String, dynamic>{};
    final type = payload['type'];
    if (type != null) {
      if (type is! int || type < 1 || type > 5) {
        throw const BangumiException('invalidQuery');
      }
      body['type'] = type;
    }
    final rate = payload['rate'];
    if (rate != null) {
      if (rate is! int || rate < 0 || rate > 10) {
        throw const BangumiException('invalidQuery');
      }
      body['rate'] = rate;
    }
    final comment = payload['comment'];
    if (comment != null) {
      if (comment is! String || comment.length > 2000) {
        throw const BangumiException('invalidQuery');
      }
      body['comment'] = comment.trim();
    }
    final isPrivate = payload['private'];
    if (isPrivate != null) {
      if (isPrivate is! bool) throw const BangumiException('invalidQuery');
      body['private'] = isPrivate;
    }
    for (final key in ['ep_status', 'vol_status']) {
      final value = payload[key];
      if (value == null) continue;
      if (value is! int || value < 0 || value > 100000) {
        throw const BangumiException('invalidQuery');
      }
      body[key] = value;
    }
    final tags = payload['tags'];
    if (tags != null) {
      if (tags is! List ||
          tags.length > 20 ||
          tags.any((t) => t is! String || t.isEmpty || t.contains(' '))) {
        throw const BangumiException('invalidQuery');
      }
      body['tags'] = tags;
    }
    if (body.isEmpty) throw const BangumiException('invalidQuery');
    // Writes keep the documented `-` shorthand: the explicit-username route
    // answers 404 for PATCH even on collected subjects (verified 2026-12-16).
    final uri = endpoints.apiUri('/v0/users/-/collections/$subjectId');
    await _sendJson(_authed(create ? 'POST' : 'PATCH', uri, token, body: body),
        BangumiApi.maxSubjectBytes,
        emptyAllowed: true);
  }

  /// Lists the main episodes (type 0) of a subject, newest order preserved.
  Future<BangumiEpisodePage> episodes(int subjectId,
      {int type = 0, int offset = 0, int limit = 100}) async {
    _checkSubject(subjectId);
    if (type < 0 ||
        type > 6 ||
        offset < 0 ||
        limit < 1 ||
        limit > bangumiMaxEpisodesPageSize) {
      throw const BangumiException('invalidQuery');
    }
    final request = http.Request(
        'GET',
        endpoints.apiUri('/v0/episodes', {
          'subject_id': '$subjectId',
          'type': '$type',
          'limit': '$limit',
          'offset': '$offset',
        }))
      ..headers.addAll({'Accept': 'application/json', 'User-Agent': userAgent});
    final data = await _sendJson(request, BangumiApi.maxSearchBytes);
    final rows = data['data'];
    final total = _nonNegative(data['total']);
    if (rows is! List || total == null) {
      throw const BangumiException('invalidResponse');
    }
    final items = <Map<String, dynamic>>[];
    for (final raw in rows) {
      if (raw is! Map<String, dynamic>) continue;
      try {
        items.add(bangumiEpisode(raw, subjectId));
      } on BangumiException {
        // Skip malformed episodes without discarding the page.
      }
    }
    final nextOffset = offset + rows.length;
    return BangumiEpisodePage(
      items: items,
      total: total,
      nextOffset: nextOffset,
      hasMore: rows.isNotEmpty && nextOffset < total,
    );
  }

  /// Reads the user's own episode states for one subject as {episodeId: type}.
  Future<Map<int, int>> myEpisodeStates(int subjectId, String accessToken,
      {int offset = 0, int limit = 100}) async {
    final token = _token(accessToken);
    _checkSubject(subjectId);
    if (offset < 0 || limit < 1 || limit > 1000) {
      throw const BangumiException('invalidQuery');
    }
    // Episode routes only accept the `-` shorthand; the username route
    // rejects the path with 400 (verified 2026-12-16).
    final data = await _sendJson(
        _authed(
            'GET',
            endpoints.apiUri('/v0/users/-/collections/$subjectId/episodes', {
              'limit': '$limit',
              // Match the regular episodes requested by the paged panel.
              'episode_type': '0',
              'offset': '$offset',
            }),
            token),
        BangumiApi.maxSearchBytes);
    final rows = data['data'];
    if (rows is! List) throw const BangumiException('invalidResponse');
    final result = <int, int>{};
    for (final raw in rows) {
      if (raw is! Map) continue;
      final episode = bangumiMap(raw['episode']);
      final id = episode['id'];
      final state = raw['type'];
      if (id is int && state is int && state >= 0 && state <= 3) {
        result[id] = state;
      }
    }
    return result;
  }

  /// Sets one episode's state: 0 none, 1 wish, 2 done, 3 dropped.
  Future<void> setEpisodeState(
      int episodeId, String accessToken, int type) async {
    final token = _token(accessToken);
    if (episodeId <= 0 || episodeId > 2147483647) {
      throw const BangumiException('invalidQuery');
    }
    if (type < 0 || type > 3) throw const BangumiException('invalidQuery');
    await _sendJson(
        _authed(
            'PUT',
            endpoints.apiUri('/v0/users/-/collections/-/episodes/$episodeId'),
            token,
            body: {'type': type}),
        BangumiApi.maxSubjectBytes,
        emptyAllowed: true);
  }

  /// Sets several episodes of one subject to the same state in one request.
  Future<void> setEpisodeStates(
      int subjectId, String accessToken, List<int> episodeIds, int type) async {
    final token = _token(accessToken);
    _checkSubject(subjectId);
    if (type < 0 || type > 3 || episodeIds.isEmpty || episodeIds.length > 500) {
      throw const BangumiException('invalidQuery');
    }
    for (final id in episodeIds) {
      if (id <= 0 || id > 2147483647) {
        throw const BangumiException('invalidQuery');
      }
    }
    await _sendJson(
        _authed(
            'PATCH',
            endpoints.apiUri('/v0/users/-/collections/$subjectId/episodes'),
            token,
            body: {'episode_id': episodeIds, 'type': type}),
        BangumiApi.maxSubjectBytes,
        emptyAllowed: true);
  }

  /// Lists long reviews (书评) for a subject. Offset is the row offset; at
  /// most 20 rows per page. Each summary links to its blog entry id.
  Future<BangumiReviewsPage> reviews(int subjectId,
      {int offset = 0, int limit = bangumiMaxReviewPageSize}) async {
    _checkSubject(subjectId);
    if (offset < 0 ||
        offset > 1000000 ||
        limit < 1 ||
        limit > bangumiMaxReviewPageSize) {
      throw const BangumiException('invalidQuery');
    }
    final request = http.Request(
        'GET',
        endpoints.nextUri('/p1/subjects/$subjectId/reviews', {
          'limit': '$limit',
          'offset': '$offset',
        }))
      ..headers.addAll({'Accept': 'application/json', 'User-Agent': userAgent});
    final data = await _sendJson(request, BangumiApi.maxCommentsBytes);
    final rows = data['data'];
    final total = _nonNegative(data['total']);
    if (rows is! List || total == null) {
      throw const BangumiException('invalidResponse');
    }
    final items = <Map<String, dynamic>>[];
    final seen = <int>{};
    for (final raw in rows) {
      final item = bangumiReviewSummary(raw);
      if (item != null && seen.add(item['id'] as int)) items.add(item);
    }
    final nextOffset = offset + rows.length;
    return BangumiReviewsPage(
      items: items,
      total: total,
      nextOffset: nextOffset,
      hasMore: rows.isNotEmpty && nextOffset < total,
    );
  }

  /// Fetches the full text of one long review (blog entry).
  Future<Map<String, dynamic>> blog(int entryId) async {
    if (entryId <= 0 || entryId > 2147483647) {
      throw const BangumiException('invalidQuery');
    }
    final request = http.Request('GET', endpoints.nextUri('/p1/blogs/$entryId'))
      ..headers.addAll({'Accept': 'application/json', 'User-Agent': userAgent});
    return bangumiBlog(await _sendJson(request, BangumiApi.maxSearchBytes));
  }

  /// Sends a request whose successful answer is a bare JSON array.
  Future<List<dynamic>> _sendList(http.Request request, int limit) async {
    try {
      request.followRedirects = false;
      final response = await _client.send(request);
      final status = response.statusCode;
      if (status == 401 || status == 403) {
        throw const BangumiException('unauthorized');
      }
      if (status == 404) throw const BangumiException('notFound');
      if (status == 429) throw const BangumiException('rateLimited');
      if (status == 413) throw const BangumiException('tooLarge');
      if (status != 200) throw const BangumiException('network');
      final out = BytesBuilder(copy: false);
      await for (final chunk in response.stream) {
        if (out.length + chunk.length > limit) {
          throw const BangumiException('tooLarge');
        }
        out.add(chunk);
      }
      final decoded = jsonDecode(utf8.decode(out.takeBytes()));
      if (decoded is! List) throw const BangumiException('invalidResponse');
      return decoded;
    } on BangumiException {
      rethrow;
    } on TimeoutException {
      throw const BangumiException('network');
    } on Exception {
      throw const BangumiException('network');
    }
  }

  /// Related subjects (series, adaptations, ...) of one subject.
  Future<List<Map<String, dynamic>>> relatedSubjects(int subjectId) async {
    _checkSubject(subjectId);
    final request = http.Request(
        'GET', endpoints.apiUri('/v0/subjects/$subjectId/subjects'))
      ..headers.addAll({'Accept': 'application/json', 'User-Agent': userAgent});
    return bangumiRelatedSubjects(
        await _sendList(request, BangumiApi.maxSubjectBytes),
        endpoints: endpoints);
  }

  /// Characters credited to one subject (may be empty for books).
  Future<List<Map<String, dynamic>>> subjectCharacters(int subjectId) async {
    _checkSubject(subjectId);
    final request = http.Request(
        'GET', endpoints.apiUri('/v0/subjects/$subjectId/characters'))
      ..headers.addAll({'Accept': 'application/json', 'User-Agent': userAgent});
    return bangumiRelatedCharacters(
        await _sendList(request, BangumiApi.maxSubjectBytes));
  }

  /// Staff and credited persons of one subject.
  Future<List<Map<String, dynamic>>> subjectPersons(int subjectId) async {
    _checkSubject(subjectId);
    final request = http.Request(
        'GET', endpoints.apiUri('/v0/subjects/$subjectId/persons'))
      ..headers.addAll({'Accept': 'application/json', 'User-Agent': userAgent});
    return bangumiRelatedPersons(
        await _sendList(request, BangumiApi.maxSubjectBytes));
  }
}

/// Identifies Modu to Bangumi's public API. The installed version is preferred.
Future<String> currentBangumiUserAgent() async {
  try {
    final version = await getAppVersion();
    return 'ModuReader/$version (https://github.com/sobranie2406/modureader)';
  } catch (_) {
    return 'ModuReader (https://github.com/sobranie2406/modureader)';
  }
}
