import 'dart:async';
import 'dart:io';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:modu_reader/models/remote_file.dart';
import 'package:modu_reader/service/sync/sync_client_base.dart';
import 'package:modu_reader/service/sync/sync_paths.dart';

/// The same file/conditional-write transport used by the library sync engine.
class ICloudSyncClient extends SyncClientBase {
  ICloudSyncClient(this.account);
  final String? account;
  static const channel = MethodChannel('com.modu.reader/icloud_reading');
  static Future<String> currentAccount() async =>
      (await channel.invokeMethod<String>('account'))!;
  static int _nextRequest = 0;

  @override
  String get protocolName => 'iCloud';
  @override
  List<Object?> get syncIdentity => [protocolName, account];
  @override
  Map<String, dynamic> get config => const {};
  @override
  bool get isConfigured => account?.isNotEmpty == true;
  @override
  void updateConfig(Map<String, dynamic> config) {}
  @override
  Future<bool> supportsAtomicSyncWrites() async => true;
  @override
  Future<void> ping() async {
    if (!isConfigured || await currentAccount() != account) {
      throw PlatformException(code: 'icloud_account');
    }
  }

  static String _path(String raw) {
    final path = raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;
    final parts = path.split('/');
    if (parts.first != SyncPaths.root ||
        parts.any((p) => p.isEmpty || p == '.' || p == '..') ||
        path.contains('\\') ||
        path.contains('\u0000')) {
      throw FormatException('Invalid iCloud sync path');
    }
    return path;
  }

  Future<T?> _call<T>(String method, Map<String, Object?> args,
      {CancelToken? cancel}) async {
    final path = args['path'];
    if (Prefs().readingDataOnly &&
        path is String &&
        (path == SyncPaths.books ||
            path.startsWith('${SyncPaths.books}/') ||
            path == SyncPaths.covers ||
            path.startsWith('${SyncPaths.covers}/'))) {
      throw StateError('iCloud book file synchronization is off');
    }
    if (!isConfigured) throw PlatformException(code: 'icloud_account');
    if (cancel?.isCancelled == true) throw cancel!.cancelError!;
    final request = ++_nextRequest;
    var pending = true;
    if (cancel != null) {
      unawaited(cancel.whenCancel.then((_) async {
        if (pending) {
          await channel.invokeMethod<void>('cancel', {'request': request});
        }
      }));
    }
    try {
      return await channel.invokeMethod<T>(
          method, {'account': account, 'request': request, ...args});
    } on PlatformException catch (e) {
      if (cancel?.isCancelled == true) throw cancel!.cancelError!;
      final status = switch (e.code) {
        'icloud_missing' => method == 'put' && args['tag'] != null ? 412 : 404,
        'icloud_conflict' => 412,
        _ => null
      };
      if (status == null) rethrow;
      final options = RequestOptions(path: method);
      throw DioException.badResponse(
          statusCode: status,
          requestOptions: options,
          response: Response(requestOptions: options, statusCode: status));
    } finally {
      pending = false;
    }
  }

  RemoteFile _metadata(Map row) {
    final path = _path(row['path'] as String);
    return RemoteFile(
        path: path,
        name: path.split('/').last,
        isDir: row['dir'] as bool,
        size: row['size'] as int,
        eTag: '"${row['tag'] as String}"',
        mTime: DateTime.fromMillisecondsSinceEpoch(row['modified'] as int,
            isUtc: true));
  }

  @override
  Future<RemoteFile?> readProps(String path) async {
    final name = _path(path);
    final row = await _call<Map>('stat', {'path': name});
    if (row == null) return null;
    final props = _metadata(row);
    if (props.path != name) {
      throw const FormatException('iCloud record path mismatch');
    }
    return props;
  }

  @override
  Future<bool> isExist(String path) async => await readProps(path) != null;

  @override
  Future<void> mkdirAll(String path) async {
    var prefix = '';
    for (final part in _path(path).split('/')) {
      prefix = prefix.isEmpty ? part : '$prefix/$part';
      await _call<void>('mkdir', {'path': prefix});
    }
  }

  final _files = <String, RemoteFile>{};
  Uint8List? _token;
  Future<void>? _refresh;

