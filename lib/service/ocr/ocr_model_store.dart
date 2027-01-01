import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'package:modu_reader/service/offline_model_import.dart';
import 'package:modu_reader/service/network/http_log.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'ocr_models.dart';

enum OcrDownloadSource { upstream, gitee }

/// The OCR pack is data, never a bundled asset or executable download.
class OcrModelStore {
  OcrModelStore(
      {this.directory,
      Dio? dio,
      this.model = OcrModels.defaultModel,
      this.downloadSource = OcrDownloadSource.upstream})
      : _dio = dio ??
            loggedDio(
                'ocr_model',
                BaseOptions(
                  connectTimeout: const Duration(seconds: 30),
                ));
  final Directory? directory;
  final Dio _dio;
  final OcrModelSpec model;
  OcrDownloadSource downloadSource;
  String? _failedFile;
  String? get failedFile => _failedFile;
  static bool _downloading = false;
  static final Set<String> _deleting = {};
  static final Map<String, int> _readers = {};

  /// Recognition holds this lease until its worker has released the model.
  Future<T> withModelFiles<T>(Future<T> Function() action) async {
    if (_downloading || _deleting.contains(model.id)) {
      throw StateError('OCR model files are busy');
    }
    _readers[model.id] = (_readers[model.id] ?? 0) + 1;
    try {
      return await action();
    } finally {
      final remaining = _readers[model.id]! - 1;
      if (remaining == 0) {
        _readers.remove(model.id);
      } else {
        _readers[model.id] = remaining;
      }
    }
  }

  Future<bool> hasLocalFiles() async {
    final dir = await root();
    for (final name in model.files.keys) {
      if (await File('${dir.path}/$name').exists() ||
          await File('${dir.path}/$name.part').exists()) {
        return true;
      }
    }
    return false;
  }

  /// Delete only catalogued model files, never the directory or user data.
  Future<void> deleteDownloaded() async {
    if (_downloading ||
        _deleting.contains(model.id) ||
        (_readers[model.id] ?? 0) > 0) {
      throw StateError('OCR model is in use');
    }
    _deleting.add(model.id);
    try {
      final dir = await root();
      final targets = <(String, FileSystemEntityType)>[];
      for (final name in model.files.keys) {
        if (!RegExp(r'^[a-zA-Z0-9_-]+\.(onnx|yml|txt)$').hasMatch(name)) {
          throw StateError('Invalid OCR model filename');
        }
        for (final suffix in ['', '.part']) {
          final path = '${dir.path}/$name$suffix';
          final type = await FileSystemEntity.type(path, followLinks: false);
          if (type == FileSystemEntityType.directory) {
            throw StateError('Unexpected directory at OCR model path');
          }
          targets.add((path, type));
        }
      }
      for (final (path, type) in targets) {
        if (type == FileSystemEntityType.link) {
          await Link(path).delete();
        } else if (type == FileSystemEntityType.file) {
          await File(path).delete();
        }
      }
    } finally {
      _deleting.remove(model.id);
    }
  }

  void close() => _dio.close(force: true);

  Future<void> importFiles(List<File> files) async {
    if (_downloading || _deleting.isNotEmpty || (_readers[model.id] ?? 0) > 0) {
      throw StateError('OCR model files are busy');
    }
    _downloading = true;
    try {
      await importPinnedModelFiles(await root(), files, {
        for (final entry in model.files.entries)
          entry.key: (size: entry.value.$2, sha256: entry.value.$3),
      });
    } finally {
      _downloading = false;
    }
  }

  static const mirrorBase =
      'https://gitee.com/sobranie2406/modu-models/releases/download/ocr-v1';
  String downloadUrl(String file, OcrDownloadSource source) {
    final spec = model.files[file];
    if (spec == null) throw ArgumentError.value(file, 'file');
    final absolute = Uri.parse(spec.$1).hasScheme;
    if (model == OcrModels.manga && source == OcrDownloadSource.gitee) {
      return 'https://gitee.com/sobranie2406/modu-models/releases/download/manga-ocr-v1/$file';
    }
    return source == OcrDownloadSource.gitee
        ? '$mirrorBase/${model.id}-${model.revision}-${absolute ? file : spec.$1.split('/').last}'
        : absolute
            ? spec.$1
            : '${model.upstreamBase}/${model.revision}/${spec.$1}';
  }

  static bool allowedDownloadUri(Uri uri, OcrDownloadSource source) {
    if (uri.scheme != 'https' || uri.userInfo.isNotEmpty || uri.port != 443) {
      return false;
    }
    final host = uri.host;
    return source == OcrDownloadSource.gitee
        ? (host == 'gitee.com' &&
                uri.path.startsWith('/sobranie2406/modu-models/')) ||
            (host == 'foruda.gitee.com' && uri.path.startsWith('/attach_file/'))
        : host == 'huggingface.co' ||
            host.endsWith('.huggingface.co') ||
            host == 'hf.co' ||
            host.endsWith('.hf.co') ||
            (host == 'www.modelscope.cn' &&
                uri.path.startsWith('/models/RapidAI/RapidOCR/')) ||
            (host == 'cdn-lfs-cn-1.modelscope.cn' &&
                uri.path.startsWith('/prod/lfs-objects/'));
  }

  int get totalBytes => model.totalBytes;

  /// All downloaded OCR packs share one directory under app support data.
  /// Storage reporting and the store must resolve this path the same way.
  static Future<Directory> modelsRoot() async => Directory(
      '${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}ocr');

