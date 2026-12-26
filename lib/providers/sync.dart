import 'package:modu_reader/service/book_source_format.dart';
import 'package:modu_reader/service/sync/matched_reading_sync.dart';
import 'package:modu_reader/service/sync/row_sync_record.dart';
import 'package:modu_reader/service/sync/icloud_client.dart';
import 'package:modu_reader/service/sync/icloud_reading_sync.dart';
import 'package:modu_reader/service/sync/book_cloud_deletions.dart';
import 'package:modu_reader/service/private_library.dart';
import 'package:modu_reader/service/sync/private_book_sync_client.dart';
import 'package:modu_reader/service/book_local_sources.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'dart:async';
import 'package:modu_reader/service/feedback/runtime_diagnostics.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'dart:io' as io;
import 'package:modu_reader/service/book.dart' show getBookMetadata;
import 'package:modu_reader/models/document_reading_mode.dart';
import 'package:modu_reader/service/sync/sync_feedback.dart';
import 'package:modu_reader/enums/sync_direction.dart';
import 'package:modu_reader/enums/sync_trigger.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/main.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/sync_state_model.dart';
import 'package:modu_reader/providers/book_list.dart';
import 'package:modu_reader/providers/current_reading.dart';
import 'package:modu_reader/providers/book_notes.dart';
import 'package:modu_reader/providers/bookmark.dart';
import 'package:modu_reader/providers/sync_database_revision.dart';
import 'package:modu_reader/providers/ai_providers.dart';
import 'package:modu_reader/providers/sync_status.dart';
import 'package:modu_reader/providers/tb_groups.dart';
import 'package:modu_reader/service/sync/sync_client_factory.dart';
import 'package:modu_reader/service/sync/sync_client_base.dart';
import 'package:modu_reader/service/sync/sync_paths.dart';
import 'package:modu_reader/service/sync/sync_preflight.dart';
import 'package:modu_reader/service/sync/sync_preview.dart';
import 'package:modu_reader/widgets/sync/sync_preview_dialog.dart';
import 'package:modu_reader/service/sync/reading_sync_retry.dart';
import 'package:modu_reader/service/sync/pending_auto_sync.dart';
import 'package:modu_reader/service/sync/webdav_client.dart';
import 'package:modu_reader/service/sync/row_sync_store.dart';
import 'package:modu_reader/service/sync/row_sync_engine.dart';
import 'package:modu_reader/service/sync/replaced_book_files.dart';
import 'package:modu_reader/service/sync/local_book_download.dart';
import 'package:modu_reader/service/sync/converted_book_checksum.dart';
import 'package:modu_reader/service/sync/book_file_sync.dart';
import 'package:modu_reader/service/sync/document_reflow_sync.dart';
import 'package:modu_reader/service/sync/weread_metadata_sync.dart';
import 'package:modu_reader/service/sync/bangumi_metadata_sync.dart';
import 'package:modu_reader/service/sync/reading_round_sync.dart';
import 'package:modu_reader/service/sync/sync_asset_listing.dart';
import 'package:modu_reader/service/sync/sync_maintenance_schedule.dart';
import 'package:modu_reader/utils/get_path/get_cache_dir.dart';
import 'package:modu_reader/service/sync/ai_settings_sync.dart';
import 'package:modu_reader/service/sync/translation_usage_sync.dart';
import 'package:modu_reader/service/database_sync_manager.dart';
import 'package:modu_reader/dao/database.dart';
import 'package:modu_reader/utils/get_path/databases_path.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:path/path.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'package:modu_reader/utils/toast/common.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/dao/book.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'sync.g.dart';

@Riverpod(keepAlive: true)
class Sync extends _$Sync {
  static final Sync _instance = Sync._internal();

  factory Sync() {
    return _instance;
  }

  Sync._internal();

  bool _syncRunning = false;
  Completer<void>? _syncIdle;
  Future<void> _lifecycleSync = Future.value();
  final _localDownloads = LocalBookDownload();
  Future<void> _bookFinalization = Future.value();
  int _activeTransfers = 0;
  bool get hasActiveTransfers => _syncRunning || _activeTransfers > 0;
  bool _pendingAutomatic = false;
  SyncDirection? _pendingManualDirection;
  final _autoStart = AutoSyncStartGate();
  final _readingRetry = ReadingSyncRetry();
  final _readingFeedback = ReadingSyncFeedback();
  final _pendingSync = PendingAutoSync(() => Prefs().prefs);
  Timer? _retryAutomatic;
  SyncClientBase? _automaticClient;
  Object? _automaticPolicy;
  SyncClientBase? _remoteListClient;
  Future<List<String>>? _remoteBookListing;
  SyncPreview? _lastPreview;

  /// Shows the read-only preview before the first write of a manual sync.
  ///
  /// The engine calls this after both libraries are loaded and before the local
  /// library is merged or cloud data is written.
  Future<SyncPreviewDecision> _confirmPreview(
      SyncPreviewContext context) async {
    final dialogContext = navigatorKey.currentContext;
    if (dialogContext == null || !dialogContext.mounted) {
      return const SyncPreviewDecision.cancel();
    }
    final resolution = await showSyncPreviewDialog(
        dialogContext,
        (resolution) =>
            buildSyncPreview(context: context, resolution: resolution));
    if (resolution == null) {
      if (dialogContext.mounted) {
        AnxToast.show(ModuStrings.text(dialogContext, '已取消同步，未合并或上传书库数据。',
            'Sync cancelled. No library data was merged or uploaded.'));
      }
      return const SyncPreviewDecision.cancel();
    }
    _lastPreview = buildSyncPreview(context: context, resolution: resolution);
    return SyncPreviewDecision(resolution);
  }

