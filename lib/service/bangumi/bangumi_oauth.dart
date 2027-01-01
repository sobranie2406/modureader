import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:modu_reader/service/network/http_log.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';

import 'bangumi_api.dart';
import 'bangumi_oauth_builtin.dart';

/// Device-local OAuth application settings for Bangumi. Bangumi requires each
/// client to register its own application (https://bgm.tv/dev/app/create) and
/// hand out a client id/secret with a fixed callback URL; the app never ships
/// a shared secret. Empty client id means OAuth is not configured and only the
/// personal-access-token path is offered.
class BangumiOAuthConfig {
  const BangumiOAuthConfig({
    this.clientId = '',
    this.clientSecret = '',
    this.redirectUri = defaultRedirectUri,
    this.tokenEndpoint = '',
  });

  static const defaultRedirectUri = 'http://localhost:17321/callback';

  /// Custom scheme used for the mobile/deep-link callback. The app owns this
  /// scheme, so only this exact host is accepted; arbitrary schemes are not.
  static const callbackScheme = 'modu';
  static const callbackHost = 'bangumi';
  static const callbackPath = '/callback';
  static const callbackUri = '$callbackScheme://$callbackHost$callbackPath';

  final String clientId, clientSecret, redirectUri;

  /// Optional HTTPS endpoint of a token-exchange proxy (for example a
  /// Cloudflare Worker) that holds the client secret. When set, the app posts
  /// the grant to this endpoint instead of calling bgm.tv directly, and no
  /// client secret is needed in the app.
  final String tokenEndpoint;

  bool get usesTokenProxy => validTokenEndpoint(tokenEndpoint);

  bool get configured =>
      clientId.trim().isNotEmpty &&
      validRedirect(redirectUri) &&
      (clientSecret.trim().isNotEmpty || usesTokenProxy);

  static bool validTokenEndpoint(String raw) {
    final uri = Uri.tryParse(raw.trim());
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment;
  }

  /// Loopback HTTP callbacks, https callbacks and the app's own custom-scheme
  /// callback are accepted; every other scheme or host is rejected.
  static bool validRedirect(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        uri.hasQuery) {
      return false;
    }
    if (uri.scheme == 'http') {
      return uri.host == 'localhost' ||
          uri.host == '127.0.0.1' ||
          uri.host == '::1';
    }
    if (uri.scheme == 'https') return true;
    return uri.scheme == callbackScheme &&
        uri.host == callbackHost &&
        !uri.hasPort &&
        uri.path == callbackPath;
  }

  bool get loopback {
    final uri = Uri.parse(redirectUri.trim());
    return uri.scheme == 'http' &&
        (uri.host == 'localhost' ||
            uri.host == '127.0.0.1' ||
            uri.host == '::1');
  }
}

/// Tokens returned by https://bgm.tv/oauth/access_token. Whitelisted so no
/// unexpected server fields leak into memory or logs.
class BangumiOAuthTokens {
  const BangumiOAuthTokens({
    required this.accessToken,
    this.refreshToken = '',
    this.expiresIn = 0,
    this.userId = 0,
  });

  final String accessToken, refreshToken;
  final int expiresIn, userId;

  static BangumiOAuthTokens fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) {
      throw const BangumiException('invalidResponse');
    }
    final access = raw['access_token'];
    final refresh = raw['refresh_token'];
    final expires = raw['expires_in'];
    final userId = raw['user_id'];
    if (access is! String || !bangumiTokenValid(access.trim())) {
      throw const BangumiException('invalidResponse');
    }
    return BangumiOAuthTokens(
      accessToken: access.trim(),
      refreshToken: refresh is String && bangumiTokenValid(refresh.trim())
          ? refresh.trim()
          : '',
      expiresIn: expires is num && expires.isFinite && expires > 0
          ? expires.toInt()
          : 0,
      userId:
          userId is num && userId.isFinite && userId > 0 ? userId.toInt() : 0,
    );
  }

  @override
  String toString() => 'BangumiOAuthTokens(userId: $userId)';
}

Uri bangumiAuthorizeUri(BangumiOAuthConfig config, String state,
    {String base = bangumiOAuthBase}) {
  final redirect = Uri.parse(config.redirectUri.trim());
  return Uri.parse('$base/oauth/authorize').replace(
    queryParameters: {
      'client_id': config.clientId.trim(),
      'response_type': 'code',
      'redirect_uri': redirect.toString(),
      'state': state,
    },
  );
}

