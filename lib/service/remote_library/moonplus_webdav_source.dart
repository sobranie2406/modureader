import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:modu_reader/service/remote_library/webdav_library.dart';

/// This transport is scoped to a single import invocation.
class MoonplusWebdavSource {
  MoonplusWebdavSource(LibraryConnection connection)
      : _library = WebdavLibrary(connection),
        _dio = Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 30),
          followRedirects: false,
          headers: {
            'Accept-Encoding': 'identity',
            if (connection.username.isNotEmpty)
              'Authorization':
                  'Basic ${base64Encode(utf8.encode('${connection.username}:${connection.password}'))}',
          },
        ));

  static const _moon = '.Moon+';
  static const _maxBytes = 256 * 1024;
  static const _chunkLength = 8000;
  static const _maxStatsDevices = 8;
  static final _deviceKey = RegExp(r'^[a-fA-F0-9]{32}$');
  static final _invalidSegment =
      RegExp(r'[:\\\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]|^ |[. ]$');

  final WebdavLibrary _library;
  final Dio _dio;
  final _files = <String, Future<String>>{};
  String? _bookPath;

  Future<Map<String, Object?>> read({
    required String kind,
    String? path,
    required int offset,
    required CancelToken cancel,
  }) async {
    _checkCancelled(cancel);
    if (!const {'index', 'progress', 'notes', 'stats'}.contains(kind) ||
        (kind == 'index') != (path == null) ||
        offset < 0 ||
        offset > _maxBytes ||
        (offset != 0 && !_files.containsKey(kind))) {
      throw const FormatException('Invalid Moon+ resource');
    }
    if (path != null) _bindBook(path);
    try {
      final text = await _files.putIfAbsent(
          kind, () => _readResource(kind, path, cancel));
      _checkCancelled(cancel);
      if (offset > text.length) {
        throw const FormatException('Invalid Moon+ offset');
      }
      var end = math.min(text.length, offset + _chunkLength);
      if (end < text.length && end > offset) {
        final last = text.codeUnitAt(end - 1);
        if (last >= 0xd800 && last <= 0xdbff) end--;
      }
      return {
        'text': text.substring(offset, end),
        'nextOffset': end < text.length ? end : null,
      };
    } on _MoonplusSizeLimit {
      return {'status': 'too-large'};
    } on LibraryListingException catch (error) {
      if (error.reason != 'tooLarge') rethrow;
      return {'status': 'too-large'};
    }
  }

  Future<void> downloadBook(
      String path, File target, CancelToken cancel) async {
    _checkCancelled(cancel);
    final segments = _bindBook(path);
    await _library.download(
        LibraryEntry(_uri(segments), segments.last, false, null),
        target,
        cancel,
        (_, __) {});
  }

  void close() {
    _files.clear();
    _dio.close(force: true);
    _library.close();
  }

  List<String> _bindBook(String path) {
    if (path.length > 1024 || (_bookPath != null && _bookPath != path)) {
      throw const FormatException('Invalid Moon+ book path');
    }
    final segments = path.split('/');
    if (segments.first.toLowerCase() == _moon.toLowerCase() ||
        segments.any((segment) =>
            segment.isEmpty ||
            segment == '.' ||
            segment == '..' ||
            _invalidSegment.hasMatch(segment))) {
      throw const FormatException('Invalid Moon+ book path');
    }
    if (!LibraryEntry(_uri(segments), segments.last, false, null).isBook) {
      throw const FormatException('Unsupported Moon+ book');
    }
    _bookPath = path;
    return segments;
  }

  Uri _uri(List<String> segments, {bool directory = false}) {
    final root = _library.root;
    final prefix = root.pathSegments;
    final uri = root.replace(pathSegments: [
      ...prefix.take(prefix.isNotEmpty && prefix.last.isEmpty
          ? prefix.length - 1
          : prefix.length),
      ...segments,
      if (directory) '',
    ]);
    if (!_library.contains(uri)) {
      throw const FormatException('Outside Moon+ library');
    }
    return uri;
  }

  static void _checkCancelled(CancelToken cancel) {
    if (cancel.isCancelled) throw cancel.cancelError!;
  }

  Future<String> _readResource(
      String kind, String? path, CancelToken cancel) async {
    if (kind == 'index') {
      final data = await _get([_moon, 'books.sync'], cancel);
      if (data == null) return '';
      final isGzip = data.length >= 2 && data[0] == 0x1f && data[1] == 0x8b;
      final isZlib = data.length >= 2 &&
          data[0] & 15 == 8 &&
          data[0] >> 4 <= 7 &&
          (data[0] * 256 + data[1]) % 31 == 0;
      return utf8
          .decode(isGzip || isZlib ? _inflate(data, gzip: isGzip) : data);
    }
    final name = path!.split('/').last;
    switch (kind) {
      case 'progress':
        return _getText([_moon, 'Cache', '$name.po'], cancel);
      case 'notes':
        return _getText([_moon, 'Notes', '$name.json'], cancel);
      case 'stats':
        return _stats(path, name, cancel);
      default:
        throw const FormatException('Invalid Moon+ resource');
    }
  }

  Future<String> _getText(List<String> segments, CancelToken cancel) async {
    final bytes = await _get(segments, cancel);
    return bytes == null ? '' : utf8.decode(bytes);
  }

  Future<Uint8List?> _get(List<String> segments, CancelToken cancel) async {
    _checkCancelled(cancel);
    final response = await _dio.getUri<ResponseBody>(_uri(segments),
        cancelToken: cancel,
        options: Options(
          responseType: ResponseType.stream,
          validateStatus: (status) => status == 200 || status == 404,
        ));
    final stream = response.data!.stream;
    if (response.statusCode == 404) {
      await stream.listen(null).cancel();
      return null;
    }
    final size =
        int.tryParse(response.headers.value('content-length') ?? '') ?? 0;
    if (size > _maxBytes) {
      await stream.listen(null).cancel();
      throw const _MoonplusSizeLimit();
    }
    final type = response.headers.value('content-type')?.toLowerCase();
    if (type?.contains('text/html') == true) {
      await stream.listen(null).cancel();
      throw const FormatException('Invalid Moon+ response');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      _checkCancelled(cancel);
      _append(bytes, chunk);
    }
    _checkCancelled(cancel);
    if (bytes.isEmpty) throw const FormatException('Invalid Moon+ response');
    return bytes.takeBytes();
  }

  Future<String> _stats(String path, String name, CancelToken cancel) async {
    const stats = [_moon, 'Stats'];
    final filename = '${md5.convert(utf8.encode(path))}.json';
    final output = BytesBuilder(copy: false)..addByte(91);
    void add(String text) {
      if (text.isEmpty) return;
      final data = jsonDecode(text);
      if (data is! List) {
        throw const FormatException('Invalid Moon+ statistics');
      }
      for (final row in data) {
        if (row is! Map ||
            (row['filename'] != path && row['filename'] != name)) {
          continue;
        }
        if (output.length > 1) _append(output, const [44]);
        _append(output, utf8.encode(jsonEncode(row)));
      }
    }

    add(await _getText([...stats, 'stats.json'], cancel));
    add(await _getText([...stats, 'books', filename], cancel));

    final List<LibraryEntry> directories;
    try {
      directories = await _library.list(
          _uri([...stats, 'devices'], directory: true),
          cancelToken: cancel);
    } on DioException catch (error) {
      if (error.response?.statusCode != 404) rethrow;
      _append(output, const [93]);
      return utf8.decode(output.takeBytes());
    }
    final devices = directories
        .where((entry) => entry.isDirectory && _deviceKey.hasMatch(entry.name));
    if (devices.length > _maxStatsDevices) throw const _MoonplusSizeLimit();
    for (final device in devices) {
      final directory = [...stats, 'devices', device.name];
      final text = await _getText([...directory, 'books', filename], cancel);
      // Earlier Moon+ builds stored files directly under the device directory.
      add(text.isNotEmpty
          ? text
          : await _getText([...directory, filename], cancel));
    }
    _append(output, const [93]);
    return utf8.decode(output.takeBytes());
  }

  static void _append(BytesBuilder target, List<int> data) {
    if (target.length + data.length > _maxBytes) {
      throw const _MoonplusSizeLimit();
    }
    target.add(data);
  }

  static Uint8List _inflate(Uint8List data, {required bool gzip}) {
    final filter = RawZLibFilter.inflateFilter(gzip: gzip);
    final output = BytesBuilder(copy: false);
    for (var offset = 0; offset < data.length; offset += 1024) {
      filter.process(data, offset, math.min(offset + 1024, data.length));
      List<int>? chunk;
      while ((chunk = filter.processed(flush: false)) != null) {
        _append(output, chunk!);
      }
    }
    List<int>? chunk;
    while ((chunk = filter.processed(end: true)) != null) {
      _append(output, chunk!);
    }
    return output.takeBytes();
  }
}

class _MoonplusSizeLimit implements Exception {
  const _MoonplusSizeLimit();
}
