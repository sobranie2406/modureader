part of 'webdav_library.dart';

// A partial response is usable only for the exact requested representation.
// Never combine ranges by name, modification date or a weak ETag alone.
class RangeUnavailable implements Exception {}

final _activeRanges = <String>{};

extension _HttpRanges on HttpBookLibrary {
  Future<Response<ResponseBody>> _range(
      Uri uri, int start, int end, int size, CancelToken token,
      {String? tag}) async {
    final response = await requestBook(uri, token, {
      'Range': 'bytes=$start-$end',
      if (tag != null) 'If-Range': tag,
    });
    // A server ignoring the probe is already sending a usable full body.
    if (tag == null && response.statusCode == 200) return response;
    final headers = response.headers;
    final validator = headers.value('etag');
    final length = headers.value('content-length');
    if (response.statusCode != 206 ||
        headers.value('content-range') != 'bytes $start-$end/$size' ||
        (length != null && int.tryParse(length) != end - start + 1) ||
        (headers.value('content-encoding') ?? 'identity') != 'identity' ||
        (headers.value('content-type') ?? '')
            .toLowerCase()
            .contains('text/html') ||
        validator == null ||
        !RegExp(r'^"[^"\r\n]*"$').hasMatch(validator) ||
        (tag != null && validator != tag)) {
      await response.data!.stream.listen(null).cancel();
      throw RangeUnavailable();
    }
    return response;
  }

  Future<Response<ResponseBody>?> _downloadRanges(LibraryEntry entry,
      File output, CancelToken cancel, void Function(int, int) progress) async {
    final size = entry.size!;
    final uri = entry.uri;
    try {
      final probe = await _range(uri, 0, 0, size, cancel);
      if (probe.statusCode == 200) return probe;
      final tag = probe.headers.value('etag')!;
      await probe.data!.stream.listen(null).cancel();
      await downloadBookParts(
          uri: uri,
          identity: cacheIdentity,
          versionTag: tag,
          cacheDirectory: cacheDirectory,
          output: output,
          size: size,
          cancel: cancel,
          progress: progress,
          read: (start, end, token, write) async {
            final response =
                await _range(uri, start, end, size, token, tag: tag);
            await for (final chunk in response.data!.stream) {
              await write(chunk);
            }
          });
      return null;
    } on RangeUnavailable {
      if (cancel.isCancelled) throw cancel.cancelError!;
      return _fullDownload(uri, cancel);
    } on DioException catch (e) {
      if (!const {400, 412, 416, 501}.contains(e.response?.statusCode)) rethrow;
      return _fullDownload(uri, cancel);
    }
  }
}

Future<void> downloadBookParts({
  required Uri uri,
  required String identity,
  required String versionTag,
  required Future<Directory> Function() cacheDirectory,
  required File output,
  required int size,
  required CancelToken cancel,
  required void Function(int, int) progress,
  required Future<void> Function(
          int, int, CancelToken, Future<void> Function(List<int>))
      read,
  Future<bool> Function()? stillCurrent,
}) async {
  final lanes = size >= (128 << 20) ? 4 : 2;
  final key = sha256
      .convert(utf8.encode(jsonEncode([uri.toString(), identity])))
      .toString();
  if (!_activeRanges.add(key)) throw RangeUnavailable();
  try {
    final cache = Directory('${(await cacheDirectory()).path}/modu-book-parts');
    await cache.create(recursive: true);
    final version = sha256.convert(utf8.encode('$versionTag:$size:$lanes'));
    final folder = Directory('${cache.path}/$key-$version');
    final cutoff = DateTime.now().subtract(const Duration(days: 3));
    await for (final item in cache.list(followLinks: false)) {
      if (item is! Directory) continue;
      final owner = item.uri.pathSegments
          .where((s) => s.isNotEmpty)
          .last
          .split('-')
          .first;
      if ((owner == key && item.path != folder.path) ||
          (!_activeRanges.contains(owner) &&
              (await item.stat()).modified.isBefore(cutoff))) {
        try {
          await item.delete(recursive: true);
        } on FileSystemException {/* cache eviction */}
      }
    }
    await folder.create(recursive: true);
    final files = List.generate(lanes, (i) => File('${folder.path}/$i.part'));
    final token = CancelToken();
    final subscription =
        cancel.whenCancel.asStream().listen((_) => token.cancel());
    var received = 0;
    Future<void> fetch(int i) async {
      final start = size * i ~/ lanes;
      final end = size * (i + 1) ~/ lanes - 1;
      final file = files[i];
      final offset = await file.exists() ? await file.length() : 0;
      if (offset > end - start + 1) throw RangeUnavailable();
      received += offset;
      if (start + offset > end) return;
      final handle = await file.open(mode: FileMode.append);
      try {
        var pos = start + offset;
        await read(pos, end, token, (chunk) async {
          if (token.isCancelled) throw token.cancelError!;
          if (pos + chunk.length > end + 1) throw RangeUnavailable();
          await handle.writeFrom(chunk);
          pos += chunk.length;
          received += chunk.length;
          progress(received, size);
        });
        if (pos != end + 1) {
          throw const HttpException('Incomplete book range');
        }
      } finally {
        await handle.close();
      }
    }

    try {
      await Future.wait([
        for (var i = 0; i < lanes; i++)
          fetch(i).catchError((Object error) {
            token.cancel();
            throw error;
          })
      ]);
      if (stillCurrent != null && !await stillCurrent()) {
        throw RangeUnavailable();
      }
      final result = await output.open(mode: FileMode.write);
      try {
        for (final file in files) {
          await for (final chunk in file.openRead()) {
            if (cancel.isCancelled) throw cancel.cancelError!;
            await result.writeFrom(chunk);
          }
        }
        if (await result.length() != size) throw RangeUnavailable();
      } finally {
        await result.close();
      }
      progress(size, size);
      await folder.delete(recursive: true);
    } on RangeUnavailable {
      await folder.delete(recursive: true);
      rethrow;
    } finally {
      await subscription.cancel();
    }
  } finally {
    _activeRanges.remove(key);
  }
}
