import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive_io.dart' hide ZLibDecoder;
import 'package:dict_reader/dict_reader.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

const _mib = 1024 * 1024;
const _gib = 1024 * _mib;
const _entryLimit = 4 * _mib;
const _indexLimit = 128 * _mib;
const _dataLimit = 4 * _gib;
const _totalLimit = 8 * _gib;
const _fileLimit = 4096;
const _wordLimit = 4000000;
const _resourceCountLimit = 500000;
const dictionaryResourceLimit = 64 * _mib;

String dictionaryResourcePath(String path) {
  final normalized =
      path.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');
  if (normalized.isEmpty ||
      normalized.contains(':') ||
      normalized.contains('\u0000') ||
      normalized.split('/').contains('..')) {
    throw const DictionaryFailure('resource');
  }
  return p.posix.normalize(normalized);
}

const dictionaryResourceTypes = {
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.gif': 'image/gif',
  '.webp': 'image/webp',
  '.svg': 'image/svg+xml',
  '.mp3': 'audio/mpeg',
  '.wav': 'audio/wav',
  '.ogg': 'audio/ogg',
  '.m4a': 'audio/mp4',
  '.aac': 'audio/aac',
  '.css': 'text/css',
  '.js': 'text/javascript',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
  '.ttf': 'font/ttf',
};

class DictionaryFailure implements Exception {
  const DictionaryFailure(this.code);
  final String code;
  @override
  String toString() => 'DictionaryFailure($code)';
}

class LocalDictionary {
  const LocalDictionary(
      this.id, this.name, this.format, this.count, this.enabled);
  final String id, name, format;
  final int count;
  final bool enabled;
}

class DictionaryEntry {
  const DictionaryEntry(this.dictionary, this.word, this.definition,
      {this.dictionaryId,
      this.sourceUri,
      this.license,
      this.licenseUri,
      this.html,
      this.attribution});
  final String dictionary, word, definition;
  final String? dictionaryId, license, attribution;
  final Uri? sourceUri, licenseUri;
  final String? html;
}

class _DictionaryQueue {
  Future<void> _tail = Future.value();

  Future<T> call<T>(Future<T> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return next;
  }
}

/// Independent local storage: deliberately outside book DB, prefs and WebDAV
/// backup manifests. Dictionary content never participates in synchronization.
class LocalDictionaryStore {
  LocalDictionaryStore(this.root);
  final String root;
  // Imports stage their own database and publish it by atomic rename.
  // Keep lookups of installed dictionaries available during a long import.
  final _serial = _DictionaryQueue();
  final _imports = _DictionaryQueue();

  Future<List<LocalDictionary>> list() => _serial(() => _listAsync(root));

  Future<void> importFiles(List<String> paths, String name,
          {void Function(int count)? onProgress,
          void Function(int count)? onResourceProgress}) =>
      _imports(() async {
        _checkName(name);
        final directory = root;
        final files = List<String>.of(paths);
        final port = ReceivePort();
        final subscription = port.listen((count) {
          if (count is int) onProgress?.call(count);
          if (count is ({int resources})) {
            onResourceProgress?.call(count.resources);
          }
        });
        final send = port.sendPort;
        try {
          await _importAsync(directory, files, name.trim(), send);
        } finally {
          await subscription.cancel();
          port.close();
        }
      });

  Future<void> rename(String id, String name) => _update(id, name: name);
  Future<void> enable(String id, bool enabled) => _update(id, enabled: enabled);
  Future<void> _update(String id, {String? name, bool? enabled}) =>
      _serial(() async {
        if (name != null) _checkName(name);
        final path = _dictionaryPath(root, id);
        await _updateAsync(path, name, enabled);
      });

  Future<void> delete(String id) => _serial(() async {
        // Only remove the imported copy. Never delete the user's source files.
        final file = File(_dictionaryPath(root, id));
        if (await file.exists()) await file.delete();
      });

  Future<List<DictionaryEntry>> lookup(String word,
          {Set<String>? dictionaryIds}) =>
      _serial(() {
        final query = word.trim();
        if (query.isEmpty || query.length > 256) {
          return Future.value(<DictionaryEntry>[]);
        }
        return _lookupAsync(root, query, dictionaryIds?.toSet());
      });

