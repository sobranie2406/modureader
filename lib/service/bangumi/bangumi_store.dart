import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:modu_reader/service/bangumi/bangumi_api.dart';
import 'package:path_provider/path_provider.dart';

/// One book's Bangumi association and public metadata cache.
///
/// A binding is a generation: linking, changing or unlinking invalidates old
/// sections, responses arriving late and snapshots written by other devices.
/// Only whitelisted public fields are ever persisted.
class BangumiData {
  static const maxBytes = 512 * 1024;
  static final _stampPattern = RegExp(r'^\d{20}:[a-f0-9]{32}$');

  static bool _validStamp(Object? value) {
    if (value is! String || !_stampPattern.hasMatch(value)) return false;
    final time = int.tryParse(value.split(':').first);
    return time != null && time > 0 && time < 8640000000000000;
  }

  static const sections = {'info', 'comments'};
  static Map<String, dynamic> empty() =>
      {'version': 1, 'binding': null, 'sections': <String, dynamic>{}};

  static String stamp(Iterable<String> previous) {
    var time = DateTime.now().toUtc().microsecondsSinceEpoch;
    for (final value in previous) {
      time = max(time, int.parse(value.split(':').first) + 1);
    }
    final random = Random.secure();
    final salt = List<String>.generate(
            16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();
    return '${time.toString().padLeft(20, '0')}:$salt';
  }

  static int? bookId(Map<String, dynamic> data) {
    final id = bangumiMap(data['binding'])['bookId'];
    return id is int ? id : null;
  }

  static String? revision(Map<String, dynamic> data) =>
      bangumiMap(data['binding'])['stamp'] as String?;

  static Map<String, dynamic> section(Map<String, dynamic> data, String name) =>
      bangumiMap(bangumiMap(data['sections'])[name]);

  static Map<String, dynamic> content(Map<String, dynamic> data, String name) =>
      bangumiMap(section(data, name)['data']);

  static DateTime updated(Map<String, dynamic> section) =>
      DateTime.fromMicrosecondsSinceEpoch(
          int.parse((section['stamp'] as String).split(':').first),
          isUtc: true);

  static Map<String, dynamic> normalize(Object? raw) {
    if (raw is! Map<String, dynamic> ||
        raw['version'] != 1 ||
        utf8.encode(jsonEncode(raw)).length > maxBytes) {
      throw const FormatException('Invalid Bangumi snapshot');
    }
    final binding = raw['binding'];
    if (binding == null) return empty();
    if (binding is! Map<String, dynamic> || !_validStamp(binding['stamp'])) {
      throw const FormatException('Invalid Bangumi binding');
    }
    final id = binding['bookId'];
    if (id != null && (id is! int || id <= 0 || id > 2147483647)) {
      throw const FormatException('Invalid Bangumi book');
    }
    final result = <String, dynamic>{
      'version': 1,
      'binding': {'bookId': id, 'stamp': binding['stamp']},
      'sections': <String, dynamic>{},
    };
    if (id == null) return result;
    final items = bangumiMap(raw['sections']);
    for (final name in sections) {
      final item = items[name];
      if (item == null) continue;
      if (item is! Map<String, dynamic> || !_validStamp(item['stamp'])) {
        throw const FormatException('Invalid Bangumi section');
      }
      late final Map<String, dynamic> normalized;
      if (name == 'info') {
        try {
          normalized = bangumiInfo(item['data']);
        } catch (_) {
          throw const FormatException('Invalid Bangumi entry');
        }
        if (normalized['id'] != id) {
          throw const FormatException('Bangumi source mismatch');
        }
      } else {
        try {
          normalized = bangumiCommentsData(item['data']);
        } catch (_) {
          throw const FormatException('Invalid Bangumi comments');
        }
      }
      (result['sections'] as Map)[name] = {
        'stamp': item['stamp'],
        'data': normalized,
      };
    }
    return result;
  }

  static Map<String, dynamic> merge(
      Map<String, dynamic> a, Map<String, dynamic> b) {
    a = normalize(a);
    b = normalize(b);
    final ar = revision(a) ?? '', br = revision(b) ?? '';
    if (ar != br) return ar.compareTo(br) > 0 ? a : b;
    // Same generation with differing identities is invalid, not a remapping.
    if (bookId(a) != bookId(b)) {
      throw const FormatException('Conflicting Bangumi binding');
    }
    for (final name in sections) {
      final left = section(a, name), right = section(b, name);
      final comparison =
          '${left['stamp'] ?? ''}'.compareTo('${right['stamp'] ?? ''}');
      if (comparison < 0 ||
          (comparison == 0 &&
              jsonEncode(left).compareTo(jsonEncode(right)) < 0)) {
        (a['sections'] as Map)[name] = right;
      }
    }
    return normalize(a);
  }
}

class BangumiStore {
  BangumiStore(this.localBookKey, {this.directory});
  final String localBookKey;
  final Directory? directory;
  static final _locks = <String, Future<void>>{};