  Future<void> _loadChanges() async {
    var token = _token;
    final changed = <String, RemoteFile?>{};
    var reset = false;
    while (true) {
      Map page;
      try {
        page = (await _call<Map>('changes', {'token': token}))!;
      } on PlatformException catch (e) {
        if (e.code != 'icloud_token' || reset || token == null) rethrow;
        token = null;
        changed.clear();
        reset = true;
        continue;
      }
      for (final row in page['records'] as List) {
        changed[row['id'] as String] = _metadata(row as Map);
      }
      for (final id in page['deleted'] as List) {
        changed[id as String] = null;
      }
      token = page['token'] as Uint8List?;
      if (page['more'] == false) break;
      if (token == null) {
        throw const FormatException('Incomplete iCloud listing');
      }
    }
    if (reset || token == null) _files.clear();
    for (final entry in changed.entries) {
      final file = entry.value;
      if (file == null) {
        _files.remove(entry.key);
      } else {
        _files[entry.key] = file;
      }
    }
    _token = token;
  }

  @override
  Future<List<RemoteFile>> readDir(String path) async {
    final parent = _path(path);
    await (_refresh ??= _loadChanges().whenComplete(() => _refresh = null));
    return [
      for (final f in _files.values)
        if (f.path!.lastIndexOf('/') == parent.length &&
            f.path!.startsWith('$parent/'))
          f
    ];
  }

  @override
  Future<List<RemoteFile>> safeReadDir(String path) async {
    if (!await isExist(path)) await mkdirAll(path);
    return readDir(path);
  }

  @override
  Future<void> uploadFileConditionally(String localPath, String remotePath,
      {String? expectedETag, bool createOnly = false}) async {
    if (!createOnly &&
        (expectedETag == null ||
            !RegExp(r'^"[^"]+"$').hasMatch(expectedETag))) {
      throw MissingSyncValidatorException();
    }
    await _call<void>('put', {
      'local': localPath,
      'path': _path(remotePath),
      'createOnly': createOnly,
      if (!createOnly)
        'tag': expectedETag!.substring(1, expectedETag.length - 1)
    });
  }

  @override
  Future<void> uploadFile(String localPath, String remotePath,
      {bool replace = true,
      void Function(int, int)? onProgress,
      CancelToken? cancelToken}) async {
    final size = await File(localPath).length();
    await _call<void>('put',
        {'local': localPath, 'path': _path(remotePath), 'createOnly': !replace},
        cancel: cancelToken);
    onProgress?.call(size, size);
  }

  @override
  Future<void> downloadFile(String remotePath, String localPath,
      {void Function(int, int)? onProgress, CancelToken? cancelToken}) async {
    final dest = File(localPath);
    await dest.parent.create(recursive: true);
    final temp = await dest.parent.createTemp('.modu-icloud-');
    try {
      final file = File('${temp.path}/download');
      await _call<void>('get', {'local': file.path, 'path': _path(remotePath)},
          cancel: cancelToken);
      if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
      final size = await file.length();
      await file.rename(dest.path);
      onProgress?.call(size, size);
    } finally {
      await temp.delete(recursive: true);
    }
  }

  @override
  Future<void> remove(String path) async {
    await _call<void>('remove', {'path': _path(path)});
  }

  @override
  Future<void> testFullCapabilities() async {
    await ping();
    final temp = await Directory.systemTemp.createTemp('modu-icloud-check-');
    final path =
        '${SyncPaths.connectionTest}/${temp.uri.pathSegments.where((p) => p.isNotEmpty).last}';
    var uploaded = false;
    try {
      final file = await File('${temp.path}/probe').writeAsString('Modu');
      await mkdirAll(SyncPaths.connectionTest);
      await uploadFileConditionally(file.path, path, createOnly: true);
      uploaded = true;
      await downloadFile(path, file.path);
      if (await file.readAsString() != 'Modu') {
        throw const FormatException('iCloud transfer check failed');
      }
    } finally {
      try {
        if (uploaded) await remove(path);
      } finally {
        await temp.delete(recursive: true);
      }
    }
  }
}
