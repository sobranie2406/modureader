import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'package:modu_reader/service/remote_library/webdav_library.dart';

/// 月读 WebDAV 访问失败。
///
/// 坚果云对不同失败的区分很粗糙——PUT 到不存在的目录回 409、目录不存在回 404，
/// 用户看到的就是「Client error - the request contains bad syntax」。这里把状态码
/// 翻成能直接照着修的说明，并把出错的相对路径带上。
class MoonplusWebdavException implements Exception {
  const MoonplusWebdavException({
    required this.action,
    this.path = '',
    this.status,
  });

  final String action;
  final String path;
  final int? status;

  bool get isNotFound => status == 404;

  String get zh {
    if (status == 401 || status == 403) {
      return '$action失败：账号或应用密码不正确，或这个目录没有读写权限。';
    }
    if (status == 404) {
      return '$action失败：云端没有 $path 这个路径。请确认默读「远程书库」的地址和月读'
          '「同步到 WebDAV」里的目录是同一个文件夹。';
    }
    if (status == 409) {
      return '$action失败：$path 的上级目录不存在（坚果云对写到不存在目录的 PUT 一律回 409）。';
    }
    if (status == 423) {
      return '$action失败：$path 被服务器锁定，稍后重试。';
    }
    if (status == 507) {
      return '$action失败：坚果云空间不足。';
    }
    if (status != null) {
      return '$action失败：服务器返回 $status（$path）。';
    }
    return '$action失败：网络不可用或地址有误（$path）。';
  }

  String get en {
    if (status == 401 || status == 403) {
      return '$action failed: wrong account/app password or no permission.';
    }
    if (status == 404) {
      return '$action failed: $path does not exist. Make sure Modu remote library '
          'and Moon+ WebDAV sync point to the same folder.';
    }
    if (status == 409) {
      return '$action failed: parent collection of $path is missing (409).';
    }
    if (status != null) return '$action failed: server returned $status ($path).';
    return '$action failed: network error ($path).';
  }

  @override
  String toString() => zh;
}

