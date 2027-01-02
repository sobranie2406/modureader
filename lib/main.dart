import 'package:modu_reader/service/sync/app_lifecycle_sync.dart';
import 'package:modu_reader/service/book_local_sources.dart';
import 'package:modu_reader/utils/toast/common.dart';
import 'package:modu_reader/service/receive_file/external_book_inbox.dart';
import 'package:modu_reader/service/receive_file/receive_share.dart';
import 'dart:io';
import 'package:modu_reader/service/feedback/runtime_diagnostics.dart';
import 'package:modu_reader/service/ios_linked_books.dart';
import 'package:modu_reader/widgets/common/app_scroll_behavior.dart';
import 'dart:async';
import 'package:modu_reader/service/installed_fonts.dart';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'package:modu_reader/widgets/app_route_surface.dart';
import 'package:modu_reader/widgets/new_year_dialog.dart';
import 'package:modu_reader/utils/app_version.dart';
import 'package:modu_reader/service/app_brightness.dart';
import 'package:modu_reader/service/app_icons.dart';
import 'package:modu_reader/utils/reader_route_observer.dart';
import 'package:modu_reader/utils/log/log_route_observer.dart';
import 'package:modu_reader/service/feedback/crash_journal.dart';
import 'package:modu_reader/service/knowledge/bundled_model_defaults.dart';
import 'package:modu_reader/service/knowledge/book_knowledge_index_queue.dart';
import 'package:modu_reader/service/knowledge/onnx_embedding_provider.dart';
import 'package:modu_reader/utils/webView/anx_headless_webview.dart';

import 'package:modu_reader/config/app_identity.dart';
import 'package:modu_reader/utils/platform_utils.dart';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/service/ai/write_confirmation.dart';
import 'package:modu_reader/widgets/ai/write_confirmation_dialog.dart';
import 'package:modu_reader/dao/database.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/l10n/app_language.dart';
import 'package:modu_reader/models/window_info.dart';
import 'package:modu_reader/page/home_page.dart';
import 'package:modu_reader/utils/webView/webview_environment_boot.dart';
import 'package:modu_reader/page/reading_page.dart';
import 'package:modu_reader/widgets/page_router/reading_route.dart';
import 'package:modu_reader/page/android_storage_startup.dart';
import 'package:modu_reader/page/migration_page.dart';
import 'package:modu_reader/service/book_player/book_player_server.dart';
import 'package:modu_reader/service/network/http_proxy_overrides.dart';
import 'package:modu_reader/service/plugins/plugin_host.dart';
import 'package:modu_reader/service/tts/tts_handler.dart';
import 'package:modu_reader/service/tts/media_diagnostics.dart';
import 'package:modu_reader/utils/get_path/macos_migration.dart';
import 'package:modu_reader/utils/color_scheme.dart';
import 'package:modu_reader/utils/error/common.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:modu_reader/utils/get_path/android_storage.dart';
import 'package:modu_reader/utils/get_path/storage_migration.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'package:modu_reader/utils/window_position_validator.dart';
import 'package:modu_reader/providers/sync.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:heroine/heroine.dart';
import 'package:provider/provider.dart' as provider;
import 'package:window_manager/window_manager.dart';
import 'package:app_links/app_links.dart';
import 'package:modu_reader/service/bangumi/bangumi_oauth_inbox.dart';
import 'package:modu_reader/service/notes/reading_link.dart';

final navigatorKey = GlobalKey<NavigatorState>();
late AudioHandler audioHandler;
final heroineController = HeroineController();

/// Whether macOS data migration is needed (checked at startup)
bool _needsMigration = false;
MigrationCheckResult? _migrationCheckResult;

