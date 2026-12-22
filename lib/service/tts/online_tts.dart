import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:modu_reader/utils/platform_utils.dart';
import 'package:modu_reader/models/tts_buffer_settings.dart';
import 'package:modu_reader/models/tts_role_config.dart';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/page/reading_page.dart';
import 'package:modu_reader/service/ai/langchain_runner.dart';
import 'package:modu_reader/service/tts/base_tts.dart';
import 'package:modu_reader/service/tts/deepseek_tts_backend.dart';
import 'package:modu_reader/service/tts/deepseek_wave.dart';
import 'package:modu_reader/service/tts/edge_tts_backend.dart';
import 'package:modu_reader/service/tts/openai_tts_backend.dart';
import 'package:modu_reader/service/tts/readany_compatible_tts_backend.dart';
import 'package:modu_reader/service/tts/tts_service.dart';
import 'package:modu_reader/service/tts/tts_service_provider.dart';
import 'package:modu_reader/service/tts/tts_synthesis_error.dart';
import 'package:modu_reader/service/tts/tts_provider.dart';
import 'package:modu_reader/service/tts/tts_text_filter.dart';
import 'package:modu_reader/service/tts/ai_role_preprocess.dart';
import 'package:modu_reader/service/tts/tts_role_plan.dart';
import 'package:modu_reader/service/tts/audio_mime_type.dart';
import 'package:modu_reader/service/tts/models/tts_segment.dart';
import 'package:modu_reader/service/tts/models/tts_sentence.dart';
import 'package:modu_reader/service/tts/models/tts_voice.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

class OnlineTts extends BaseTts {
  static final OnlineTts _instance = OnlineTts._internal();

  factory OnlineTts() {
    return _instance;
  }

  OnlineTts._internal();

  @visibleForTesting
  OnlineTts.forTesting({
    required Future<List<TtsSentence>> Function(int) collect,
    Future<Uint8List> Function(String)? synthesize,
    TtsServiceProvider? backend,
    Future<void> Function(TtsSegment)? play,
    AudioPlayer? player,
    AudioPlayer Function()? createPlayer,
    bool localPitch = false,
    Future<void> Function(TtsSegment)? highlight,
    Future<void> Function(TtsSentence, double)? followProgress,
  })  : assert(synthesize != null || backend != null),
        _backendOverride = backend,
        _collectOverride = collect,
        _synthesizeOverride = synthesize,
        _playOverride = play,
        _highlightOverride = highlight,
        _followProgressOverride = followProgress,
        _player = player,
        _createPlayer = createPlayer,
        _localPitchOverride = localPitch;

  Future<List<TtsSentence>> Function(int)? _collectOverride;
  Future<Uint8List> Function(String)? _synthesizeOverride;
  Future<void> Function(TtsSegment)? _playOverride;
  Future<void> Function(TtsSegment)? _highlightOverride;
  Future<void> Function(TtsSentence, double)? _followProgressOverride;
  bool _isHighlighting = false;
  String? _playbackError;
  @override
  String? get playbackError => _playbackError;

  // ============ Configuration ============
  TtsBufferSettings _settings = const TtsBufferSettings();
  int get _bufferCapacity => _settings.ahead + 1;
  int get _batchSize => _settings.concurrency;
  static const int _maxRetries = 2;
  int _nextFetchId = 0;
  static final TtsCache _audioCache = TtsCache(maxEntries: 256);
  static int get cachedAudioBytes => _audioCache.byteCount;
  static int get cachedAudioEntries => _audioCache.entryCount;
  static void clearCachedAudio() => _audioCache.clear();
  static void updateCacheRetention() {
    final minutes = Prefs().ttsBufferSettings.cacheMinutes;
    _audioCache.setRetention(minutes == 0 ? null : Duration(minutes: minutes));
  }

  void _clearSessionCacheIfNeeded() {
    if (Prefs().ttsBufferSettings.cacheMinutes == 0) clearCachedAudio();
  }

  // ============ Audio Player ============
  AudioPlayer? _player;
  AudioPlayer Function()? _createPlayer;
  bool? _localPitchOverride;
  bool get _usesLocalPitch =>
      (backend is XiaomiMimoTtsProvider ||
          backend is OpenAiTtsProvider ||
          backend is DeepSeekTtsProvider) &&
      (_localPitchOverride ?? (AnxPlatform.isAndroid || AnxPlatform.isMacOS));
  double get _synthesisPitch => _usesLocalPitch ? 1.0 : pitch;

  Future<void> _applyLocalPitch(AudioPlayer player) async {
    if (!_usesLocalPitch) return;
    await const MethodChannel('xyz.luan/audioplayers').invokeMethod<void>(
        'setPitch', {'playerId': player.playerId, 'pitch': pitch});
  }

  StreamSubscription<void>? _playerCompleteSubscription;
  StreamSubscription<Duration>? _deepSeekPositions;
  int? _deepSeekLastPositionMs;
  Future<void>? _stopping;

  // ============ Ordered Buffer ============
  // Segments are added in order; audio is fetched in background
  final List<TtsSegment> _buffer = [];
  TtsSegment? _currentSegment;
  String? _currentVoiceText;
  int _audioFetchVersion = 0; // Version counter for audio fetches
  int _cursorRevision = 0;
  bool _advancingCursor = false;
  final Set<Completer<void>> _fetchCancellations = {};
  // ============ Prefetcher State ============
  bool _isPrefetcherRunning = false;
  Completer<void>? _prefetcherCompleter;

  CancelableLangchainRunner? _roleRequest;

  // ============ Player State ============
  bool _isPlayerRunning = false;
  Completer<void>? _playerCompleter;
  Completer<void>? _playbackCompleter;

  // ============ Lifecycle ============
  late Function getHereFunction;
  late Function getNextTextFunction;
  late Function getPrevTextFunction;
  bool isInit = false;
  bool _shouldStop = false;
  int _generation = 0;
  int _commandVersion = 0;
  bool _isStarting = false;
  int _controlVersion = 0;
  Future<void> _audioControl = Future<void>.value();
  bool? _navigationPlaying;