  Future<Directory> root() async =>
      directory ??
      Directory(
          '${(await modelsRoot()).path}${Platform.pathSeparator}${model.id}');
  Future<bool> available() async {
    final dir = await root();
    for (final entry in model.files.entries) {
      final file = File('${dir.path}/${entry.key}');
      if (!await file.exists() || await file.length() != entry.value.$2) {
        return false;
      }
    }
    return true;
  }

  Future<void> verify() async {
    final dir = await root();
    for (final entry in model.files.entries) {
      if (!await validFile(
          '${dir.path}/${entry.key}', entry.value.$2, entry.value.$3)) {
        throw const FormatException('OCR model integrity check failed');
      }
    }
  }

  static Future<bool> validFile(String path, int length, String digest) =>
      Isolate.run(() async {
        final file = File(path);
        return await file.exists() &&
            await file.length() == length &&
            (await sha256.bind(file.openRead()).first).toString() == digest;
      });

  /// UI owns cancellation. No startup, import or reading path calls download.
  Future<void> download(
      CancelToken token, void Function(int, int) progress) async {
    if (_downloading || _deleting.isNotEmpty || (_readers[model.id] ?? 0) > 0) {
      throw StateError('OCR model files are busy');
    }
    _downloading = true;
    _failedFile = null;
    try {
      await _downloadFiles(token, progress, downloadSource);
    } finally {
      _downloading = false;
    }
  }

  Future<void> _downloadFiles(CancelToken token,
      void Function(int, int) progress, OcrDownloadSource source) async {
    void check() {
      if (token.isCancelled) throw token.cancelError!;
    }

    final dir = await root();
    await dir.create(recursive: true);
    var done = 0;
    for (final entry in model.files.entries) {
      check();
      final path = '${dir.path}/${entry.key}', spec = entry.value;
      if (!await validFile(path, spec.$2, spec.$3)) {
        final partial = File('$path.part');
        try {
          final base = downloadUrl(entry.key, source);
          final split = model == OcrModels.manga &&
              source == OcrDownloadSource.gitee &&
              entry.key == 'decoder.onnx';
          const limit = 64 * 1024 * 1024;
          final parts = split
              ? [('$base.part-01', limit), ('$base.part-02', spec.$2 - limit)]
              : [(base, spec.$2)];
          // Own the handle: IOSink.addStream closes it on stream errors,
          // so a second close can hide the original network failure.
          final output = await partial.open(mode: FileMode.write);
          try {
            var offset = 0;
            for (final (url, size) in parts) {
              await _downloadPart(output, offset, Uri.parse(url), size, source,
                  token, (n) => progress(done + offset + n, totalBytes));
              offset += size;
            }
          } finally {
            await output.close();
          }
          check();
          if (!await validFile(partial.path, spec.$2, spec.$3)) {
            throw const FormatException('OCR model integrity check failed');
          }
          check();
          // Only this pack's invalid file can be replaced.
          final old = File(path);
          if (await old.exists()) await old.delete();
          await partial.rename(path);
        } catch (_) {
          _failedFile = entry.key;
          rethrow;
        } finally {
          if (await partial.exists()) await partial.delete();
        }
      }
      done += spec.$2;
      progress(done, totalBytes);
    }
  }

  Future<void> _downloadPart(
      RandomAccessFile output,
      int offset,
      Uri url,
      int size,
      OcrDownloadSource source,
      CancelToken token,
      void Function(int) progress) async {
    for (var attempt = 0;; attempt++) {
      if (token.isCancelled) throw token.cancelError!;
      try {
        final body = await _openDownload(url, source, token);
        var received = 0;
        await for (final chunk
            in body.stream.timeout(const Duration(minutes: 2))) {
          if (token.isCancelled) throw token.cancelError!;
          received += chunk.length;
          if (received > size) {
            throw const FormatException('Oversized OCR model');
          }
          await output.writeFrom(chunk);
          progress(received);
        }
        if (received != size) throw const HttpException('Incomplete OCR model');
        return;
      } catch (error) {
        if (token.isCancelled) throw token.cancelError!;
        if (attempt != 0 || !_transient(error)) rethrow;
        // The mirror may ignore Range. Restart only this part at its original URL.
        await output.setPosition(offset);
        progress(0);
        await Future.any([
          token.whenCancel,
          Future<void>.delayed(const Duration(seconds: 1))
        ]);
      }
    }
  }

  static bool _transient(Object error) {
    if (error is DioException) {
      if (error.type == DioExceptionType.badResponse) {
        return const {408, 500, 502, 503, 504}
            .contains(error.response?.statusCode);
      }
      if (error.type != DioExceptionType.unknown) {
        return const {
          DioExceptionType.connectionError,
          DioExceptionType.connectionTimeout,
          DioExceptionType.receiveTimeout,
          DioExceptionType.sendTimeout,
        }.contains(error.type);
      }
      error = error.error ?? error;
    }
    return error is TimeoutException ||
        error is SocketException ||
        error is HttpException;
  }

  Future<ResponseBody> _openDownload(
      Uri uri, OcrDownloadSource source, CancelToken token) async {
    for (var hop = 0; hop <= 5 && allowedDownloadUri(uri, source); hop++) {
      final response = await _dio.get<ResponseBody>(uri.toString(),
          cancelToken: token,
          options: Options(
              responseType: ResponseType.stream,
              receiveTimeout: const Duration(minutes: 2),
              followRedirects: false,
              validateStatus: (status) =>
                  status == 200 || [301, 302, 303, 307, 308].contains(status)));
      final body = response.data!;
      if (response.statusCode == 200) return body;
      await body.stream.listen(null).cancel();
      final location = response.headers.value('location');
      if (location == null) {
        throw const FormatException('Missing OCR model redirect');
      }
      uri = uri.resolve(location);
    }
    throw const FormatException('Untrusted OCR model download redirect');
  }
}