  Future<Uint8List?> resource(String id, String name) => _serial(() {
        final file = _dictionaryPath(root, id);
        final key = dictionaryResourcePath(name);
        return _resourceAsync(file, key);
      });
}

// Separate top-level scopes prevent Isolate.run from capturing a store's
// pending Future, Flutter widgets or the progress callback along with its data.
Future<Uint8List?> _resourceAsync(String file, String key) => Isolate.run(() {
      final db = sqlite3.open(file, mode: OpenMode.readOnly);
      try {
        if (db
            .select("SELECT name FROM sqlite_master WHERE name='resources'")
            .isEmpty) {
          return null;
        }
        final rows =
            db.select('SELECT data FROM resources WHERE path=?', [key]);
        return rows.isEmpty ? null : rows.single['data'] as Uint8List;
      } finally {
        db.dispose();
      }
    });
Future<List<LocalDictionary>> _listAsync(String directory) =>
    Isolate.run(() => _list(directory));
Future<void> _importAsync(
        String directory, List<String> files, String name, SendPort send) =>
    Isolate.run(() => _import(directory, files, name, send));
Future<void> _updateAsync(String path, String? name, bool? enabled) =>
    Isolate.run(() {
      final db = sqlite3.open(path, mode: OpenMode.readWrite);
      try {
        if (name != null) db.execute('UPDATE info SET name=?', [name.trim()]);
        if (enabled != null) {
          db.execute('UPDATE info SET enabled=?', [enabled ? 1 : 0]);
        }
      } finally {
        db.dispose();
      }
    });
Future<List<DictionaryEntry>> _lookupAsync(
        String directory, String query, Set<String>? ids) =>
    Isolate.run(() {
      final result = <DictionaryEntry>[];
      for (final dictionary in _list(directory)
          .where((d) => d.enabled && (ids == null || ids.contains(d.id)))) {
        final db = sqlite3.open(_dictionaryPath(directory, dictionary.id),
            mode: OpenMode.readOnly);
        try {
          result.addAll(_lookup(db, query, <String>{}).map((row) =>
              DictionaryEntry(dictionary.name, row.$1, row.$2,
                  html: row.$3, dictionaryId: dictionary.id)));
        } finally {
          db.dispose();
        }
      }
      return result;
    });

void _checkName(String name) {
  if (name.trim().isEmpty || name.trim().length > 80) {
    throw const DictionaryFailure('name');
  }
}

String _dictionaryPath(String root, String id) {
  if (!RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$').hasMatch(id)) {
    throw const DictionaryFailure('id');
  }
  return p.join(root, '$id.sqlite');
}

List<LocalDictionary> _list(String root) {
  final dir = Directory(root);
  if (!dir.existsSync()) return [];
  final result = <LocalDictionary>[];
  for (final file in dir.listSync(followLinks: false).whereType<File>()) {
    if (!file.path.endsWith('.sqlite')) continue;
    final id = p.basenameWithoutExtension(file.path);
    _dictionaryPath(root, id);
    final db = sqlite3.open(file.path, mode: OpenMode.readOnly);
    try {
      final row = db.select('SELECT * FROM info').single;
      result.add(LocalDictionary(id, row['name'] as String,
          row['format'] as String, row['count'] as int, row['enabled'] == 1));
    } finally {
      db.dispose();
    }
  }
  result.sort((a, b) => a.name.compareTo(b.name));
  return result;
}

List<(String, String, String?)> _lookup(
    Database db, String word, Set<String> visited) {
  final key = word.trim().toLowerCase();
  if (visited.length >= 8 || !visited.add(key)) return [];
  final hasHtml = db
      .select('PRAGMA table_info(entries)')
      .any((row) => row['name'] == 'html');
  final rows = db.select(
      'SELECT word,body,${hasHtml ? 'html' : 'NULL AS html'} FROM entries WHERE lookup=? LIMIT 20',
      [key]);
  final result = <(String, String, String?)>[];
  for (final row in rows) {
    if (result.length >= 20) break;
    final body = row['body'] as String;
    if (body.startsWith('@@@LINK=')) {
      result.addAll(_lookup(db, body.substring(8).trim(), visited)
          .take(20 - result.length));
    } else {
      result.add((row['word'] as String, body, row['html'] as String?));
    }
  }
  return result;
}