  // ============ Backend ============
  TtsServiceProvider? _currentBackend;
  TtsServiceProvider? _backendOverride;

  TtsServiceProvider get backend {
    if (_backendOverride != null) return _backendOverride!;
    TtsService service = getTtsService(Prefs().ttsService);
    if (_currentBackend?.service != service) {
      _currentBackend = service.provider;
    }
    return _currentBackend!;
  }

  // ============ TtsStateNotifier ============
  @override
  final ValueNotifier<TtsStateEnum> ttsStateNotifier =
      ValueNotifier<TtsStateEnum>(TtsStateEnum.stopped);

  @override
  void updateTtsState(TtsStateEnum newState) {
    ttsStateNotifier.value = newState;
    if (newState == TtsStateEnum.stopped) clearBuffering();
  }

  // ============ Properties ============
  @override
  double get volume => Prefs().ttsVolume;

  @override
  set volume(double volume) {
    Prefs().ttsVolume = volume;
    final player = _player;
    if (player != null) {
      unawaited(player.setVolume(volume).catchError((Object error) {
        AnxLog.warning('TTS volume update failed: ${error.runtimeType}');
      }));
    }
  }

  @override
  double get pitch => Prefs().ttsPitch;

  @override
  set pitch(double pitch) {
    if (!pitch.isFinite || pitch < 0.5 || pitch > 2 || pitch == this.pitch) {
      return;
    }
    Prefs().ttsPitch = pitch;
    if (_usesLocalPitch) {
      final player = _player;
      final command = _commandVersion;
      unawaited(_serializeAudioControl(() async {
        if (command != _commandVersion ||
            player == null ||
            !identical(player, _player)) {
          return;
        }
        await player.setPlaybackRate(_playbackRateForSegment(_currentSegment));
        await _applyLocalPitch(player);
      }).catchError((Object error) {
        if (command == _commandVersion) _controlFailed(error);
      }));
    } else {
      _clearPendingAudio();
    }
  }

  @override
  set rate(double rate) {
    if (!rate.isFinite || rate < 0.1 || rate > 4 || rate == this.rate) return;
    final previousRate = this.rate;
    Prefs().ttsRate = rate;
    if (_buffer.any((segment) =>
        _synthesisRateFor(previousRate * segment.roleRate) !=
        _synthesisRateFor(rate * segment.roleRate))) {
      _clearPendingAudio();
    }
    if (_usesPlaybackRate) {
      // Only reuse audio at an unchanged synthesis rate, including slow roles
      // whose effective Edge rate may remain below 2x even at a high global rate.
      final player = _player;
      final command = _commandVersion;
      unawaited(_serializeAudioControl(() async {
        if (command != _commandVersion ||
            player == null ||
            !identical(player, _player) ||
            !isPlaying ||
            _playbackCompleter?.isCompleted != false) {
          return;
        }
        await player.setPlaybackRate(_playbackRateForSegment(_currentSegment));
      }).catchError((Object error) {
        if (command == _commandVersion) _controlFailed(error);
      }));
    }
  }

  @override
  double get rate => Prefs().ttsRate;

  bool get _usesPlaybackRate =>
      backend is XiaomiMimoTtsProvider ||
      backend is EdgeTtsProvider ||
      backend is OpenAiTtsProvider ||
      backend is DashScopeTtsProvider ||
      backend is DeepSeekTtsProvider;

  bool get _usesLocalSpeed =>
      backend is XiaomiMimoTtsProvider ||
      backend is OpenAiTtsProvider ||
      backend is DeepSeekTtsProvider;

  double _playbackRateFor(double rate) {
    if (!rate.isFinite) return 1.0;
    if (_usesLocalSpeed) return rate.clamp(0.1, 4.0);
    // Retain Edge's existing synthesis range. High speeds use 2x synthesis
    // plus local acceleration, rather than an unverified high-speed request.
    if (backend is EdgeTtsProvider) return rate.clamp(2.0, 4.0) / 2;
    if (backend is OpenAiTtsProvider || backend is DashScopeTtsProvider) {
      return rate.clamp(0.1, 4.0) / _synthesisRateFor(rate);
    }
    return 1.0;
  }

  double _synthesisRateFor(double rate) {
    if (_usesLocalSpeed) return 1.0;
    if (backend is EdgeTtsProvider) return rate.clamp(0.1, 2.0);
    // APIs bottom out at 0.25x; local playback supplies the remaining slowdown.
    if (backend is OpenAiTtsProvider || backend is DashScopeTtsProvider) {
      return rate.clamp(0.25, 4.0);
    }
    return rate;
  }

  /// Per-role multiplier from the multi-speaker configuration. Voices have
  /// different natural tempos, so narration and dialogue can otherwise sound
  /// like two different speeds even at the same global rate.
  double _roleRateFactor(TtsSpeakerRole? role) {
    if (role == null) return 1.0;
    final config = roleConfig;
    if (!config.enabled) return 1.0;
    return config.rateFor(role);
  }

  double _effectiveRate(TtsSpeakerRole? role) => rate * _roleRateFactor(role);

  double _playbackRateForRole(TtsSpeakerRole? role) =>
      _playbackRateFor(_effectiveRate(role));

  double _playbackRateForSegment(TtsSegment? segment) {
    final effective = rate * (segment?.roleRate ?? 1);
    final synthesized = segment?.synthesizedEffectiveRate;
    // A rate change that needs new audio applies to the next passage. Pause,
    // resume and local pitch changes must not reinterpret the active audio.
    final playbackRate = synthesized != null &&
            _synthesisRateFor(synthesized) != _synthesisRateFor(effective)
        ? segment?.playbackRate ?? _playbackRateFor(synthesized)
        : _playbackRateFor(effective);
    segment?.playbackRate = playbackRate;
    return playbackRate;
  }