  String _previewSummary(SyncPreview preview) {
    final context = navigatorKey.currentContext!;
    String signed(int value) => value > 0 ? '+$value' : '$value';
    List<String> parts({required bool upload}) {
      final parts = <String>[];
      final added =
          upload ? preview.uploadedBooks.length : preview.addedBooks.length;
      final removed = upload
          ? preview.cloudRemovedBooks.length
          : preview.removedBooks.length;
      final notes = upload ? preview.uploadNoteDelta : preview.noteDelta;
      final minutes = ((upload
                  ? preview.uploadReadingTimeDelta
                  : preview.readingTimeDelta) /
              60)
          .round();
      if (added > 0) {
        parts.add(ModuStrings.text(context, '新增 $added 本', '$added added'));
      }
      if (removed > 0) {
        parts.add(
            ModuStrings.text(context, '移除 $removed 本', '$removed removed'));
      }
      if (notes != 0) {
        parts.add(ModuStrings.text(
            context, '笔记 ${signed(notes)}', 'notes ${signed(notes)}'));
      }
      if (minutes != 0) {
        parts.add(ModuStrings.text(context, '时长 ${signed(minutes)} 分钟',
            'time ${signed(minutes)} min'));
      }
      return parts;
    }

    final downloaded = parts(upload: false);
    final uploaded = parts(upload: true);
    if (downloaded.isEmpty && uploaded.isEmpty) {
      return ModuStrings.text(
          context, '同步完成，两端已一致', 'Sync complete; both sides agree');
    }
    if (uploaded.isEmpty) {
      return ModuStrings.text(context, '同步完成：${downloaded.join(' · ')}',
          'Synced: ${downloaded.join(' · ')}');
    }
    if (downloaded.isEmpty) {
      return ModuStrings.text(context, '已上传：${uploaded.join(' · ')}',
          'Uploaded: ${uploaded.join(' · ')}');
    }
    return ModuStrings.text(
        context,
        '同步完成：本机 ${downloaded.join(' · ')}；云端 ${uploaded.join(' · ')}',
        'Synced: device ${downloaded.join(' · ')}; cloud ${uploaded.join(' · ')}');
  }

  bool get _chineseFeedback {
    final context = navigatorKey.currentContext;
    return context == null ||
        Localizations.maybeLocaleOf(context)?.languageCode == 'zh';
  }

  bool get _autoSyncAllowed => _automaticSyncAllowed();

  bool _automaticSyncAllowed({bool background = false}) {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return Prefs().webdavStatus &&
        Prefs().autoSync &&
        // A confirmation cannot be shown for a background start. While the
        // preview is enabled every merge has to be started and confirmed by the
        // user, so automatic starts stay paused instead of merging silently.
        !Prefs().syncPreviewBeforeSync &&
        (background
            ? lifecycle == AppLifecycleState.hidden ||
                lifecycle == AppLifecycleState.paused ||
                lifecycle == AppLifecycleState.inactive ||
                lifecycle == AppLifecycleState.resumed
            : lifecycle == null || lifecycle == AppLifecycleState.resumed);
  }

  void pauseAutomaticSync() {
    _autoStart.invalidate();
    _readingRetry.cancel();
    _pendingAutomatic = false;
    _retryAutomatic?.cancel();
    _retryAutomatic = null;
  }

  void _retryPendingSyncLater() {
    if (!_pendingSync.pending ||
        !_autoSyncAllowed ||
        _syncClient?.isConfigured != true ||
        _retryAutomatic != null) {
      return;
    }
    // No busy loop while offline. The normal gate still enforces DAV cooldowns.
    _retryAutomatic = Timer(const Duration(minutes: 1), () {
      _retryAutomatic = null;
      if (_pendingSync.pending && _autoSyncAllowed) {
        unawaited(syncData(SyncDirection.both, null));
      }
    });
  }

  @override
  SyncStateModel build() {
    ref.onDispose(pauseAutomaticSync);
    return const SyncStateModel(
      direction: SyncDirection.both,
      isSyncing: false,
      total: 0,
      count: 0,
      fileName: '',
    );
  }

  void changeState(SyncStateModel s) {
    state = s;
  }

  void _finishTransfer() {
    if (_activeTransfers > 0) return;
    changeState(state.copyWith(
      isSyncing: _syncRunning,
      direction: SyncDirection.both,
      fileName: '',
      count: 0,
      total: 0,
    ));
  }

  SyncClientBase? get _syncClient {
    if (SyncClientFactory.currentClient == null) {
      SyncClientFactory.initializeCurrentClient();
    }
    return SyncClientFactory.currentClient;
  }

  Future<void> init() async {
    final client = _syncClient;
    if (client == null) {
      AnxLog.severe('No sync client configured');
      return;
    }

    AnxLog.info('${client.protocolName}: init');
  }

  Future<void> _createSyncDir() async {
    final client = _syncClient;
    if (client == null) return;

    for (final directory in [SyncPaths.books, SyncPaths.covers]) {
      if (!await client.isExist('$directory/')) {
        await client.mkdirAll(directory);
      }
    }
  }

  Future<bool> shouldSync({bool automatic = false}) async {
    if (!Prefs().webdavStatus) {
      if (!automatic) throw const SyncFeedbackFailure(SyncFailureCode.disabled);
      return false;
    }

    if (_isReading) return _networkReady();
    if (!automatic &&
        Prefs().onlySyncWhenWifi &&
        !(await Connectivity().checkConnectivity())
            .contains(ConnectivityResult.wifi)) {
      throw const SyncFeedbackFailure(SyncFailureCode.wifiRequired);
    }
    return true;
  }

  bool get _isReading => ref.read(currentReadingProvider).isReading;

  Future<bool> _networkReady({bool silent = false}) async {
    try {
      return syncNetworkAllowed(await Connectivity().checkConnectivity(),
          onlyWifi: Prefs().onlySyncWhenWifi);
    } catch (error) {
      if (!_isReading && !silent) rethrow;
      AnxLog.warning('Sync network check unavailable: ${error.runtimeType}');
      return false;
    }
  }

  Future<void> syncData(
    SyncDirection direction,
    WidgetRef? ref, {
    SyncTrigger trigger = SyncTrigger.auto,
    bool Function()? shouldStart,
    bool immediate = false,
    Future<void>? savedReading,
  }) =>
      _runSyncData(direction, ref,
          trigger: trigger,
          shouldStart: shouldStart,
          immediate: immediate,
          savedReading: savedReading);

  Future<void> syncForLifecycle(
      {required bool background, Future<void>? savedReading}) {
    var savedSuccessfully = true;
    final saved = _pendingSync.request(
        savedReading: savedReading?.catchError((Object error) {
      savedSuccessfully = false;
      AnxLog.warning('Lifecycle progress save failed: ${error.runtimeType}');
    }));
    return _lifecycleSync = _lifecycleSync.then((_) async {
      await saved;
      if (!savedSuccessfully) return;
      await _runSyncData(SyncDirection.both, null,
          immediate: true,
          recordPending: false,
          background: background,
          lifecycleRequest: true);
    }).catchError((Object error) {
      AnxLog.warning('Lifecycle sync failed: ${error.runtimeType}');
    });
  }