String bangumiOAuthState() {
  final random = Random.secure();
  final bytes = List<int>.generate(24, (_) => random.nextInt(256));
  return base64UrlEncode(bytes).replaceAll('=', '');
}

/// Minimal OAuth client for Bangumi. Talks to https://bgm.tv/oauth only and
/// never attaches tokens to any other host.
class BangumiOAuth {
  BangumiOAuth(
      {http.Client? client,
      this.userAgent = 'ModuReader',
      this.base = bangumiOAuthBase,
      this.tokenEndpointOverride})
      : _client = loggedHttpClient('bangumi_oauth', inner: client);

  final http.Client _client;
  final String userAgent;

  /// Test-only override for the token-exchange proxy endpoint.
  final String? tokenEndpointOverride;

  /// The OAuth host. Only https://bgm.tv is used in the app; the parameter
  /// exists so the end-to-end test can point at a local mock server.
  final String base;
  void close() => _client.close();

  Future<Map<String, dynamic>> _postForm(
      String path, Map<String, String> form) async {
    try {
      final request = http.Request('POST', Uri.parse('$base$path'))
        ..followRedirects = false
        ..headers.addAll({
          'Accept': 'application/json',
          'Content-Type': 'application/x-www-form-urlencoded',
          'User-Agent': userAgent,
        })
        ..bodyFields = form;
      final response =
          await _client.send(request).timeout(const Duration(seconds: 20));
      final status = response.statusCode;
      final bytes = await response.stream.toBytes();
      if (bytes.length > 64 * 1024) {
        throw const BangumiException('tooLarge');
      }
      if (status == 400 || status == 401 || status == 403) {
        // The token endpoint reports invalid_client / invalid_grant with 400.
        throw const BangumiException('oauthRejected');
      }
      if (status == 429) throw const BangumiException('rateLimited');
      if (status != 200) throw const BangumiException('network');
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map<String, dynamic>) {
        throw const BangumiException('invalidResponse');
      }
      return decoded;
    } on BangumiException {
      rethrow;
    } on TimeoutException {
      throw const BangumiException('network');
    } on Exception {
      throw const BangumiException('network');
    }
  }

  /// Posts a JSON grant to the token-exchange proxy. The proxy adds the
  /// client id/secret server-side, so the app never learns the secret.
  Future<Map<String, dynamic>> _postJsonProxy(
      String url, Map<String, Object?> body) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || uri.scheme != 'https') {
      throw const BangumiException('oauthFailed');
    }
    try {
      final request = http.Request('POST', uri)
        ..followRedirects = false
        ..headers.addAll({
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'User-Agent': userAgent,
        })
        ..bodyBytes = utf8.encode(jsonEncode(body));
      final response =
          await _client.send(request).timeout(const Duration(seconds: 20));
      final status = response.statusCode;
      final bytes = await response.stream.toBytes();
      if (bytes.length > 64 * 1024) {
        throw const BangumiException('tooLarge');
      }
      if (status == 400 || status == 401 || status == 403) {
        throw const BangumiException('oauthRejected');
      }
      if (status == 429) throw const BangumiException('rateLimited');
      if (status != 200) throw const BangumiException('network');
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map<String, dynamic>) {
        throw const BangumiException('invalidResponse');
      }
      return decoded;
    } on BangumiException {
      rethrow;
    } on TimeoutException {
      throw const BangumiException('network');
    } on Exception {
      throw const BangumiException('network');
    }
  }

  /// Exchanges the one-time authorization code for tokens.
  Future<BangumiOAuthTokens> exchangeCode(
      BangumiOAuthConfig config, String code, String state) async {
    final value = code.trim();
    if (value.isEmpty || value.length > 512 || config.clientId.trim().isEmpty) {
      throw const BangumiException('invalidQuery');
    }
    if (config.usesTokenProxy) {
      final endpoint = tokenEndpointOverride ?? config.tokenEndpoint.trim();
      final data = await _postJsonProxy(endpoint, {
        'grant_type': 'authorization_code',
        'client_id': config.clientId.trim(),
        'code': value,
        'redirect_uri': Uri.parse(config.redirectUri.trim()).toString(),
        if (state.isNotEmpty) 'state': state,
      });
      return BangumiOAuthTokens.fromJson(data);
    }
    final data = await _postForm('/oauth/access_token', {
      'grant_type': 'authorization_code',
      'client_id': config.clientId.trim(),
      'client_secret': config.clientSecret.trim(),
      'code': value,
      'redirect_uri': Uri.parse(config.redirectUri.trim()).toString(),
      if (state.isNotEmpty) 'state': state,
    });
    return BangumiOAuthTokens.fromJson(data);
  }

  /// Refreshes an expired access token; returns new tokens with refresh token.
  Future<BangumiOAuthTokens> refresh(
      BangumiOAuthConfig config, String refreshToken) async {
    final value = refreshToken.trim();
    if (value.isEmpty || config.clientId.trim().isEmpty) {
      throw const BangumiException('invalidQuery');
    }
    if (config.usesTokenProxy) {
      final endpoint = tokenEndpointOverride ?? config.tokenEndpoint.trim();
      final data = await _postJsonProxy(endpoint, {
        'grant_type': 'refresh_token',
        'client_id': config.clientId.trim(),
        'refresh_token': value,
        'redirect_uri': Uri.parse(config.redirectUri.trim()).toString(),
      });
      return BangumiOAuthTokens.fromJson(data);
    }
    final data = await _postForm('/oauth/access_token', {
      'grant_type': 'refresh_token',
      'client_id': config.clientId.trim(),
      'client_secret': config.clientSecret.trim(),
      'refresh_token': value,
      'redirect_uri': Uri.parse(config.redirectUri.trim()).toString(),
    });
    return BangumiOAuthTokens.fromJson(data);
  }
}

