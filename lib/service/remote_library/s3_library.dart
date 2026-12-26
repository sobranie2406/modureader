import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:modu_reader/service/remote_library/webdav_library.dart';
import 'package:modu_reader/service/sync/s3_client.dart';
import 'package:modu_reader/service/sync/s3_config.dart';
import 'package:modu_reader/utils/get_path/get_cache_dir.dart';
import 'package:shared_preferences/shared_preferences.dart';

class S3LibraryStore {
  static const key = 'remoteS3LibraryConnection';

  static Map<String, dynamic> decode(String raw) {
    if (raw.isEmpty) return {};
    final config = jsonDecode(raw) as Map<String, dynamic>;
    if (!S3Config(config, library: true).configured) {
      throw const FormatException('Missing S3 library credentials');
    }
    return config;
  }

  static Future<Map<String, dynamic>> load() async =>
      decode((await SharedPreferences.getInstance()).getString(key) ?? '');

  static Future<void> save(Map<String, dynamic> config) async {
    final raw = config.isEmpty ? '' : jsonEncode(config);
    decode(raw);
    if (!await (await SharedPreferences.getInstance()).setString(key, raw)) {
      throw StateError('Cannot save S3 library');
    }
  }
}

class S3Library extends HttpBookLibrary {
  S3Library(Map<String, dynamic> config, {this.cacheDirectory = getAnxCacheDir})
      : _client = S3SyncClient(config, library: true),
        root = Uri(scheme: 's3', host: config['bucket'] as String, path: '/');

  final S3SyncClient _client;
  @override
  final Future<Directory> Function() cacheDirectory;
  @override
  final Uri root;
  @override
  String get cacheIdentity => jsonEncode(_client.syncIdentity);

  @override
  bool contains(Uri uri) {
    if (uri.scheme != root.scheme ||
        uri.authority != root.authority ||
        uri.hasQuery ||
        uri.hasFragment ||
        !uri.path.startsWith('/')) {
      return false;
    }
    try {
      if (uri != root) S3Config.checkPath(_path(uri));
      return true;
    } on FormatException {
      return false;
    }
  }

  // Keep the bucket prefix inside the S3 client. Breadcrumbs only see paths
  // relative to this library, never endpoint URLs or signed requests.
  String _path(Uri uri) {
    final parts = uri.pathSegments.toList();
    if (parts.isNotEmpty && parts.last.isEmpty) parts.removeLast();
    if (parts.any((p) => p.contains('/'))) {
      throw const FormatException('Invalid S3 key');
    }
    return ['modu', ...parts].join('/');
  }

  @override
  Future<List<LibraryEntry>> list(Uri directory,
      {CancelToken? cancelToken}) async {
    if (!contains(directory)) throw const FormatException('Outside S3 library');
    final files = await _client.listLibrary(_path(directory), cancelToken);
    return [
      for (final f in files)
        LibraryEntry(
            directory
                .resolve(Uri.encodeComponent(f.name!) + (f.isDir! ? '/' : '')),
            f.name!,
            f.isDir!,
            f.size,
            modifiedAt: f.mTime?.toUtc())
    ]..sort((a, b) => a.isDirectory != b.isDirectory
        ? (a.isDirectory ? -1 : 1)
        : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  @override
  Future<Response<ResponseBody>> requestBook(
      Uri uri, CancelToken cancel, Map<String, String> headers) {
    if (!contains(uri) || uri.path.endsWith('/')) {
      throw const FormatException('Outside S3 library');
    }
    return _client.getLibraryBook(_path(uri), cancel, headers);
  }

  @override
  void close() => _client.close();
}