  /// Exposed for tests: the effective playback rate for one speaker role.
  @visibleForTesting
  double rolePlaybackRateFor(TtsSpeakerRole role) => _playbackRateForRole(role);

  /// Exposed for tests: a preview must come out at the original speed.
  @visibleForTesting
  double previewPlaybackRateFor(double rate) => _playbackRateFor(rate);

  @visibleForTesting
  double previewSynthesisRateFor(double rate) => _synthesisRateFor(rate);

  @override
  bool get isPlaying => ttsStateNotifier.value == TtsStateEnum.playing;

  @override
  String? get currentVoiceText => _currentVoiceText;

  @override
  Future<List<TtsVoice>> getVoices() async {
    return await backend.getVoices();
  }

  // ============ Initialization ============
  @override
  Future<void> init(Function getCurrentText, Function getNextText,
      Function getPrevText) async {
    getHereFunction = getCurrentText;
    getNextTextFunction = getNextText;
    getPrevTextFunction = getPrevText;
    isInit = true;
  }

  // ============ Audio Player Management ============
  AudioContext _audioContext({required bool preview}) => AudioContext(
        android: AudioContextAndroid(
          contentType: AndroidContentType.speech,
          usageType: AndroidUsageType.media,
          stayAwake: true,
          // The reading session owns focus; a settings preview has no session.
          audioFocus: preview ? AndroidAudioFocus.gain : AndroidAudioFocus.none,
        ),
        iOS: AudioContextIOS(options: {
          if (Prefs().allowMixWithOtherAudio)
            AVAudioSessionOptions.mixWithOthers,
        }),
      );

  BytesSource _playbackSource(Uint8List bytes, double playbackRate) {
    if (AnxPlatform.isAndroid && backend is DeepSeekTtsProvider) {
      // Keep cached audio unchanged when the reader changes speed or replays.
      bytes = checkedDeepSeekWave(bytes, androidPlaybackRate: playbackRate) ??
          bytes;
    }
    if (_deepSeekPositions != null) _deepSeekLastPositionMs = null;
    return BytesSource(bytes, mimeType: ttsAudioMimeType(bytes));
  }

  Future<AudioPlayer> _ensurePlayer({bool preview = false}) async {
    if (_player != null) {
      await _player!.setAudioContext(_audioContext(preview: preview));
      return _player!;
    }
    final player = _createPlayer?.call() ?? AudioPlayer();
    try {
      await player.setReleaseMode(ReleaseMode.stop);
      await player.setPlayerMode(PlayerMode.mediaPlayer);
      await player.setAudioContext(_audioContext(preview: preview));
      await player.setVolume(volume);
      if (backend case DeepSeekTtsProvider(webSocket: true)) {
        // Some players seek to zero before emitting the completion event.
        _deepSeekPositions = player.onPositionChanged.listen((position) {
          if (identical(_player, player) && position.inMilliseconds > 0) {
            _deepSeekLastPositionMs = position.inMilliseconds;
          }
        });
      }
      _playerCompleteSubscription = player.onPlayerComplete.listen((_) {
        if (identical(_player, player) && _deepSeekPositions != null) {
          AnxLog.info('DeepSeek WebSocket playback complete '
              'lastObservedMs=${_deepSeekLastPositionMs ?? "unknown"}');
        }
        if (identical(_player, player) &&
            _playbackCompleter?.isCompleted == false) {
          _playbackCompleter!.complete();
        }
      });
      // Publish only after successful native initialization. Never reuse a
      // half-configured player on the next sentence/retry.
      _player = player;
      return player;
    } catch (_) {
      await _releasePlayer(player, null);
      rethrow;
    }
  }

  Future<void> _disposePlayer() async {
    final player = _player;
    final subscription = _playerCompleteSubscription;
    _player = null;
    _playerCompleteSubscription = null;
    await _releasePlayer(player, subscription);
  }

  Future<void> _releasePlayer(
      AudioPlayer? player, StreamSubscription<void>? subscription) async {
    final positions = _deepSeekPositions;
    _deepSeekPositions = null;
    // Detach before awaiting. A plugin failure must not retain a half-disposed
    // player or prevent subsequent cleanup/restart from the notification.
    for (final release in <Future<void> Function()>[
      if (player != null) player.stop,
      if (subscription != null) subscription.cancel,
      if (positions != null) positions.cancel,
      if (player != null) player.dispose,
    ]) {
      try {
        await release();
      } catch (error) {
        AnxLog.warning('TTS player cleanup failed: ${error.runtimeType}');
      }
    }
  }

  // ============ Buffer Management ============
  VoidCallback _trackSpeechProgress(AudioPlayer player, TtsSegment segment) {
    if (pageSource != null) return () {};
    var duration = Duration.zero;
    var lastMs = -500;
    var live = true;
    var following = false;
    final durations = player.onDurationChanged.listen((value) {
      if (live) duration = value;
    });
    final positions = player.onPositionChanged.listen((position) async {
      final ms = position.inMilliseconds;
      if (!live ||
          following ||
          !isPlaying ||
          _shouldStop ||
          !identical(_currentSegment, segment) ||
          duration.inMilliseconds <= 0 ||
          ms <= 0 ||
          ms - lastMs < 500) {
        return;
      }
      lastMs = ms;
      following = true;
      final fraction = (ms / duration.inMilliseconds).clamp(0.0, 0.999);
      try {
        if (_followProgressOverride != null) {
          await _followProgressOverride!(segment.sentence, fraction);
        } else {
          await epubPlayerKey.currentState?.ttsFollowProgress(
              cfi: segment.sentence.cfi,
              text: segment.sentence.text,
              fraction: fraction);
        }
      } catch (_) {
        // Page following is optional; cached speech must continue.
      } finally {
        following = false;
      }
    });
    return () {
      live = false;
      unawaited(durations.cancel());
      unawaited(positions.cancel());
    };
  }

  void _resetBuffer() {
    _buffer.clear();
    _currentSegment = null;
    _currentVoiceText = null;
  }

