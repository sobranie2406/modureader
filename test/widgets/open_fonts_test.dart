import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/page/settings_page/subpage/font_management.dart';
import 'package:modu_reader/providers/fonts.dart';
import 'package:modu_reader/service/installed_fonts.dart';
import 'package:modu_reader/service/open_fonts.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Offline extends Fonts {
  @override
  Future<List<RemoteFontModel>> build() async =>
      throw const HttpException('403');
}

void main() {
  late Directory root;
  late String originalPath;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    originalPath = documentPath;
    root = await Directory.systemTemp.createTemp('modu-download-');
    documentPath = root.path;
    await getFontDir().create();
  });
  tearDown(() async {
    documentPath = originalPath;
    await root.delete(recursive: true);
  });

  testWidgets(
      'font management keeps official downloads when the other catalog fails',
      (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [fontsProvider.overrideWith(_Offline.new)],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(1.8)),
          child: child!,
        ),
        home: const FontManagementPage(),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('font-download')));
    await tester.pumpAndSettle();
    expect(find.text('Source Han Serif SC Regular (Full)'), findsOneWidget);
    expect(find.text('23.4 MiB'), findsOneWidget);
    expect(find.byIcon(Icons.download), findsWidgets);
    await tester.scrollUntilVisible(find.text('Retry loading more fonts'), 320);
    expect(find.text('Literata (Latin serif)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('a valid third party entry remains alongside the protected downloads',
      () async {
    final sample = openFontDownloads.first;
    final external = sample.copyWith(id: 'more', files: ['extra/More.ttf']);
    final response = jsonEncode([
      external,
      sample,
      external.copyWith(id: 'protected', files: [bundledFontFilename])
    ]);
    final merged = await http.runWithClient(() => Fonts().build(),
        () => MockClient((_) async => http.Response(response, 200)));
    expect(merged, [...openFontDownloads, external]);
    expect(openFontDownloads.length, 6);
    for (final font in openFontDownloads) {
      expect(font.files.single, isNot(bundledFontFilename));
      expect(isLocalFontFilename(font.files.single), isTrue);
      expect(openFonts[font.id]!.sha256, matches(RegExp(r'^[a-f0-9]{64}$')));
      expect(
          font.license.url, startsWith('https://raw.githubusercontent.com/'));
    }
  });

  test('mirror must match every pinned file and cannot set the download URL',
      () async {
    final manifest = [
      for (final entry in openFonts.entries)
        {
          'file': entry.key,
          'size': entry.value.size,
          'sha256': entry.value.sha256,
          'source': 'https://example.org/untrusted'
        },
    ];
    for (final valid in [true, false]) {
      if (!valid) manifest.last['sha256'] = 'bad';
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await http.runWithClient(() async {
        container.listen(fontMirrorAvailableProvider, (_, __) {});
        expect(await container.read(fontMirrorAvailableProvider.future), valid);
      },
          () => MockClient((request) async {
                expect(request.url.host, 'gitee.com');
                return http.Response(jsonEncode(manifest), 200);
              }));
      container.read(useFontMirrorProvider.notifier).state = true;
      final downloads = container.read(fontDownloadsProvider.notifier);
      final font = openFontDownloads.first;
      Uri? requested;
      downloads.dio.interceptors
          .add(InterceptorsWrapper(onRequest: (options, handler) {
        requested = options.uri;
        handler.resolve(Response(
            requestOptions: options,
            data: ResponseBody.fromString('invalid', 200),
            statusCode: 200));
      }));
      await downloads.startDownload(font);
      expect(
          requested!.host, valid ? 'gitee.com' : 'raw.githubusercontent.com');
      if (valid) expect(requested!.path, endsWith('/fonts-v1/${font.id}'));
      expect(container.read(fontDownloadsProvider)[font.id]!.error,
          contains('checksum'));
    }
  });

  test('a bad download is discarded without replacing the built-in font',
      () async {
    final builtin = await File('${getFontDir().path}/$bundledFontFilename')
        .writeAsString('protected');
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final downloads = container.read(fontDownloadsProvider.notifier);
    final font = openFontDownloads.last;
    downloads.dio.interceptors
        .add(InterceptorsWrapper(onRequest: (options, handler) {
      expect(options.uri.host, 'raw.githubusercontent.com');
      handler.resolve(Response(
        requestOptions: options,
        data: ResponseBody.fromBytes(List.filled(font.size, 0), 200),
        statusCode: 200,
      ));
    }));
    await downloads.startDownload(font);
    final state = container.read(fontDownloadsProvider)[font.id]!;
    expect(state.status, DownloadStatus.failed);
    expect(state.error, contains('checksum'));
    expect(downloads.isDownloaded(font.id, font.id), isFalse);
    expect(getFontDir().listSync(), hasLength(1));
    expect(await builtin.readAsString(), 'protected');
  });
}