Future<void> main(List<String> arguments) async {
  AnxLog.bootstrap();
  AnxLog.info('App main start');
  ModuWidgetsBinding();
  listenForExternalBooks();
  externalBookInbox.add(arguments);
  // Listen before storage prompts/migration. The inbox waits for a usable home
  // navigator, and keeps only the latest request rather than dropping cold links.
  if (!AnxPlatform.isOhos && !Platform.isLinux) {
    AppLinks().stringLinkStream.listen((raw) {
      readingLinkInbox.add(raw);
      // The Bangumi OAuth callback uses the app's own custom scheme.
      bangumiOAuthInbox.add(raw);
      // Apple native callbacks stage security-scoped documents; Android/Harmony
      // use share_handler to resolve content providers before reaching Dart.
      if (Platform.isWindows) externalBookInbox.add([raw]);
    }, onError: (_) {});
  }
  if (Platform.isLinux) {
    const MethodChannel('gtk/application').setMethodCallHandler((call) async {
      final List<String> paths;
      if (call.method == 'command-line') {
        paths = (call.arguments as List).cast<String>();
      } else if (call.method == 'open') {
        paths = ((call.arguments as Map)['files'] as List).cast<String>();
      } else {
        return;
      }
      for (final value in paths) {
        readingLinkInbox.add(value);
      }
      externalBookInbox.add(paths);
    });
  }
  for (final value in arguments) {
    readingLinkInbox.add(value);
    // A cold start can carry the Bangumi OAuth callback on the command line.
    bangumiOAuthInbox.add(value);
  }
  String diagnosticVersion = 'unknown';
  try {
    diagnosticVersion = await getAppVersion();
  } catch (_) {}
  RuntimeDiagnostics.start(diagnosticVersion);
  AnxLog.info('App start; version=$diagnosticVersion');
  await CrashJournal.initialize(version: diagnosticVersion);
  // Record startup failures too; AnxError later installs the normal handlers
  // with the same journal calls once ordinary logging is initialized.
  FlutterError.onError = (details) {
    CrashJournal.recordError(details.exception, details.stack, framework: true);
    FlutterError.presentError(details);
    AnxLog.severe(
        'Framework error: ${details.exceptionAsString()}', details.stack);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    CrashJournal.recordError(error, stack);
    AnxLog.severe('Unhandled platform error: $error', stack);
    return false;
  };
  LicenseRegistry.addLicense(() async* {
    for (final entry in {
      'Modu': 'LICENSE',
      'Anx Reader': 'LICENSES/Anx-Reader-MIT.txt',
      'ReadAny': 'LICENSES/ReadAny-GPL-3.0-or-later.txt',
      'edge-tts (v2 token adaptation)': 'LICENSES/edge-tts-LGPL-3.0.txt',
      'MiniLM embedding model': 'LICENSES/MiniLM-Embedding-Apache-2.0.txt',
      'BGE embedding models': 'LICENSES/BGE-Embedding-MIT.txt',
      'E5 embedding model': 'LICENSES/E5-Embedding-MIT.txt',
      'PP-OCRv4 / RapidOCR models': 'LICENSES/PaddleOCR-Apache-2.0.txt',
      'Source Han Serif': 'LICENSES/SourceHanSerif-OFL.txt',
      'Source Han Sans': 'LICENSES/SourceHanSans-OFL.txt',
      'LXGW WenKai': 'LICENSES/LXGWWenKai-OFL.txt',
      'Literata': 'LICENSES/Literata-OFL.txt',
      'Atkinson Hyperlegible Next': 'LICENSES/AtkinsonHyperlegibleNext-OFL.txt',
    }.entries) {
      yield LicenseEntryWithLineBreaks(
          [entry.key], await rootBundle.loadString(entry.value));
    }
  });
  await Prefs().initPrefs();
  unawaited(bangumiOAuthInbox.processPending());
  // A Bangumi OAuth callback can start the app cold. The link carries the
  // code and state, and the state was stored before the browser opened, so the
  // exchange can run without any page being open.
  if (!AnxPlatform.isOhos && !Platform.isLinux) {
    try {
      final cold = await AppLinks().getInitialLinkString();
      if (cold != null && cold.isNotEmpty) bangumiOAuthInbox.add(cold);
    } catch (_) {
      // A missing platform implementation must not block the app start.
    }
  }
  if (AnxPlatform.isWindows) {
    final prefs = Prefs().prefs;
    final target = prefs.getString('pendingStorageMigration');
    if (target != null) {
      var committed = false;
      try {
        // Do not silently fall back to another library if the old drive is absent.
        final source = prefs.getString('customStoragePath') ??
            await getDefaultStoragePath();
        final copied = await performStorageMigration(
            sourcePath: source, destinationPath: target);
        committed =
            copied && await prefs.setString('customStoragePath', target);
      } catch (_) {
        debugPrint('Storage migration failed; original library retained');
        AnxLog.warning('Storage migration failed; original library retained');
      }
      // SharedPreferences updates its cache even when persistence fails.
      if (!committed) await prefs.reload();
      await prefs.remove('pendingStorageMigration');
      await prefs.setBool('storageMigrationSucceeded', committed);
    }
  }
  if (Platform.isIOS ||
      Platform.isAndroid ||
      Platform.isMacOS ||
      AnxPlatform.isOhos) {
    try {
      await IosLinkedBooks.restore();
    } catch (_) {
      // Unavailable providers must not prevent opening the local library.
      debugPrint('Unable to restore linked-book access');
      AnxLog.warning('Unable to restore linked-book access');
    }
  }
  AppMotion.platformDisabled = Prefs().eInkMotionDisabled;
  Prefs().addListener(() {
    AppMotion.platformDisabled = Prefs().eInkMotionDisabled;
  });
  await AppBrightness.instance.initialize(Prefs().prefs);
  await applyBundledModelDefaults(Prefs().prefs);
  await LocalOnnxEmbeddingProvider.initializeOhos();
  Prefs().addListener(applyVectorizationQueueSettings);
  applyVectorizationQueueSettings();
  HttpOverrides.global = AnxHttpProxyOverrides();

  // Initialize desktop window with validated position
  if (AnxPlatform.isDesktop) {
    await initializeDesktopWindow();
  }

  // Check if migration is needed before initializing paths
  if (AnxPlatform.isMacOS) {
    _migrationCheckResult = await checkMigrationNeeded();
    _needsMigration = _migrationCheckResult?.needsMigration ?? false;
  }

  if (AnxPlatform.isAndroid) {
    // Storage bootstrap does not use providers; _startConfiguredApp adds scope.
    // ignore: missing_provider_scope
    runApp(AndroidStorageStartup(start: () async {
      await prepareAndroidStorage();
      await _startConfiguredApp(diagnosticVersion);
    }));
    return;
  }
  await _startConfiguredApp(diagnosticVersion);
}