/// Convert untrusted dictionary markup to text, retaining paragraph boundaries.
/// No web view, scripts, CSS, external images, URLs or resource loads are used.
String dictionaryPlainText(String source) {
  final document = html.parseFragment(source);
  document
      .querySelectorAll('script,style,iframe,object,embed,svg,head')
      .forEach((element) => element.remove());
  final out = StringBuffer();
  const blocks = {'p', 'div', 'br', 'li', 'tr', 'h1', 'h2', 'h3', 'h4', 'hr'};
  void visit(dom.Node node) {
    if (node is dom.Text) out.write(node.text);
    if (node is dom.Element && blocks.contains(node.localName)) out.writeln();
    for (final child in node.nodes) {
      visit(child);
    }
    if (node is dom.Element && blocks.contains(node.localName)) out.writeln();
  }

  visit(document);
  return out
      .toString()
      .replaceAll('\u0000', '')
      .replaceAll(RegExp(r'\n[ \t]*\n(?:[ \t]*\n)+'), '\n\n')
      .trim();
}

Future<void> _import(
    String root, List<String> paths, String name, SendPort progress) async {
  Directory(root).createSync(recursive: true);
  final stage = Directory(root).createTempSync('.import-');
  Database? db;
  try {
    if (paths.isEmpty) throw const DictionaryFailure('files');
    if (paths.length > _fileLimit) throw const DictionaryFailure('fileCount');
    final fromArchive =
        paths.length == 1 && paths.single.toLowerCase().endsWith('.zip');
    if (fromArchive) {
      paths = await _unzip(paths.single, stage.path);
    }
    final mdx = paths.where((f) => f.toLowerCase().endsWith('.mdx')).toList();
    final ifo = paths.where((f) => f.toLowerCase().endsWith('.ifo')).toList();
    if (mdx.length + ifo.length != 1) throw const DictionaryFailure('files');
    final output = p.join(stage.path, 'dictionary.db');
    db = sqlite3.open(output);
    db.execute('PRAGMA cache_size=-4096');
    db.execute('PRAGMA temp_store=FILE');
    db.execute(
        'CREATE TABLE entries(id INTEGER PRIMARY KEY, word TEXT NOT NULL, lookup TEXT NOT NULL, body TEXT NOT NULL, html TEXT)');
    db.execute(
        'CREATE TABLE resources(path TEXT PRIMARY KEY, data BLOB NOT NULL)');
    db.execute(
        'CREATE TABLE info(name TEXT, format TEXT, count INTEGER, enabled INTEGER)');
    var count = 0;
    var totalBytes = 0;
    final insert = db
        .prepare('INSERT INTO entries(word,lookup,body,html) VALUES(?,?,?,?)');
    void add(String word, String body, [String? markup]) {
      word = word.replaceAll('\u0000', '').trim();
      if (word.isEmpty || word.length > 4096) {
        throw const DictionaryFailure('entry');
      }
      if (body.length > _entryLimit) throw const DictionaryFailure('entrySize');
      totalBytes += utf8.encode(body).length;
      if (markup != null) totalBytes += utf8.encode(markup).length;
      if (totalBytes > _totalLimit) throw const DictionaryFailure('totalSize');
      if (count >= _wordLimit) throw const DictionaryFailure('wordCount');
      insert.execute([word, word.toLowerCase(), body, markup]);
      count++;
      if (count % 1000 == 0) progress.send(count);
    }

    db.execute('BEGIN');
    try {
      if (mdx.isNotEmpty) {
        if (File(mdx.single).lengthSync() > _gib) {
          throw const DictionaryFailure('mdxSize');
        }
        final reader = DictReader(mdx.single);
        try {
          await _initReader(reader, mdx.single, media: false);
          await for (final entry in reader.readWithMdxData()) {
            if (entry.data.length > _entryLimit) {
              throw const DictionaryFailure('entrySize');
            }
            add(entry.keyText, dictionaryPlainText(entry.data), entry.data);
          }
          if (count != reader.numEntries) {
            throw const DictionaryFailure('count');
          }
        } finally {
          await reader.close();
        }
        await _importResources(db, paths, mdx.single, _totalLimit - totalBytes,
            fromArchive: fromArchive, progress: progress);
      } else {
        await _readStarDict(ifo.single, paths, stage.path, db, add);
      }
      if (count == 0) throw const DictionaryFailure('empty');
      db.execute('CREATE INDEX word_lookup ON entries(lookup)');
      db.execute('INSERT INTO info VALUES(?,?,?,1)',
          [name, mdx.isEmpty ? 'StarDict' : 'MDX', count]);
      db.execute('COMMIT');
    } finally {
      insert.dispose();
    }
    db.dispose();
    db = null;
    File(output).renameSync(_dictionaryPath(root, const Uuid().v4()));
    progress.send(count);
  } on DictionaryFailure {
    rethrow;
  } on FileSystemException {
    throw const DictionaryFailure('io');
  } on SqliteException catch (e) {
    if (e.resultCode == SqlError.SQLITE_FULL ||
        e.resultCode == SqlError.SQLITE_IOERR) {
      throw const DictionaryFailure('io');
    }
    throw const DictionaryFailure('format');
  } catch (_) {
    // Parser errors may contain paths or dictionary text. Do not log/display them.
    throw const DictionaryFailure('format');
  } finally {
    db?.dispose();
    if (stage.existsSync()) stage.deleteSync(recursive: true);
  }
}

