import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:modu_reader/service/update/app_update.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class Adapter implements HttpClientAdapter {
  Adapter(this.handler);
  final FutureOr<ResponseBody> Function(RequestOptions) handler;
  final requests = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

final payload = utf8.encode('synthetic installer bytes — not executable');
UpdateAsset get asset => UpdateAsset(
    'Modu-1.0.9-android-arm64.apk',
    '$moduReleasePage/download/v1.0.9/Modu-1.0.9-android-arm64.apk',
    payload.length,
    sha256.convert(payload).toString());

UpdateAsset linuxAsset(String suffix) {
  final name = 'Modu-1.0.9-linux-x64$suffix';
  return UpdateAsset(name, '$moduReleasePage/download/v1.0.9/$name',
      payload.length, sha256.convert(payload).toString());
}

Map<String, dynamic> releaseJson([List<UpdateAsset>? assets]) => {
      'tag_name': 'v1.0.9',
      'draft': false,
      'prerelease': false,
      'body': 'Release notes',
      'assets': [
        for (final releaseAsset in assets ?? [asset])
          <String, dynamic>{
            'name': releaseAsset.name,
            'browser_download_url': releaseAsset.url,
            'state': 'uploaded',
            'size': releaseAsset.size,
            'digest': 'sha256:${releaseAsset.digest}',
          }
      ],
    };
Map<String, dynamic> mirrorJson([List<UpdateAsset>? assets]) =>
    {...releaseJson(assets), 'modu_update_schema': 1};
UpdateRelease parse(Map<String, dynamic> json) =>
    UpdateRelease.parse(json, platform: 'android', abi: 'android_arm64');

class ControlledTransport extends UpdateTransport {
  Future<UpdateRelease> Function()? response;
  int checks = 0, downloads = 0;
  UpdateSource? checkedSource, downloadedSource;
  bool? downloadAllowsFallback;
  @override
  Future<UpdateRelease> latest(String platform, String abi,
      {UpdateSource source = UpdateSource.github, bool appImage = false}) async {
    checkedSource = source;
    checks++;
    return response != null
        ? await response!()
        : UpdateRelease.parse(releaseJson(),
            platform: platform,
            abi: 'android_arm64',
            fromMirror: source == UpdateSource.gitee);
  }

  @override
  Future<File> download(UpdateAsset a, Directory d, CancelToken c,
      void Function(int, int) progress,
      {UpdateSource source = UpdateSource.github,
      bool allowFallback = true}) async {
    downloadedSource = source;
    downloadAllowsFallback = allowFallback;
    downloads++;
    await d.create(recursive: true);
    return File('${d.path}/${a.name}').writeAsBytes(payload);
  }
}

void main() {
  test('semantic version ordering, prerelease upgrade, no build-only downgrade',
      () {
    expect(isNewerRelease('1.0.10', '1.0.9+10026'), isTrue);
    expect(isNewerRelease('1.0.9', '1.0.9-beta.1+10026'), isTrue);
    expect(isNewerRelease('1.0.9', '1.0.9+10026'), isFalse);
    expect(isNewerRelease('1.0.9', '1.1.0'), isFalse);
    expect(() => isNewerRelease('v1.0.9', '1.0.8'), throwsFormatException);
    expect(
        () => isNewerRelease('1.0.9', 'not-a-version'), throwsFormatException);
  });

  test('release assets match process ABI; unsupported ABIs are refused', () {
    for (final platform in ['android', 'windows', 'macos', 'linux']) {
      for (final arch in ['arm64', 'x64']) {
        expect(updateAssetName('1.0.9', platform, '${platform}_$arch'),
            startsWith('Modu-1.0.9-$platform-$arch'));
      }
    }
    expect(updateAssetName('1.0.9', 'ios', 'ios_arm64'),
        'Modu-1.0.9-ios-arm64.ipa');
    expect(updateAssetName('1.0.9', 'ios', 'ios_x64'), isNull);
    expect(updateAssetName('1.0.9', 'android', 'android_arm'),
        'Modu-1.0.9-android-armeabi-v7a.apk');
    final arm64 = releaseJson()['assets'][0] as Map<String, dynamic>;
    final armv7 = {
      ...arm64,
      'name': 'Modu-1.0.9-android-armeabi-v7a.apk',
      'browser_download_url': (arm64['browser_download_url'] as String)
          .replaceFirst('android-arm64', 'android-armeabi-v7a'),
    };
    final both = {
      ...releaseJson(),
      'assets': [arm64, armv7]
    };
    expect(
        UpdateRelease.parse(both, platform: 'android', abi: 'android_arm')
            .asset
            ?.name,
        armv7['name']);
    expect(
        UpdateRelease.parse(both, platform: 'android', abi: 'android_arm64')
            .asset
            ?.name,
        arm64['name']);
    expect(updateAssetName('1.0.9', 'linux', 'linux_riscv64'), isNull);
  });

  test('Android ARM64 accepts the full ABI filename across update sources', () {
    final fullAbiName = asset.name.replaceFirst('arm64.apk', 'arm64-v8a.apk');
    final fullAbi = UpdateAsset(
      fullAbiName,
      asset.url.replaceFirst(asset.name, fullAbiName),
      asset.size,
      asset.digest,
    );
    final onlyFullAbi = releaseJson([fullAbi]);
    expect(parse(onlyFullAbi).asset?.name, fullAbiName);
    expect(
        UpdateRelease.parse(onlyFullAbi,
                platform: 'android', abi: 'android_arm64', fromMirror: true)
            .asset
            ?.mirrorUrl,
        '$moduMirrorReleasePage/download/v1.0.9/$fullAbiName');
    expect(parse(releaseJson([asset, fullAbi])).asset?.name, asset.name);
    expect(parse(releaseJson([fullAbi, fullAbi])).asset, isNull);
    expect(
        UpdateRelease.parse(onlyFullAbi,
                platform: 'android', abi: 'android_arm')
            .asset,
        isNull);
  });

  test('Linux update matches the running package format and ABI', () {
    final deb = linuxAsset('.deb');
    final image = linuxAsset('.AppImage');
    final json = releaseJson([deb, image]);
    expect(
        UpdateRelease.parse(json, platform: 'linux', abi: 'linux_x64')
            .asset
            ?.name,
        deb.name);
    expect(
        UpdateRelease.parse(json,
                platform: 'linux', abi: 'linux_x64', appImage: true)
            .asset
            ?.name,
        image.name);
    expect(
        updateAssetName('1.0.9', 'linux', 'linux_arm64', appImage: true),
        isNull);
  });

  test(
      'release parser accepts only stable releases and verified matching assets',
      () {
    expect(parse(releaseJson()).asset?.digest, asset.digest);
    for (final mutation in [
      {'draft': true},
      {'prerelease': true},
      {'tag_name': 'v1.0.9-beta.1'},
      {'tag_name': '../../evil'},
    ]) {
      expect(
          () => parse({...releaseJson(), ...mutation}), throwsFormatException);
    }
    for (final mutation in [
      {'digest': null},
      {'digest': 'sha1:abc'},
      {'size': 0},
      {'state': 'uploading'},
      {'browser_download_url': 'https://example.com/installer.apk'},
      {'browser_download_url': '${asset.url}?replacement=true'},
    ]) {
      final json = releaseJson();
      (json['assets'] as List).first.addAll(mutation);
      expect(parse(json).asset, isNull);
    }
    final duplicate = releaseJson();
    (duplicate['assets'] as List).add((duplicate['assets'] as List).first);
    expect(parse(duplicate).asset, isNull);
  });

  test('redirect allowlist rejects HTTP, credentials and unrelated origins',
      () {
    for (final url in [
      'http://github.com/a',
      'https://github.com.evil.test/a',
      'https://user:secret@github.com/a',
      'https://127.0.0.1/a',
      'https://github.com:444/a'
    ]) {
      expect(UpdateTransport.trustedUrl(Uri.parse(url)), isFalse);
    }
    expect(
        UpdateTransport.trustedUrl(
            Uri.parse('https://release-assets.githubusercontent.com/a')),
        isTrue);
  });

  late Directory directory;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('modu-update-test-');
  });
  tearDown(() async {
    await directory.delete(recursive: true);
  });

  UpdateTransport transport(Adapter adapter) =>
      UpdateTransport(dio: Dio()..httpClientAdapter = adapter);

  test('explicit Gitee checks skip GitHub, including on mirror failure',
      () async {
    final adapter =
        Adapter((_) => ResponseBody.fromString(jsonEncode(mirrorJson()), 200));
    final r = await transport(adapter)
        .latest('android', 'android_arm64', source: UpdateSource.gitee);
    expect(r.fromMirror, isTrue);
    expect(adapter.requests.map((r) => r.uri.toString()), [moduMirrorManifest]);
    final failed = Adapter((_) => ResponseBody.fromString('Unavailable', 503));
    await expectLater(
        transport(failed)
            .latest('android', 'android_arm64', source: UpdateSource.gitee),
        throwsA(isA<DioException>()));
    expect(failed.requests.map((r) => r.uri.toString()), [moduMirrorManifest]);
  });

  test('older Gitee manifests support DEB and fall back to the release page '
      'for AppImage', () async {
    final deb = linuxAsset('.deb');
    final adapter = Adapter(
        (_) => ResponseBody.fromString(jsonEncode(mirrorJson([deb])), 200));
    final t = transport(adapter);
    final image = await t.latest('linux', 'linux_x64',
        source: UpdateSource.gitee, appImage: true);
    expect(image.asset, isNull);
    expect(image.url, '$moduMirrorReleasePage/tag/v1.0.9');
    final package =
        await t.latest('linux', 'linux_x64', source: UpdateSource.gitee);
    expect(package.asset?.name, deb.name);
  });

  test('AppImage downloads from the selected source and verifies before '
      'manual replacement', () async {
    final image = linuxAsset('.AppImage');
    final mirrorUrl = '$moduMirrorReleasePage/download/v1.0.9/${image.name}';
    final adapter = Adapter((o) {
      if (o.uri.toString() == moduMirrorManifest) {
        return ResponseBody.fromString(
            jsonEncode(mirrorJson([linuxAsset('.deb'), image])), 200);
      }
      expect(o.uri.toString(), mirrorUrl);
      return ResponseBody.fromBytes(payload, 200);
    });
    final t = transport(adapter);
    final c = AppUpdateController(
        transport: t,
        platform: 'linux',
        abi: 'linux_x64',
        appImage: true,
        installedVersion: () async => '1.0.8',
        directory: () async => directory);
    addTearDown(c.dispose);
    c.selectSource(UpdateSource.gitee);
    await c.check();
    expect(c.release?.asset?.name, image.name);
    await c.download();
    expect(c.phase, UpdatePhase.ready);
    expect(await t.verify(c.downloaded!, image), isTrue);
    await c.install((_) async => fail('AppImage was sent to an installer'));
    expect(c.phase, UpdatePhase.ready);
    expect(adapter.requests.map((r) => r.uri.toString()),
        [moduMirrorManifest, mirrorUrl]);
  });

  test('Gitee rejects a malformed advertised AppImage asset', () async {
    final doc = mirrorJson([linuxAsset('.AppImage')]);
    (doc['assets'] as List).first['digest'] = 'sha256:bad';
    final adapter =
        Adapter((_) => ResponseBody.fromString(jsonEncode(doc), 200));
    await expectLater(
        transport(adapter).latest('linux', 'linux_x64',
            source: UpdateSource.gitee, appImage: true),
        throwsFormatException);
  });

  test('explicit Gitee downloads directly and still verifies the same digest',
      () async {
    final a = parse(releaseJson()).asset!;
    final adapter = Adapter((_) => ResponseBody.fromBytes(payload, 200));
    final t = transport(adapter);
    final file = await t.download(a, directory, CancelToken(), (_, __) {},
        source: UpdateSource.gitee);
    expect(adapter.requests.map((r) => r.uri.toString()), [a.mirrorUrl]);
    expect(await t.verify(file, a), isTrue);
  });

  test('explicit Gitee cannot bypass checksum errors or silently use GitHub',
      () async {
    final a = parse(releaseJson()).asset!;
    final adapter = Adapter(
        (_) => ResponseBody.fromBytes(List.filled(payload.length, 0), 200));
    await expectLater(
        transport(adapter).download(a, directory, CancelToken(), (_, __) {},
            source: UpdateSource.gitee),
        throwsFormatException);
    expect(adapter.requests.map((r) => r.uri.toString()), [a.mirrorUrl]);
    expect(await directory.list().toList(), isEmpty);
  });

  test('one source controls checks and downloads and is locked while busy',
      () async {
    final t = ControlledTransport();
    final c = AppUpdateController(
        transport: t,
        platform: 'android',
        installedVersion: () async => '1.0.8',
        directory: () async => directory);
    addTearDown(c.dispose);
    expect(c.source, UpdateSource.github);
    c.selectSource(UpdateSource.gitee);
    await c.check();
    expect(t.checkedSource, UpdateSource.gitee);
    expect(c.source, UpdateSource.gitee);
    await c.download();
    expect(t.downloadedSource, UpdateSource.gitee);
    expect(t.downloadAllowsFallback, isFalse);
    final gate = Completer<UpdateRelease>();
    t.response = () => gate.future;
    final checking = c.check();
    c.selectSource(UpdateSource.github);
    expect(c.source, UpdateSource.gitee);
    gate.complete(UpdateRelease.parse(releaseJson(),
        platform: 'android', abi: 'android_arm64', fromMirror: true));
    await checking;
  });

  test('changing source clears the old result and requires a fresh check',
      () async {
    final t = ControlledTransport();
    final c = AppUpdateController(
        transport: t,
        platform: 'android',
        installedVersion: () async => '1.0.8',
        directory: () async => directory);
    addTearDown(c.dispose);
    await c.check();
    await c.download();
    expect(c.phase, UpdatePhase.ready);
    c.selectSource(UpdateSource.gitee);
    expect(c.phase, UpdatePhase.idle);
    expect(c.release, isNull);
    expect(c.downloaded, isNull);
    expect(c.checkedAt, isNull);
    expect(c.progress, 0);
    expect(c.error, isEmpty);
    await c.download();
    await c.install((_) async => throw StateError('must recheck first'));
    expect(t.downloads, 1);
    await c.check();
    await c.download();
    expect(t.checkedSource, UpdateSource.gitee);
    expect(t.downloadedSource, UpdateSource.gitee);
    expect(c.release!.fromMirror, isTrue);
    expect(c.phase, UpdatePhase.ready);
  });

  test('check fallback switches both the source and subsequent download',
      () async {
    final adapter = Adapter((o) {
      if (o.uri.toString() == moduReleaseApi) {
        return ResponseBody.fromString('unavailable', 503);
      }
      if (o.uri.toString() == moduMirrorManifest) {
        return ResponseBody.fromString(jsonEncode(mirrorJson()), 200);
      }
      return ResponseBody.fromBytes(payload, 200);
    });
    final c = AppUpdateController(
        transport: transport(adapter),
        platform: 'android',
        abi: 'android_arm64',
        installedVersion: () async => '1.0.8',
        directory: () async => directory);
    addTearDown(c.dispose);
    await c.check();
    expect(c.source, UpdateSource.gitee);
    await c.download();
    expect(c.phase, UpdatePhase.ready);
    expect(adapter.requests.map((r) => r.uri.toString()),
        [moduReleaseApi, moduMirrorManifest, c.release!.asset!.mirrorUrl]);
  });

  test('download failure cannot silently use a different check source',
      () async {
    final adapter = Adapter((o) => o.uri.toString() == moduReleaseApi
        ? ResponseBody.fromString(jsonEncode(releaseJson()), 200)
        : ResponseBody.fromString('unavailable', 503));
    final c = AppUpdateController(
        transport: transport(adapter),
        platform: 'android',
        abi: 'android_arm64',
        installedVersion: () async => '1.0.8',
        directory: () async => directory);
    addTearDown(c.dispose);
    await c.check();
    await c.download();
    expect(c.source, UpdateSource.github);
    expect(c.phase, UpdatePhase.error);
    expect(c.downloaded, isNull);
    expect(adapter.requests.map((r) => r.uri.toString()),
        [moduReleaseApi, asset.url]);
    expect(await directory.list().toList(), isEmpty);
  });

  test('fetches fixed official endpoint with bounded metadata', () async {
    final adapter = Adapter((o) => o.uri.host == 'gitee.com'
        ? ResponseBody.fromString('Not deployed', 404)
        : ResponseBody.fromString(jsonEncode(releaseJson()), 200));
    final release = await transport(adapter).latest('android', 'android_arm64');
    expect(release.version, '1.0.9');
    expect(adapter.requests.map((r) => r.uri.toString()), [moduReleaseApi]);
    expect(adapter.requests.every((r) => !r.followRedirects), isTrue);
    final oversized = Adapter(
        (o) => ResponseBody.fromBytes(List.filled(1024 * 1024 + 1, 32), 200));
    await expectLater(transport(oversized).latest('android', 'android_arm64'),
        throwsFormatException);
    expect(oversized.requests.length, 1);
  });

  test('checks GitHub first and uses mirror only when unavailable', () async {
    final adapter = Adapter((o) => o.uri.host == 'gitee.com'
        ? ResponseBody.fromString(jsonEncode(mirrorJson()), 200)
        : ResponseBody.fromString('unavailable', 503));
    final r = await transport(adapter).latest('android', 'android_arm64');
    expect(r.fromMirror, isTrue);
    expect(r.url, '$moduMirrorReleasePage/tag/v1.0.9');
    expect(r.asset!.mirrorUrl,
        '$moduMirrorReleasePage/download/v1.0.9/${asset.name}');
    expect(r.asset!.digest, asset.digest);
    expect(adapter.requests.map((r) => r.uri.toString()),
        [moduReleaseApi, moduMirrorManifest]);
  });

  test('Gitee raw CDN serves the exact official manifest without GitHub',
      () async {
    final adapter = Adapter((o) {
      if (o.uri.host == 'gitee.com') {
        return ResponseBody.fromString('', 302, headers: {
          'location': [
            'https://raw.giteeusercontent.com/sobranie2406/modureader/raw/master/updates/latest.json?signature=public-link'
          ]
        });
      }
      if (o.uri.host == 'raw.giteeusercontent.com') {
        return ResponseBody.fromString(jsonEncode(mirrorJson()), 200);
      }
      return ResponseBody.fromString('unavailable', 503);
    });
    final r = await transport(adapter).latest('android', 'android_arm64');
    expect(r.fromMirror, isTrue);
    expect(r.asset!.digest, asset.digest);
    expect(adapter.requests.map((r) => r.uri.host),
        ['api.github.com', 'gitee.com', 'raw.giteeusercontent.com']);
  });

  test('raw CDN rejects other repositories, paths, ports and lookalikes',
      () async {
    for (final url in [
      'https://raw.giteeusercontent.com/other/modureader/raw/master/updates/latest.json',
      'https://raw.giteeusercontent.com/sobranie2406/modureader/raw/master/evil.json',
      'https://raw.giteeusercontent.com.evil.test/sobranie2406/modureader/raw/master/updates/latest.json',
      'http://raw.giteeusercontent.com/sobranie2406/modureader/raw/master/updates/latest.json',
      'https://raw.giteeusercontent.com:444/sobranie2406/modureader/raw/master/updates/latest.json',
    ]) {
      final adapter = Adapter((o) => o.uri.host == 'gitee.com'
          ? ResponseBody.fromString('', 302, headers: {
              'location': [url]
            })
          : ResponseBody.fromString('unavailable', 503));
      await expectLater(transport(adapter).latest('android', 'android_arm64'),
          throwsFormatException);
      expect(adapter.requests.map((r) => r.uri.host),
          ['api.github.com', 'gitee.com']);
    }
  });

  test('healthy GitHub does not contact mirror when records agree', () async {
    final adapter = Adapter((o) => ResponseBody.fromString(
        jsonEncode(o.uri.host == 'gitee.com' ? mirrorJson() : releaseJson()),
        200));
    final r = await transport(adapter).latest('android', 'android_arm64');
    expect(r.fromMirror, isFalse);
    expect(adapter.requests.single.uri.toString(), moduReleaseApi);
  });

  test('stale mirror does not hide a newer upstream release', () async {
    final old =
        jsonDecode(jsonEncode(mirrorJson()).replaceAll('1.0.9', '1.0.8'));
    final adapter = Adapter((o) => ResponseBody.fromString(
        jsonEncode(o.uri.host == 'gitee.com' ? old : releaseJson()), 200));
    final r = await transport(adapter).latest('android', 'android_arm64');
    expect(r.version, '1.0.9');
    expect(r.fromMirror, isFalse);
    expect(adapter.requests.single.uri.toString(), moduReleaseApi);
  });

  test('same-version mirror digest disagreement uses upstream digest',
      () async {
    final mirror = mirrorJson();
    (mirror['assets'] as List).first['digest'] = 'sha256:${'a' * 64}';
    final adapter = Adapter((o) => ResponseBody.fromString(
        jsonEncode(o.uri.host == 'gitee.com' ? mirror : releaseJson()), 200));
    final r = await transport(adapter).latest('android', 'android_arm64');
    expect(r.fromMirror, isFalse);
    expect(r.asset!.digest, asset.digest);
  });

  test('fallback still rejects malformed or incomplete mirror metadata',
      () async {
    for (final body in [
      '<html>Login required</html>',
      '[]',
      jsonEncode(releaseJson()), // Missing manifest schema.
      jsonEncode({...mirrorJson(), 'assets': []}),
      jsonEncode({...mirrorJson(), 'assets': {}}),
      jsonEncode({...mirrorJson(), 'draft': true}),
    ]) {
      final adapter = Adapter((o) => ResponseBody.fromString(
          o.uri.host == 'gitee.com' ? body : 'unavailable',
          o.uri.host == 'gitee.com' ? 200 : 503));
      await expectLater(transport(adapter).latest('android', 'android_arm64'),
          throwsFormatException);
      expect(adapter.requests.length, 2);
    }
  });

  test('slow GitHub check times out before checking mirror', () async {
    final never = Completer<ResponseBody>();
    final adapter = Adapter((o) => o.uri.host == 'api.github.com'
        ? never.future
        : ResponseBody.fromString(jsonEncode(mirrorJson()), 200));
    final t = UpdateTransport(
        dio: Dio()..httpClientAdapter = adapter,
        githubCheckTimeout: const Duration(milliseconds: 20));
    final r = await t.latest('android', 'android_arm64');
    expect(r.fromMirror, isTrue);
    expect(adapter.requests.map((r) => r.uri.toString()),
        [moduReleaseApi, moduMirrorManifest]);
  });

  test('stalled GitHub response body also falls back within deadline',
      () async {
    final stream = StreamController<Uint8List>();
    final adapter = Adapter((o) => o.uri.host == 'api.github.com'
        ? ResponseBody(stream.stream, 200)
        : ResponseBody.fromString(jsonEncode(mirrorJson()), 200));
    final t = UpdateTransport(
        dio: Dio()..httpClientAdapter = adapter,
        githubCheckTimeout: const Duration(milliseconds: 20));
    expect((await t.latest('android', 'android_arm64')).fromMirror, isTrue);
    await stream.close();
    expect(adapter.requests.length, 2);
  });

  test('network errors and service unavailability allow fallback', () async {
    for (final type in [
      DioExceptionType.connectionError,
      DioExceptionType.connectionTimeout,
      DioExceptionType.sendTimeout,
      DioExceptionType.receiveTimeout,
      DioExceptionType.badCertificate,
      DioExceptionType.unknown,
    ]) {
      final adapter = Adapter((o) {
        if (o.uri.host == 'api.github.com') {
          throw DioException(
              requestOptions: o,
              type: type,
              error: const SocketException('offline'));
        }
        return ResponseBody.fromString(jsonEncode(mirrorJson()), 200);
      });
      expect(
          (await transport(adapter).latest('android', 'android_arm64'))
              .fromMirror,
          isTrue);
      expect(adapter.requests.first.uri.toString(), moduReleaseApi);
    }
    for (final status in [
      400,
      401,
      403,
      404,
      407,
      408,
      410,
      429,
      451,
      500,
      502,
      503,
      504
    ]) {
      final adapter = Adapter((o) => o.uri.host == 'api.github.com'
          ? ResponseBody.fromString('unavailable', status)
          : ResponseBody.fromString(jsonEncode(mirrorJson()), 200));
      expect(
          (await transport(adapter).latest('android', 'android_arm64'))
              .fromMirror,
          isTrue);
    }
  });

  test('GitHub 403 rate limits fall back to verified mirror metadata',
      () async {
    for (final headers in [
      {
        'x-ratelimit-remaining': ['0']
      },
      {
        'retry-after': ['60']
      },
    ]) {
      final adapter = Adapter((o) => o.uri.host == 'api.github.com'
          ? ResponseBody.fromString('rate limited', 403, headers: headers)
          : ResponseBody.fromString(jsonEncode(mirrorJson()), 200));
      final result =
          await transport(adapter).latest('android', 'android_arm64');
      expect(result.fromMirror, isTrue);
      expect(result.asset!.digest, asset.digest);
      expect(adapter.requests.map((r) => r.uri.toString()),
          [moduReleaseApi, moduMirrorManifest]);
    }
  });

  test(
      'TLS and unspecified transport failures fall back for check and download',
      () async {
    for (final error in [
      const HandshakeException('TLS handshake failed'),
      const TlsException('TLS failed'),
      DioException(requestOptions: RequestOptions()),
      DioException(
          requestOptions: RequestOptions(),
          type: DioExceptionType.badCertificate),
    ]) {
      final adapter = Adapter((o) {
        if (o.uri.host == 'api.github.com' || o.uri.host == 'github.com') {
          throw error;
        }
        return o.uri.path.endsWith('.json')
            ? ResponseBody.fromString(jsonEncode(mirrorJson()), 200)
            : ResponseBody.fromBytes(payload, 200);
      });
      final t = transport(adapter);
      final release = await t.latest('android', 'android_arm64');
      expect(release.fromMirror, isTrue);
      final file = await t.download(
          release.asset!, directory, CancelToken(), (_, __) {});
      expect(await file.readAsBytes(), payload);
      expect(adapter.requests.map((r) => r.uri.toString()), [
        moduReleaseApi,
        moduMirrorManifest,
        release.asset!.url,
        release.asset!.mirrorUrl
      ]);
      await file.delete();
    }
  });

  test('rate-limit fallback still rejects an invalid mirror manifest',
      () async {
    final adapter = Adapter((o) => o.uri.host == 'api.github.com'
        ? ResponseBody.fromString('rate limited', 403, headers: {
            'x-ratelimit-remaining': ['0']
          })
        : ResponseBody.fromString('<html>not a manifest</html>', 200));
    await expectLater(transport(adapter).latest('android', 'android_arm64'),
        throwsFormatException);
    expect(adapter.requests.length, 2);
  });

  test('invalid GitHub metadata and unsafe redirects never switch sources',
      () async {
    for (final body in [
      '<html>invalid</html>',
      '[]',
      jsonEncode({...releaseJson(), 'draft': true}),
      jsonEncode({...releaseJson(), 'assets': {}}),
    ]) {
      final adapter = Adapter((o) => ResponseBody.fromString(body, 200));
      await expectLater(transport(adapter).latest('android', 'android_arm64'),
          throwsFormatException);
      expect(adapter.requests.length, 1);
    }
    final adapter = Adapter((o) => ResponseBody.fromString('', 302, headers: {
          'location': ['https://evil.test/manifest']
        }));
    await expectLater(transport(adapter).latest('android', 'android_arm64'),
        throwsFormatException);
    expect(adapter.requests.length, 1);
  });

  test('cancellation and programming errors do not fall back', () async {
    for (final type in [
      DioExceptionType.cancel,
    ]) {
      final adapter =
          Adapter((o) => throw DioException(requestOptions: o, type: type));
      await expectLater(transport(adapter).latest('android', 'android_arm64'),
          throwsA(isA<DioException>()));
      expect(adapter.requests.length, 1);
    }
    for (final error in [StateError('bug'), const FormatException('invalid')]) {
      final adapter = Adapter((o) => throw DioException(
          requestOptions: o, type: DioExceptionType.unknown, error: error));
      await expectLater(transport(adapter).latest('android', 'android_arm64'),
          throwsA(isA<DioException>()));
      expect(adapter.requests.length, 1);
    }
  });

  test('unsupported or missing upstream package does not trigger mirror lookup',
      () async {
    for (final abi in ['android_arm64', 'android_arm']) {
      final adapter = Adapter((o) => ResponseBody.fromString(
          jsonEncode({...releaseJson(), 'assets': []}), 200));
      final r = await transport(adapter).latest('android', abi);
      expect(r.asset, isNull);
      expect(r.fromMirror, isFalse);
      expect(adapter.requests.length, 1);
    }
  });

  test('failure of both sources reports failure rather than latest version',
      () async {
    final adapter = Adapter((o) => ResponseBody.fromString('unavailable', 503));
    await expectLater(transport(adapter).latest('android', 'android_arm64'),
        throwsA(isA<DioException>()));
    expect(adapter.requests.map((r) => r.uri.toString()),
        [moduReleaseApi, moduMirrorManifest]);
  });

  test('GitHub package is preferred without contacting mirror', () async {
    final adapter = Adapter((o) => ResponseBody.fromBytes(payload, 200));
    final a = parse(releaseJson()).asset!;
    final file = await transport(adapter)
        .download(a, directory, CancelToken(), (_, __) {});
    expect(await file.readAsBytes(), payload);
    expect(adapter.requests.single.uri.toString(), a.url);
  });

  test('mirror metadata does not change GitHub-first download order', () async {
    final release = UpdateRelease.parse(mirrorJson(),
        platform: 'android', abi: 'android_arm64', fromMirror: true);
    final adapter = Adapter((o) => ResponseBody.fromBytes(payload, 200));
    final file = await transport(adapter)
        .download(release.asset!, directory, CancelToken(), (_, __) {});
    expect(await file.readAsBytes(), payload);
    expect(adapter.requests.single.uri.toString(), release.asset!.url);
  });

  test('download security and local storage errors never start fallback',
      () async {
    for (final error in [
      const FileSystemException('write failed'),
      const FormatException('invalid asset'),
    ]) {
      final adapter = Adapter((o) => throw error);
      await expectLater(
          transport(adapter).download(parse(releaseJson()).asset!, directory,
              CancelToken(), (_, __) {}),
          throwsA(isA<Exception>()));
      expect(adapter.requests.single.uri.toString(), asset.url);
      expect(await directory.list().toList(), isEmpty);
    }
  });

  test('unavailable GitHub retries the same verified mirror asset', () async {
    for (final response in [
      ResponseBody.fromString('Forbidden', 403),
      ResponseBody.fromString('Not found', 404),
      ResponseBody.fromString('Proxy authentication required', 407),
      ResponseBody.fromString('Rate limited', 403, headers: {
        'x-ratelimit-remaining': ['0']
      }),
      ResponseBody.fromString('Rate limited', 403, headers: {
        'retry-after': ['60']
      }),
      ResponseBody.fromString('Timeout', 408),
      ResponseBody.fromString('Rate limited', 429),
      ResponseBody.fromString('Unavailable', 503),
    ]) {
      final a = parse(releaseJson()).asset!;
      final adapter = Adapter((o) => o.uri.host == 'github.com'
          ? response
          : ResponseBody.fromBytes(payload, 200));
      final progress = <int>[];
      final file = await transport(adapter)
          .download(a, directory, CancelToken(), (n, _) => progress.add(n));
      expect(await file.readAsBytes(), payload);
      expect(
          adapter.requests.map((r) => r.uri.toString()), [a.url, a.mirrorUrl]);
      expect(progress, contains(0));
      expect(await File('${file.path}.part').exists(), isFalse);
      await file.delete();
    }
  });

  test('cancelling GitHub download never starts fallback', () async {
    final a = parse(releaseJson()).asset!;
    final adapter = Adapter((o) => ResponseBody.fromBytes(payload, 200));
    final cancel = CancelToken();
    await expectLater(
        transport(adapter)
            .download(a, directory, cancel, (_, __) => cancel.cancel()),
        throwsA(isA<DioException>()));
    expect(adapter.requests.length, 1);
    expect(await directory.list().toList(), isEmpty);
  });

  test('mirror redirect cannot escape repository or leak to unrelated hosts',
      () async {
    final a = parse(releaseJson()).asset!;
    for (final url in [
      'http://gitee.com/sobranie2406/modureader/attach_files/1/download',
      'https://gitee.com/another-owner/modureader/attach_files/1/download',
      'https://gitee.com/sobranie2406/modureader-evil/file',
      'https://evil.test/installer',
      'https://foruda.gitee.com/unrelated/installer',
      'https://foruda.gitee.com.evil.test/attach_file/installer',
      'https://github.com/someone/other-project',
    ]) {
      final adapter = Adapter((o) => o.uri.host == 'gitee.com'
          ? ResponseBody.fromString('', 302, headers: {
              'location': [url]
            })
          : ResponseBody.fromString('unavailable', 503));
      await expectLater(
          transport(adapter).download(a, directory, CancelToken(), (_, __) {}),
          throwsFormatException);
      expect(
          adapter.requests.map((r) => r.uri.toString()), [a.url, a.mirrorUrl]);
      expect(await directory.list().toList(), isEmpty);
    }
  });

  test('supports same-repository Gitee attachment redirect', () async {
    final a = parse(releaseJson()).asset!;
    final adapter = Adapter((o) => o.uri.host == 'github.com'
        ? ResponseBody.fromString('unavailable', 503)
        : o.uri.path.contains('/releases/download/')
            ? ResponseBody.fromString('', 302, headers: {
                'location': [
                  '/sobranie2406/modureader/attach_files/123/download'
                ]
              })
            : ResponseBody.fromBytes(payload, 200));
    await transport(adapter).download(a, directory, CancelToken(), (_, __) {});
    expect(adapter.requests.map((o) => o.uri.host),
        ['github.com', 'gitee.com', 'gitee.com']);
  });

  test('corrupt GitHub package fails without fallback or installable file',
      () async {
    final a = parse(releaseJson()).asset!;
    final adapter =
        Adapter((o) => ResponseBody.fromBytes(payload.sublist(1), 200));
    await expectLater(
        transport(adapter).download(a, directory, CancelToken(), (_, __) {}),
        throwsFormatException);
    expect(adapter.requests.length, 1);
    expect(await directory.list().toList(), isEmpty);
  });

  test('fallback Gitee attachment CDN verifies the same SHA', () async {
    final a = parse(releaseJson()).asset!;
    final adapter = Adapter((o) {
      if (o.uri.host == 'github.com') {
        return ResponseBody.fromString('unavailable', 503);
      }
      if (o.uri.path.contains('/releases/download/')) {
        return ResponseBody.fromString('', 302, headers: {
          'location': ['/sobranie2406/modureader/attach_files/123/download']
        });
      }
      if (o.uri.host == 'gitee.com') {
        return ResponseBody.fromString('', 302, headers: {
          'location': [
            'https://foruda.gitee.com/attach_file/123/${a.name}?token=public-link'
          ]
        });
      }
      return ResponseBody.fromBytes(payload, 200);
    });
    final t = transport(adapter);
    final file = await t.download(a, directory, CancelToken(), (_, __) {});
    expect(await t.verify(file, a), isTrue);
    expect(adapter.requests.map((r) => r.uri.host),
        ['github.com', 'gitee.com', 'gitee.com', 'foruda.gitee.com']);
  });

  test('partial GitHub network failure restarts mirror from zero', () async {
    final a = parse(releaseJson()).asset!;
    Stream<Uint8List> interrupted() async* {
      yield Uint8List.fromList(payload.sublist(0, 5));
      throw const SocketException('connection reset');
    }

    final adapter = Adapter((o) => o.uri.host == 'github.com'
        ? ResponseBody(interrupted(), 200)
        : ResponseBody.fromBytes(payload, 200));
    final progress = <int>[];
    final file = await transport(adapter)
        .download(a, directory, CancelToken(), (n, _) => progress.add(n));
    expect(await file.readAsBytes(), payload);
    expect(progress, containsAllInOrder([5, 0, payload.length]));
    expect(adapter.requests.map((r) => r.uri.toString()), [a.url, a.mirrorUrl]);
    expect(await File('${file.path}.part').exists(), isFalse);
  });

  test('download connection errors and timeouts use mirror', () async {
    for (final type in [
      DioExceptionType.connectionError,
      DioExceptionType.connectionTimeout,
      DioExceptionType.receiveTimeout
    ]) {
      final a = parse(releaseJson()).asset!;
      final adapter = Adapter((o) {
        if (o.uri.host == 'github.com') {
          throw DioException(requestOptions: o, type: type);
        }
        return ResponseBody.fromBytes(payload, 200);
      });
      final file = await transport(adapter)
          .download(a, directory, CancelToken(), (_, __) {});
      expect(await file.readAsBytes(), payload);
      expect(
          adapter.requests.map((r) => r.uri.toString()), [a.url, a.mirrorUrl]);
      await file.delete();
    }
  });

  test('corrupt fallback or two unavailable sources leave no installer',
      () async {
    for (final response in [
      ResponseBody.fromBytes(payload.sublist(1), 200),
      ResponseBody.fromBytes(List.filled(payload.length, 42), 200),
      ResponseBody.fromString('unavailable', 503),
    ]) {
      final a = parse(releaseJson()).asset!;
      final adapter = Adapter((o) => o.uri.host == 'github.com'
          ? ResponseBody.fromString('unavailable', 503)
          : response);
      await expectLater(
          transport(adapter).download(a, directory, CancelToken(), (_, __) {}),
          throwsA(anyOf(isA<FormatException>(), isA<DioException>())));
      expect(
          adapter.requests.map((r) => r.uri.toString()), [a.url, a.mirrorUrl]);
      expect(await directory.list().toList(), isEmpty);
    }
  });

  test('cancel during fallback never leaves an installer', () async {
    final a = parse(releaseJson()).asset!;
    final adapter = Adapter((o) => o.uri.host == 'github.com'
        ? ResponseBody.fromString('unavailable', 503)
        : ResponseBody.fromBytes(payload, 200));
    final cancel = CancelToken();
    await expectLater(
        transport(adapter).download(a, directory, cancel, (n, _) {
          if (n > 0) cancel.cancel();
        }),
        throwsA(isA<DioException>()));
    expect(adapter.requests.length, 2);
    expect(await directory.list().toList(), isEmpty);
  });

  test('verifies download size and SHA-256 before exposing the installer',
      () async {
    final adapter = Adapter((o) => ResponseBody.fromBytes(payload, 200));
    final received = <int>[];
    final t = transport(adapter);
    final file = await t.download(asset, directory, CancelToken(), (n, total) {
      received.add(n);
    });
    expect(await file.readAsBytes(), payload);
    expect(received.last, payload.length);
    expect(await File('${file.path}.part').exists(), isFalse);
    await t.download(asset, directory, CancelToken(), (_, __) {});
    expect(adapter.requests.length, 1,
        reason: 'Reuse only a verified cache file');
    await file.writeAsString('tampered');
    await t.download(asset, directory, CancelToken(), (_, __) {});
    expect(adapter.requests.length, 2);
    expect(await t.verify(file, asset), isTrue);
  });

  test('redirects to untrusted host fail without contacting that host',
      () async {
    final adapter = Adapter((o) => ResponseBody.fromString('', 302, headers: {
          'location': ['https://evil.test/update.apk']
        }));
    await expectLater(
        transport(adapter)
            .download(asset, directory, CancelToken(), (_, __) {}),
        throwsFormatException);
    expect(adapter.requests.length, 1);
    expect(await directory.list().toList(), isEmpty);
  });

  test('allows official GitHub asset CDN redirects', () async {
    final adapter = Adapter((o) => o.uri.host == 'github.com'
        ? ResponseBody.fromString('', 302, headers: {
            'location': ['https://release-assets.githubusercontent.com/blob']
          })
        : ResponseBody.fromBytes(payload, 200));
    await transport(adapter)
        .download(asset, directory, CancelToken(), (_, __) {});
    expect(adapter.requests.length, 2);
  });

  test('truncated, oversized and corrupted packages never become installable',
      () async {
    for (final bytes in [
      payload.sublist(1),
      [...payload, 0],
      List.filled(payload.length, 42)
    ]) {
      final adapter = Adapter((o) => ResponseBody.fromBytes(bytes, 200));
      await expectLater(
          transport(adapter)
              .download(asset, directory, CancelToken(), (_, __) {}),
          throwsFormatException);
      expect(await directory.list().toList(), isEmpty);
    }
  });

  test('cancel removes partial file and never renames it into an installer',
      () async {
    final cancel = CancelToken();
    final adapter = Adapter((o) => ResponseBody.fromBytes(payload, 200));
    await expectLater(
        transport(adapter)
            .download(asset, directory, cancel, (_, __) => cancel.cancel()),
        throwsA(isA<DioException>()));
    expect(await directory.list().toList(), isEmpty);
  });

  test('checking is single-flight and never downloads without consent',
      () async {
    final gate = Completer<UpdateRelease>();
    final t = ControlledTransport()..response = () => gate.future;
    final c = AppUpdateController(
        transport: t, installedVersion: () async => '1.0.8+10026');
    final first = c.check();
    await c.check();
    await Future<void>.delayed(Duration.zero);
    expect(t.checks, 1);
    expect(c.phase, UpdatePhase.checking);
    gate.complete(parse(releaseJson()));
    await first;
    expect(c.phase, UpdatePhase.available);
    expect(t.downloads, 0);
  });

  test('offline and rate limits are errors, never reported as up-to-date',
      () async {
    final t = ControlledTransport()
      ..response = () async => throw const SocketException('offline');
    final c = AppUpdateController(
        transport: t, installedVersion: () async => '1.0.8');
    await c.check();
    expect(c.phase, UpdatePhase.error);
    expect(c.error, 'network');
    t.response = () async => throw DioException(
        requestOptions: RequestOptions(),
        response: Response(requestOptions: RequestOptions(), statusCode: 403));
    await c.check();
    expect(c.error, 'access_denied');
    t.response = () async => throw DioException(
        requestOptions: RequestOptions(),
        response: Response(
            requestOptions: RequestOptions(),
            statusCode: 403,
            headers: Headers.fromMap({
              'x-ratelimit-remaining': ['0']
            })));
    await c.check();
    expect(c.error, 'rate_limit');
    t.response = () async => parse({...releaseJson(), 'tag_name': 'v1.0.7'});
    await c.check();
    expect(c.phase, UpdatePhase.current);
  });

  test(
      'install revalidates cache; opening installer is not installation success',
      () async {
    final t = ControlledTransport();
    final c = AppUpdateController(
        transport: t,
        platform: 'android',
        installedVersion: () async => '1.0.8',
        directory: () async => directory);
    await c.check();
    await c.download();
    expect(c.phase, UpdatePhase.ready);
    var opened = 0;
    await c.install((_) async {
      opened++;
      return 'permission_required';
    });
    expect(opened, 1);
    expect(c.error, 'permission_required');
    expect(c.phase, UpdatePhase.ready);
    await c.downloaded!.writeAsString('tampered');
    await c.install((_) async {
      opened++;
      return 'opened';
    });
    expect(opened, 1);
    expect(c.phase, UpdatePhase.error);
    expect(c.error, 'integrity');
    expect(c.downloaded, isNull);
  });

  final macAsset = UpdateAsset(
      'Modu-1.1.3-macos-arm64.dmg',
      '$moduReleasePage/download/v1.1.3/Modu-1.1.3-macos-arm64.dmg',
      payload.length,
      sha256.convert(payload).toString(),
      mirrorUrl:
          '$moduMirrorReleasePage/download/v1.1.3/Modu-1.1.3-macos-arm64.dmg');

  test('browser handoff probes CDN, cancels body and returns stable GitHub URL',
      () async {
    var cancelled = false;
    final body = StreamController<Uint8List>(onCancel: () => cancelled = true);
    addTearDown(body.close);
    final adapter = Adapter((o) => o.uri.host == 'github.com'
        ? ResponseBody.fromString('', 302, headers: {
            'location': ['https://release-assets.githubusercontent.com/signed']
          })
        : ResponseBody(body.stream, 200));
    expect(await transport(adapter).browserDownloadUrl(macAsset),
        Uri.parse(macAsset.url));
    // Dio forwards cancellation to the adapter's body asynchronously.
    await Future<void>.delayed(Duration.zero);
    expect(cancelled, isTrue);
    expect(adapter.requests.length, 2);
    expect(await directory.list().toList(), isEmpty);
  });

  for (final status in [401, 403, 404, 429, 500, 503]) {
    test('browser download falls back on HTTP $status without saving a file',
        () async {
      final adapter = Adapter((o) => o.uri.host == 'github.com'
          ? ResponseBody.fromString('unavailable', status)
          : ResponseBody.fromBytes(payload, 200));
      expect(await transport(adapter).browserDownloadUrl(macAsset),
          Uri.parse(macAsset.mirrorUrl!));
      expect(adapter.requests.map((o) => o.uri.toString()),
          [macAsset.url, macAsset.mirrorUrl]);
      expect(await directory.list().toList(), isEmpty);
    });
  }

  test('browser download bounds probe time and falls back to Gitee', () async {
    final gate = Completer<ResponseBody>();
    final adapter = Adapter((o) => o.uri.host == 'github.com'
        ? gate.future
        : ResponseBody.fromBytes(payload, 200));
    final t = UpdateTransport(
        dio: Dio()..httpClientAdapter = adapter,
        githubCheckTimeout: const Duration(milliseconds: 20));
    expect(
        await t.browserDownloadUrl(macAsset), Uri.parse(macAsset.mirrorUrl!));
    gate.complete(ResponseBody.fromString('', 200));
    expect(adapter.requests.length, 2);
  });

  test('browser handoff rejects unsafe redirects instead of masking them',
      () async {
    final adapter = Adapter((o) => ResponseBody.fromString('', 302, headers: {
          'location': ['https://evil.test/installer.dmg']
        }));
    await expectLater(
        transport(adapter).browserDownloadUrl(macAsset), throwsFormatException);
    expect(adapter.requests.length, 1);
  });

  test('explicit mirror retry skips GitHub, including its timeout', () async {
    final adapter = Adapter((o) => ResponseBody.fromBytes(payload, 200));
    expect(
        await transport(adapter).browserDownloadUrl(macAsset, mirrorOnly: true),
        Uri.parse(macAsset.mirrorUrl!));
    expect(adapter.requests.single.uri.toString(), macAsset.mirrorUrl);
  });

  test('macOS cannot download or install old sandbox cache via controller',
      () async {
    final t = ControlledTransport()
      ..response = () async => UpdateRelease('1.1.3', '', macAsset);
    final c = AppUpdateController(
        transport: t,
        platform: 'macos',
        installedVersion: () async => '1.1.2',
        directory: () async => throw StateError('must not access disk'));
    addTearDown(c.dispose);
    await c.check();
    await c.download();
    expect(t.downloads, 0);
    expect(c.error, 'browser_required');
    c.downloaded = File('/synthetic/quarantined.dmg');
    await c.install((_) async => throw StateError('must not open old cache'));
    expect(c.error, 'browser_required');
    await c.check();
    expect(c.downloaded, isNull);
    expect(c.phase, UpdatePhase.available);
  });

  test('browser open failure is retryable; success never means downloaded',
      () async {
    final adapter = Adapter((o) => ResponseBody.fromBytes(payload, 200));
    final c =
        AppUpdateController(platform: 'macos', transport: transport(adapter))
          ..currentVersion = '1.1.2'
          ..release = UpdateRelease('1.1.3', '', macAsset);
    addTearDown(c.dispose);
    await c.openBrowserDownload((_) async => false);
    expect(c.error, 'browser_open_failed');
    expect(c.phase, UpdatePhase.error);
    final gate = Completer<bool>();
    final opened = <Uri>[];
    final pending = c.openBrowserDownload((url) {
      opened.add(url);
      return gate.future;
    });
    await c.openBrowserDownload((_) async => throw StateError('duplicate'));
    expect(c.busy, isTrue);
    gate.complete(true);
    await pending;
    expect(opened, [Uri.parse(macAsset.url)]);
    expect(c.phase, UpdatePhase.available);
    expect(c.error, 'browser_github_opened');
    expect(c.downloaded, isNull);
    c.selectSource(UpdateSource.gitee);
    c.release = UpdateRelease('1.1.3', '', macAsset, fromMirror: true);
    await c.openBrowserDownload((_) async => true);
    expect(c.error, 'browser_gitee_opened');
  });

  test('macOS browser download keeps the checked source on endpoint failure',
      () async {
    final adapter = Adapter((_) => ResponseBody.fromString('unavailable', 503));
    final c =
        AppUpdateController(platform: 'macos', transport: transport(adapter))
          ..currentVersion = '1.1.2'
          ..release = UpdateRelease('1.1.3', '', macAsset);
    addTearDown(c.dispose);
    var opened = false;
    await c.openBrowserDownload((_) async {
      opened = true;
      return true;
    });
    expect(opened, isFalse);
    expect(c.phase, UpdatePhase.error);
    expect(c.source, UpdateSource.github);
    expect(adapter.requests.single.uri.toString(), macAsset.url);
  });
}
