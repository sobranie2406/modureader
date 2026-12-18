import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/service/bangumi/bangumi_api.dart';
import 'package:modu_reader/service/bangumi/bangumi_oauth.dart';
import 'package:modu_reader/service/bangumi/bangumi_oauth_inbox.dart';
import 'package:modu_reader/service/bangumi/bangumi_secure_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SecureStorage extends Fake implements FlutterSecureStorage {
  final values = <String, String>{};
  bool unavailable = false;

  @override
  dynamic noSuchMethod(Invocation call) {
    final key = call.namedArguments[#key];
    if (call.memberName == #read) return Future<String?>.value(values[key]);
    if (unavailable) {
      return Future<void>.error(StateError('storage unavailable'));
    }
    if (call.memberName == #delete) {
      values.remove(key);
    } else if (call.memberName == #write) {
      values[key as String] = call.namedArguments[#value] as String;
    } else {
      return super.noSuchMethod(call);
    }
    return Future<void>.value();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('cold callbacks wait for preferences and are exchanged only once',
      () async {
    const link = 'modu://bangumi/callback?code=test-code&state=test-state';
    var exchanges = 0;
    final inbox = BangumiOAuthCallbackInbox();
    inbox.oauthFactory = () => BangumiOAuth(client: MockClient((request) async {
          exchanges++;
          expect(request.bodyFields['state'], 'test-state');
          expect(Prefs().bangumiOAuthPendingState, isEmpty);
          return http.Response(
              jsonEncode({'access_token': 'test-access-token-1234'}), 200);
        }));
    inbox.apiFactory = () => BangumiApi(
        userAgent: 'test',
        client: MockClient((_) async => http.Response(
            jsonEncode({'id': 1, 'username': 'reader', 'nickname': 'Reader'}),
            200)));
    final expires = DateTime.now().add(const Duration(minutes: 5));
    SharedPreferences.setMockInitialValues({
      'bangumiOAuthPendingState':
          '${expires.millisecondsSinceEpoch}:test-state',
      'bangumiOAuthClientId': 'client',
      'bangumiOAuthClientSecret': 'secret',
      'bangumiOAuthRedirect': BangumiOAuthConfig.callbackUri,
    });
    expect(Prefs.isReady, isFalse);
    inbox.add(link);
    await Prefs().initPrefs();
    await inbox.processPending();
    inbox.add(link);
    await inbox.processPending();
    expect(exchanges, 1);
    expect(Prefs().bangumiSignedIn, isTrue);
    expect(inbox.message, contains('Reader'));
  });

  test('expired or mismatched callbacks cannot consume an authorization',
      () async {
    SharedPreferences.setMockInitialValues(
        {'bangumiOAuthPendingState': '1:expired'});
    await Prefs().initPrefs();
    await expectLater(
        consumeBangumiOAuthState('expired'), throwsA(isA<BangumiException>()));
    await Prefs().saveBangumiOAuthPendingState('valid');
    await expectLater(
        consumeBangumiOAuthState('other'), throwsA(isA<BangumiException>()));
    expect(Prefs().bangumiOAuthPendingState, 'valid');
    await consumeBangumiOAuthState('valid');
    await expectLater(
        consumeBangumiOAuthState('valid'), throwsA(isA<BangumiException>()));
  });

  group('secure storage', () {
    late _SecureStorage storage;
    setUp(() async {
      final old = BangumiSecureStore.storage;
      final enabled = BangumiSecureStore.enabled;
      storage = _SecureStorage();
      BangumiSecureStore.storage = storage;
      BangumiSecureStore.enabled = true;
      addTearDown(() {
        BangumiSecureStore.storage = old;
        BangumiSecureStore.enabled = enabled;
      });
      SharedPreferences.setMockInitialValues({});
      await Prefs().initPrefs();
    });

    test('a failed token change neither reports success nor stores plaintext',
        () async {
      await Prefs().saveBangumiAccessToken('previous-account');
      storage.unavailable = true;
      await expectLater(
          Prefs().saveBangumiAccessToken('new-account'), throwsStateError);
      await expectLater(Prefs().saveBangumiAccessToken(null), throwsStateError);
      expect(Prefs().prefs.containsKey('bangumiAccessToken'), isFalse);
      expect(Prefs().bangumiAccessToken, 'previous-account');
      storage.unavailable = false;
      await Prefs().saveBangumiAccessToken(null);
      await Prefs().initPrefs();
      expect(Prefs().bangumiAccessToken, isEmpty);
    });

    test('logout fails visibly until both OAuth credentials can be cleared',
        () async {
      await Prefs().saveBangumiOAuthTokens(
          accessToken: 'access',
          refreshToken: 'refresh',
          expiresAt: 0,
          user: 'Reader');
      Future<void> logout() => Prefs().saveBangumiOAuthTokens(
          accessToken: '', refreshToken: '', expiresAt: 0, user: '');
      storage.unavailable = true;
      await expectLater(logout(), throwsStateError);
      expect(Prefs().bangumiSignedIn, isTrue);
      storage.unavailable = false;
      await logout();
      await Prefs().initPrefs();
      expect(Prefs().bangumiSignedIn, isFalse);
      expect(Prefs().bangumiOAuthRefreshToken, isEmpty);
      expect(storage.values, isEmpty);
    });
  });
}