Future<void> _initReader(DictReader reader, String path,
    {required bool media}) async {
  // dict_reader streams records but loads the key table into memory.
  // Validate its declared size and count before allowing that allocation.
  final input = File(path).openSync();
  try {
    final headerSize = ByteData.sublistView(input.readSync(4)).getUint32(0);
    if (headerSize < 2 ||
        headerSize > 2 * _mib ||
        headerSize + 8 > input.lengthSync()) {
      throw const DictionaryFailure('format');
    }
    await reader.initDict(readKeys: false, readRecordBlockInfo: false);
    final version =
        double.tryParse(reader.header['GeneratedByEngineVersion'] ?? '') ?? 0;
    final encrypted = reader.header['Encrypted'] ?? 'No';
    if (version < 1 ||
        version >= 3 ||
        encrypted == 'Yes' ||
        ((int.tryParse(encrypted) ?? 0) & 1) != 0) {
      throw const DictionaryFailure('format');
    }
    input.setPositionSync(headerSize + 8);
    final wide = version >= 2;
    final fields = ByteData.sublistView(input.readSync(wide ? 40 : 16));
    final count = wide ? fields.getUint64(8) : fields.getUint32(4);
    final info = wide ? fields.getUint64(24) : fields.getUint32(8);
    final keys = wide ? fields.getUint64(32) : fields.getUint32(12);
    if (count < 0 || info < 0 || keys < 0) {
      throw const DictionaryFailure('format');
    }
    if (count > (media ? _resourceCountLimit : _wordLimit)) {
      throw DictionaryFailure(media ? 'resourceCount' : 'wordCount');
    }
    if (info > _indexLimit || keys > _indexLimit - info) {
      throw const DictionaryFailure('indexSize');
    }
  } finally {
    input.closeSync();
  }
  // MDD lookups need block offsets. MDX still streams entries sequentially.
  await reader.initDict(readHeader: false, readRecordBlockInfo: media);
}

