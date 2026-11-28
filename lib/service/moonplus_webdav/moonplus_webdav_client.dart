import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'package:modu_reader/service/remote_library/webdav_library.dart';

/// 只做「读」的最小 WebDAV 客户端：拉月读边车和小文件。
///
/// 复用 Modu 现有的 [LibraryConnection] 校验与凭据约定（坚果云请填应用密码）。
/// 不写回云端：阶段一只把月读数据导入 Modu，避免误覆盖 Kindle 上的进度。
class MoonplusWebdavClient {
 MoonplusWebdavClient(LibraryConnection connection)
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
  final LibraryConnection _connection;
  final Dio _dio;

  static const maxSidecarBytes = 32 * 1024 * 1024;
  static const maxBookBytes = 512 * 1024 * 1024;

  Uri uri(String relativePath) => root.resolve(Uri.encodeFull(relativePath));

  /// Depth:1 列目录；复用 Modu 的 WebDAV 清单解析与路径边界校验。
  Future<List<LibraryEntry>> list(String relativeDirectory) async {
    final directory = uri(relativeDirectory.endsWith('/')
        ? relativeDirectory
        : '$relativeDirectory/');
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
    final helper = WebdavLibrary(_connection);
    try {
      return helper.parseListing(utf8.decode(bytes.takeBytes()), directory);
    } finally {
      helper.close();
    }
  }

  Future<Uint8List> read(String relativePath,
      {int maxBytes = maxSidecarBytes}) async {
    final response = await _dio.getUri<ResponseBody>(uri(relativePath),
        options: Options(
          responseType: ResponseType.stream,
          validateStatus: (code) => code == 200,
        ));
    final contentType =
        response.headers.value('content-type')?.toLowerCase() ?? '';
    final declared =
        int.tryParse(response.headers.value('content-length') ?? '') ?? 0;
    if (contentType.contains('text/html') || declared > maxBytes) {
      await response.data!.stream.listen(null).cancel();
      throw const FormatException('WebDAV 返回的不是可读文件，请检查地址与凭据');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.data!.stream) {
      if (bytes.length + chunk.length > maxBytes) {
        throw const FormatException('月读同步文件超过大小限制');
      }
      bytes.add(chunk);
    }
    if (bytes.isEmpty) throw const FormatException('月读同步文件为空');
    return bytes.takeBytes();
  }

  /// 写回月读边车（只用于显式确认的进度上行）。
  Future<void> write(String relativePath, Uint8List bytes) async {
    if (bytes.isEmpty || bytes.length > maxSidecarBytes) {
      throw const FormatException('回写内容为空或超过大小限制');
    }
    final response = await _dio.putUri<void>(uri(relativePath),
        data: Stream<Uint8List>.fromIterable([bytes]),
        options: Options(
          headers: {'Content-Type': 'text/plain; charset=utf-8'},
          validateStatus: (code) => code == 200 || code == 201 || code == 204,
        ));
    if (response.statusCode == null || response.statusCode! >= 300) {
      throw StateError('WebDAV 回写失败：${response.statusCode}');
    }
  }

  Future<bool> exists(String relativePath) async {
    try {
      final response = await _dio.headUri<void>(uri(relativePath),
          options: Options(validateStatus: (_) => true));
      return response.statusCode == 200;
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
    } finally {
      await output?.close();
      if (await partial.exists()) await partial.delete();
    }
  }

  void close() => _dio.close(force: true);
}
