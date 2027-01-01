import 'dart:async';
import 'dart:io';
import 'package:modu_reader/service/offline_model_import.dart';
import 'package:modu_reader/service/knowledge/bundled_embedding_assets.dart';
import 'package:modu_reader/service/knowledge/embedding_model_manifest.dart';
import 'package:crypto/crypto.dart';

import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:http/http.dart' as http;
import 'package:modu_reader/service/network/http_log.dart';
import 'package:path/path.dart' as path;

typedef ModelDownloadProgress = void Function(double progress);

class LocalEmbeddingModel {
  const LocalEmbeddingModel({
    required this.id,
    required this.hfModelId,
    required this.name,
    required this.sizeLabel,
    required this.dimensions,
    required this.languages,
    required this.description,
    this.recommended = false,
  });

  final String id;
  final String hfModelId;
  final String name;
  final String sizeLabel;
  final int dimensions;
  final String languages;
  final String description;
  final bool recommended;
}

class LocalEmbeddingModels {
  const LocalEmbeddingModels._();

  static const String defaultModelId = 'bge-small-zh-v1.5';

  /// The four local embedding models shipped by ReadAny's model catalogue.
  static const List<LocalEmbeddingModel> all = [
    LocalEmbeddingModel(
      id: 'all-MiniLM-L6-v2',
      hfModelId: 'Xenova/all-MiniLM-L6-v2',
      name: 'all-MiniLM-L6-v2',
      sizeLabel: '~24 MB',
      dimensions: 384,
      languages: 'English',
      description: 'Small and fast English sentence embedding model.',
    ),
    LocalEmbeddingModel(
      id: 'bge-small-en-v1.5',
      hfModelId: 'Xenova/bge-small-en-v1.5',
      name: 'BGE Small EN v1.5',
      sizeLabel: '~35 MB',
      dimensions: 384,
      languages: 'English',
      description: 'English retrieval model with strong semantic matching.',
    ),
    LocalEmbeddingModel(
      id: 'bge-small-zh-v1.5',
      hfModelId: 'Xenova/bge-small-zh-v1.5',
      name: 'BGE Small ZH v1.5',
      sizeLabel: '~25 MB',
      dimensions: 512,
      languages: '中文',
      description: '针对中文语义检索优化的轻量向量模型。',
      recommended: true,
    ),
    LocalEmbeddingModel(
      id: 'multilingual-e5-small',
      hfModelId: 'Xenova/multilingual-e5-small',
      name: 'Multilingual E5 Small',
      sizeLabel: '~136 MB',
      dimensions: 384,
      languages: 'Multilingual',
      description: 'Multilingual retrieval for Chinese, English, and more.',
    ),
  ];

  static LocalEmbeddingModel byId(String? id) {
    return all.firstWhere(
      (model) => model.id == id,
      orElse: () => all.singleWhere((model) => model.id == defaultModelId),
    );
  }
}

class LocalEmbeddingModelStore {
  LocalEmbeddingModelStore({
    Directory? rootDirectory,
    http.Client? client,
    EmbeddingModelManifest? manifest,
    BundledEmbeddingAssets? bundledAssets,
    this.useBundledAssets = false,
    this.downloadSource = EmbeddingDownloadSource.huggingFace,
    this.downloadTimeout = const Duration(seconds: 60),
  })  : _rootDirectory = rootDirectory,
        _client = loggedHttpClient('embedding_models', inner: client),
        _manifest = manifest ?? EmbeddingModelManifest(),
        _bundledAssets = bundledAssets ?? BundledEmbeddingAssets();

  final Directory? _rootDirectory;
  final http.Client _client;
  final EmbeddingModelManifest _manifest;
  final BundledEmbeddingAssets _bundledAssets;
  final bool useBundledAssets;
  EmbeddingDownloadSource downloadSource;
  final Duration downloadTimeout;
  bool _closed = false;
  static final Map<String, Future<void>> _downloads = {};
  static final Map<String, int> _users = {};
  static final Set<String> _deleting = {};
  final Map<String, String> _verifiedFiles = {};

  /// Hold from readiness checking through the end of an indexing/query task,
  /// including the gaps between inference batches. Shared across store instances.
  Future<void Function()> acquireUse(LocalEmbeddingModel model) async {
    final key = (await modelDirectory(model)).absolute.path;
    if (_deleting.contains(key)) throw StateError('模型正在删除，请稍后重试');
    _users[key] = (_users[key] ?? 0) + 1;
    var released = false;
    return () {
      if (released) return;
      released = true;
      final remaining = (_users[key] ?? 1) - 1;
      if (remaining == 0) {
        _users.remove(key);
      } else {
        _users[key] = remaining;
      }
    };
  }