/// One-shot loopback HTTP listener that receives Bangumi's redirect with the
/// authorization code. Binds to loopback only, verifies `state`, answers once
/// and shuts down. Only used when the registered redirect URI is loopback.
class BangumiOAuthCallbackServer {
  BangumiOAuthCallbackServer(this.redirectUri);
  final String redirectUri;
  HttpServer? _server;

  int get port => _server?.port ?? 0;

  Future<void> start() async {
    final uri = Uri.parse(redirectUri.trim());
    final host = uri.host == 'localhost' ? '127.0.0.1' : uri.host;
    _server = await HttpServer.bind(host, uri.hasPort ? uri.port : 80);
  }

  /// Waits for the callback and returns the code; rejects state mismatch.
  Future<String> waitForCode(String expectedState,
      {Duration timeout = const Duration(minutes: 5)}) async {
    final server = _server;
    if (server == null) throw const BangumiException('oauthFailed');
    final expectedPath = Uri.parse(redirectUri.trim()).path;
    final completer = Completer<String>();
    late final StreamSubscription<HttpRequest> subscription;
    subscription = server.listen((request) async {
      try {
        if (request.method != 'GET' || request.uri.path != expectedPath) {
          request.response
            ..statusCode = HttpStatus.notFound
            ..headers.contentType = ContentType.html
            ..write('<!doctype html><meta charset="utf-8"><p>Not found.</p>');
          await request.response.close();
          return;
        }
        final code = request.uri.queryParameters['code'] ?? '';
        final state = request.uri.queryParameters['state'] ?? '';
        final error = request.uri.queryParameters['error'] ?? '';
        final ok = error.isEmpty && code.isNotEmpty && state == expectedState;
        request.response
          ..statusCode = ok ? HttpStatus.ok : HttpStatus.badRequest
          ..headers.contentType = ContentType.html
          ..write(ok
              ? '<!doctype html><meta charset="utf-8"><title>Modu</title><p>Bangumi 授权完成，请返回默读。</p>'
              : '<!doctype html><meta charset="utf-8"><p>授权未完成，请返回默读重试。</p>');
        await request.response.close();
        if (ok) {
          if (!completer.isCompleted) completer.complete(code);
        } else if (!completer.isCompleted) {
          completer.completeError(const BangumiException('oauthDenied'));
        }
      } catch (_) {
        if (!completer.isCompleted) {
          completer.completeError(const BangumiException('oauthFailed'));
        }
      }
    });
    try {
      return await completer.future.timeout(timeout, onTimeout: () {
        throw const BangumiException('oauthTimeout');
      });
    } finally {
      await subscription.cancel();
    }
  }