/// 月读 `.Moon+/` 的读写客户端。
///
/// 复用 Modu 现有的 [LibraryConnection] 校验与凭据约定（坚果云请填应用密码）。
/// [prefix] 是 `.Moon+` 所在目录相对配置根目录的路径——月读允许把同步目录设成
/// WebDAV 下的子文件夹，`root` 却常常是服务器根，所以两者需要对齐。
class MoonplusWebdavClient {
  MoonplusWebdavClient(LibraryConnection connection, {this.prefix = ''})
      : root = connection.root,
        _connection = connection,
        _dio = Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 30),
          sendTimeout: const Duration(seconds: 15),
          followRedirects: false,
          headers: {
            'Accept-Encoding': 'identity',
            if (connection.username.isNotEmpty)
              'Authorization':
                  'Basic ${base64Encode(utf8.encode('${connection.username}:${connection.password}'))}',
          },
        ));

  final Uri root;

  /// `.Moon+` 所在目录相对配置根目录的路径；`''` 表示就在根目录下。
  String prefix;

  final LibraryConnection _connection;
  final Dio _dio;

  /// 本进程已确认存在的目录（相对路径），避免每次写回都重发 MKCOL。
  final Set<String> _collections = <String>{};

  static const maxSidecarBytes = 32 * 1024 * 1024;
  static const maxBookBytes = 512 * 1024 * 1024;

  /// [fromRoot] 为真时忽略 [prefix]，用于定位 `.Moon+` 本身。
  Uri uri(String relativePath, {bool fromRoot = false}) {
    final base =
        fromRoot || prefix.isEmpty ? relativePath : '$prefix/$relativePath';
    final clean = base.replaceAll(RegExp(r'^/+'), '');
    if (clean.isEmpty) return root;
    return root.resolve(_encodePath(clean));
  }

  /// 逐段编码：文件名里的 `#`、`?`、`%`、空格不编码会被当成 URL 语义。
  ///
  /// `+` 保持在路径里原样出现——它是合法 pchar，而 `.Moon+` 这个名字一旦被写成
  /// `%2B`，个别服务器会解成空格，反而找不到目录。
  static String _encodePath(String path) => path
      .split('/')
      .map((segment) => Uri.encodeComponent(segment).replaceAll('%2B', '+'))
      .join('/');

  /// Depth:1 列目录；复用 Modu 的 WebDAV 清单解析与路径边界校验。
  ///
  /// 404 说明目录不存在，而不是解析失败——探测布局时要能区分这两种情况。
  Future<List<LibraryEntry>> list(String relativeDirectory,
      {bool fromRoot = false}) async {
    final directory = uri(
        relativeDirectory.endsWith('/')
            ? relativeDirectory
            : '$relativeDirectory/',
        fromRoot: fromRoot);
    final body = await _propfind(directory, relativeDirectory);
    final helper = WebdavLibrary(_connection);
    try {
      return helper.parseListing(utf8.decode(body), directory);
    } on Object {
      throw MoonplusWebdavException(
          action: '读取目录', path: relativeDirectory, status: null);
    } finally {
      helper.close();
    }
  }

  Future<Uint8List> _propfind(Uri directory, String label) async {
    try {
      final response = await _dio.requestUri<ResponseBody>(directory,
          data: '<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop>'
              '<d:resourcetype/><d:getcontentlength/>'
              '<d:getlastmodified/></d:prop></d:propfind>',
          options: Options(
            method: 'PROPFIND',
            responseType: ResponseType.stream,
            headers: {
              'Depth': '1',
              'Content-Type': 'application/xml; charset=utf-8',
            },
            validateStatus: (code) => code == 207,
          ));
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.data!.stream) {
        bytes.add(chunk);
      }
      return bytes.takeBytes();
    } on DioException catch (error) {
      throw _translate('读取目录', label, error);
    }
  }

  Future<Uint8List> read(String relativePath,
      {int maxBytes = maxSidecarBytes}) async {
    final (stream, headers) = await _open(relativePath);
    final contentType = headers.value('content-type')?.toLowerCase() ?? '';
    final declared = int.tryParse(headers.value('content-length') ?? '') ?? 0;
    if (contentType.contains('text/html') || declared > maxBytes) {
      await stream.stream.listen(null).cancel();
      throw const FormatException('WebDAV 返回的不是可读文件，请检查地址与凭据');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in stream.stream) {
      if (bytes.length + chunk.length > maxBytes) {
        throw const FormatException('月读同步文件超过大小限制');
      }
      bytes.add(chunk);
    }
    if (bytes.isEmpty) throw const FormatException('月读同步文件为空');
    return bytes.takeBytes();
  }

  Future<(ResponseBody, Headers)> _open(String relativePath) async {
    try {
      final response = await _dio.getUri<ResponseBody>(uri(relativePath),
          options: Options(
            responseType: ResponseType.stream,
            validateStatus: (code) => code == 200,
          ));
      return (response.data!, response.headers);
    } on DioException catch (error) {
      throw _translate('读取文件', relativePath, error);
    }
  }

  /// 写回月读边车。
  ///
  /// 先按层 MKCOL 建父目录：坚果云对「父目录不存在」的 PUT 回 409，而月读自己在
  /// 上传前也会 `ensurePath`，这里保持同样的行为。
  Future<void> write(String relativePath, Uint8List bytes) async {
    if (bytes.isEmpty || bytes.length > maxSidecarBytes) {
      throw const FormatException('回写内容为空或超过大小限制');
    }
    final parent = _parentOf(relativePath);
    await ensureDirectories(parent);
    try {
      await _put(relativePath, bytes);
    } on MoonplusWebdavException catch (error) {
      if (error.status != 409 && error.status != 404) rethrow;
      // 目录可能刚被别的设备删掉：清缓存重来一次。
      _collections.clear();
      await ensureDirectories(parent);
      await _put(relativePath, bytes);
    }
  }

  Future<void> _put(String relativePath, Uint8List bytes) async {
    try {
      await _dio.putUri<void>(uri(relativePath),
          data: Stream<Uint8List>.fromIterable([bytes]),
          options: Options(
            headers: {'Content-Type': 'text/plain; charset=utf-8'},
            validateStatus: (code) => code == 200 || code == 201 || code == 204,
          ));
    } on DioException catch (error) {
      throw _translate('写回文件', relativePath, error);
    }
  }

  /// 逐层创建目录，已存在的直接跳过。
  Future<void> ensureDirectories(String relativeDirectory) async {
    final clean = relativeDirectory.replaceAll(RegExp(r'^/+|/+$'), '');
    if (clean.isEmpty) return;
    final parts = clean.split('/').where((part) => part.isNotEmpty).toList();
    final buffer = <String>[];
    for (final part in parts) {
      buffer.add(part);
      final relative = buffer.join('/');
      final key = prefix.isEmpty ? relative : '$prefix/$relative';
      if (_collections.contains(key)) continue;
      await _makeCollection(relative);
      _collections.add(key);
    }
  }

  Future<void> _makeCollection(String relative) async {
    final code = await _mkcol(relative);
    // 201 新建、200/204 已有、405 已存在——都算成功。
    if (code == 200 || code == 201 || code == 204 || code == 405) return;
    // 其余状态码先核实目录是不是已经在了：403/409 在不同服务上都可能是「已在」。
    if (await _isDirectory(relative)) return;
    throw MoonplusWebdavException(
        action: '创建目录', path: relative, status: code);
  }

  Future<int> _mkcol(String relative) async {
    try {
      final response = await _dio.requestUri<void>(uri('$relative/'),
          options: Options(method: 'MKCOL', validateStatus: (_) => true));
      return response.statusCode ?? 0;
    } on DioException catch (error) {
      throw _translate('创建目录', relative, error);
    }
  }

  Future<bool> _isDirectory(String relative) async {
    try {
      await list(relative);
      return true;
    } on Object {
      return false;
    }
  }

  /// 判断远端是否存在这个文件。
  ///
  /// 用 `PROPFIND Depth: 0` 而不是 HEAD：pCloud 这类服务对 HEAD 的支持不一致，
  /// 而 PROPFIND 是 WebDAV 的必备方法，能直接区分「存在(207)」和「不存在(404)」。
  /// 重定向（301/302）也按存在处理——那是目录缺尾斜杠，不是不存在。
  Future<bool> exists(String relativePath, {bool fromRoot = false}) async {
    final target = uri(relativePath, fromRoot: fromRoot);
    try {
      final response = await _dio.requestUri<String>(target,
          data: '<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop>'
              '<d:resourcetype/><d:getcontentlength/></d:prop></d:propfind>',
          options: Options(
            method: 'PROPFIND',
            responseType: ResponseType.plain,
            headers: {
              'Depth': '0',
              'Content-Type': 'application/xml; charset=utf-8',
            },
            validateStatus: (_) => true,
          ));
      final code = response.statusCode ?? 0;
      if (code == 207 || code == 301 || code == 302) return true;
      if (code == 404 || code == 410) return false;
    } on DioException {
      // 服务器不认 PROPFIND 时退回 HEAD 再试一次。
    }
    try {
      final response = await _dio.headUri<void>(target,
          options: Options(validateStatus: (_) => true));
      final code = response.statusCode ?? 0;
      return code == 200 || code == 204 || code == 301 || code == 302;
    } on DioException {
      return false;
    }
  }

  /// 下载书文件到 [target]；已有目标不会被覆盖。
  Future<void> downloadBook(String relativePath, File target) async {
    if (await target.exists()) return;
    final partial = File('${target.path}.part');
    if (await partial.exists()) await partial.delete();
    RandomAccessFile? output;
    try {
      final response = await _dio.getUri<ResponseBody>(uri(relativePath),
          options: Options(
            responseType: ResponseType.stream,
            validateStatus: (code) => code == 200,
          ));
      final total =
          int.tryParse(response.headers.value('content-length') ?? '') ?? -1;
      if (total > maxBookBytes) {
        await response.data!.stream.listen(null).cancel();
        throw const FormatException('书籍文件超过 512 MiB');
      }
      output = await partial.open(mode: FileMode.write);
      var received = 0;
      await for (final chunk in response.data!.stream) {
        received += chunk.length;
        if (received > maxBookBytes) {
          throw const FormatException('书籍文件超过 512 MiB');
        }
        await output.writeFrom(chunk);
      }
      await output.close();
      output = null;
      if (received == 0 || (total >= 0 && received != total)) {
        throw const FormatException('书籍下载不完整');
      }
      await partial.rename(target.path);
    } on DioException catch (error) {
      throw _translate('下载书籍', relativePath, error);
    } finally {
      await output?.close();
      if (await partial.exists()) await partial.delete();
    }
  }

  void close() => _dio.close(force: true);

  static String _parentOf(String relativePath) {
    final index = relativePath.lastIndexOf('/');
    return index <= 0 ? '' : relativePath.substring(0, index);
  }

  static MoonplusWebdavException _translate(
          String action, String path, DioException error) =>
      MoonplusWebdavException(
          action: action, path: path, status: error.response?.statusCode);
}