  Future<File> _file() async {
    final root = directory ??
        Directory(
            '${(await getApplicationSupportDirectory()).path}/bangumi-metadata');
    return File(
        '${root.path}/${sha256.convert(utf8.encode(localBookKey))}.json');
  }

  Future<Map<String, dynamic>> _read(File file) async {
    if (!await file.exists()) return BangumiData.empty();
    if (await file.length() > BangumiData.maxBytes) {
      throw const FormatException('Bangumi cache too large');
    }
    return BangumiData.normalize(jsonDecode(await file.readAsString()));
  }

  Future<Map<String, dynamic>> read() async {
    final file = await _file();
    await _locks[file.path];
    return _read(file);
  }

  Future<Map<String, dynamic>> _change(
      Map<String, dynamic> Function(Map<String, dynamic>) change) async {
    final file = await _file();
    final previous = _locks[file.path];
    final done = Completer<void>();
    _locks[file.path] = done.future;
    await previous;
    try {
      final data = BangumiData.normalize(change(await _read(file)));
      await file.parent.create(recursive: true);
      final temp = File('${file.path}.part');
      await temp.writeAsString(jsonEncode(data), flush: true);
      await temp.rename(file.path);
      return data;
    } finally {
      done.complete();
      if (identical(_locks[file.path], done.future)) _locks.remove(file.path);
    }
  }

  /// Associates this local book with a Bangumi subject and its public details.
  /// Passing null clears the association but keeps a tombstone for sync.
  Future<Map<String, dynamic>> bind(Map<String, dynamic>? info) =>
      _change((old) {
        final stamp = BangumiData.stamp([
          if (BangumiData.revision(old) case final String s) s,
        ]);
        return {
          'version': 1,
          'binding': {'bookId': info?['id'], 'stamp': stamp},
          'sections': {
            if (info != null)
              'info': {'stamp': stamp, 'data': bangumiInfo(info)},
          },
        };
      });

  Future<Map<String, dynamic>> saveInfo(
          String expectedRevision, Map<String, dynamic> info) =>
      _change((data) {
        if (BangumiData.revision(data) != expectedRevision) return data;
        final old = BangumiData.section(data, 'info');
        (data['sections'] as Map)['info'] = {
          'stamp': BangumiData.stamp([
            expectedRevision,
            if (old['stamp'] case final String s) s,
          ]),
          'data': bangumiInfo(info),
        };
        return data;
      });

  /// Caches one fetched page of public short comments. First pages replace the
  /// section; later pages append unique comments in server order. The binding
  /// revision guards against pages arriving after a rebind or unlink.
  Future<Map<String, dynamic>> saveComments(
          String expectedRevision, BangumiCommentsPage page,
          {bool reset = false}) =>
      _change((data) {
        if (BangumiData.revision(data) != expectedRevision) return data;
        final old = BangumiData.section(data, 'comments');
        final items = <int, Map<String, dynamic>>{};
        if (!reset) {
          for (final raw
              in (BangumiData.content(data, 'comments')['items'] as List? ??
                  const [])) {
            if (raw is Map<String, dynamic> && raw['id'] is int) {
              items[raw['id'] as int] = raw;
            }
          }
        }
        var truncated = false;
        for (final raw in page.comments) {
          final comment = bangumiComment(raw);
          if (comment == null) continue;
          final id = comment['id'] as int;
          if (items.containsKey(id)) continue;
          if (items.length >= bangumiMaxCachedComments) {
            truncated = true;
            break;
          }
          items[id] = comment;
        }
        (data['sections'] as Map)['comments'] = {
          'stamp': BangumiData.stamp([
            expectedRevision,
            if (old['stamp'] case final String s) s,
          ]),
          'data': {
            'total': page.total,
            'nextOffset': page.nextOffset,
            'hasMore': page.hasMore && !truncated,
            'items': items.values.toList(),
          },
        };
        return data;
      });

  Future<Map<String, dynamic>> merge(Map<String, dynamic> incoming) =>
      _change((local) => BangumiData.merge(local, incoming));
}