Future<void> _startConfiguredApp(String diagnosticVersion) async {
  AnxLog.info('Startup: configuring application');
  // If no migration needed, initialize paths normally
  if (!_needsMigration) {
    await initBasePath();
    AnxLog.info('Startup: base path ready');
    await restoreInterfaceFont();
    await BookSources.initialize(Directory(documentPath));
    AnxLog.info('Startup: book sources ready');
    await AnxLog.init();
    await AnxError.init();
    await DBHelper().initDB();
    AnxLog.info('Startup: database ready');
    try {
      await PluginHost.instance.initialize();
      AnxLog.info('Startup: plugin host ready');
    } catch (error) {
      // A broken plugin must never prevent the app from opening.
      AnxLog.severe('Plugin host initialization failed: $error');
    }
  }

  Server().start();
  AnxLog.info('Startup: local server started');

  audioHandler = await AudioService.init(
    builder: () => TtsHandler(),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.modu.reader.tts.channel.audio',
      androidNotificationChannelName: 'Modu TTS',
      androidNotificationOngoing: false,
      androidNotificationIcon: 'drawable/ic_stat_read_aloud',
      // Keep the media service resumable from the lock screen after a pause.
      // Explicit stop/end-of-book still changes processingState to idle.
      androidStopForegroundOnPause: false,
    ),
  );

  if (MediaDiagnostics.enabled && AnxPlatform.isAndroid) {
    unawaited(MediaDiagnostics.start(audioHandler));
  }

  SmartDialog.config.custom = SmartConfigCustom(
    maskColor: Colors.black.withAlpha(35),
    useAnimation: true,
    animationType: SmartAnimationType.centerFade_otherSlide,
  );

  WriteConfirmationRegistry.handler = (proposal, {cancelled}) {
    final context = navigatorKey.currentContext;
    if (context == null) {
      return Future.value(const WriteConfirmationOutcome(
        decision: WriteConfirmationDecision.ignored,
        applied: false,
        message: 'No confirmation UI is available; the write was not applied.',
      ));
    }
    return showWriteConfirmationDialog(context, proposal, cancelled: cancelled);
  };
  runApp(
    ProviderScope(
      child: MyApp(version: diagnosticVersion),
    ),
  );
  AnxLog.info('Startup: UI attached');
  if (!_needsMigration) unawaited(DBHelper().repairLegacyBookCovers());
}