  Future<void> _runSyncData(
    SyncDirection direction,
    WidgetRef? ref, {
    SyncTrigger trigger = SyncTrigger.auto,
    bool Function()? shouldStart,
    bool immediate = false,
    Future<void>? savedReading,
    bool recordPending = true,
    bool background = false,
    bool lifecycleRequest = false,
  }) async {
    if (shouldStart != null && (!shouldStart() || _syncRunning)) return;
    final automatic = trigger == SyncTrigger.auto;
    try {
      if (automatic && immediate && recordPending) {
        await _pendingSync.request(savedReading: savedReading);
      }
      await _pendingSync.ready;
    } catch (error) {
      AnxLog.warning('Sync progress save failed: ${error.runtimeType}');
      return;
    }
    if (lifecycleRequest) {
      while (_syncRunning) {
        await _syncIdle!.future;
      }
    }
    bool automaticAllowed() => _automaticSyncAllowed(background: background);
    Future<bool> networkReady() => _networkReady(silent: lifecycleRequest);
    final scheduledClient = _syncClient;
    final policy =
        scheduledClient is WebdavClient ? scheduledClient.requestPolicy : null;
    if (automatic && !automaticAllowed()) return;
    if ((_isReading || lifecycleRequest) && !await networkReady()) {
      _retryPendingSyncLater();
      return;
    }
    (Object, StackTrace)? preparationFailure;
    try {
      await policy?.prepare();
    } catch (error, stack) {
      if (!_isReading) {
        if (!background) {
          AnxToast.show(syncFailureMessage(error, chinese: _chineseFeedback));
        }
        _retryPendingSyncLater();
        return;
      }
      // Report preparation failures through the same bounded reader retry cycle.
      preparationFailure = (error, stack);
    }
    if (!identical(_automaticClient, scheduledClient) ||
        !identical(_automaticPolicy, policy)) {
      // A pending long delay for the old account must not swallow the first
      // automatic trigger after changing server/account.
      _autoStart.invalidate();
      _automaticClient = scheduledClient;
      _automaticPolicy = policy;
      _readingFeedback.reset();
    }
    if (automatic) {
      if (!automaticAllowed()) return;
      if (_syncRunning) {
        if (lifecycleRequest) {
          await _syncIdle!.future;
          return _runSyncData(direction, ref,
              immediate: immediate,
              recordPending: false,
              background: background,
              lifecycleRequest: true);
        }
        _pendingAutomatic = true;
        return;
      }
      // Foreground/exit requests supersede a reader-only or ordinary delayed start.
      if (immediate) _autoStart.invalidate();
      if (!await _autoStart.wait(
          () =>
              automaticAllowed() &&
              identical(scheduledClient, _syncClient) &&
              (scheduledClient is! WebdavClient ||
                  identical(policy, scheduledClient.requestPolicy)) &&
              (shouldStart?.call() ?? true),
          duration:
              policy?.automaticStartDelay(immediate: _pendingSync.pending) ??
                  (_pendingSync.pending
                      ? Duration.zero
                      : const Duration(seconds: 2)))) {
        _retryPendingSyncLater();
        return;
      }
    } else {
      _autoStart.invalidate();
    }
    // Covers preflight and direction selection as well as byte transfer.
    if (_syncRunning) {
      if (lifecycleRequest) {
        await _syncIdle!.future;
        return _runSyncData(direction, ref,
            immediate: immediate,
            recordPending: false,
            background: background,
            lifecycleRequest: true);
      }
      if (!automatic) _pendingManualDirection = direction;
      return;
    }
    _syncRunning = true;
    _syncIdle = Completer<void>();
    final diagnosticTimer = Stopwatch()..start();
    RuntimeDiagnostics.record(RuntimeEvent.syncStart);
    _retryAutomatic?.cancel();
    _retryAutomatic = null;
    try {
      if (!(shouldStart?.call() ?? true)) return;
      await _pendingSync.ready;
      final pendingRevision = _pendingSync.revision;
      final generation = _autoStart.generation;
      final identity = List<Object?>.of(scheduledClient?.syncIdentity ?? []);
      bool stillAllowed() =>
          (shouldStart?.call() ?? true) &&
          identical(scheduledClient, _syncClient) &&
          listEquals(identity, scheduledClient?.syncIdentity ?? []) &&
          (!automatic ||
              (automaticAllowed() && generation == _autoStart.generation));
      final completed = await _readingRetry.run(
        enabled: stillAllowed,
        reading: () => _isReading,
        networkReady: networkReady,
        policyDelay: () =>
            policy?.automaticStartDelay(immediate: true) ?? Duration.zero,
        synchronize: () async {
          final failedPreparation = preparationFailure;
          preparationFailure = null;
          if (failedPreparation != null) {
            Error.throwWithStackTrace(
                failedPreparation.$1, failedPreparation.$2);
          }
          await policy?.prepare();
          if (!stillAllowed()) return false;
          return _syncData(direction, ref,
              trigger: trigger,
              shouldStart: stillAllowed,
              background: background);
        },
      );
      if (completed) await _pendingSync.acknowledge(pendingRevision);
      RuntimeDiagnostics.record(
          completed ? RuntimeEvent.syncComplete : RuntimeEvent.syncPending,
          durationMs: diagnosticTimer.elapsedMilliseconds);
    } catch (e, stack) {
      // Declining the preview is not a failure: nothing was written, and the
      // user already received the "cancelled" confirmation.
      if (e is SyncPreviewCancelled) {
        RuntimeDiagnostics.record(RuntimeEvent.syncPending,
            durationMs: diagnosticTimer.elapsedMilliseconds);
        AnxLog.info('Sync cancelled before merge at the user\'s request');
        return;
      }
      RuntimeDiagnostics.record(RuntimeEvent.syncFailed,
          durationMs: diagnosticTimer.elapsedMilliseconds);
      // Avoid logging DioException.toString(): it can contain private URLs.
      AnxLog.warning(
          'Sync incomplete: ${syncFailureDiagnostic(e)}, automatic=$automatic',
          null,
          stack);
      // Intentional pause/cancellation is not a failed synchronization.
      // Reader failures reach here only after the bounded reconciliation retries.
      if (automatic &&
          (!automaticAllowed() || !(shouldStart?.call() ?? true))) {
        return;
      }
      if (!background &&
          (!_isReading || await networkReady()) &&
          _readingFeedback.failure(reading: _isReading)) {
        AnxToast.show(syncFailureMessage(e, chinese: _chineseFeedback));
      }
    } finally {
      _syncRunning = false;
      final idle = _syncIdle;
      _syncIdle = null;
      idle?.complete();
      changeState(state.copyWith(isSyncing: false));
      final pending = _pendingManualDirection;
      final pendingAutomatic = _pendingAutomatic;
      _pendingManualDirection = null;
      _pendingAutomatic = false;
      if (pending != null) {
        unawaited(syncData(pending, null, trigger: SyncTrigger.manual));
      } else if (pendingAutomatic && _autoSyncAllowed) {
        unawaited(
            syncData(SyncDirection.both, null, trigger: SyncTrigger.auto));
      } else {
        _retryPendingSyncLater();
      }
    }
  }