Future<void> _importResources(
    Database db, List<String> paths, String mdx, int budget,
    {required bool fromArchive, required SendPort progress}) async {
  // Publishers may ship an updated CSS or script next to an older MDD.
  // Prefer explicit companions regardless of picker order.
  final loose = <String, File>{};
  for (final path in paths) {
    if (!dictionaryResourceTypes.containsKey(p.extension(path).toLowerCase())) {
      continue;
    }
    // Pickers can put each loose file in a separate cache directory.
    final key = dictionaryResourcePath(fromArchive
        ? p.relative(path, from: p.dirname(mdx))
        : p.basename(path));
    if (loose.containsKey(key)) throw const DictionaryFailure('files');
    loose[key] = File(path);
  }
  final statement = db.prepare('INSERT INTO resources(path,data) VALUES(?,?)');
  var total = 0, count = 0;
  void add(String key, List<int> bytes) {
    if (bytes.length > dictionaryResourceLimit) {
      throw const DictionaryFailure('resourceSize');
    }
    if (!dictionaryResourceTypes
        .containsKey(p.posix.extension(key).toLowerCase())) {
      return;
    }
    total += bytes.length;
    if (total > budget) throw const DictionaryFailure('totalSize');
    if (++count > _resourceCountLimit) {
      throw const DictionaryFailure('resourceCount');
    }
    statement
        .execute([key, bytes is Uint8List ? bytes : Uint8List.fromList(bytes)]);
  }

  try {
    for (final path in paths) {
      final ext = p.extension(path).toLowerCase();
      if (ext == '.mdd') {
        final stem = p.basenameWithoutExtension(mdx).toLowerCase();
        if (!RegExp('^${RegExp.escape(stem)}(?:\\.\\d+)?\\.mdd\$',
                caseSensitive: false)
            .hasMatch(p.basename(path))) {
          throw const DictionaryFailure('companions');
        }
        if (File(path).lengthSync() > _dataLimit) {
          throw const DictionaryFailure('mddSize');
        }
        final reader = DictReader(path);
        try {
          await _initReader(reader, path, media: true);
          // dict_reader 1.6.1 can overflow sequential block offsets past
          // 1 GiB on Android AOT. Indexed reads use block-local segments.
          progress.send((resources: count));
          final keys = reader.search('');
          if (keys.length != reader.numEntries) {
            throw const DictionaryFailure('count');
          }
          for (final rawKey in keys) {
            final key = dictionaryResourcePath(rawKey);
            if (loose.containsKey(key) ||
                !dictionaryResourceTypes
                    .containsKey(p.posix.extension(key).toLowerCase())) {
              continue;
            }
            final location = await reader.locate(rawKey);
            if (location == null) throw const DictionaryFailure('resource');
            final length = location.segments
                .fold<int>(0, (sum, segment) => sum + segment.$3 - segment.$2);
            if (length > dictionaryResourceLimit) {
              throw const DictionaryFailure('resourceSize');
            }
            if (length > budget - total) {
              throw const DictionaryFailure('totalSize');
            }
            add(key, await reader.readOneMdd(location));
            if (count % 1000 == 0) progress.send((resources: count));
          }
          progress.send((resources: count));
        } finally {
          await reader.close();
        }
      }
    }
    for (final entry in loose.entries) {
      if (entry.value.lengthSync() > dictionaryResourceLimit) {
        throw const DictionaryFailure('resourceSize');
      }
      add(entry.key, await entry.value.readAsBytes());
    }
  } finally {
    statement.dispose();
  }
}

Future<List<String>> _unzip(String path, String target) async {
  if (File(path).lengthSync() > _dataLimit) {
    throw const DictionaryFailure('zipSize');
  }
  final input = InputFileStream(path);
  try {
    // Read headers only. ZipDecoder(verify:true) eagerly inflates every file,
    // including unrelated attachments, before sizes can be checked.
    final archive = ZipDirectory.read(input);
    final result = <String>[];
    final names = <String>{};
    var total = 0;
    if (archive.fileHeaders.length > _fileLimit) {
      throw const DictionaryFailure('fileCount');
    }
    for (final header in archive.fileHeaders) {
      final entry = header.file!;
      final name = header.filename.replaceAll('\\', '/');
      final mode = (header.externalFileAttributes ?? 0) >> 16;
      if (name.startsWith('/') ||
          name.split('/').contains('..') ||
          name.contains(':') ||
          mode & 0xf000 == 0xa000) {
        throw const DictionaryFailure('archive');
      }
      if (name.endsWith('/')) continue;
      final base = p.posix.basename(name);
      final dictionaryFile = RegExp(
              r'\.(mdx|mdd|ifo|idx|idx\.gz|dict|dict\.dz|syn)$',
              caseSensitive: false)
          .hasMatch(base);
      if (!dictionaryFile &&
          !dictionaryResourceTypes
              .containsKey(p.posix.extension(base).toLowerCase())) {
        continue;
      }
      final size = header.uncompressedSize ?? -1;
      total += size;
      if (size < 0 || size > _dataLimit || total > _totalLimit) {
        throw const DictionaryFailure('archiveSize');
      }
      if (!names.add((dictionaryFile ? base : name).toLowerCase())) {
        throw const DictionaryFailure('files');
      }
      if (entry.flags & 1 != 0 || !{0, 8}.contains(entry.compressionMethod)) {
        throw const DictionaryFailure('archive');
      }
      final raw = entry.rawContent!;
      Stream<List<int>> compressed() async* {
        while (!raw.isEOS) {
          yield raw.readBytes(raw.length.clamp(0, 16384)).toUint8List();
        }
      }

      final stream = entry.compressionMethod == 8
          ? compressed().transform(ZLibDecoder(raw: true))
          : compressed();
      var written = 0, crc = 0;
      final file = File(p.join(target, name));
      file.parent.createSync(recursive: true);
      final sink = await file.open(mode: FileMode.write);
      try {
        await for (final bytes in stream) {
          written += bytes.length;
          if (written > size) throw const DictionaryFailure('archive');
          crc = getCrc32(bytes, crc);
          await sink.writeFrom(bytes);
        }
      } finally {
        await sink.close();
      }
      if (written != size || crc != header.crc32) {
        throw const DictionaryFailure('archive');
      }
      result.add(file.path);
    }
    return result;
  } finally {
    await input.close();
  }
}