class MyApp extends ConsumerStatefulWidget {
  const MyApp({super.key, required this.version});
  final String version;

  @override
  ConsumerState<ConsumerStatefulWidget> createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp>
    with WidgetsBindingObserver, WindowListener {
  bool _closingWindow = false;
  Timer? _themeScheduleTimer;
  ThemeMode? _lastScheduledTheme;

  void _checkThemeSchedule() {
    final prefs = Prefs();
    final mode = prefs.themeMode;
    final changed = _lastScheduledTheme != mode;
    _lastScheduledTheme = mode;
    _themeScheduleTimer?.cancel();
    if (prefs.scheduledTheme &&
        !prefs.eInkMode &&
        (WidgetsBinding.instance.lifecycleState == null ||
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed)) {
      final now = DateTime.now();
      _themeScheduleTimer = Timer(
          Duration(milliseconds: 60000 - now.second * 1000 - now.millisecond),
          _checkThemeSchedule);
    }
    if (changed) {
      prefs.refreshLinkedReadTheme();
      prefs.notifyExternalChange();
    }
  }

  StreamSubscription<List<ConnectivityResult>>? _syncConnectivity;

  Future<void>? _foregroundSync;

  Future<void> _resumeAutomaticSync() {
    final active = _foregroundSync;
    if (active != null) return active;
    late final Future<void> request;
    request = _syncForeground().whenComplete(() {
      if (identical(_foregroundSync, request)) _foregroundSync = null;
    });
    return _foregroundSync = request;
  }

  Future<void> _syncForeground() async {
    if (!mounted ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        !Prefs().webdavStatus ||
        !Prefs().autoSync ||
        Prefs().syncPreviewBeforeSync) {
      return;
    }
    final reader = readingPageKey.currentState;
    if (reader != null) {
      await reader.syncAndRefreshReading();
      return;
    }
    await ref.read(syncProvider.notifier).syncForLifecycle(background: false);
  }

  late final _lifecycleSync = AppLifecycleSync(
    pauseAutomatic: () => Sync().pauseAutomaticSync(),
    synchronize: (background) async {
      if (!mounted) return;
      if (background) {
        // An interrupted foreground request must not swallow the next return.
        _foregroundSync = null;
        await ref.read(syncProvider.notifier).syncForLifecycle(
              background: true,
              savedReading:
                  readingPageKey.currentState?.prepareBackgroundSync(),
            );
      } else {
        await _resumeAutomaticSync();
      }
    },
    onError: (error, _) =>
        AnxLog.warning('Lifecycle sync failed: ${error.runtimeType}'),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    windowManager.addListener(this);
    unawaited(AppIcons.instance.initialize());
    Prefs().addListener(_checkThemeSchedule);
    _checkThemeSchedule();
    _syncConnectivity =
        Connectivity().onConnectivityChanged.listen((connections) {
      if (connections.any((value) => value != ConnectivityResult.none) &&
          (!Prefs().onlySyncWhenWifi ||
              connections.contains(ConnectivityResult.wifi))) {
        unawaited(_resumeAutomaticSync());
      }
    }, onError: (Object error) {
      AnxLog.warning('Sync connectivity monitor failed: ${error.runtimeType}');
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    windowManager.removeListener(this);
    AppIcons.instance.dispose();
    Prefs().removeListener(_checkThemeSchedule);
    _themeScheduleTimer?.cancel();
    _syncConnectivity?.cancel();
    super.dispose();
  }

  @override
  Future<void> onWindowClose() async {
    if (_closingWindow) return;
    _closingWindow = true;
    try {
      if (await closeDesktopReader()) {
        _closingWindow = false;
        return;
      }
    } catch (error, stack) {
      CrashJournal.recordError(error, stack);
      _closingWindow = false;
      SmartDialog.showToast('未能关闭当前书籍，请重试。');
      return;
    }
    try {
      CrashJournal.readerStage('closing_jobs');
      await bookKnowledgeIndexQueue
          .pauseAndCancelAll()
          .timeout(const Duration(seconds: 20));
      CrashJournal.readerStage('closing_readers');
      await AnxHeadlessWebView.disposeAll()
          .timeout(const Duration(seconds: 20));
    } catch (error, stack) {
      // Do not tear down the engine underneath a still-running native job.
      CrashJournal.readerStage('close_failed');
      CrashJournal.recordError(error, stack);
      _closingWindow = false;
      bookKnowledgeIndexQueue.resumeAccepting();
      AnxHeadlessWebView.resumeAccepting();
      SmartDialog.showToast('后台任务尚未安全停止，请稍后重试关闭窗口。');
      return;
    }
    try {
      await Server().stop();
      // Visible Windows WebViews are still mounted here. Their environment
      // must outlive them; let the native plugin own its teardown with the
      // Flutter engine instead of freeing it ahead of those controllers.
      if (!Platform.isWindows) {
        await WebViewEnvironmentBoot.instance.dispose();
      }
      PluginHost.instance.dispose();
      await DBHelper.close();
      CrashJournal.readerStage('closing_window');
      CrashJournal.closeSession();
      await windowManager.destroy();
    } catch (error, stack) {
      CrashJournal.recordError(error, stack);
      _closingWindow = false;
      SmartDialog.showToast('窗口关闭失败，请重试。');
    }
  }

  @override
  Future<void> onWindowMoved() async {
    await _updateWindowInfo();
  }

  @override
  Future<void> onWindowMaximize() async {
    await _updateWindowInfo();
  }

  @override
  Future<void> onWindowUnmaximize() async {
    await _updateWindowInfo();
  }

  @override
  Future<void> onWindowResized() async {
    await _updateWindowInfo();
  }

  Future<void> _updateWindowInfo() async {
    if (!AnxPlatform.isDesktop) {
      return;
    }
    final windowOffset = await windowManager.getPosition();
    final windowSize = await windowManager.getSize();
    final isMaximized = await windowManager.isMaximized();

    Prefs().windowInfo = WindowInfo(
        x: windowOffset.dx,
        y: windowOffset.dy,
        width: windowSize.width,
        height: windowSize.height,
        isMaximized: isMaximized);
    AnxLog.info('onWindowClose: Offset: $windowOffset, Size: $windowSize');
  }

  void _scheduleGreeting() {
    final date = DateTime.now();
    if (!isNewYearHoliday(date)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final overlay = navigatorKey.currentState?.overlay;
      if (!mounted ||
          overlay == null ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      showNewYearGreeting(
          overlay.context, Prefs().prefs, DateTime.now(), widget.version,
          eInk: Prefs().eInkMode);
    });
  }

  @override
  void didChangePlatformBrightness() {
    Prefs().refreshLinkedReadTheme();
  }

  @override
  Future<void> didChangeAppLifecycleState(AppLifecycleState state) async {
    AnxLog.info('Lifecycle: ${state.name}');
    RuntimeDiagnostics.record(RuntimeEvent.lifecycle, state: state.name);
    if (state == AppLifecycleState.detached) CrashJournal.closeSession();
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      unawaited(AnxLog.flush());
      _themeScheduleTimer?.cancel();
    } else if (state == AppLifecycleState.resumed) {
      _scheduleGreeting();
      _checkThemeSchedule();
      unawaited(AppIcons.instance.refresh());
      Prefs().refreshLinkedReadTheme();
      if (AnxPlatform.isIOS) {
        Server().start();
      }
    }
    _lifecycleSync.update(state);
  }

  @override
  Widget build(BuildContext context) {
    return provider.MultiProvider(
      providers: [
        provider.ChangeNotifierProvider(
          create: (_) => Prefs(),
        ),
      ],
      child: provider.Consumer<Prefs>(
        builder: (context, prefsNotifier, child) {
          final motion = !prefsNotifier.eInkMotionDisabled;
          SmartDialog.config.custom = SmartConfigCustom(
              maskColor: Colors.black.withAlpha(35),
              useAnimation: motion,
              animationType: SmartAnimationType.centerFade_otherSlide);
          SmartDialog.config.attach = SmartConfigAttach(useAnimation: motion);
          SmartDialog.config.loading = SmartConfigLoading(useAnimation: motion);
          SmartDialog.config.toast = SmartConfigToast(useAnimation: motion);
          SmartDialog.config.notify = SmartConfigNotify(useAnimation: motion);
          return MaterialApp(
            themeAnimationDuration: AppMotion.duration(kThemeAnimationDuration),
            debugShowCheckedModeBanner: false,
            scrollBehavior: const AppScrollBehavior().copyWith(
              physics: prefsNotifier.eInkMotionDisabled
                  ? const EinkScrollPhysics()
                  : const BouncingScrollPhysics(),
              // dragDevices: {
              //   PointerDeviceKind.touch,
              //   PointerDeviceKind.mouse,
              // },
            ),
            navigatorObservers: [
              readerRouteObserver,
              logRouteObserver,
              FlutterSmartDialog.observer,
              heroineController
            ],
            builder: (context, child) {
              if (navigatorKey.currentState == null) _scheduleGreeting();
              return AppRouteSurface(
                  child: EinkMotionScope(
                enabled: prefsNotifier.eInkMotionDisabled,
                child: FlutterSmartDialog.init(
                  toastBuilder: (message) => Builder(
                      builder: (context) => AnxToast.content(context, message)),
                  loadingBuilder: prefsNotifier.eInkMotionDisabled
                      ? (message) => Material(
                            color: Colors.white,
                            shape: RoundedRectangleBorder(
                              side: const BorderSide(color: Colors.black),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.hourglass_empty,
                                      color: Colors.black),
                                  if (message.isNotEmpty) ...[
                                    const SizedBox(height: 12),
                                    Text(message,
                                        style: const TextStyle(
                                            color: Colors.black)),
                                  ],
                                ],
                              ),
                            ),
                          )
                      : null,
                )(context, child),
              ));
            },
            navigatorKey: navigatorKey,
            locale: prefsNotifier.locale,
            localeListResolutionCallback: _resolveLocale,
            localizationsDelegates: L10n.localizationsDelegates,
            supportedLocales: L10n.supportedLocales,
            title: AppIdentity.globalDisplayName,
            themeMode: prefsNotifier.themeMode,
            theme: colorSchema(prefsNotifier, context, Brightness.light),
            darkTheme: colorSchema(prefsNotifier, context, Brightness.dark),
            home: _needsMigration
                ? _MigrationWrapper(
                    migrationCheckResult: _migrationCheckResult!)
                : const HomePage(),
          );
        },
      ),
    );
  }

  Locale _resolveLocale(
    List<Locale>? preferredLocales,
    Iterable<Locale> supportedLocales,
  ) {
    return resolveAppLocale(preferredLocales, supportedLocales);
  }
}