  /// Clear audio for all pending segments (not currently playing)
  /// so they will be re-fetched with new settings
  void _clearPendingAudio() {
    _audioFetchVersion++; // Increment version to invalidate in-flight fetches
    for (final segment in _buffer) {
      // Clear audio so it will be re-fetched
      segment.audio = null;
      segment.synthesizedEffectiveRate = null;
      segment.playbackRate = null;
      segment.isSilent = false;
      segment.error = null;
      segment.fetchVersion = _audioFetchVersion; // Mark with current version
    }
    AnxLog.info(
        'Cleared pending audio buffer for retry/settings update (version: $_audioFetchVersion)');
  }

  // ============ Producer: Prefetcher Loop ============
  /// Reader passages represented in the buffer. A passage split into narration
  /// and dialogue runs still counts once, so skipping the queued snapshot keeps
  /// the same boundaries as before the split.
  int get _bufferedCursorUnits =>
      _buffer.where((segment) => segment.sentence.advanceCursor).length +
      ((_currentSegment?.sentence.advanceCursor ?? false) ? 1 : 0);

  TtsRolePlan _rolePlan() {
    var config = roleConfig;
    // Do not touch the backend at all while the feature is off.
    if (!config.enabled) {
      return TtsRolePlan(config: TtsRoleConfig.disabled, fallbackVoice: '');
    }
    var fallback = '';
    final provider = backend;
    if (provider is DeepSeekTtsProvider) {
      config = config.copyWith(
        narrationVoice: provider.supportedRoleVoice(config.narrationVoice),
        dialogueVoice: provider.supportedRoleVoice(config.dialogueVoice),
      );
    }
    try {
      fallback = backend.getSelectedVoice();
    } catch (_) {
      // A missing selection surfaces as a synthesis configuration error later.
    }
    return TtsRolePlan(config: config, fallbackVoice: fallback);
  }

  Future<Map<String, TtsSpeakerRole>?> _prepareAiRoles(
    TtsRolePlan plan, {
    required int bookId,
    required String chapter,
    required String text,
  }) async {
    final request = CancelableLangchainRunner();
    _roleRequest = request;
    try {
      return await AiRolePreprocessor(
        maxChunkCharacters: plan.config.aiPreprocessMaxChars,
        preprocessProviderEnabled: plan.config.aiPreprocessProviderEnabled,
        preprocessProviderId: plan.config.aiPreprocessProviderId,
      )
          .preprocess(
        bookKey: bookId.toString(),
        chapterKey: chapter,
        chapterText: text,
        request: request,
      )
          .timeout(const Duration(seconds: 15), onTimeout: () {
        unawaited(request.cancel().catchError((Object _) {}));
        return null;
      });
    } catch (error) {
      AnxLog.warning('AI role preprocessing failed: ${error.runtimeType}');
      return null;
    } finally {
      _roleRequest = null;
    }
  }

  Future<void> _startPrefetcher() async {
    if (_isPrefetcherRunning) return;
    _isPrefetcherRunning = true;
    _prefetcherCompleter = Completer<void>();
    (int, String)? contextChapter;
    List<String> contextSentences = const [];

    try {
      while (!_shouldStop) {
        // Check for segments that need audio re-fetch (after settings change)
        final segmentsNeedingAudio =
            _buffer.where((s) => !s.isReady && !s.isSilent).toList();

        if (segmentsNeedingAudio.isNotEmpty) {
          // Re-fetch audio for segments that were cleared
          for (var i = 0; i < segmentsNeedingAudio.length; i += _batchSize) {
            if (_shouldStop) break;
            final batch =
                segmentsNeedingAudio.skip(i).take(_batchSize).toList();
            final futures =
                batch.map((segment) => _fetchAudioForSegment(segment));
            await Future.wait(futures);
          }
        }

        // Refill during playback, not only after the whole batch is exhausted.
        // The current passage and queued passages already belong to this
        // cursor, so skip them in the non-mutating reader snapshot below.
        // Count cursor units, not segments: one passage may be split into
        // narration and dialogue runs that must be skipped together.
        final queuedUnits = _bufferedCursorUnits;
        if (_advancingCursor || queuedUnits >= _bufferCapacity) {
          await Future.delayed(const Duration(milliseconds: 50));
          continue;
        }

        // Collect sentences from the reader
        final revision = _cursorRevision;
        final collected = await _collectSentences(_bufferCapacity);
        // A WebView reply may arrive after the consumer changed chapters.
        // Never append a snapshot belonging to an older reader position.
        if (_shouldStop) break;
        if (_advancingCursor || revision != _cursorRevision) continue;
        final sentences = collected.skip(queuedUnits).toList();

        if (sentences.isEmpty) {
          await Future.delayed(const Duration(milliseconds: 100));
          continue;
        }

        // Create placeholder segments in ORDER first
        final plan = _rolePlan();
        Map<String, TtsSpeakerRole>? aiRoles;
        final reader = epubPlayerKey.currentState;
        if (plan.config.aiPreprocess &&
            plan.active &&
            pageSource == null &&
            reader != null &&
            reader.mounted) {
          final chapter = (reader.book.id, reader.chapterHref);
          final text = [
            if (chapter == contextChapter) ...contextSentences,
            ...sentences.map((sentence) => sentence.text),
          ].join('\n');
          aiRoles = await _prepareAiRoles(plan,
              bookId: chapter.$1, chapter: chapter.$2, text: text);
          if (_shouldStop) break;
          if (_advancingCursor ||
              revision != _cursorRevision ||
              !reader.mounted ||
              reader != epubPlayerKey.currentState ||
              chapter != (reader.book.id, reader.chapterHref)) {
            continue;
          }
          contextChapter = chapter;
          contextSentences = AiRolePreprocessor.splitSentences(text)
              .reversed
              .take(AiRolePreprocessor.overlapSentences)
              .toList()
              .reversed
              .toList();
        } else {
          contextChapter = null;
          contextSentences = const [];
        }
        final newSegments = <TtsSegment>[];
        for (final sentence in sentences) {
          if (_shouldStop) break;
          for (final run in plan.expand(sentence, aiRoles: aiRoles)) {
            final segment = TtsSegment(
              sentence: run,
              roleRate: plan.config.enabled && run.role != null
                  ? plan.config.rateFor(run.role!)
                  : 1,
            );
            segment.fetchVersion = _audioFetchVersion;
            newSegments.add(segment);
            _buffer.add(segment); // Add in order!
          }
        }

        // Now fetch audio in batches to limit concurrency
        for (var i = 0; i < newSegments.length;) {
          if (_shouldStop) break;
          // Get the first passage ready before issuing speculative work.
          final size = i == 0 && queuedUnits == 0 ? 1 : _batchSize;
          final batch = newSegments.skip(i).take(size).toList();
          final futures =
              batch.map((segment) => _fetchAudioForSegment(segment));
          await Future.wait(futures);
          i += size;
        }
      }
    } catch (e) {
      AnxLog.severe('Prefetcher error: $e');
      if (!_shouldStop) {
        _playbackError = '朗读文本获取失败，请重试 / Could not read speech text; retry.';
        _shouldStop = true;
        updateTtsState(TtsStateEnum.paused);
      }
    } finally {
      _isPrefetcherRunning = false;
      _prefetcherCompleter?.complete();
      _prefetcherCompleter = null;
    }
  }

