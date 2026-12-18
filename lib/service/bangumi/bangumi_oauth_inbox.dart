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
  String? _pending;
  bool _running = false;
  String? _message;

  /// The last outcome, so a page that opens later can show it.
  String? get message => _message;

  /// Accepts a deep link. Unrelated links are ignored.
  void add(String raw) {
    if (parseBangumiOAuthCallback(raw) == null) return;
    _pending = raw;
    unawaited(_drain());
  }

  /// Registers an observer that is notified after every completed exchange.
  void attach(Future<void> Function(String message) handler) {
    _handler = handler;
    unawaited(_drain());
  }

  void detach() => _handler = null;

  /// Exchanges a stored callback link for tokens. Returns true when the
  /// account is now signed in.
  Future<bool> completePending() async {
    final raw = _pending;
    if (raw == null) return false;
    final callback = parseBangumiOAuthCallback(raw);
    if (callback == null) {
      _pending = null;
      return false;
    }
    final expected = Prefs().bangumiOAuthPendingState;
    if (expected.isEmpty || callback.state != expected) {
      _pending = null;
      await Prefs().saveBangumiOAuthPendingState('');
      _message =
          'The Bangumi authorization state did not match. Please retry the sign-in.';
      return false;
    }
    final config = currentBangumiOAuthConfig();
    if (!config.configured) {
      _pending = null;
      await Prefs().saveBangumiOAuthPendingState('');
      _message =
          'The Bangumi OAuth application is not configured. Check the settings.';
      return false;
    }
    final oauth = oauthFactory?.call() ??
        BangumiOAuth(userAgent: await currentBangumiUserAgent());
    try {
      final tokens = await oauth.exchangeCode(config, callback.code, callback.state);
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
        _message =
            'Signed in to Bangumi as ${me['nickname']} (@${me['username']}).';
      } finally {
        api.close();
      }
      _pending = null;
      await Prefs().saveBangumiOAuthPendingState('');
      return true;
    } on BangumiException {
      _pending = null;
      await Prefs().saveBangumiOAuthPendingState('');
      _message =
          'Could not complete the Bangumi sign-in. Please retry the sign-in.';
      return false;
    } finally {
      oauth.close();
    }
  }

  Future<void> _drain() async {
    if (_running) return;
    _running = true;
    try {
      while (_pending != null) {
        final raw = _pending!;
        _pending = null;
        _pending = raw;
        await completePending();
        final handler = _handler;
        if (handler != null && _message != null) {
          await handler(_message!);
        }
        if (identical(_pending, raw)) _pending = null;
      }
    } finally {
      _running = false;
    }
  }
}

/// The single inbox that receives OAuth deep links from the platform.
final bangumiOAuthInbox = BangumiOAuthCallbackInbox();