  /// Delete only catalogue model files, never books or generated indexes.
  /// Release any cached native session before removing weights (Windows locks
  /// mapped model files). No download/use can begin until removal settles.
  Future<void> deleteDownloaded(LocalEmbeddingModel model,
      {required Future<void> Function() releaseModel}) async {
    if (!LocalEmbeddingModels.all.any((item) => item.id == model.id)) {
      throw ArgumentError('Unknown local model');
    }
    final directory = await modelDirectory(model);
    final key = directory.absolute.path;
    if (_downloads.containsKey(key) ||
        (_users[key] ?? 0) > 0 ||
        _deleting.contains(key)) {
      throw StateError('模型正在下载或使用中，请等待任务完成或停止向量化后再删除');
    }
    _deleting.add(key);
    try {
      await releaseModel();
      if (await FileSystemEntity.type(directory.path, followLinks: false) ==
          FileSystemEntityType.link) {
        throw StateError('模型目录不可为符号链接');
      }
      for (final name in ['model_quantized.onnx', 'tokenizer.json']) {
        for (final suffix in ['', '.part']) {
          final file = File(path.join(directory.path, '$name$suffix'));
          await _deleteIfExists(file);
          _verifiedFiles.remove(file.path);
        }
      }
      if (await directory.exists() && await directory.list().isEmpty) {
        await directory.delete();
      }
    } finally {
      _deleting.remove(key);
    }
  }

  Future<void> ensureAvailable(LocalEmbeddingModel model) async {
    if (await isDownloaded(model)) return;
    if (await isBundled(model)) await download(model);
    if (!await isDownloaded(model)) {
      throw StateError(
          '本地模型 ${model.name} 尚未下载或文件损坏，请前往「设置 → 离线本地模型设置 → 向量模型」下载后重试');
    }
  }

  Future<void> importFiles(LocalEmbeddingModel model, List<File> files,
      {required Future<void> Function() releaseModel}) async {
    if (_closed || !LocalEmbeddingModels.all.contains(model)) {
      throw StateError('Unknown model or closed model store');
    }
    final directory = await modelDirectory(model);
    final key = directory.absolute.path;
    if (_downloads.containsKey(key) ||
        (_users[key] ?? 0) > 0 ||
        _deleting.contains(key)) {
      throw StateError('Model is downloading or in use');
    }
    _deleting.add(key); // Reuse the exclusive model-file mutation lease.
    try {
      final manifest = await _manifest.files(model.id);
      await releaseModel();
      await importPinnedModelFiles(directory, files, {
        for (final file in manifest)
          file.name: (size: file.size, sha256: file.sha256),
      });
      _verifiedFiles.clear();
    } finally {
      _deleting.remove(key);
    }
  }

  Future<bool> isBundled(LocalEmbeddingModel model) async =>
      useBundledAssets && await _bundledAssets.contains(model.id);

  Future<Directory> get rootDirectory async {
    if (_rootDirectory != null) return _rootDirectory;
    final appDirectory = await getAnxDocumentDir();
    return Directory(path.join(
      appDirectory.path,
      'models',
      'embeddings',
    ));
  }

  Future<Directory> modelDirectory(LocalEmbeddingModel model) async {
    return Directory(path.join((await rootDirectory).path, model.id));
  }

  Future<File> modelFile(LocalEmbeddingModel model) async {
    return File(path.join(
      (await modelDirectory(model)).path,
      'model_quantized.onnx',
    ));
  }

  Future<File> tokenizerFile(LocalEmbeddingModel model) async {
    return File(path.join(
      (await modelDirectory(model)).path,
      'tokenizer.json',
    ));
  }

  Future<bool> isDownloaded(LocalEmbeddingModel model) async {
    final directory = await modelDirectory(model);
    for (final item in await _manifest.files(model.id)) {
      if (!await _valid(File(path.join(directory.path, item.name)), item)) {
        return false;
      }
    }
    return true;
  }

