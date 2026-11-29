import 'package:dio/dio.dart';

/// KOReader 的进度同步接口（kosync）。
///
/// 协议固定四个端点：
///   POST /users/create            {username, password(md5)}
///   GET  /users/auth              x-auth-user / x-auth-key
///   PUT  /syncs/progress          {document, progress, percentage, device, device_id}
///   GET  /syncs/progress/{doc}
class KosyncClient {
  KosyncClient(String server)
      : _dio = Dio(BaseOptions(
          baseUrl: _normalize(server),
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 12),
          sendTimeout: const Duration(seconds: 12),
          headers: const {'accept': 'application/vnd.koreader.v1+json'},
          validateStatus: (_) => true,
        ));

  final Dio _dio;

  static String _normalize(String raw) {
    var value = raw.trim();
    if (value.isEmpty) return value;
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      value = 'http://$value';
    }
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  Map<String, String> _auth(String user, String key) => {
        'x-auth-user': user,
        'x-auth-key': key,
      };

  /// 201 表示注册成功，402 表示用户名已存在。
  Future<int> register(String user, String key) async {
    final response = await _dio.post('/users/create',
        data: {'username': user, 'password': key},
        options: Options(contentType: Headers.jsonContentType));
    return response.statusCode ?? 0;
  }

  Future<int> authorize(String user, String key) async {
    final response =
        await _dio.get('/users/auth', options: Options(headers: _auth(user, key)));
    return response.statusCode ?? 0;
  }

  Future<int> putProgress({
    required String user,
    required String key,
    required String document,
    required String progress,
    required double percentage,
    required String device,
    required String deviceId,
  }) async {
    final response = await _dio.put('/syncs/progress',
        data: {
          'document': document,
          'progress': progress,
          'percentage': percentage,
          'device': device,
          'device_id': deviceId,
        },
        options: Options(
            headers: _auth(user, key), contentType: Headers.jsonContentType));
    return response.statusCode ?? 0;
  }

  /// 没有记录时服务器返回 200 且不带 percentage。
  Future<Map<String, dynamic>?> getProgress({
    required String user,
    required String key,
    required String document,
  }) async {
    final response = await _dio.get('/syncs/progress/$document',
        options: Options(headers: _auth(user, key)));
    if (response.statusCode != 200) return null;
    final data = response.data;
    if (data is! Map) return null;
    return Map<String, dynamic>.from(data);
  }
}