  Future<bool> _syncData(
    SyncDirection direction,
    WidgetRef? ref, {
    SyncTrigger trigger = SyncTrigger.auto,
    bool Function()? shouldStart,
    bool background = false,
  }) async {
    if (trigger == SyncTrigger.auto && !Prefs().autoSync) {
      return false;
    }

    if (!(await shouldSync(automatic: trigger == SyncTrigger.auto))) {
      return false;
    }

    final client = _syncClient;
    if (client == null) {
      throw const SyncFeedbackFailure(SyncFailureCode.notConfigured);
    }

    // Do not overlap a library sync with an active file transfer.
    if (state.isSyncing) {
      AnxLog.info('Sync already in progress, skipping');
      return false;
    }

    // Fail visibly without treating authentication/network errors as absence.
    final generation = _autoStart.generation;
    if (!await SyncPreflight().run(
      automatic: trigger == SyncTrigger.auto && !_isReading,
      enabled: () =>
          (shouldStart?.call() ?? true) &&
          Prefs().webdavStatus &&
          (trigger != SyncTrigger.auto ||
              (_automaticSyncAllowed(background: background) &&
                  generation == _autoStart.generation)),
      networkReady: () => _networkReady(silent: background),
      probe: client.ping,
    )) {
      return false;
    }
    if (!(shouldStart?.call() ?? true)) return false;
    // An offline attempt must not consume Jianguoyun's ten-minute sync interval.
    if (client is WebdavClient) {
      client.requestPolicy.syncStarted();
      await client.requestPolicy.persist();
    }
    final preview = trigger == SyncTrigger.manual &&
            Prefs().webdavStatus &&
            Prefs().syncPreviewBeforeSync
        ? _confirmPreview
        : null;
    if (Prefs().readingDataOnly) {
      changeState(state.copyWith(isSyncing: true));
      try {
        final store = RowSyncStore(await DBHelper().database);
        final old = !Prefs().progressOnly &&
                client is ICloudSyncClient &&
                Prefs().prefs.getBool('iCloudReadingSync') == true
            ? await readLegacyICloudHistory(store, client.account!)
            : null;
        final matched = await _prepareMatchedReading(store, client,
            readFullLibrary: !Prefs().progressOnly,
            progressOnly: Prefs().progressOnly);
        await matched.mergeAndPublish(
            preview: preview, legacy: old ?? const []);
        Prefs().lastUploadBookDate = DateTime.now();
        this.ref.read(syncDatabaseRevisionProvider.notifier).state++;
        this.ref.invalidate(bookListProvider);
        if (_readingFeedback.success(
            reading: _isReading,
            enabled: Prefs().syncCompletedToast && !background)) {
          AnxToast.show(syncSuccessMessage(chinese: _chineseFeedback));
        }
        return true;
      } finally {
        changeState(state.copyWith(isSyncing: false));
      }
    }
    if (preview == null) await _prepareSyncWrites();
    AnxLog.info('Sync ping success');

    // Reject future formats. Never guess which whole database should win.
    final remoteFiles = preview == null
        ? await client.safeReadDir(SyncPaths.root)
        : await client.readProps(SyncPaths.root) == null
            ? []
            : await client.readSyncDirectory(SyncPaths.root);
    for (final file in remoteFiles) {
      final match = RegExp(r'^database(\d+)\.db$').firstMatch(file.name ?? '');
      if (match != null && int.parse(match.group(1)!) > currentDbVersion) {
        throw const SyncFeedbackFailure(SyncFailureCode.newerDatabase);
      }
    }
    if (!(shouldStart?.call() ?? true)) return false;
    changeState(state.copyWith(isSyncing: true));

    _lastPreview = null;

    try {
      final assetListing = SyncAssetListing(client);
      final outcome = await syncDatabase(direction,
          assetListing: assetListing,
          preview: preview,
          hasMatchedReading: remoteFiles.any((f) =>
              f.isDir == true && f.name == MatchedReadingSync.folderName));
      final hasPendingChanges =
          outcome == RowSyncOutcome.publishedWithPendingChanges;
      if (hasPendingChanges) await _pendingSync.request();

      await syncFiles(assetListing: assetListing);
      var skippedLegacyDeletion = false;
      if (!hasPendingChanges) {
        await BookCloudDeletions.local().apply(
            client, await bookDao.selectAllBooks(),
            stillDeleted: bookDao.stillDeleted,
            onUnverified: () => skippedLegacyDeletion = true);
      }
      await DocumentReflowSync(
        client: client,
        cache: await getAnxCacheDir(),
        durableDirectory: await getAnxDataBasesDir(),
      ).sync(await bookDao.selectNotDeleteBooks());
      await WereadMetadataSync(
        client: client,
        cache: await getAnxCacheDir(),
        durableDirectory: await getAnxDataBasesDir(),
      ).sync(await bookDao.selectNotDeleteBooks());
      try {
        await BangumiMetadataSync(
          client: client,
          cache: await getAnxCacheDir(),
          durableDirectory: await getAnxDataBasesDir(),
        ).sync(await bookDao.selectNotDeleteBooks());
      } catch (_) {
        AnxLog.warning('Bangumi metadata transfer deferred');
      }
      await this
          .ref
          .read(syncStatusProvider.notifier)
          .refresh(remoteFileNames: assetListing.bookNames);

      // Reclaim only after database publication and book transfer.
      // This is recoverable maintenance; failure does not undo a good sync.
      try {
        final durableDirectory = await getAnxDataBasesDir();
        final reclaimed = await SyncMaintenanceSchedule(durableDirectory).run(
            client,
            () async => ReplacedBookFiles(
                  store: RowSyncStore(await DBHelper().database),
                  client: client,
                  cache: await getAnxCacheDir(),
                  durableDirectory: durableDirectory,
                ).reclaim());
        if (reclaimed != null) {
          AnxLog.info('Replaced-book cleanup: reclaimed=$reclaimed');
        }
      } catch (error) {
        AnxLog.warning('Replaced-book cleanup deferred: ${error.runtimeType}');
      }
      await _cleanupReplacedLocalBooks();

      imageCache.clear();
      imageCache.clearLiveImages();

      try {
        this.ref.read(bookListProvider.notifier).refresh();
        this.ref.read(groupDaoProvider.notifier).refresh();
      } catch (e) {
        AnxLog.info('Failed to refresh book list: $e');
      }

      // Backup cleanup is now handled by DatabaseSyncManager

      if (skippedLegacyDeletion) {
        AnxToast.show(_chineseFeedback
            ? '旧版云端删除请求无法核实，已保留云端文件，请核对。'
            : 'Unverified older deletion requests were skipped. Please check your cloud copies.');
      } else if (!hasPendingChanges &&
          preview != null &&
          (_lastPreview?.hasChanges ?? false) &&
          navigatorKey.currentContext != null) {
        AnxToast.show(_previewSummary(_lastPreview!));
      } else if (!hasPendingChanges &&
          _readingFeedback.success(
              reading: _isReading,
              enabled: Prefs().syncCompletedToast && !background)) {
        AnxToast.show(syncSuccessMessage(chinese: _chineseFeedback));
      }
      return !hasPendingChanges;
    } finally {
      changeState(state.copyWith(isSyncing: false));
      // _deleteBackUpDb();
    }
  }