Future<String> _inflateFile(String source, String output, int limit) async {
  final sink = await File(output).open(mode: FileMode.write);
  var count = 0;
  try {
    await for (final bytes in File(source).openRead().transform(gzip.decoder)) {
      count += bytes.length;
      if (count > limit) {
        throw DictionaryFailure(
            limit == _indexLimit ? 'indexSize' : 'dataSize');
      }
      await sink.writeFrom(bytes);
    }
  } finally {
    await sink.close();
  }
  return output;
}

// IDX and SYN both contain NUL-terminated words followed by fixed-width
// numbers. Keep only the unfinished record between reads, even for large files.
Iterable<(String, int, int)> _starIndex(File file, int offsetWidth) sync* {
  final input = file.openSync();
  final buffer = Uint8List(64 * 1024);
  final numbers = ByteData.sublistView(buffer);
  final maxWordBytes = offsetWidth == 0 ? 16384 : 4096;
  var pending = 0;
  try {
    while (true) {
      final read = input.readIntoSync(buffer, pending);
      if (read == 0) {
        if (pending != 0) throw const DictionaryFailure('format');
        return;
      }
      final length = pending + read;
      final bytes = Uint8List.sublistView(buffer, 0, length);
      var at = 0;
      while (at < length) {
        final end = bytes.indexOf(0, at);
        if ((end < 0 ? length : end) - at > maxWordBytes) {
          throw const DictionaryFailure('format');
        }
        final next = end + 1 + offsetWidth + 4;
        if (end < 0 || next > length) break;
        final word = utf8.decode(Uint8List.sublistView(bytes, at, end));
        final offset = offsetWidth == 8
            ? numbers.getUint64(end + 1)
            : numbers.getUint32(end + 1);
        // SYN stores only the original row number.
        final size =
            offsetWidth == 0 ? 0 : numbers.getUint32(end + 1 + offsetWidth);
        yield (word, offset, size);
        at = next;
      }
      pending = length - at;
      if (pending > 0) buffer.setRange(0, pending, buffer, at);
    }
  } finally {
    input.closeSync();
  }
}

