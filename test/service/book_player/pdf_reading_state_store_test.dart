import 'package:modu_reader/models/pdf_page_theme.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/service/book_player/pdf_reading_state_store.dart';
import 'package:modu_reader/models/pdf_reading_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const position = {'page': 2, 'panel': 3, 'signature': '[[0,0,0.5,0.5]]'};
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('page colors are local to one PDF and survive position writes',
      () async {
    final prefs = await SharedPreferences.getInstance();
    final store = PdfReadingStateStore(prefs);
    const theme = PdfPageTheme(
        preset: PdfThemePreset.custom,
        customPaper: 0xecdabc,
        customInk: 0x120401,
        inversion: PdfInversion.luma,
        comicMode: true,
        preserveImages: true);
    for (final preset in PdfThemePreset.values) {
      final selected = theme.copyWith(
        preset: preset,
        palette:
            preset == PdfThemePreset.modu || preset == PdfThemePreset.episteme
                ? (id: 'ink', dark: true, paper: 0x15120d, ink: 0xede4d3)
                : null,
      );
      await store.saveView('first', PdfReadingView(theme: selected));
      await store.savePosition('first', 'cfi', {...position, 'zoom': 2});
      final view = PdfReadingStateStore(prefs).readView('first');
      expect(view.zoom, 2);
      expect(view.theme.toJson(), selected.toJson());
      expect(view.theme.comicMode, isTrue);
      expect(store.readView('second').theme.comicMode, isFalse);
      expect(view.theme.customPaper, theme.customPaper);
      expect(view.theme.customInk, theme.customInk);
      expect(store.readView('second').theme.preset, PdfThemePreset.auto);
    }
    final old = const PdfReadingView(mode: 'scroll', zoom: 2).toJson()
      ..remove('theme');
    expect(PdfReadingView.fromJson(old).theme.preset, PdfThemePreset.auto);
    old['theme'] = {
      'preset': 'custom',
      'ink': -1,
      'paper': 'invalid',
      'inversion': 'missing'
    };
    final restored = PdfReadingView.fromJson(old);
    expect(restored.theme.paper, const PdfPageTheme().customPaper);
    expect(restored.theme.ink, const PdfPageTheme().customInk);
    expect(restored.theme.inversion, PdfInversion.rgb);
    expect(restored.mode, 'scroll');
    expect(restored.zoom, 2);
  });
  test(
      'page zoom memories are independent and concurrent writes retain all pages',
      () async {
    final store = PdfReadingStateStore(await SharedPreferences.getInstance());
    await store.setEnabled('book', true);
    await Future.wait([
      store.savePosition('book', 'cfi-a', {
        ...position,
        'zoom': 2,
        'center': {'x': .3, 'y': .4}
      }),
      store.savePosition('book', 'cfi-b', {
        ...position,
        'page': 3,
        'zoom': 3,
        'center': {'x': .6, 'y': .7}
      }),
    ]);
    final reopened =
        PdfReadingStateStore(await SharedPreferences.getInstance());
    final pages = reopened.read('book')['pageViews'] as Map;
    expect(pages['2:3']['zoom'], 2);
    expect(pages['3:3']['center'], {'x': .6, 'y': .7});
    expect(reopened.read('other')['pageViews'], isNull);
    for (final zoom in [0, 16, double.nan, '2']) {
      expect(
          () => store.savePosition('book', 'cfi', {...position, 'zoom': zoom}),
          throwsFormatException);
    }
    await store.savePosition('book', 'cfi-reset', {...position, 'zoom': 1});
    expect((store.read('book')['pageViews'] as Map)['3:3']['zoom'], 3);
  });
  test(
      'first interaction preserves automatic document mode without an opening write',
      () async {
    final store = PdfReadingStateStore(await SharedPreferences.getInstance());
    expect(store.hasSavedMode('fresh'), isFalse);
    await store.saveView('fresh', const PdfReadingView(zoom: 2), enabled: true);
    expect(store.read('fresh')['enabled'], isTrue);
    await store.savePosition('fresh-position', 'cfi', null, enabled: true);
    expect(store.read('fresh-position')['enabled'], isTrue);
  });
  test(
      'legacy view defaults to single page; layout preference persists per book',
      () async {
    expect(
        PdfReadingView.fromJson({'zoom': 2, 'fit': 'width', 'rotation': 0})
            .mode,
        'single');
    expect(
        () => PdfReadingView.fromJson(
            {'zoom': 1, 'fit': 'screen', 'rotation': 0, 'mode': 'invalid'}),
        throwsFormatException);
    final store = PdfReadingStateStore(await SharedPreferences.getInstance());
    await store.saveView('scroll-book', const PdfReadingView(mode: 'scroll'));
    await store.saveView('spread-book', const PdfReadingView(mode: 'spread'));
    expect(store.readView('scroll-book').mode, 'scroll');
    expect(store.readView('spread-book').mode, 'spread');
    expect(store.readView('other-book').mode, 'single');
    await store.savePosition('spread-book', 'cfi', {
      ...position,
      'signature': 'pdf-spread',
      'zoom': 2,
    });
    expect(store.readView('spread-book').zoom, 2);
    expect(store.read('spread-book')['position']['signature'], 'pdf-spread');
    expect(store.read('spread-book')['pageViews'], isNull);
  });
  test('viewport preferences and normalized center survive independent writes',
      () async {
    final prefs = await SharedPreferences.getInstance();
    final store = PdfReadingStateStore(prefs);
    await store.setEnabled('a', true);
    await Future.wait([
      store.saveView(
          'a', const PdfReadingView(zoom: 15, fit: 'width', rotation: 270)),
      store.savePosition('a', 'cfi', {
        ...position,
        'center': {'x': .3, 'y': .7}
      }),
    ]);
    final reload = PdfReadingStateStore(prefs);
    expect(reload.readView('a').zoom, 8);
    expect(reload.readView('a').rotation, 270);
    expect(reload.read('a')['position']['center'], {'x': .3, 'y': .7});
    expect(reload.readView('missing').zoom, 1);
    for (final value in [-1, 2, double.nan]) {
      expect(
          () => store.savePosition('a', 'cfi', {
                ...position,
                'center': {'x': value, 'y': .5}
              }),
          throwsFormatException);
    }
    expect(() => store.saveView('a', const PdfReadingView(zoom: 16)),
        throwsFormatException);
  });
  test(
      'mode and source-page position survive reload and concurrent book writes',
      () async {
    final prefs = await SharedPreferences.getInstance();
    final store = PdfReadingStateStore(prefs);
    expect(store.read('a')['enabled'], false);
    await Future.wait(
        [store.setEnabled('a', true), store.setEnabled('b', true)]);
    await Future.wait([
      store.savePosition('a', 'epubcfi(/6/6)', position),
      store.setEnabled('b', false)
    ]);
    final reload = PdfReadingStateStore(prefs);
    expect(reload.read('a')['position'], position);
    expect(reload.read('a')['enabled'], true);
    expect(reload.read('b')['enabled'], false);
    await reload.setEnabled('a', false);
    expect(reload.read('a')['position'], null);
  });
  test(
      'invalid positions are rejected; corrupt collections cannot be overwritten',
      () async {
    final prefs = await SharedPreferences.getInstance();
    final store = PdfReadingStateStore(prefs);
    expect(() => store.savePosition('a', '', position), throwsFormatException);
    expect(() => store.savePosition('a', 'cfi', {...position, 'panel': 9}),
        throwsFormatException);
    await prefs.setString(PdfReadingStateStore.key, 'corrupt');
    expect(store.read('a')['enabled'], false);
    await store.setEnabled('a', true);
    expect(store.read('a')['enabled'], true);
    expect(prefs.getString(PdfReadingStateStore.key), 'corrupt');
  });
  test('lazy migration prunes default views and isolates broken records',
      () async {
    final prefs = await SharedPreferences.getInstance();
    const prefix = PdfReadingStateStore.prefix;
    const legacy =
        '{"a":{"enabled":true,"pageViews":{"1:0":{"zoom":1},"1:1":{"zoom":2}}},"b":{"enabled":true}}';
    await prefs.setString(PdfReadingStateStore.key, legacy);
    final store = PdfReadingStateStore(prefs);
    await store.savePosition('a', 'cfi', {
      ...position,
      'zoom': 1,
      'center': {'x': .5, 'y': .5}
    });
    expect((store.read('a')['pageViews'] as Map).keys, ['1:1']);
    expect(prefs.getString(PdfReadingStateStore.key), legacy);
    expect(store.hasSavedMode('b'), isTrue);
    await prefs.setString('${prefix}a', '[');
    await store.setEnabled('a', false);
    expect(prefs.getString('${prefix}corrupt.a'), '[');
    expect(store.read('b')['enabled'], true);
  });

  test(
      'global import/export never transfers PDF device-local mode or positions',
      () async {
    await Prefs().initPrefs();
    final store = PdfReadingStateStore(Prefs().prefs);
    await store.setEnabled('a', true);
    expect(await Prefs().buildPrefsBackupMap(),
        isNot(contains(PdfReadingStateStore.key)));
    expect(
        (await Prefs().buildPrefsBackupMap())
            .keys
            .where((k) => k.startsWith(PdfReadingStateStore.prefix)),
        isEmpty);
    await Prefs().applyPrefsBackupMap({
      '${PdfReadingStateStore.prefix}a': {'type': 'string', 'value': '{}'},
      PdfReadingStateStore.key: {'type': 'string', 'value': '{}'}
    });
    expect(store.read('a')['enabled'], true);
  });

  test(
      'new and existing PDFs default to physical pages without a settings write',
      () async {
    final prefs = await SharedPreferences.getInstance();
    final store = PdfReadingStateStore(prefs);
    expect(store.readPageBreaks('new'), isEmpty);
    expect(store.hasSavedMode('new'), isFalse);
    await store.savePosition('old', 'cfi', position);
    expect(PdfReadingStateStore(prefs).readPageBreaks('old'), isEmpty);
    expect(store.read('old')['position'], position);
    expect(store.read('old'), isNot(contains('pageBreaks')));
  });

  test('per-book page breaks survive concurrent viewport writes and reset',
      () async {
    final prefs = await SharedPreferences.getInstance();
    final store = PdfReadingStateStore(prefs);
    final breaks = [
      {'page': 23, 'style': 'decimal', 'start': 1}
    ];
    await Future.wait([
      store.savePageBreaks('book', breaks),
      store.saveView('book', const PdfReadingView(zoom: 2)),
    ]);
    final reopened = PdfReadingStateStore(prefs);
    expect(reopened.readPageBreaks('book'), breaks);
    expect(reopened.readView('book').zoom, 2);
    expect(reopened.readPageBreaks('other'), isEmpty);
    await reopened.savePageBreaks('book', []);
    expect(reopened.readPageBreaks('book'), isEmpty);
    await reopened.savePageBreaks('book', null);
    await reopened.savePosition('book', 'cfi', position);
    expect(PdfReadingStateStore(prefs).readPageBreaks('book'), isNull);
    expect(reopened.readPageBreaks('other'), isEmpty);
  });
}
