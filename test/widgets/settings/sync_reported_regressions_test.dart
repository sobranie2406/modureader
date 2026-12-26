import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/enums/sync_protocol.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/main.dart' show navigatorKey;
import 'package:modu_reader/page/settings_page/sync.dart';
import 'package:modu_reader/page/settings_page/global_settings.dart';
import 'package:modu_reader/providers/sync.dart';
import 'package:modu_reader/service/sync/sync_client_factory.dart';
import 'package:modu_reader/widgets/bookshelf/sync_status_bottom_sheet.dart';
import 'package:modu_reader/widgets/settings/database_backup_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const chinese = Locale('zh', 'CN');
  setUpAll(() async {
    await L10n.delegate.load(const Locale('en'));
    await L10n.delegate.load(chinese);
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    Prefs().setSyncInfo(SyncProtocol.webdav, {
      'url': 'https://old.example.test/dav',
      'username': '',
      'password': ''
    });
  });

  test(
      'UTC server timestamps and local file timestamps show the same local clock',
      () {
    final local = DateTime(2026, 9, 12, 18, 23, 45);
    final remote = DateTime.parse(local.toUtc().toIso8601String());
    expect(formatSyncTimestamp(remote), '2026-09-12 18:23:45');
    expect(formatSyncTimestamp(local), formatSyncTimestamp(remote));
  });

  Future<void> open(WidgetTester tester,
      {Locale locale = const Locale('en'), double width = 1000}) async {
    tester.view.physicalSize = Size(width, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
      navigatorKey: navigatorKey,
      builder: FlutterSmartDialog.init(),
      locale: locale,
      supportedLocales: L10n.supportedLocales,
      localizationsDelegates: const [
        L10n.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate
      ],
      home: const Scaffold(body: SyncSetting()),
    )));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'global settings backup opens from sync without enabling sync or credentials',
      (tester) async {
    final syncBefore = Prefs().getSyncInfo(SyncProtocol.webdav);
    await open(tester);
    await tester.tap(find
        .descendant(
            of: find.byKey(const ValueKey('global-settings-backup')),
            matching: find.byType(Text))
        .first);
    await tester.pumpAndSettle();
    expect(find.byType(GlobalSettingsPage), findsOneWidget);
    expect(Prefs().webdavStatus, isFalse);
    expect(Prefs().syncAiSettingsToWebdav, isFalse);
    expect(Prefs().getSyncInfo(SyncProtocol.webdav), syncBefore);
    Navigator.of(tester.element(find.byType(GlobalSettingsPage))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(SyncSetting), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'database export uses the renamed dialog and cancellation unlocks actions',
      (tester) async {
    await open(tester);
    final export = find.byKey(const ValueKey('database-backup-export'));
    await tester.scrollUntilVisible(export, 500,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(export);
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Export database backup')),
        findsOneWidget);
    expect(
        tester
            .widget<DatabaseBackupSection>(find.byType(DatabaseBackupSection))
            .busy,
        true);
    expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        false);
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('Cancel')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(
        tester
            .widget<DatabaseBackupSection>(find.byType(DatabaseBackupSection))
            .busy,
        false);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'saving WebDAV immediately refreshes URL without leaving settings',
      (tester) async {
    await open(tester);
    await tester.ensureVisible(find.text('https://old.example.test/dav'));
    await tester.tap(find.text('https://old.example.test/dav'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byType(TextField).first, ' https://new.example.test/dav ');
    const username = 'reader+1@example.test';
    const password = ' 空格+%# ';
    await tester.enterText(find.byType(TextField).at(1), username);
    await tester.enterText(find.byType(TextField).last, password);
    await tester
        .tap(find.text(L10n.of(navigatorKey.currentContext!).commonSave));
    await tester.pumpAndSettle();
    final saved = Prefs().getSyncInfo(SyncProtocol.webdav);
    expect(saved['url'], 'https://new.example.test/dav');
    expect(saved['username'], username);
    expect(saved['password'], password);
    expect(SyncClientFactory.currentClient!.config['password'], password);
    expect(find.text('https://new.example.test/dav'), findsOneWidget);
    expect(find.text('https://old.example.test/dav'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('active WebDAV cannot be accidentally switched or reconfigured',
      (tester) async {
    Prefs().saveWebdavStatus(true);
    final saved = Prefs().prefs.getString('webdavInfo');
    await open(tester);
    await tester.tap(find.text('Object storage'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(SimpleDialog), findsNothing);
    await tester.ensureVisible(find.text('https://old.example.test/dav'));
    await tester.tap(find.text('https://old.example.test/dav'),
        warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(SimpleDialog), findsNothing);
    expect(Prefs().prefs.getString('webdavInfo'), saved);
    expect(Prefs().syncProtocol, isNull);
    expect(Prefs().webdavStatus, true);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Apple sync method switches without changing the WebDAV connections',
      (tester) async {
    final prefs = Prefs();
    final dav = prefs.getSyncInfo(SyncProtocol.webdav);
    await prefs.prefs
        .setString('remoteLibraryConnection', 'independent-library');
    await open(tester);
    final sources = find.byKey(const ValueKey('sync-backend-tabs'));
    expect(find.text('Sync method'), findsOneWidget);
    expect(find.byType(SegmentedButton<SyncProtocol>), findsOneWidget);
    expect(find.descendant(of: sources, matching: find.text('S3')),
        findsOneWidget);
    await tester
        .tap(find.descendant(of: sources, matching: find.text('iCloud')));
    await tester.pumpAndSettle();
    expect(prefs.iCloudLibrarySelected, isTrue);
    expect(find.text('https://old.example.test/dav'), findsNothing);
    expect(find.text('Sensitive data sync'), findsOneWidget);
    expect(prefs.syncBookFilesEnabled, isTrue);
    await tester.tap(find.text('Reading data sync'));
    await tester.pumpAndSettle();
    expect(prefs.readingDataOnly, isTrue);
    await tester.tap(find.descendant(of: sources, matching: find.text('S3')));
    await tester.pumpAndSettle();
    expect(prefs.syncProtocol, 's3');
    expect(prefs.readingDataOnly, isFalse);
    expect(find.byKey(const ValueKey('sync-scope')), findsOneWidget);
    await tester
        .tap(find.descendant(of: sources, matching: find.text('WebDAV')));
    await tester.pumpAndSettle();
    expect(prefs.iCloudLibrarySelected, isFalse);
    expect(find.text('https://old.example.test/dav'), findsOneWidget);
    expect(prefs.getSyncInfo(SyncProtocol.webdav), dav);
    expect(prefs.prefs.getString('remoteLibraryConnection'),
        'independent-library');
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  SyncScope? selectedScope(WidgetTester tester) => tester
      .widget<RadioGroup<SyncScope>>(find.byType(RadioGroup<SyncScope>))
      .groupValue;

  for (final files in [true, false]) {
    for (final progress in [true, false]) {
      testWidgets('restore sync scope from files=$files and progress=$progress',
          (tester) async {
        final prefs = Prefs().prefs;
        await prefs.setBool('bookFiles.webdav', files);
        await prefs.setBool('progressOnly.webdav', progress);
        await open(tester);
        expect(
            selectedScope(tester),
            progress
                ? SyncScope.lightweight
                : files
                    ? SyncScope.full
                    : SyncScope.reading);
        expect(prefs.getBool('bookFiles.webdav'), files);
        expect(prefs.getBool('progressOnly.webdav'), progress);
      });
    }
  }

  testWidgets('Chinese sync options fit a narrow phone and accept a label tap',
      (tester) async {
    await open(tester, locale: chinese, width: 360);
    for (final label in ['同步范围', '完整同步', '阅读记录同步', '轻量同步', '省流量']) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.text('轻量同步'));
    await tester.pumpAndSettle();
    expect(selectedScope(tester), SyncScope.lightweight);
    expect(tester.takeException(), isNull);
  });

  testWidgets('scope changes are exclusive and preserve the explicit interval',
      (tester) async {
    await open(tester);
    final prefs = Prefs();
    expect(find.text('Sync scope'), findsOneWidget);
    expect(find.byType(RadioListTile<SyncScope>), findsNWidgets(3));
    expect(find.text('Saves data'), findsOneWidget);
    await tester.tap(find.text('Lightweight sync'));
    await tester.pumpAndSettle();
    expect(selectedScope(tester), SyncScope.lightweight);
    expect(prefs.progressOnly, isTrue);
    expect(prefs.readingDataOnly, isTrue);
    expect(prefs.readingSyncMinutes, 15);
    prefs.readingSyncMinutes = 10;
    await tester.tap(find.text('Reading data sync'));
    await tester.pumpAndSettle();
    expect(selectedScope(tester), SyncScope.reading);
    expect(prefs.progressOnly, isFalse);
    expect(prefs.readingDataOnly, isTrue);
    await tester.tap(find.text('Full sync'));
    await tester.pumpAndSettle();
    expect(selectedScope(tester), SyncScope.full);
    expect(prefs.syncBookFilesEnabled, isTrue);
    expect(prefs.readingSyncMinutes, 10);
  });

  testWidgets('scope defaults to full and is saved separately for each service',
      (tester) async {
    await open(tester);
    final prefs = Prefs();
    expect(selectedScope(tester), SyncScope.full);
    await tester.tap(find.text('Reading data sync'));
    await tester.pumpAndSettle();
    expect(prefs.readingDataOnly, isTrue);
    final services = find.byKey(const ValueKey('sync-backend-tabs'));
    await tester.tap(find.descendant(
        of: services,
        matching: find.text(Prefs.supportsICloud ? 'S3' : 'Object storage')));
    await tester.pumpAndSettle();
    expect(selectedScope(tester), SyncScope.full);
    await tester.tap(find.text('Lightweight sync'));
    await tester.pumpAndSettle();
    expect(selectedScope(tester), SyncScope.lightweight);
    await tester
        .tap(find.descendant(of: services, matching: find.text('WebDAV')));
    await tester.pumpAndSettle();
    expect(selectedScope(tester), SyncScope.reading);
  }, variant: TargetPlatformVariant.all());

  testWidgets(
      'backend tabs restore independent connection settings without enabling sync',
      (tester) async {
    final dav = Prefs().prefs.getString('webdavInfo');
    Prefs().setSyncInfo(SyncProtocol.s3, {
      'endpoint': 'https://objects.example.test',
      'bucket': 'saved-bucket',
      'accessKeyId': 'example-id',
      'secretAccessKey': 'example-secret',
    });
    final s3 = Prefs().prefs.getString('s3Info');
    await open(tester);
    expect(find.text('https://old.example.test/dav'), findsOneWidget);
    await tester.tap(find.text('Object storage'));
    await tester.pumpAndSettle();
    expect(Prefs().syncProtocol, 's3');
    expect(find.text('saved-bucket'), findsOneWidget);
    expect(find.text('https://old.example.test/dav'), findsNothing);
    expect(Prefs().webdavStatus, false);
    final tabs = find.byKey(const ValueKey('sync-backend-tabs'));
    await tester.tap(find.descendant(of: tabs, matching: find.text('WebDAV')));
    await tester.pumpAndSettle();
    expect(Prefs().syncProtocol, 'webdav');
    expect(find.text('https://old.example.test/dav'), findsOneWidget);
    expect(Prefs().prefs.getString('webdavInfo'), dav);
    expect(Prefs().prefs.getString('s3Info'), s3);
    expect(Prefs().webdavStatus, false);
    expect(tester.takeException(), isNull);
  });

  testWidgets('active object storage cannot switch to WebDAV', (tester) async {
    Prefs().syncProtocol = 's3';
    Prefs().saveWebdavStatus(true);
    await open(tester);
    final tabs = find.byKey(const ValueKey('sync-backend-tabs'));
    await tester.tap(find.descendant(of: tabs, matching: find.text('WebDAV')),
        warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(Prefs().syncProtocol, 's3');
    expect(Prefs().webdavStatus, true);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'WebDAV password reveal never changes saved credentials on cancel',
      (tester) async {
    final saved = Prefs().prefs.getString('webdavInfo');
    await open(tester);
    await tester.tap(find.text('https://old.example.test/dav'));
    await tester.pumpAndSettle();
    final password = find.byType(TextField).last;
    expect(tester.widget<TextField>(password).obscureText, true);
    await tester.tap(find.byTooltip('Show sensitive value'));
    await tester.pump();
    expect(tester.widget<TextField>(password).obscureText, false);
    await tester.enterText(password, 'unsaved-example');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(Prefs().prefs.getString('webdavInfo'), saved);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'backup management Cancel dismisses only its dialog and keeps settings',
      (tester) async {
    await open(tester);
    // Missing path-provider host is safely treated as no backups by production.
    late Future<void> pending;
    await tester.runAsync(() async {
      pending = Sync().showBackupManagementDialog();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    final l10n = L10n.of(navigatorKey.currentContext!);
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text(l10n.commonCancel)));
    await tester.pumpAndSettle();
    await tester.runAsync(() => pending);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(SyncSetting), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