  Future<void> _prepareSyncWrites() async {
    await _createSyncDir();

    // Materialize encrypted settings before merging, after confirmation when
    // requested, without storing plaintext keys.
    try {
      await AiSettingsSyncService().prepareLocalDatabase(
        enabled: Prefs().syncAiSettingsToWebdav,
        password: Prefs().syncAiSettingsEncryptionPassword,
      );
      for (final s3 in [false, true]) {
        await RemoteLibrarySettingsSyncService(s3: s3).prepareLocalDatabase(
          enabled: Prefs().syncAiSettingsToWebdav,
          password: Prefs().syncAiSettingsEncryptionPassword,
        );
      }
      await TranslationUsageSyncService().prepareLocalDatabase(
        enabled: Prefs().syncAiSettingsToWebdav,
        password: Prefs().syncAiSettingsEncryptionPassword,
      );
    } on AiSyncPasswordMissingException {
      AnxLog.warning('AI settings sync skipped: encryption password missing');
      rethrow;
    } catch (e) {
      AnxLog.severe(
          'Failed to prepare encrypted AI settings for sync: ${e.runtimeType}');
      throw const SyncFeedbackFailure(SyncFailureCode.encryptionFailed);
    }
  }

  List<Object?>? get cloudDeletionTarget {
    final client = _syncClient;
    if (client == null || !client.isConfigured || Prefs().readingDataOnly) {
      return null;
    }
    return List<Object?>.of(client.syncIdentity);
  }

  Future<void> queueCloudBookDeletion(
      Iterable<Book> books, List<Object?>? target) async {
    final publicBooks =
        books.where(PrivateLibrary.instance.canSyncBook).toList();
    if (publicBooks.isEmpty) return;
    final client = _syncClient;
    if (client == null ||
        target == null ||
        !listEquals(target, cloudDeletionTarget)) {
      throw StateError('Sync target changed during deletion');
    }
    await BookCloudDeletions.local().enqueue(client, publicBooks);
    await _pendingSync.request();
  }

  Future<void> syncFiles({SyncAssetListing? assetListing}) async {
    final client = _syncClient;
    if (client == null) return;

    if (Prefs().readingDataOnly) return;
    AnxLog.info('Sync: syncFiles');
    final localBooks = await bookDao.selectNotDeleteBooks();
    final allBooks = await bookDao.selectAllBooks();
    bool allowed(String path) => canSyncBookAsset(allBooks, path);
    final bookFiles = {
      for (final book in localBooks.where((book) =>
          !book.isLinked &&
          !book.isRemovedLocally &&
          PrivateLibrary.instance.canSyncBook(book) &&
          allowed(book.filePath)))
        book.filePath: book.fileFullPath
    };
    final currentBooks = bookFiles.keys.toList();
    final currentCover = localBooks
        .map((book) => book.coverPath)
        .where((path) => path.isNotEmpty && allowed(path))
        .toSet()
        .toList();
    if (currentBooks.isEmpty && currentCover.isEmpty) return;

    final listing = assetListing ?? SyncAssetListing(client);
    if (!identical(listing.client, client)) {
      throw StateError('Sync client changed during asset synchronization');
    }
    final remoteBooksName = await listing.read(SyncPaths.books, currentBooks);
    final remoteCoversName = await listing.read(SyncPaths.covers, currentCover);

    // Sync cover files
    for (var file in currentCover) {
      if (!allowed(file)) continue;
      if (!remoteCoversName.contains(file) &&
          io.File(getBasePath(file)).existsSync()) {
        await uploadFile(getBasePath(file), SyncPaths.data(file));
        listing.uploaded(file);
      }
      if (!io.File(getBasePath(file)).existsSync() &&
          remoteCoversName.contains(file) &&
          allowed(file)) {
        await downloadFile(SyncPaths.data(file), getBasePath(file));
      }
    }

    // Sync book files
    await syncBookFiles(
      client: client,
      currentPaths: currentBooks,
      listedPaths: remoteBooksName,
      canSyncPath: allowed,
      onRemotePresent: listing.uploaded,
      localFile: (path) => io.File(bookFiles[path]!),
      upload: (local, remote) async {
        await uploadFile(local, remote);
        listing.uploaded(remote.substring('${SyncPaths.root}/data/'.length));
      },
    );

    // Do not garbage-collect by absence: an offline/concurrent device can
    // still reference these files. Deletions are synchronized as tombstones;
    // Explicit replacements are reclaimed separately, AFTER successful sync,
    // with verified recovery copies. Unknown historical files remain untouched.
    if (assetListing == null) {
      await ref
          .read(syncStatusProvider.notifier)
          .refresh(remoteFileNames: listing.bookNames);
    }
  }

  Future<MatchedReadingSync> _prepareMatchedReading(
      RowSyncStore store, SyncClientBase client,
      {bool readFullLibrary = false, bool progressOnly = false}) async {
    final matched = MatchedReadingSync(store, client, await getAnxCacheDir(),
        progressOnly: progressOnly,
        durableDirectory: await getAnxDataBasesDir(),
        enabled: () =>
            Prefs().webdavStatus &&
            Prefs().progressOnly == progressOnly &&
            identical(client, _syncClient));
    final hashes = <String>{};
    final originals = <String, String>{};
    final formats = BookSourceFormat(Prefs().prefs);
    for (final book in await bookDao.selectNotDeleteBooks()) {
      if (book.md5 != null &&
          !book.isRemovedLocally &&
          PrivateLibrary.instance.canSyncBook(book) &&
          await io.File(book.fileFullPath).exists()) {
        final hash = book.md5!.toLowerCase();
        hashes.add(hash);
        final original = formats.sourceHash(book);
        if (original != null) originals[hash] = original;
      }
    }
    await matched.prepare(hashes,
        sourceHashes: originals, readFullLibrary: readFullLibrary);
    return matched;
  }

