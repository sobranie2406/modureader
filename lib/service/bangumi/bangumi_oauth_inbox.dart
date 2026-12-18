import 'dart:async';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/service/bangumi/bangumi_api.dart';
import 'package:modu_reader/service/bangumi/bangumi_oauth.dart';

/// Handles the Bangumi OAuth callback that arrives through the app's custom
/// scheme (`modu://bangumi/callback`). The link reaches the app while it is
/// running or as a cold start, so the exchange does not depend on any open
/// page: the pending state lives in preferences and the tokens are stored as
/// soon as the callback is verified.
class BangumiOAuthCallbackInbox {
  /// Builds the OAuth client. Tests replace it with a mock server client.
  BangumiOAuth Function()? oauthFactory;

  /// Builds the API client used to read the signed-in profile.
  BangumiApi Function()? apiFactory;

  Future<void> Function(String message)? _handler;
  BangumiOAuthCallback? _pending;
  bool _running = false;
  String? _message;

  /// The last outcome, so a page that opens later can show it.
  String? get message => _message;

  /// Accepts a deep link. Unrelated links are ignored.
  void add(String raw) {
    final callback = parseBangumiOAuthCallback(raw);
    if (callback == null) return;
    _pending = callback;
    unawaited(processPending());
  }

  /// Registers an observer that is notified after every completed exchange.
  void attach(Future<void> Function(String message) handler) {
    _handler = handler;
    unawaited(processPending());
  }

  void detach() => _handler = null;

  Future<String> _exchange(BangumiOAuthCallback callback) async {
    final config = currentBangumiOAuthConfig();
    if (!config.configured ||
        config.redirectUri != BangumiOAuthConfig.callbackUri) {
      return 'The Bangumi OAuth application is not configured for deep links.';
    }
    await consumeBangumiOAuthState(callback.state);
    final oauth = oauthFactory?.call() ??
        BangumiOAuth(userAgent: await currentBangumiUserAgent());
    try {
      final tokens =
          await oauth.exchangeCode(config, callback.code, callback.state);
      final api = apiFactory?.call() ??
          BangumiApi(
            userAgent: await currentBangumiUserAgent(),
            endpoints: BangumiEndpoints.fromStored(
              apiBase: Prefs().bangumiApiBase,
              nextBase: Prefs().bangumiNextBase,
              coverBase: Prefs().bangumiCoverBase,
            ),
          );
      try {
        final me = await api.me(tokens.accessToken);
        await Prefs().saveBangumiOAuthTokens(
          accessToken: tokens.accessToken,
          refreshToken: tokens.refreshToken,
          expiresAt: tokens.expiresIn > 0
              ? DateTime.now().millisecondsSinceEpoch +
                  tokens.expiresIn * 1000 -
                  60000
              : 0,
          user: '${me['nickname']} (@${me['username']})',
        );
        return 'Signed in to Bangumi as ${me['nickname']} (@${me['username']}).';
      } finally {
        api.close();
      }
    } finally {
      oauth.close();
    }
  }

  /// The OS can send the same cold link through both the stream and initial link.
  Future<void> processPending() async {
    if (!Prefs.isReady || _running) return;
    _running = true;
    try {
      while (_pending != null) {
        final callback = _pending!;
        _pending = null;
        final expected = Prefs().bangumiOAuthPendingState;
        if (expected.isEmpty) continue;
        try {
          if (callback.state != expected) {
            await Prefs().saveBangumiOAuthPendingState('');
            _message =
                'The Bangumi authorization state did not match. Please retry the sign-in.';
          } else {
            _message = await _exchange(callback);
          }
        } catch (_) {
          _message =
              'Could not complete the Bangumi sign-in. Please retry the sign-in.';
        }
        await _handler?.call(_message!);
      }
    } finally {
      _running = false;
    }
  }
}

/// The single inbox that receives OAuth deep links from the platform.
final bangumiOAuthInbox = BangumiOAuthCallbackInbox();