  Future<bool> _valid(File file, EmbeddingModelFile item) async {
    try {
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file || stat.size != item.size) {
        _verifiedFiles.remove(file.path);
        return false;
      }
      final stamp =
          '${item.sha256}:${stat.size}:${stat.modified}:${stat.changed}';
      if (_verifiedFiles[file.path] == stamp) return true;
      if ((await sha256.bind(file.openRead()).first).toString() !=
          item.sha256) {
        _verifiedFiles.remove(file.path);
        return false;
      }
      _verifiedFiles[file.path] = stamp;
      return true;
    } on FileSystemException {
      return false;
    }
  }

  Future<void> download(
    LocalEmbeddingModel model, {
    ModelDownloadProgress? onProgress,
  }) async {
    if (_closed) throw StateError('Model downloader is closed');
    final key = (await modelDirectory(model)).absolute.path;
    if (_deleting.contains(key)) throw StateError('模型正在删除，请稍后重试');
    final pending = _downloads[key];
    if (pending != null) {
      await pending;
      onProgress?.call(1);
      return;
    }
    final operation =
        _download(model, source: downloadSource, onProgress: onProgress);
    _downloads[key] = operation;
    try {
      await operation;
    } finally {
      _downloads.remove(key);
    }
  }

  Future<void> _download(
    LocalEmbeddingModel model, {
    required EmbeddingDownloadSource source,
    ModelDownloadProgress? onProgress,
  }) async {
    final directory = await modelDirectory(model);
    await directory.create(recursive: true);
    final files = await _manifest.files(model.id);
    final bundled = await isBundled(model);
    final total = files.fold<int>(0, (sum, file) => sum + file.size);
    var completed = 0;

    try {
      for (final item in files) {
        final destination = File(path.join(directory.path, item.name));
        if (!await _valid(destination, item)) {
          void report(double fileProgress) {
            onProgress?.call(
                ((completed + item.size * fileProgress) / total).clamp(0, .99));
          }

          if (bundled) {
            final temporary = File('${destination.path}.part');
            await _bundledAssets.copyFile(model.id, item.name, temporary);
            if (!await _valid(temporary, item)) {
              throw const FormatException('内嵌模型文件校验失败，请重新安装完整安装包');
            }
            await _deleteIfExists(destination);
            await temporary.rename(destination.path);
            report(1);
          } else {
            await _downloadFile(item, destination,
                source: source, onProgress: report);
          }
        }
        completed += item.size;
      }
      if (!await isDownloaded(model)) {
        throw const FormatException('下载的模型文件校验失败，请重试');
      }
      onProgress?.call(1);
    } catch (_) {
      await _deleteIfExists(File('${(await modelFile(model)).path}.part'));
      await _deleteIfExists(File('${(await tokenizerFile(model)).path}.part'));
      rethrow;
    }
  }

  Future<void> _downloadFile(
    EmbeddingModelFile item,
    File destination, {
    required EmbeddingDownloadSource source,
    required ModelDownloadProgress onProgress,
  }) async {
    final temporary = File('${destination.path}.part');
    await _deleteIfExists(temporary);
    if (_closed) throw StateError('Model downloader is closed');
    final sink = temporary.openWrite();
    var received = 0;
    try {
      // addStream applies file-sink backpressure instead of buffering a whole
      // model in RAM (important on mobile devices).
      for (final part in item.downloads(source)) {
        final response = await _get(part.uri, source);
        var partReceived = 0;
        await sink
            .addStream(response.stream.timeout(downloadTimeout).map((bytes) {
          if (_closed) throw StateError('Model downloader is closed');
          received += bytes.length;
          partReceived += bytes.length;
          if (received > item.size || partReceived > part.size) {
            throw const FormatException('模型下载大小超出预期');
          }
          onProgress((received / item.size).clamp(0, 1));
          return bytes;
        }));
        if (partReceived != part.size) {
          throw const FormatException('模型文件或分片不完整，请重试');
        }
      }
      await sink.flush();
    } catch (_) {
      // addStream may already close the sink on a network/size error. Do not
      // replace the useful original error with a second "File closed" error.
      try {
        await sink.close();
      } catch (_) {}
      rethrow;
    }
    await sink.close();

    if (!await _valid(temporary, item)) {
      await _deleteIfExists(temporary);
      throw const FormatException('模型文件大小或 SHA-256 校验失败，请重试');
    }
    await _deleteIfExists(destination);
    await temporary.rename(destination.path);
    onProgress(1);
  }

  Future<http.StreamedResponse> _get(
      Uri uri, EmbeddingDownloadSource source) async {
    for (var hop = 0; hop <= 5; hop++) {
      if (_closed) throw StateError('Model downloader is closed');
      final host = uri.host;
      final allowed = source == EmbeddingDownloadSource.gitee
          ? (host == 'gitee.com' &&
                  uri.path.startsWith('/sobranie2406/modu-models/')) ||
              // Observed public Release attachment redirect. Never send app
              // credentials here; the complete file still requires pinned SHA.
              (host == 'foruda.gitee.com' &&
                  uri.path.startsWith('/attach_file/'))
          : host == 'huggingface.co' ||
              host.endsWith('.huggingface.co') ||
              host == 'hf.co' ||
              host.endsWith('.hf.co') ||
              host.endsWith('.xethub.hf.co');
      if (uri.scheme != 'https' ||
          uri.userInfo.isNotEmpty ||
          uri.port != 443 ||
          !allowed) {
        throw const FormatException('不可信的模型下载地址');
      }
      final response = await _client
          .send(http.Request('GET', uri)..followRedirects = false)
          .timeout(downloadTimeout);
      if (response.statusCode == 200) return response;
      await response.stream.listen(null).cancel();
      final location = response.headers['location'];
      if ([301, 302, 303, 307, 308].contains(response.statusCode) &&
          location != null) {
        uri = uri.resolve(location);
        continue;
      }
      throw HttpException(
          source == EmbeddingDownloadSource.gitee
              ? 'Gitee 模型镜像暂不可用 (${response.statusCode})，请重试或切换 Hugging Face'
              : '模型下载失败 (${response.statusCode})',
          uri: uri);
    }
    throw const FormatException('模型下载重定向次数过多');
  }

  Future<void> _deleteIfExists(File file) async {
    if (await file.exists()) await file.delete();
  }

  void close() {
    _closed = true;
    _client.close();
  }
}