  Future<List<TtsSentence>> _collectSentences(int count) async {
    if (pageSource != null) return pageSource!.collect(count);
    if (_collectOverride != null) return _collectOverride!(count);
    final state = epubPlayerKey.currentState;
    if (state == null) return [];

    try {
      final sentences = await state.ttsCollectDetails(
        count: count,
        includeCurrent: true,
      );

      // Note: We do NOT call getNextTextFunction here.
      // Advancing the reader position should only happen in the player loop
      // after playback completes, to avoid interfering with highlighting.

      return sentences;
    } catch (e) {
      AnxLog.severe('Collect sentences error: $e');
      rethrow;
    }
  }

  Future<void> _fetchAudioForSegment(TtsSegment segment) async {
    if (_shouldStop) return;
    if (segment.isReady) return;

    // Punctuation-only paragraphs (such as "……") produce no speech. Keep a
    // silent segment in the ordered buffer so only the consumer advances the
    // reader cursor, including when this separator ends a chapter.
    if (isTtsSeparator(segment.sentence.text)) {
      segment.isSilent = true;
      return;
    }

    // Capture the version at the start of fetching
    final targetVersion = segment.fetchVersion;
    final fetchId = ++_nextFetchId;
    final providerId = _synthesizeOverride == null ? backend.serviceId : 'test';

    for (var attempt = 0; attempt <= _maxRetries; attempt++) {
      if (_shouldStop || segment.fetchVersion != targetVersion) return;
      if (segment.isReady) return;
      final watch = Stopwatch()..start();
      final effectiveRate = rate * segment.roleRate;
      try {
        if (_synthesizeOverride != null) {
          final bytes =
              await _untilStopped(_synthesizeOverride!(segment.sentence.text));
          if (bytes == null) return;
          if (_shouldStop || segment.fetchVersion != targetVersion) return;
          if (bytes.isEmpty) {
            throw TtsSynthesisError(
                TtsFailureReason.invalidAudio, 'Empty speech audio');
          }
          segment.audio = bytes;
          segment.synthesizedEffectiveRate = effectiveRate;
          if (attempt > 0) {
            AnxLog.info(
                'TTS fetch recovered: provider=$providerId fetch=$fetchId attempt=${attempt + 1}');
          }
          return;
        }
        final currentBackend = backend;
        // A passage may carry its own voice (narration vs quoted dialogue).
        final sentenceVoice = segment.sentence.voice;
        final voice = sentenceVoice != null && sentenceVoice.isNotEmpty
            ? sentenceVoice
            : currentBackend.getSelectedVoice();
        final synthesisRate = _synthesisRateFor(effectiveRate);
        final bytes = await _untilStopped(_audioCache
            .synthesize(
              _ProviderAdapter(
                provider: currentBackend,
                rate: synthesisRate,
                pitch: _synthesisPitch,
                voice: voice,
              ),
              TtsRequest(
                text: segment.sentence.text,
                voice: voice,
                model: currentBackend.serviceId,
                parameters: {
                  'rate': synthesisRate.toStringAsFixed(4),
                  'pitch': _synthesisPitch.toStringAsFixed(4),
                  'config': currentBackend.cacheConfiguration(),
                },
              ),
            )
            .timeout(
                currentBackend.synthesisTimeout + const Duration(seconds: 1))
            .then((audio) => audio.bytes));
        if (bytes == null) return;

        // Check if version is still valid (settings haven't changed during fetch)
        if (_shouldStop || segment.fetchVersion != targetVersion) {
          AnxLog.info(
              'Audio fetch discarded: stopped=$_shouldStop, segmentVersion=${segment.fetchVersion}, targetVersion=$targetVersion');
          return;
        }

        if (bytes.isEmpty) {
          throw TtsSynthesisError(
              TtsFailureReason.invalidAudio, 'Empty speech audio');
        } else {
          // Cache and playback share encoded bytes; consumers cannot mutate them.
          segment.audio = bytes is Uint8List
              ? bytes.asUnmodifiableView()
              : Uint8List.fromList(bytes).asUnmodifiableView();
          segment.synthesizedEffectiveRate = effectiveRate;
        }
        if (attempt > 0) {
          AnxLog.info(
              'TTS fetch recovered: provider=$providerId fetch=$fetchId attempt=${attempt + 1}');
        }
        return; // Success, exit retry loop
      } catch (e) {
        if (_shouldStop || segment.fetchVersion != targetVersion) return;
        final failure = TtsSynthesisError.classify(e);
        var delay = Duration(seconds: 1 << attempt);
        if (failure.retryAfter != null && failure.retryAfter! > delay) {
          delay = failure.retryAfter!;
        }
        // Never retry earlier than the server permits. Long cooldowns require
        // an explicit retry instead of keeping the reader waiting indefinitely.
        final retry = failure.retryable &&
            attempt < _maxRetries &&
            delay <= const Duration(seconds: 60);
        AnxLog.warning(
            'TTS fetch failed: provider=$providerId fetch=$fetchId attempt=${attempt + 1}/${_maxRetries + 1} '
            'reason=${failure.reason.name} http=${failure.statusCode ?? "none"} type=${e.runtimeType} '
            'elapsedMs=${watch.elapsedMilliseconds} retry=$retry waitMs=${retry ? delay.inMilliseconds : 0} '
            'retryAfterMs=${failure.retryAfter?.inMilliseconds ?? 0}');
        if (!retry) {
          segment.error = failure;
          return;
        }
        // Short ticks also notice settings changes, not just an explicit Stop.
        var remaining = delay;
        while (remaining > Duration.zero) {
          if (_shouldStop || segment.fetchVersion != targetVersion) return;
          final tick = remaining < const Duration(milliseconds: 50)
              ? remaining
              : const Duration(milliseconds: 50);
          await Future<void>.delayed(tick);
          remaining -= tick;
        }
      }
    }
  }

