import 'package:dio/dio.dart';
import 'package:http/http.dart' as http;
import 'package:modu_reader/utils/log/common.dart';

const String _dioWatchKey = 'modu_http_log_watch';

/// Keeps only scheme, host, port and path so query tokens, fragments and
/// credentials never reach the log file.
String logSafeUrl(Uri uri) {
  final port = uri.hasPort ? ':${uri.port}' : '';
  return '${uri.scheme}://${uri.host}$port${uri.path}';
}

/// Creates an HTTP client that logs method, host/path, status and elapsed
/// time for every request.
http.Client loggedHttpClient(String scope, {http.Client? inner}) =>
    _LoggedHttpClient(scope, inner ?? http.Client());

class _LoggedHttpClient extends http.BaseClient {
  _LoggedHttpClient(this.scope, this._inner);
  final String scope;
  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final watch = Stopwatch()..start();
    final target = 'HTTP $scope ${request.method} ${logSafeUrl(request.url)}';
    try {
      final response = await _inner.send(request);
      final elapsed = watch.elapsedMilliseconds;
      if (response.statusCode >= 400) {
        AnxLog.warning('$target -> ${response.statusCode} ($elapsed ms)');
      } else {
        AnxLog.info('$target -> ${response.statusCode} ($elapsed ms)');
      }
      return response;
    } catch (error) {
      AnxLog.warning(
          '$target failed (${watch.elapsedMilliseconds} ms): ${error.runtimeType}');
      rethrow;
    }
  }

  @override
  void close() => _inner.close();
}

/// Creates a Dio client with request/response/failure logging attached.
Dio loggedDio(String scope, [BaseOptions? options]) {
  final dio = Dio(options);
  attachHttpLogging(dio, scope);
  return dio;
}

/// Attaches request/response/failure logging to a Dio instance.
void attachHttpLogging(Dio dio, String scope) {
  if (dio.interceptors
      .whereType<_DioLogInterceptor>()
      .any((interceptor) => interceptor.scope == scope)) {
    return;
  }
  dio.interceptors.add(_DioLogInterceptor(scope));
}

class _DioLogInterceptor extends Interceptor {
  _DioLogInterceptor(this.scope);
  final String scope;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.extra[_dioWatchKey] = Stopwatch()..start();
    handler.next(options);
  }

  @override
  void onResponse(
      Response<dynamic> response, ResponseInterceptorHandler handler) {
    final options = response.requestOptions;
    final watch = options.extra[_dioWatchKey];
    final elapsed = watch is Stopwatch ? watch.elapsedMilliseconds : -1;
    final line =
        'HTTP $scope ${options.method} ${logSafeUrl(options.uri)} -> ${response.statusCode} ($elapsed ms)';
    if (response.statusCode != null && response.statusCode! >= 400) {
      AnxLog.warning(line);
    } else {
      AnxLog.info(line);
    }
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final options = err.requestOptions;
    final watch = options.extra[_dioWatchKey];
    final elapsed = watch is Stopwatch ? watch.elapsedMilliseconds : -1;
    final status = err.response?.statusCode;
    AnxLog.warning(
        'HTTP $scope ${options.method} ${logSafeUrl(options.uri)} failed'
        '${status == null ? '' : ' -> $status'} ($elapsed ms): ${err.type.name}');
    handler.next(err);
  }
}
