import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/service/bangumi/bangumi_api.dart';
import 'package:modu_reader/service/bangumi/bangumi_oauth.dart';
import 'package:modu_reader/service/bangumi/bangumi_oauth_inbox.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A fake API that only answers the profile request.
class FakeProfileApi extends BangumiApi {
  FakeProfileApi() : super(userAgent: 'test');
  @override
  Future<Map<String, dynamic>> me(String accessToken) async =>
      {'id': 42, 'username': 'reader', 'nickname': 'Reader'};

  @override
  void close() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
  });

  test('a deep link with the matching state signs the user in', () async {
    const state = 'pending-state-value';
    await Prefs().saveBangumiOAuthPendingState(state);
    final exchanges = <Map<String, String>>[];
    final inbox = BangumiOAuthCallbackInbox();
    inbox.oauthFactory = () => BangumiOAuth(
        client: MockClient((request) async {
      exchanges.add(request.bodyFields);
      return http.Response.bytes(
          utf8.encode(jsonEncode({
            'access_token': 'inbox-access-token-123456',
            'refresh_token': 'inbox-refresh-token-123456',
            'expires_in': 604800,
            'user_id': 42,
          })),
          200);
    }));
    inbox.apiFactory = FakeProfileApi.new;
    await Prefs().saveBangumiOAuthConfig(
        clientId: 'client-id',
        clientSecret: 'client-secret-value',
        redirect: BangumiOAuthConfig.callbackUri);
    final messages = <String>[];
    inbox.attach((message) async => messages.add(message));
    inbox.add('modu://bangumi/callback?code=the-code&state=$state');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(exchanges, hasLength(1));
    expect(exchanges.single['grant_type'], 'authorization_code');
    expect(exchanges.single['code'], 'the-code');
    expect(exchanges.single['state'], state);
    expect(Prefs().bangumiOAuthAccessToken, 'inbox-access-token-123456');
    expect(Prefs().bangumiOAuthPendingState, isEmpty);
    expect(messages.single, contains('Reader'));
    expect(messages.single, isNot(contains('inbox-access-token')));
  });

  test('a deep link with the wrong state is rejected', () async {
    await Prefs().saveBangumiOAuthPendingState('pending-state-value');
    var exchanges = 0;
    final inbox = BangumiOAuthCallbackInbox();
    inbox.oauthFactory = () => BangumiOAuth(
        client: MockClient((_) async {
      exchanges++;
      return http.Response('{}', 200);
    }));
    inbox.apiFactory = FakeProfileApi.new;
    await Prefs().saveBangumiOAuthConfig(
        clientId: 'client-id',
        clientSecret: 'client-secret-value',
        redirect: BangumiOAuthConfig.callbackUri);
    final messages = <String>[];
    inbox.attach((message) async => messages.add(message));
    inbox.add('modu://bangumi/callback?code=the-code&state=other-state');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(exchanges, 0);
    expect(Prefs().bangumiOAuthAccessToken, isEmpty);
    expect(Prefs().bangumiOAuthPendingState, isEmpty);
    expect(messages.single, contains('did not match'));
  });

  test('unrelated links never reach the OAuth inbox', () {
    final inbox = BangumiOAuthCallbackInbox();
    inbox.add('modu://read?title=Book&cfi=epubcfi(x)');
    inbox.add('https://example.com/anything');
    inbox.add('');
    expect(inbox.message, isNull);
    expect(Prefs().bangumiOAuthAccessToken, isEmpty);
  });
}
