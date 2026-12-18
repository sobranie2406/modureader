import 'package:flutter/foundation.dart' show visibleForTesting;

import 'bangumi_oauth.dart';

/// Compile-time Bangumi OAuth application configuration.
///
/// The defaults are deliberately empty so a stock checkout never ships an
/// OAuth client. Provide the values for a private build with `--dart-define`:
///
///   --dart-define=BANGUMI_OAUTH_CLIENT_ID=...
///   --dart-define=BANGUMI_OAUTH_REDIRECT_URI=modu://bangumi/callback
///   --dart-define=BANGUMI_OAUTH_TOKEN_ENDPOINT=https://your-worker.workers.dev/oauth/token
///
/// The token endpoint is a small HTTPS proxy you deploy (for example a
/// Cloudflare Worker) that keeps the client secret server-side and exchanges
/// authorization codes / refresh tokens with bgm.tv. The app never contains
/// the client secret. When no token endpoint is configured the OAuth sign-in
/// UI is hidden and only the personal access token path is offered.
class BangumiOAuthBuiltin {
  static const String clientId =
      String.fromEnvironment('BANGUMI_OAUTH_CLIENT_ID');
  static const String redirectUri =
      String.fromEnvironment('BANGUMI_OAUTH_REDIRECT_URI');
  static const String tokenEndpoint =
      String.fromEnvironment('BANGUMI_OAUTH_TOKEN_ENDPOINT');

  /// Replaces the compile-time values in tests.
  @visibleForTesting
  static BangumiOAuthConfig? debugOverride;

  /// Returns the configuration only when a token-exchange proxy is configured;
  /// otherwise the OAuth UI is not built at all.
  static BangumiOAuthConfig? get resolved {
    final config = debugOverride ?? _fromEnvironment();
    if (config == null) return null;
    final usable = config.clientId.trim().isNotEmpty &&
        BangumiOAuthConfig.validRedirect(config.redirectUri) &&
        config.usesTokenProxy;
    return usable ? config : null;
  }

  static BangumiOAuthConfig? _fromEnvironment() {
    final id = clientId.trim();
    final endpoint = tokenEndpoint.trim();
    if (id.isEmpty || endpoint.isEmpty) return null;
    final redirect = redirectUri.trim().isEmpty
        ? BangumiOAuthConfig.defaultRedirectUri
        : redirectUri.trim();
    return BangumiOAuthConfig(
      clientId: id,
      redirectUri: redirect,
      tokenEndpoint: endpoint,
    );
  }

  static bool get configured => resolved != null;
}