  Future<RowSyncOutcome> syncDatabase(SyncDirection direction,
      {SyncAssetListing? assetListing,
      SyncPreviewHook? preview,
      bool hasMatchedReading = false}) async {
    final client = _syncClient;
    if (client == null) {
      throw const SyncFeedbackFailure(SyncFailureCode.notConfigured);
    }
    // Existing upload/download callers now converge records safely in both
    // directions; no entry point may overwrite a whole live library.
    try {
      var prepared = preview == null;
      final store = RowSyncStore(await DBHelper().database);
      final migrateHistory = client is ICloudSyncClient &&
          Prefs().prefs.getBool('iCloudReadingSync') == true;
      final oldHistory = migrateHistory
          ? await readLegacyICloudHistory(store, client.account!)
          : const <RowSyncRecord>[];
      final matched = hasMatchedReading
          ? await _prepareMatchedReading(store, client)
          : null;
      var importHistory = true;
      final outcome = await RowSyncEngine(
        store: store,
        additionalReadingRecords: [...?oldHistory, ...?matched?.incoming],
        client: client,
        cache: await getAnxCacheDir(),
        durableDirectory: await getAnxDataBasesDir(),
        onPreview: preview == null
            ? null
            : (context) async {
                final decision = await preview(context);
                importHistory =
                    decision.resolution != SyncConflictResolution.uploadOnly;
                return decision;
              },
        beforePublish: () async {
          if (!prepared) {
            await _prepareSyncWrites();
            prepared = true;
          }
          await syncFiles(assetListing: assetListing);
        },
        beforeMerge: _createMergeBackup,
        afterMerge: () async {
          // Round records arrive before/with the time rows; reconcile derived
          // caches (current_round, cancelled-round time) before publishing.
          await ReadingRoundSync.reconcile(await DBHelper().database);
          await ConvertedBookChecksum(await DBHelper().database)
              .repairLocalBooks(
                  localFile: (path) => io.File(getBasePath(path)));
        },
      ).synchronize();
      if (migrateHistory && importHistory && oldHistory != null) {
        await Prefs().prefs.remove('iCloudReadingSync');
      }
      AnxLog.info('Row sync database outcome: ${outcome.name}');
      await _restoreAiSettingsAfterDatabaseDownload();
      // Compatibility mode may not have a database8.db at all. Completion is
      // determined by the verified transport, not the old shared file's mtime.
      Prefs().lastUploadBookDate = DateTime.now();
      return outcome;
    } finally {
      // A local merge may succeed even if a later upload fails. Refresh live
      // readers/editors in that case too; never leave stale snapshots active.
      ref.invalidate(bookNotesControllerProvider);
      ref.invalidate(bookmarkProvider);
      ref.read(syncDatabaseRevisionProvider.notifier).state++;
    }
  }

  Future<void> _createMergeBackup() async {
    final snapshot = await DBHelper.prepareUploadSnapshot();
    final cache = await getAnxCacheDir();
    final timestamp = DateTime.now().toIso8601String().replaceAll(':', '-');
    await io.File(snapshot)
        .rename(join(cache.path, 'backup_database_$timestamp.db'));
    await DatabaseSyncManager.pruneBackups();
  }

  Future<void> _restoreAiSettingsAfterDatabaseDownload() async {
    final restored =
        await AiSettingsSyncService().restoreFromDownloadedDatabase(
      enabled: Prefs().syncAiSettingsToWebdav,
      password: Prefs().syncAiSettingsEncryptionPassword,
    );
    if (restored) {
      ref.read(aiProvidersProvider.notifier).refresh();
    }
    for (final s3 in [false, true]) {
      await RemoteLibrarySettingsSyncService(s3: s3)
          .restoreFromDownloadedDatabase(
        enabled: Prefs().syncAiSettingsToWebdav,
        password: Prefs().syncAiSettingsEncryptionPassword,
      );
    }
    await TranslationUsageSyncService().restoreFromDownloadedDatabase(
      enabled: Prefs().syncAiSettingsToWebdav,
      password: Prefs().syncAiSettingsEncryptionPassword,
    );
  }

  Future<SyncClientBase> _assetTransferClient(
      SyncClientBase client, String remotePath) async {
    const prefix = '${SyncPaths.root}/data/';
    if (!remotePath.startsWith(prefix)) return client;
    final path = remotePath.substring(prefix.length);
    if (!path.startsWith('file/') && !path.startsWith('cover/')) return client;
    if (Prefs().readingDataOnly) {
      throw StateError('Book file synchronization is off');
    }
    final books = await bookDao.selectAllBooks();
    final guarded =
        PrivateBookSyncClient(client, () => canSyncBookAsset(books, path));
    guarded.check();
    return guarded;
  }

  Future<void> uploadFile(
    String localPath,
    String remotePath, [
    bool replace = true,
  ]) async {
    final configured = _syncClient;
    final client = configured == null
        ? null
        : await _assetTransferClient(configured, remotePath);
    changeState(state.copyWith(
      direction: SyncDirection.upload,
      fileName: localPath.split('/').last,
      count: 0,
      total: 0,
    ));

    if (client != null) {
      final status = ref.read(syncStatusProvider.notifier);
      var completed = false;
      _activeTransfers++;
      try {
        await status.addUploading(remotePath);
        await client.uploadFile(
          localPath,
          remotePath,
          replace: replace,
          onProgress: (sent, total) {
            changeState(state.copyWith(
              isSyncing: true,
              direction: SyncDirection.upload,
              fileName: localPath.split('/').last,
              count: sent,
              total: total,
            ));
          },
        );
        completed = true;
      } finally {
        _activeTransfers--;
        _finishTransfer();
        await status.removeUploading(remotePath, completed: completed);
      }
    } else {
      _finishTransfer();
    }
  }

  Future<void> downloadFile(String remotePath, String localPath,
      {String? expectedMd5}) async {
    final configured = _syncClient;
    if (configured == null) {
      throw const SyncFeedbackFailure(SyncFailureCode.notConfigured);
    }
    final client = await _assetTransferClient(configured, remotePath);
    _activeTransfers++;
    changeState(state.copyWith(isSyncing: true));
    var completed = false;
    try {
      await _localDownloads.ensure(io.File(localPath), expectedMd5: expectedMd5,
          download: (temporary) async {
        changeState(state.copyWith(
          isSyncing: true,
          direction: SyncDirection.download,
          fileName: remotePath.split('/').last,
          count: 0,
          total: 0,
        ));
        final status = ref.read(syncStatusProvider.notifier);
        await status.addDownloading(remotePath);
        await client.downloadFile(
          remotePath,
          temporary.path,
          onProgress: (received, total) {
            changeState(state.copyWith(
              isSyncing: true,
              direction: SyncDirection.download,
              fileName: remotePath.split('/').last,
              count: received,
              total: total,
            ));
          },
        );
      });
      completed = true;
    } finally {
      // Publish completion only after checksum verification and atomic rename.
      _activeTransfers--;
      _finishTransfer();
      await ref
          .read(syncStatusProvider.notifier)
          .removeDownloading(remotePath, completed: completed);
    }
  }