  // ============ Consumer: Player Loop ============
  // A navigation command must not wait for a remote paragraph to finish.
  // The request may still finish/cache its result, but cannot touch the old
  // cursor or playback buffer after cancellation (including late errors).
  Future<T?> _untilStopped<T>(Future<T> request) async {
    final cancellation = Completer<void>();
    _fetchCancellations.add(cancellation);
    try {
      return await Future.any<T?>([
        request,
        cancellation.future.then<T?>((_) => null),
      ]);
    } finally {
      // Do not retain every completed audio result on a session-long future.
      _fetchCancellations.remove(cancellation);
    }
  }

  Future<void> _startPlayer() async {
    if (_isPlayerRunning) return;
    _isPlayerRunning = true;
    _playerCompleter = Completer<void>();

    try {
      final audioPlayer = _playOverride == null ? await _ensurePlayer() : null;
      while (!_shouldStop) {
        if (ttsStateNotifier.value == TtsStateEnum.paused) {
          await Future.delayed(const Duration(milliseconds: 30));
          continue;
        }
        final finishBuffering = beginBuffering();
        late TtsSegment segment;
        try {
          // Wait for buffer to have a segment
          while (_buffer.isEmpty && !_shouldStop) {
            await Future.delayed(const Duration(milliseconds: 50));
          }
          if (_shouldStop) break;
          if (ttsStateNotifier.value == TtsStateEnum.paused) continue;

          // Get the FIRST segment (preserving order)
          segment = _buffer.first;

          // Wait for this segment's audio to be ready
          while (!segment.isReady && !_shouldStop) {
            await Future.delayed(const Duration(milliseconds: 30));
          }
        } finally {
          finishBuffering();
        }
        if (_shouldStop) break;
        if (ttsStateNotifier.value == TtsStateEnum.paused) continue;
        if (segment.error != null) {
          _playbackError =
              '语音生成失败，已保留当前位置，请重试 / Speech synthesis failed; retry this sentence.';
          _shouldStop = true;
          updateTtsState(TtsStateEnum.paused);
          break;
        }

        // Now remove it from buffer
        _buffer.removeAt(0);
        _currentSegment = segment;
        _currentVoiceText = segment.sentence.text;

        // Presentation must never gate audio on a suspended/background WebView.
        unawaited(_highlightSegment(segment));
        if (_shouldStop) break;

        // Silent separators still pass through the normal pause/stop and
        // cursor-advance path below, but never reach the audio player.
        if (!segment.isSilent) {
          _playbackCompleter = Completer<void>();

          try {
            if (_playOverride != null) {
              await _playOverride!(segment);
            } else {
              // Each role has its own multiplier, so compute the rate for this
              // segment instead of reusing the global playback rate.
              final playbackRate = _playbackRateForSegment(segment);
              if (_usesPlaybackRate) {
                await audioPlayer!.setPlaybackRate(playbackRate);
              }
              await _applyLocalPitch(audioPlayer!);
              final stopTracking = _trackSpeechProgress(audioPlayer, segment);
              try {
                await audioPlayer
                    .play(_playbackSource(segment.audio!, playbackRate));
                // A new source resets MediaEngine's playback rate on Windows.
                // Re-apply it after play() so the next sentence keeps the
                // speed shown in the slider.
                if (_usesPlaybackRate) {
                  await audioPlayer.setPlaybackRate(playbackRate);
                }
                await _playbackCompleter!.future;
              } finally {
                stopTracking();
              }
            }
          } catch (e) {
            AnxLog.severe('Playback error: $e');
            if (!_shouldStop) {
              _buffer.insert(0, segment);
              _playbackError =
                  '音频播放失败，请重试 / Audio playback failed; retry this sentence.';
              _shouldStop = true;
              updateTtsState(TtsStateEnum.paused);
            }
          }
        }

        _playbackCompleter = null;
        if (!segment.isSilent && segment.sentence.endsParagraph) {
          // Short cancellable ticks keep Stop/Next responsive even at 3s.
          // Paused time does not consume the remaining paragraph pause.
          var remaining = _settings.paragraphPauseMs;
          while (remaining > 0 && !_shouldStop) {
            final step = remaining < 30 ? remaining : 30;
            final paused = ttsStateNotifier.value == TtsStateEnum.paused;
            await Future<void>.delayed(Duration(milliseconds: step));
            if (!paused && ttsStateNotifier.value != TtsStateEnum.paused) {
              remaining -= step;
            }
          }
        }
        // Advance reader position. A passage split into several voices advances
        // only once, on its final run.
        if (!_shouldStop && segment.sentence.advanceCursor) {
          while (
              ttsStateNotifier.value == TtsStateEnum.paused && !_shouldStop) {
            await Future.delayed(const Duration(milliseconds: 30));
          }
          if (!_shouldStop) {
            _advancingCursor = true;
            dynamic next;
            try {
              next = await waitForSpeechInput<dynamic>(
                  () => getNextTextFunction());
            } finally {
              _cursorRevision++;
              _advancingCursor = false;
            }
            if (next == null || (next is String && next.trim().isEmpty)) {
              _shouldStop = true;
              updateTtsState(TtsStateEnum.stopped);
            }
          }
        }
        _currentSegment = null;
      }
    } catch (e) {
      AnxLog.severe('Player loop error: $e');
      if (!_shouldStop) {
        _playbackError = '朗读定位失败，请重试 / Reader navigation failed; retry.';
        _shouldStop = true;
        updateTtsState(TtsStateEnum.paused);
      }
    } finally {
      _isPlayerRunning = false;
      if (ttsStateNotifier.value == TtsStateEnum.stopped) {
        _clearSessionCacheIfNeeded();
      }
      _playerCompleter?.complete();
      _playerCompleter = null;
    }
  }