/// Widget that wraps the migration flow on macOS.
/// Shows MigrationPage during migration, then navigates to HomePage.
class _MigrationWrapper extends StatefulWidget {
  final MigrationCheckResult migrationCheckResult;

  const _MigrationWrapper({required this.migrationCheckResult});

  @override
  State<_MigrationWrapper> createState() => _MigrationWrapperState();
}

class _MigrationWrapperState extends State<_MigrationWrapper> {
  bool _migrationComplete = false;

  Future<void> _onMigrationComplete() async {
    // Initialize paths and DB after migration
    await initBasePath();
    await restoreInterfaceFont();
    await BookSources.initialize(Directory(documentPath));
    await AnxLog.init();
    await AnxError.init();
    await DBHelper().initDB();
    AnxLog.info('Startup: database ready after migration');
    try {
      await PluginHost.instance.initialize();
    } catch (error) {
      AnxLog.severe(
          'Plugin host initialization failed after migration: $error');
    }
    if (mounted) {
      setState(() {
        _migrationComplete = true;
      });
    }
    unawaited(DBHelper().repairLegacyBookCovers());
  }

  @override
  Widget build(BuildContext context) {
    if (_migrationComplete) {
      return const HomePage();
    }
    return MigrationPage(onMigrationComplete: _onMigrationComplete);
  }
}