  Future<List<String>> listRemoteBookFiles() async {
    final client = _syncClient;
    if (client == null || Prefs().readingDataOnly) return [];
    // Share only an in-flight request, never a cached snapshot: a later sync
    // must still see changes made by other devices.
    if (identical(client, _remoteListClient) && _remoteBookListing != null) {
      return _remoteBookListing!;
    }
    final pending = client
        .safeReadDir(SyncPaths.books)
        .then((files) => files.map((e) => e.name!).toList());
    _remoteListClient = client;
    _remoteBookListing = pending;
    try {
      return await pending;
    } finally {
      if (identical(_remoteBookListing, pending)) _remoteBookListing = null;
    }
  }

  Future<void> downloadBook(Book book, {bool asInternalCopy = false}) async {
    try {
      await _downloadBook(book, asInternalCopy: asInternalCopy);
    } catch (e) {
      // Error handling is done in _downloadBook
    }
  }

  Future<void> releaseBook(Book book) async {
    book = await bookDao.selectBookById(book.id);
    if (Prefs().readingDataOnly || !PrivateLibrary.instance.canSyncBook(book)) {
      return;
    }
    if (book.isLinked) {
      AnxToast.show(ModuStrings.text(
          navigatorKey.currentContext!,
          '原位书籍未复制到默读，无需释放原书空间。',
          'This book is read in place; no copied book storage to release.'));
      return;
    }
    final syncStatus = await ref.read(syncStatusProvider.future);

    Future<void> deleteLocalBook() async {
      if (!PrivateLibrary.instance.canSyncBook(book)) {
        throw const PrivateBookSyncBlocked();
      }
      final client = _syncClient;
      if (client != null) {
        await WereadMetadataSync(
          client: client,
          cache: await getAnxCacheDir(),
          durableDirectory: await getAnxDataBasesDir(),
        ).sync([book]);
        try {
          await BangumiMetadataSync(
            client: client,
            cache: await getAnxCacheDir(),
            durableDirectory: await getAnxDataBasesDir(),
          ).sync([book]);
        } catch (_) {
          AnxLog.warning('Bangumi metadata transfer deferred');
        }
        await DocumentReflowSync(
          client: client,
          cache: await getAnxCacheDir(),
          durableDirectory: await getAnxDataBasesDir(),
        ).sync([book]);
      }
      if (!PrivateLibrary.instance.canSyncBook(book)) {
        throw const PrivateBookSyncBlocked();
      }
      if (Prefs().readingDataOnly) return;
      await io.File(book.fileFullPath).delete();
      await BookSources.store?.remove(book.md5, book.filePath);
    }

    Future<void> uploadBook() async {
      try {
        final remotePath = SyncPaths.data(book.filePath);
        final localPath = book.fileFullPath;
        await uploadFile(localPath, remotePath);
      } catch (e) {
        AnxToast.show(
            L10n.of(navigatorKey.currentContext!).bookSyncStatusUploadFailed);
        AnxLog.severe('Failed to upload book\n$e');
        rethrow;
      }
    }

    if (syncStatus.remoteOnly.contains(book.id)) {
      AnxToast.show(
          L10n.of(navigatorKey.currentContext!).bookSyncStatusSpaceReleased);
      return;
    } else if (syncStatus.both.contains(book.id)) {
      await deleteLocalBook();
      ref.read(syncStatusProvider.notifier).refresh();
    } else {
      try {
        await uploadBook();
        await deleteLocalBook();
      } catch (e) {
        AnxToast.show(
            L10n.of(navigatorKey.currentContext!).bookSyncStatusUploadFailed);
      }
    }
  }

  Future<void> downloadMultipleBooks(List<int> bookIds) async {
    final books = <Book>[];
    for (final id in bookIds.toSet()) {
      final book = await bookDao.selectBookById(id);
      if (PrivateLibrary.instance.canSyncBook(book)) books.add(book);
    }
    if (books.isEmpty) return;
    AnxLog.info('WebDAV: Starting download for ${books.length} remote books.');
    int successCount = 0;
    int failCount = 0;

    final client = _syncClient;
    try {
      if (client != null) {
        await client.ping();
      } else {
        throw Exception('No sync client configured');
      }
    } catch (e) {
      AnxLog.severe(
          'WebDAV connection failed before batch download, ping failed\n${e.toString()}');
      return;
    }

    await forEachBookTransfer(client, books, (book) async {
      final bookId = book.id;
      if (!PrivateLibrary.instance.canSyncBook(book)) return;
      try {
        AnxLog.info('WebDAV: Downloading book ID $bookId: ${book.title}');
        await _downloadBook(book);
        successCount++;
      } on PrivateBookSyncBlocked {
        return;
      } catch (e) {
        AnxLog.severe('WebDAV: Failed to download book ID $bookId: $e');
        failCount++;
      }
    });

    final summary = bookDownloadSummary(L10n.of(navigatorKey.currentContext!),
        success: successCount, failed: failCount);
    AnxLog.info(summary);
    AnxToast.show(summary);
  }

  Future<void> _cleanupReplacedLocalBooks() async {
    try {
      final count = await ReplacedBookFiles.reclaimLocal(
        db: await DBHelper().database,
        files: getFileDir(),
        isInUse: (path) {
          final reading = ref.read(currentReadingProvider);
          return (BookSources.store?.ownedPaths.contains(path) ?? false) ||
              (reading.isReading && reading.book?.filePath == path);
        },
      );
      if (count > 0) {
        AnxLog.info('Local replaced-book cleanup: reclaimed=$count');
      }
    } catch (error) {
      // Maintenance must not turn a successful download into an error.
      AnxLog.warning(
          'Local replaced-book cleanup deferred: ${error.runtimeType}');
    }
  }

  Future<void> _downloadBook(Book book, {bool asInternalCopy = false}) async {
    try {
      if (Prefs().readingDataOnly) {
        final context = navigatorKey.currentContext;
        if (context != null) {
          AnxToast.show(ModuStrings.text(context, '请在本机导入同一份书籍文件，即可匹配阅读记录。',
              'Import the same book file on this device to match its reading history.'));
        }
        return;
      }
      // A shelf widget can still hold the pre-replacement filename.
      book = await bookDao.selectBookById(book.id);
      if (book.isDeleted) return;
      if (!PrivateLibrary.instance.canSyncBook(book)) {
        throw const PrivateBookSyncBlocked();
      }
      if (book.isLinked && !asInternalCopy) {
        throw StateError(
            '原位书籍未上传原书，请在当前设备重新授权或普通导入。 / Add the original in place or import it on this device.');
      }
      final remotePath = SyncPaths.data(book.filePath);
      final localPath = getBasePath(book.filePath);
      await downloadFile(remotePath, localPath, expectedMd5: book.md5);
      // Metadata, OCR and old-file reclamation share state across books.
      final ready =
          _bookFinalization.then((_) => _finishBookDownload(book, localPath));
      _bookFinalization = ready.catchError((Object _) {});
      await ready;
    } on PrivateBookSyncBlocked {
      rethrow;
    } catch (e) {
      AnxToast.show(e is BookFileIntegrityException
          ? bookIntegrityFailureMessage(
              chinese: _chineseFeedback, reason: e.reason)
          : L10n.of(navigatorKey.currentContext!).bookSyncStatusDownloadFailed);
      AnxLog.severe('Failed to download book: ${syncFailureDiagnostic(e)}');
      rethrow;
    }
  }