  Future<void> _highlightSegment(TtsSegment segment) async {
    if (pageSource != null) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    if (_isHighlighting) return;
    _isHighlighting = true;
    try {
      if (_highlightOverride != null) {
        await _highlightOverride!(segment);
      } else {
        final state = epubPlayerKey.currentState;
        final cfi = segment.sentence.cfi;
        if (state == null || cfi == null || cfi.isEmpty) return;
        await state.ttsHighlightByCfi(cfi);
      }
    } catch (_) {
      // Visual feedback is optional; speech/navigation owns the cursor.
    } finally {
      _isHighlighting = false;
    }
  }

  // ============ Public API ============
  @override
  Future<void> speak({String? content}) async {
    final stopping = _stopping;
    if (stopping != null) await stopping;
    if (_isPlayerRunning || _isStarting) return;
    // Freeze buffer boundaries for this run; changing settings while paused
    // must not reinterpret queued CFIs or skip/repeat part of a paragraph.
    if (content == null) _settings = Prefs().ttsBufferSettings;
    updateCacheRetention();
    _isStarting = true;
    final generation = ++_generation;
    // A naturally ended/failed producer may still be finishing its current
    // request. Do not revive that old loop by clearing the stop flag early.
    if (_shouldStop) await _prefetcherCompleter?.future;
    if (generation != _generation) return;
    _shouldStop = false;
    _playbackError = null;
    updateTtsState(TtsStateEnum.playing);

    // Sync to current location first
    dynamic here;
    try {
      here =
          content ?? await waitForSpeechInput<dynamic>(() => getHereFunction());
    } catch (error) {
      if (generation == _generation) {
        AnxLog.warning(
            'TTS online reader initialization failed: ${error.runtimeType}');
        _shouldStop = true;
        _playbackError = '朗读初始化失败，请重试 / Could not start reading; retry.';
        updateTtsState(TtsStateEnum.paused);
      }
      return;
    } finally {
      if (generation == _generation) _isStarting = false;
    }
    if (_shouldStop || generation != _generation) return;
    if (here is String && here.trim().isEmpty) {
      _shouldStop = true;
      updateTtsState(TtsStateEnum.stopped);
      return;
    }

    // Start both loops
    unawaited(_startPrefetcher());
    await _startPlayer();
  }

  @override
  Future<void> stop({bool forNavigation = false}) async {
    pageSource?.cancelAdvance();
    if (!forNavigation) {
      _navigationPlaying = null;
      // Explicit Stop wins even when navigation is already cleaning up.
      updateTtsState(TtsStateEnum.stopped);
    }
    ++_commandVersion;
    final pending = _stopping;
    if (pending != null) return pending;
    final operation = _stop(forNavigation: forNavigation);
    _stopping = operation;
    try {
      await operation;
    } finally {
      _stopping = null;
    }
  }

  Future<void> _stop({bool forNavigation = false}) async {
    ++_generation;
    _isStarting = false;
    _shouldStop = true;
    _playbackError = null;
    clearBuffering();
    final roleRequest = _roleRequest;
    if (roleRequest != null) {
      unawaited(roleRequest.cancel().catchError((Object _) {}));
    }
    for (final cancellation in _fetchCancellations.toList()) {
      if (!cancellation.isCompleted) cancellation.complete();
    }
    updateTtsState(forNavigation ? TtsStateEnum.paused : TtsStateEnum.stopped);

    // Complete any pending playback
    if (_playbackCompleter?.isCompleted == false) {
      _playbackCompleter!.complete();
    }

    // Wait for loops to finish
    await _prefetcherCompleter?.future;
    await _playerCompleter?.future;

    // Cleanup
    await _disposePlayer();
    _resetBuffer();
    _clearSessionCacheIfNeeded();
  }

  @override
  Future<void> pause() async {
    if (_navigationPlaying != null) _navigationPlaying = false;
    updateTtsState(TtsStateEnum.paused);
    final command = _commandVersion;
    final control = ++_controlVersion;
    try {
      await _serializeAudioControl(() async {
        if (command != _commandVersion || control != _controlVersion) return;
        await _player?.pause();
      });
    } catch (error) {
      if (command == _commandVersion && control == _controlVersion) {
        _controlFailed(error);
      }
    }
  }

  // Serialize native controls, not the lifetime of the speech loop. The last
  // requested state wins even when Android completes pause/resume out of order.
  Future<void> _serializeAudioControl(Future<void> Function() action) {
    final operation = _audioControl.then((_) => action());
    _audioControl =
        operation.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return operation;
  }