Future<void> _readStarDict(String ifo, List<String> files, String stage,
    Database db, void Function(String, String) add) async {
  if (File(ifo).lengthSync() > 2 * _mib) {
    throw const DictionaryFailure('ifoSize');
  }
  final lines = File(ifo).readAsLinesSync();
  if (lines.isEmpty || lines.first != "StarDict's dict ifo file") {
    throw const DictionaryFailure('format');
  }
  final info = <String, String>{};
  for (final line in lines.skip(1)) {
    final at = line.indexOf('=');
    if (at > 0) {
      info[line.substring(0, at).trim()] = line.substring(at + 1).trim();
    }
  }
  if (!{'2.4.2', '3.0.0'}.contains(info['version']) ||
      !{'32', '64'}.contains(info['idxoffsetbits'] ?? '32')) {
    throw const DictionaryFailure('format');
  }
  final stem = p.basenameWithoutExtension(ifo).toLowerCase();
  String? companion(List<String> extensions) {
    final matches = files
        .where((f) =>
            extensions.any((ext) => p.basename(f).toLowerCase() == '$stem$ext'))
        .toList();
    if (matches.length > 1) throw const DictionaryFailure('files');
    return matches.firstOrNull;
  }

  var idxPath = companion(['.idx', '.idx.gz']);
  var dataPath = companion(['.dict', '.dict.dz']);
  if (idxPath == null || dataPath == null) {
    throw const DictionaryFailure('companions');
  }
  if (idxPath.toLowerCase().endsWith('.gz')) {
    idxPath =
        await _inflateFile(idxPath, p.join(stage, 'index.raw'), _indexLimit);
  }
  if (dataPath.toLowerCase().endsWith('.dz')) {
    dataPath =
        await _inflateFile(dataPath, p.join(stage, 'data.raw'), _dataLimit);
  }
  if (File(idxPath).lengthSync() > _indexLimit) {
    throw const DictionaryFailure('indexSize');
  }
  if (File(dataPath).lengthSync() > _dataLimit) {
    throw const DictionaryFailure('dataSize');
  }
  final idx = File(idxPath);
  if (idx.lengthSync() != int.tryParse(info['idxfilesize'] ?? '')) {
    throw const DictionaryFailure('count');
  }
  final width = info['idxoffsetbits'] == '64' ? 8 : 4;
  final data = File(dataPath).openSync();
  var words = 0;
  try {
    final length = data.lengthSync();
    for (final (word, offset, size) in _starIndex(idx, width)) {
      if (size > _entryLimit) throw const DictionaryFailure('entrySize');
      if (offset < 0 || offset > length - size) {
        throw const DictionaryFailure('entry');
      }
      data.setPositionSync(offset);
      final record = data.readSync(size);
      if (record.length != size) throw const DictionaryFailure('entry');
      add(word, starDictDefinition(record, info['sametypesequence']));
      words++;
    }
  } finally {
    data.closeSync();
  }
  if (words != int.tryParse(info['wordcount'] ?? '')) {
    throw const DictionaryFailure('count');
  }
  final synonyms = companion(['.syn']);
  if (synonyms != null) {
    if (File(synonyms).lengthSync() > _indexLimit) {
      throw const DictionaryFailure('indexSize');
    }
    var count = 0;
    for (final (word, original, _) in _starIndex(File(synonyms), 0)) {
      if (original >= words) throw const DictionaryFailure('entry');
      final row = db
          .select('SELECT body FROM entries WHERE id=?', [original + 1]).single;
      add(word, row['body'] as String);
      count++;
    }
    if (count != int.tryParse(info['synwordcount'] ?? '')) {
      throw const DictionaryFailure('count');
    }
  } else if ((int.tryParse(info['synwordcount'] ?? '0') ?? 0) != 0) {
    throw const DictionaryFailure('companions');
  }
}

String starDictDefinition(Uint8List bytes, String? sequence) {
  var at = 0;
  final parts = <String>[];
  var field = 0;
  while (at < bytes.length) {
    final type = sequence == null
        ? String.fromCharCode(bytes[at++])
        : (field < sequence.length ? sequence[field] : '');
    if (!RegExp(r'^[a-zA-Z]$').hasMatch(type)) {
      throw const DictionaryFailure('format');
    }
    final binary = type == type.toUpperCase();
    final last = sequence != null && field == sequence.length - 1;
    int end;
    if (last) {
      end = bytes.length;
    } else if (binary) {
      if (at + 4 > bytes.length) throw const DictionaryFailure('format');
      final length = ByteData.sublistView(bytes).getUint32(at);
      at += 4;
      end = at + length;
    } else {
      end = bytes.indexOf(0, at);
    }
    if (end < at || end > bytes.length) throw const DictionaryFailure('format');
    if (!binary) {
      if (!{'m', 't', 'y', 'h', 'g', 'x', 'k', 'w', 'n', 'r'}.contains(type)) {
        throw const DictionaryFailure('type');
      }
      final text = utf8.decode(bytes.sublist(at, end));
      if (type != 'r') {
        parts.add({'h', 'g', 'x', 'k'}.contains(type)
            ? dictionaryPlainText(text)
            : text);
      }
    }
    at = end + (!last && !binary ? 1 : 0);
    field++;
  }
  if (sequence != null && field != sequence.length) {
    throw const DictionaryFailure('format');
  }
  return parts.join('\n').replaceAll('\u0000', '').trim();
}