  Future<void> _finishBookDownload(Book book, String localPath) async {
    if (!PrivateLibrary.instance.canSyncBook(book)) {
      throw const PrivateBookSyncBlocked();
    }
    await BookSources.store?.save(book.md5, book.filePath,
        kind: 'internal', locator: book.filePath);
    await _cleanupReplacedLocalBooks();
    try {
      final client = _syncClient;
      if (client != null) {
        await WereadMetadataSync(
          client: client,
          cache: await getAnxCacheDir(),
          durableDirectory: await getAnxDataBasesDir(),
        ).sync([book]);
      }
    } catch (_) {
      await _pendingSync.request();
      _retryPendingSyncLater();
      AnxLog.warning('WeRead metadata transfer deferred');
    }
    try {
      final client = _syncClient;
      if (client != null) {
        await BangumiMetadataSync(
          client: client,
          cache: await getAnxCacheDir(),
          durableDirectory: await getAnxDataBasesDir(),
        ).sync([book]);
      }
    } catch (_) {
      await _pendingSync.request();
      _retryPendingSyncLater();
      AnxLog.warning('Bangumi metadata transfer deferred');
    }
    try {
      final client = _syncClient;
      if (client != null) {
        await DocumentReflowSync(
          client: client,
          cache: await getAnxCacheDir(),
          durableDirectory: await getAnxDataBasesDir(),
        ).sync([book]);
      }
    } catch (error) {
      // Keep a successful original download; retry only its optional OCR data.
      await _pendingSync.request();
      _retryPendingSyncLater();
      AnxLog.warning(
          'Downloaded book OCR cache deferred: ${error.runtimeType}');
      AnxToast.show(ModuStrings.text(
          navigatorKey.currentContext!,
          '书籍已下载，OCR 缓存同步失败，将在下次同步重试。',
          'Book downloaded. OCR cache transfer will retry on the next sync.'));
    }
    if (DocumentReadingMode.supportsImageBook(book.filePath)) {
      try {
        await getBookMetadata(io.File(localPath),
            book: book, classificationOnly: true);
      } catch (_) {
        // Advisory detection cannot turn a successful download into a failure.
        AnxLog.warning(
            'Downloaded book classification unavailable; manual mode remains available');
      }
    }
    await ref.read(bookListProvider.notifier).refresh();
  }

  Future<bool> isCurrentEmpty() async {
    List<String> currentBooks = await bookDao.getCurrentBooks();
    List<String> currentCover = await bookDao.getCurrentCover();
    List<String> totalCurrentFiles = [...currentCover, ...currentBooks];
    return totalCurrentFiles.isEmpty;
  }

  /// Get available database backup list
  Future<List<String>> getAvailableBackups() async {
    return await DatabaseSyncManager.getAvailableBackups();
  }

  /// Show database backup management dialog
  Future<void> showBackupManagementDialog() async {
    try {
      final backups = await getAvailableBackups();
      final dialogContext = navigatorKey.currentContext;
      if (dialogContext == null || !dialogContext.mounted) return;
      // Use the same navigator route that the Cancel button dismisses.
      await showDialog<void>(
        animationStyle: AppMotion.style,
        context: dialogContext,
        builder: (context) => AlertDialog(
          title: Text(L10n.of(context).databaseBackupManagement),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(L10n.of(context).availableBackups),
                const SizedBox(height: 12),
                if (backups.isEmpty)
                  Text(
                    L10n.of(context).noBackupsAvailable,
                    style: const TextStyle(color: Colors.grey),
                  )
                else
                  SizedBox(
                    height: 200,
                    child: ListView.builder(
                      itemCount: backups.length,
                      itemBuilder: (context, index) {
                        final backup = backups[index];
                        final fileName = backup.split('/').last;
                        final timestamp = fileName
                            .replaceAll('backup_database_', '')
                            .replaceAll('.db', '');

                        return ListTile(
                          title: Text('Backup ${index + 1}'),
                          subtitle: Text(timestamp),
                          trailing: ElevatedButton(
                            onPressed: () async {
                              // Navigator.of(context).pop();
                              await _restoreFromBackup(backup);
                            },
                            child: Text(L10n.of(context).restore),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(L10n.of(context).commonCancel),
            ),
          ],
        ),
      );
    } catch (e) {
      AnxLog.severe('Failed to show backup management dialog: $e');
      AnxToast.show('Failed to get backup list: $e');
    }
  }

  /// Restore database from specified backup
  Future<void> _restoreFromBackup(String backupPath) async {
    try {
      final databasePath = await getAnxDataBasesPath();
      final localDbPath = join(databasePath, 'app_database.db');

      // Confirmation dialog
      final confirmed = await SmartDialog.show<bool>(
        builder: (context) => AlertDialog(
          title: Text(L10n.of(context).confirmRestore),
          content: Text(L10n.of(context).restoreWarning),
          actions: [
            TextButton(
              onPressed: () => SmartDialog.dismiss(result: false),
              child: Text(L10n.of(context).commonCancel),
            ),
            FilledButton(
              onPressed: () => SmartDialog.dismiss(result: true),
              child: Text(L10n.of(context).commonConfirm),
            ),
          ],
        ),
      );

      if (confirmed != true) return;

      // Execute restore
      await DBHelper.close();
      await DBHelper.cleanupWalFiles(localDbPath);
      await io.File(backupPath).copy(localDbPath);
      await DBHelper().initDB();

      // Refresh related providers
      try {
        ref.read(bookListProvider.notifier).refresh();
        ref.read(groupDaoProvider.notifier).refresh();
      } catch (e) {
        AnxLog.info('Failed to refresh providers after restore: $e');
      }

      AnxToast.show(L10n.of(navigatorKey.currentContext!).restoreSuccess);
      AnxLog.info('Database restored from backup: $backupPath');
    } catch (e) {
      AnxLog.severe('Failed to restore from backup: $e');
      AnxToast.show('Restore failed: $e');
    }
  }
}