  @override
  Future<void> resume() async {
    if (_navigationPlaying != null) {
      _navigationPlaying = true;
      return;
    }
    final command = _commandVersion;
    final control = ++_controlVersion;
    Future<void>? playback;
    try {
      await _serializeAudioControl(() async {
        if (command != _commandVersion || control != _controlVersion) return;
        final stopping = _stopping;
        if (stopping != null) await stopping;
        if (command != _commandVersion || control != _controlVersion) return;
        if (_shouldStop && _playbackError == null && !_isPlayerRunning) {
          // Manual navigation while paused has a cursor but no active player.
          playback = speak(content: _currentVoiceText);
        } else if (_shouldStop && _playbackError != null) {
          await _prefetcherCompleter?.future;
          await _playerCompleter?.future;
          if (command != _commandVersion || control != _controlVersion) return;
          await _disposePlayer();
          if (command != _commandVersion || control != _controlVersion) return;
          _currentSegment = null;
          _clearPendingAudio();
          _playbackError = null;
          _shouldStop = false;
          updateTtsState(TtsStateEnum.playing);
          unawaited(_startPrefetcher());
          playback = _startPlayer();
        } else {
          // A completed source remains loaded in the native player. Resuming
          // it while the consumer waits for the reader/next audio can replay
          // the previous sentence. Only resume an unfinished active segment;
          // otherwise restore the loop state and let it play the next source.
          if (!_isPlayerRunning || _playbackCompleter?.isCompleted == false) {
            // Keep the active role's multiplier across pause/resume.
            final playbackRate = _playbackRateForSegment(_currentSegment);
            if (_usesPlaybackRate) {
              await _player?.setPlaybackRate(playbackRate);
            }
            await _player?.resume();
            if (_usesPlaybackRate) {
              await _player?.setPlaybackRate(playbackRate);
            }
          }
          if (command == _commandVersion && control == _controlVersion) {
            updateTtsState(TtsStateEnum.playing);
          }
        }
      });
    } catch (error) {
      if (command == _commandVersion && control == _controlVersion) {
        _controlFailed(error);
      }
    }
    // The lock covers recovery only, not the duration of the resumed audio.
    // A later pause must still be resumable while this future is running.
    if (playback != null) await playback;
  }

  void _controlFailed(Object error) {
    _playbackError =
        '音频控制失败，已保留当前位置，请重试 / Audio control failed; retry this sentence.';
    _shouldStop = true;
    final segment = _currentSegment;
    if (segment != null && !_buffer.contains(segment)) {
      _buffer.insert(0, segment);
    }
    if (_playbackCompleter?.isCompleted == false) {
      _playbackCompleter!.complete();
    }
    updateTtsState(TtsStateEnum.paused);
    AnxLog.warning('TTS player control failed: ${error.runtimeType}');
  }

  @override
  Future<void> prev({FutureOr<dynamic> Function()? locate}) async {
    await _navigate(locate ?? () => getPrevTextFunction());
  }

  @override
  Future<void> next({FutureOr<dynamic> Function()? locate}) async {
    await _navigate(locate ?? () => getNextTextFunction());
  }

  @override
  Future<void> restart() async {
    await _navigate(() => getHereFunction());
  }

  Future<void> _navigate(FutureOr<dynamic> Function() locate) async {
    _navigationPlaying ??= isPlaying;
    final previousText = _currentVoiceText;
    final stopping = stop(forNavigation: true);
    final command = _commandVersion;
    await stopping;
    if (command != _commandVersion) return;
    try {
      final text = await locate();
      if (command != _commandVersion) return;
      final wasPlaying = _navigationPlaying == true;
      _navigationPlaying = null;
      if (text is String && text.isNotEmpty) {
        _currentVoiceText = text;
        if (wasPlaying) {
          await speak(content: text);
        } else {
          updateTtsState(TtsStateEnum.paused);
        }
      } else {
        _currentVoiceText = previousText;
      }
    } catch (error) {
      if (command != _commandVersion) return;
      _navigationPlaying = null;
      _playbackError = '朗读定位失败，请重试 / Reader navigation failed; retry.';
      updateTtsState(TtsStateEnum.paused);
      AnxLog.warning('TTS navigation failed: ${error.runtimeType}');
    }
  }

  /// For testing a specific voice in settings.
  ///
  /// A preview always speaks at the original 1.0x speed: the reader rate is a
  /// playback preference, and hearing the sample at 2.5x says nothing about the
  /// voice. Pitch still follows the user's setting.
  Future<void> speakWithVoice(String content, String voice,
      {double? rate}) async {
    await stop();
    final audioPlayer = await _ensurePlayer(preview: true);
    final previewRate = rate ?? this.rate;
    final synthesisRate = _synthesisRateFor(previewRate);
    final playbackRate = _playbackRateFor(previewRate);

    final bytes =
        await backend.speak(content, voice, synthesisRate, _synthesisPitch);
    if (bytes.isNotEmpty) {
      final source = _playbackSource(bytes, playbackRate);
      if (_usesPlaybackRate) {
        await audioPlayer.setPlaybackRate(playbackRate);
      }
      await _applyLocalPitch(audioPlayer);
      await audioPlayer.play(source);
      if (_usesPlaybackRate) {
        // play() installs a new source and resets the native rate.
        await audioPlayer.setPlaybackRate(playbackRate);
      }
    }
  }

  @override
  Future<void> dispose() async {
    await stop();
    isInit = false;
  }
}

class _ProviderAdapter implements TtsProvider {
  const _ProviderAdapter({
    required this.provider,
    required this.rate,
    required this.pitch,
    required this.voice,
  });

  final TtsServiceProvider provider;
  final double rate;
  final double pitch;
  final String voice;

  @override
  Future<TtsAudioChunk> synthesize(TtsRequest request) async {
    // Bound the operation inside the cache too: a timed-out shared request
    // must be removed from its in-flight map so retry can issue a fresh one.
    final bytes = await provider
        .speak(request.text, voice, rate, pitch)
        .timeout(provider.synthesisTimeout);
    return TtsAudioChunk(bytes: bytes, mimeType: ttsAudioMimeType(bytes));
  }
}