  Future<void> close() async {
    await _server?.close(force: true);
    _server = null;
  }
}

/// Result of a deep-link callback: the authorization code and the state that
/// came back with it. The state is compared with the pending value the app
/// stored when it opened the authorization page.
class BangumiOAuthCallback {
  const BangumiOAuthCallback({required this.code, required this.state});
  final String code, state;
}

/// A pasted callback must match the registered redirect just like a deep link.
BangumiOAuthCallback? parseBangumiOAuthCallback(String raw,
    {String redirectUri = BangumiOAuthConfig.callbackUri}) {
  if (raw.isEmpty ||
      raw.length > 4096 ||
      !BangumiOAuthConfig.validRedirect(redirectUri)) {
    return null;
  }
  final uri = Uri.tryParse(raw.trim());
  final expected = Uri.parse(redirectUri.trim());
  if (uri == null ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment ||
      uri.scheme != expected.scheme ||
      uri.authority != expected.authority ||
      uri.path != expected.path) {
    return null;
  }
  final Map<String, List<String>> query;
  try {
    query = uri.queryParametersAll;
  } on FormatException {
    return null;
  }
  if (query.containsKey('error') ||
      query['code']?.length != 1 ||
      query['state']?.length != 1) {
    return null;
  }
  final code = query['code']!.single;
  final state = query['state']!.single;
  if (code.isEmpty ||
      code.length > 512 ||
      RegExp(r'\s').hasMatch(code) ||
      state.isEmpty) {
    return null;
  }
  return BangumiOAuthCallback(code: code, state: state);
}

/// Consume before any network I/O so two callback paths cannot reuse a login.
Future<void> consumeBangumiOAuthState(String state) async {
  if (state.isEmpty || state != Prefs().bangumiOAuthPendingState) {
    throw const BangumiException('oauthDenied');
  }
  await Prefs().saveBangumiOAuthPendingState('');
}

/// The OAuth application configuration: the compile-time built-in values when
/// the build provided them, otherwise the legacy device-local preferences.
BangumiOAuthConfig currentBangumiOAuthConfig() {
  final builtin = BangumiOAuthBuiltin.resolved;
  if (builtin != null) return builtin;
  return BangumiOAuthConfig(
    clientId: Prefs().bangumiOAuthClientId,
    clientSecret: Prefs().bangumiOAuthClientSecret,
    redirectUri: Prefs().bangumiOAuthRedirect.isEmpty
        ? BangumiOAuthConfig.defaultRedirectUri
        : Prefs().bangumiOAuthRedirect,
  );
}

/// Returns the token to use for personal Bangumi requests. When an OAuth
/// session exists it is refreshed shortly before expiry (using the stored
/// refresh token and application credentials); otherwise the PAT is used.
Future<String> bangumiWriteToken() async {
  final prefs = Prefs();
  final access = prefs.bangumiOAuthAccessToken;
  if (access.isEmpty) return prefs.bangumiAccessToken;
  final expiresAt = prefs.bangumiOAuthExpiresAt;
  if (expiresAt == 0 ||
      expiresAt > DateTime.now().millisecondsSinceEpoch + 60000) {
    return access;
  }
  final refresh = prefs.bangumiOAuthRefreshToken;
  final config = currentBangumiOAuthConfig();
  if (refresh.isEmpty || !config.configured) return access;
  final oauth = BangumiOAuth(userAgent: await currentBangumiUserAgent());
  try {
    final tokens = await oauth.refresh(config, refresh);
    if (prefs.bangumiOAuthAccessToken != access ||
        prefs.bangumiOAuthRefreshToken != refresh) {
      return '';
    }
    await prefs.saveBangumiOAuthTokens(
      accessToken: tokens.accessToken,
      refreshToken: tokens.refreshToken.isEmpty ? refresh : tokens.refreshToken,
      expiresAt: DateTime.now().millisecondsSinceEpoch +
          tokens.expiresIn * 1000 -
          60000,
      user: prefs.bangumiOAuthUser,
    );
    return tokens.accessToken;
  } on StateError {
    return '';
  } on BangumiException {
    // Refresh failed (expired/revoked): keep the old token so the API call
    // surfaces `unauthorized` and the UI asks the user to sign in again.
    return access;
  } finally {
    oauth.close();
  }
}
