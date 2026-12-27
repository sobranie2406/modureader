import 'dart:async';
import 'package:modu_reader/page/reading_page.dart';
import 'package:modu_reader/utils/platform_utils.dart';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/tts_role_config.dart';
import 'package:modu_reader/service/ai/langchain_runner.dart';
import 'package:modu_reader/service/tts/base_tts.dart';
import 'package:modu_reader/service/tts/ai_role_preprocess.dart';
import 'package:modu_reader/service/tts/models/tts_sentence.dart';
import 'package:modu_reader/service/tts/models/tts_voice.dart';
import 'package:modu_reader/service/tts/system_voice_identity.dart';
import 'package:modu_reader/service/tts/system_tts_support.dart';
import 'package:modu_reader/service/tts/tts_role_plan.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, visibleForTesting, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

class SystemTts extends BaseTts {
  static final SystemTts _instance = SystemTts._internal();

  factory SystemTts() {
    return _instance;
  }

  SystemTts._internal();

  @visibleForTesting
  SystemTts.forTesting(
      {required bool supported,
      Duration startTimeout = const Duration(seconds: 60)})
      : _supportedOverride = supported,
        _startTimeout = startTimeout;

  Duration _startTimeout = const Duration(seconds: 60);
  VoidCallback? _cancelNativeSpeech;

  bool? _supportedOverride;
  bool get isSupported => _supportedOverride ?? supportsSystemTts();

  void _requireSupport() {
    if (!isSupported) {
      throw UnsupportedError(systemTtsUnsupportedMessage(chinese: true));
    }
  }

  final FlutterTts flutterTts = FlutterTts();

  /// Test seam: replaces the AI role lookup for upcoming passages.
  @visibleForTesting
  Future<Map<String, TtsSpeakerRole>?> Function(
      TtsRoleConfig config, String paragraph)? aiRoleOverride;

  static const double _minRate = 0.1;
  static const double _maxRate = 4.0;

  String? _currentVoiceText;
  CancelableLangchainRunner? _roleRequest;
  String? _aiChapterKey;
  final Map<String, TtsSpeakerRole> _aiRoles = {};
  final List<String> _aiContext = [];

  bool _hasExplicitVoice = false;
  int _generation = 0;
  Future<void>? _running;
  Future<dynamic>? _pendingAdvance;
  Future<dynamic>? _resumeAfterAdvance;
  String? _playbackError;

  @override
  String? get playbackError => _playbackError;

  bool restarting = false;

  late Function getHereFunction;
  late Function getNextTextFunction;
  late Function getPrevTextFunction;

  @override
  final ValueNotifier<TtsStateEnum> ttsStateNotifier =
      ValueNotifier<TtsStateEnum>(TtsStateEnum.stopped);

  @override
  void updateTtsState(TtsStateEnum newState) {
    ttsStateNotifier.value = newState;
    if (newState == TtsStateEnum.stopped) clearBuffering();
  }

  bool get isIOS => AnxPlatform.isIOS;
  bool get isAndroid => AnxPlatform.isAndroid;
  bool get isWindows => AnxPlatform.isWindows;
  bool get isWeb => kIsWeb;

  @override
  double get volume => Prefs().ttsVolume;

  @override
  set volume(double volume) {
    Prefs().ttsVolume = volume;
    restart();
  }

  @override
  double get pitch => Prefs().ttsPitch;

  @override
  set pitch(double pitch) {
    if (!pitch.isFinite || pitch < 0.5 || pitch > 2 || pitch == this.pitch) {
      return;
    }
    Prefs().ttsPitch = pitch;
    restart();
  }

  @override
  double get rate => Prefs().ttsRate;

  @override
  set rate(double rate) {
    if (!rate.isFinite || rate < 0.1 || rate > 4 || rate == this.rate) return;
    Prefs().ttsRate = rate;
    restart();
  }

  @override
  bool get isPlaying => ttsStateNotifier.value == TtsStateEnum.playing;

  @override
  String? get currentVoiceText => _currentVoiceText;

  @override
  Future<void> init(Function getCurrentText, Function getNextText,
      Function getPrevText) async {
    getHereFunction = getCurrentText;
    getNextTextFunction = getNextText;
    getPrevTextFunction = getPrevText;

    // Opening a book must not fail just because no supported voice service
    // has been chosen. Report the actionable error only when playing.
    if (!isSupported) return;

    await setAwaitOptions();

    // Await one utterance, then advance once. Native start/completion callbacks
    // must not enqueue or move the reader independently.
  }

  Future<void> setAwaitOptions() async {
    _requireSupport();
    await flutterTts.awaitSpeakCompletion(true);
    if (isAndroid) {
      await flutterTts.awaitSynthCompletion(true);
      await flutterTts.setQueueMode(0);
    }
  }

  /// Android's plugin reports native onError separately without resolving the
  /// pending awaitSpeakCompletion result. Race that event, not speech duration.
  ///
  /// [progressText] is the reader passage this utterance belongs to. A role
  /// split speaks several sub-runs of one passage; the reader cursor/highlight
  /// still points at the whole passage, so progress offsets are rebased onto it.
  Future<dynamic> _speakNative(String text,
      {String? progressText, int progressOffset = 0}) async {
    final signal = Completer<dynamic>();
    final finishBuffering = beginBuffering();
    final watch = Stopwatch()..start();
    var live = true;
    var started = false;
    void cancel() {
      if (!signal.isCompleted) signal.complete(0);
    }

    _cancelNativeSpeech = cancel;
    final timer = Timer(_startTimeout, () {
      if (live && !started && !signal.isCompleted) {
        signal.completeError(TimeoutException('System speech did not start'));
      }
    });
    final slowStart = Timer(const Duration(seconds: 5), () {
      if (live && !started) {
        AnxLog.warning('TTS system waiting for native audio start');
      }
    });
    flutterTts.setStartHandler(() {
      if (!live) return;
      started = true;
      timer.cancel();
      slowStart.cancel();
      finishBuffering();
      if (watch.elapsedMilliseconds >= 5000) {
        AnxLog.info(
            'TTS system audio started; elapsedMs=${watch.elapsedMilliseconds}');
      }
    });
    var lastProgressMs = -500;
    flutterTts.setProgressHandler((spoken, start, end, word) {
      final paragraph = progressText ?? text;
      if (pageSource != null ||
          !live ||
          !isPlaying ||
          spoken != text ||
          paragraph != _currentVoiceText ||
          watch.elapsedMilliseconds - lastProgressMs < 500) {
        return;
      }
      lastProgressMs = watch.elapsedMilliseconds;
      unawaited(epubPlayerKey.currentState
          ?.ttsFollowProgress(text: paragraph, offset: progressOffset + start));
    });
    flutterTts.setErrorHandler((message) {
      if (!live || signal.isCompleted) return;
      // Only record the numeric native code, never plugin text/book content.
      final code =
          RegExp(r' - (-?\d+)$').firstMatch(message.toString())?.group(1);
      AnxLog.warning(
          'TTS system native error; provider=system reason=native code=${code ?? "unknown"}');
      signal.completeError(PlatformException(code: 'system_tts_error'));
    });
    try {
      return await Future.any<dynamic>([
        Future<dynamic>.sync(() => flutterTts.speak(text)),
        signal.future,
      ]);
    } catch (_) {
      live = false;
      // Release the plugin's retained result before allowing another utterance.
      if (identical(_cancelNativeSpeech, cancel)) {
        try {
          await flutterTts.stop().timeout(const Duration(seconds: 2));
        } catch (error) {
          AnxLog.warning('TTS system cleanup failed: ${error.runtimeType}');
        }
      }
      rethrow;
    } finally {
      live = false;
      timer.cancel();
      slowStart.cancel();
      finishBuffering();
      if (identical(_cancelNativeSpeech, cancel)) {
        _cancelNativeSpeech = null;
        flutterTts.setStartHandler(() {});
        flutterTts.setErrorHandler((_) {});
      }
    }
  }

  Future<List> _installedVoices() async {
    try {
      final voices = await flutterTts.getVoices;
      if (voices is List) return voices;
    } catch (_) {
      // A transient lookup failure should not interrupt narration.
    }
    return const [];
  }

  Future<bool> _applyVoice(String id, List voices) async {
    if (id.isEmpty) return false;
    final voice = findSystemVoice(voices, id);
    if (voice == null) return false;
    try {
      final selected = await flutterTts.setVoice({
        'name': voice['name'],
        'locale': voice['locale'],
      });
      if (selected == 0) return false;
      _hasExplicitVoice = true;
      final canonical = systemVoiceId(voice);
      if (id != canonical && Prefs().getTtsVoiceModel('system') == id) {
        Prefs().setTtsVoiceModel('system', canonical);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _applyRunVoice(
      String voice, String selected, List voices) async {
    if (await _applyVoice(voice, voices)) return;
    if (selected != voice && await _applyVoice(selected, voices)) return;
    if (!_hasExplicitVoice) return;

    // Both Apple plugins remember the last voice's language. setLanguage
    // resets both fields, whereas iOS clearVoice only clears the voice.
    if (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      final locale = WidgetsBinding.instance.platformDispatcher.locale;
      final language = locale.languageCode;
      final region = locale.countryCode;
      for (final tag in [if (region != null) '$language-$region', language]) {
        try {
          if (await flutterTts.setLanguage(tag) == 1) {
            _hasExplicitVoice = false;
            return;
          }
        } catch (_) {
          // The installed language may only match the shorter tag.
        }
      }
    }
    try {
      if (await flutterTts.clearVoice() == 1) _hasExplicitVoice = false;
    } catch (_) {
      // Keep speaking if this platform cannot restore its default voice.
    }
  }

  void _cancelRoleRequest() {
    final request = _roleRequest;
    if (request != null) {
      unawaited(request.cancel().catchError((Object _) {}));
    }
  }

  double _nativeRate(double speed) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return speed;

    // AVSpeechUtterance uses 0.5 for normal speech. Measured iOS voices
    // span roughly 0.55x–1x below that midpoint and 1x–4x above it.
    final span = speed < 1.0 ? 0.45 : 3.0;
    return (0.5 + 0.5 * (speed - 1.0) / span).clamp(0.0, 1.0).toDouble();
  }

  /// For testing a specific voice in settings (matching OnlineTts API).
  /// A preview always speaks at the original 1.0x speed so the sample reflects
  /// the voice rather than the reader's playback preference.
  Future<void> speakWithVoice(String content, String voiceShortName,
      {double? rate}) async {
    _requireSupport();
    await stop();
    await flutterTts.setVolume(volume);
    await flutterTts.setSpeechRate(_nativeRate(rate ?? this.rate));
    await flutterTts.setPitch(pitch);
    await _applyRunVoice(voiceShortName, '',
        voiceShortName.isEmpty ? const [] : await _installedVoices());
    await setAwaitOptions();
    await _speakNative(content);
  }

  @override
  Future<void> speak({String? content}) async {
    _requireSupport();
    if (_running != null) return _running!;
    final generation = ++_generation;
    _playbackError = null;
    final continuous = isPlaying;
    final run = _speakLoop(generation, content, continuous);
    _running = run;
    return run.whenComplete(() {
      if (identical(_running, run)) _running = null;
    });
  }

  Future<void> _speakLoop(
      int generation, String? content, bool continuous) async {
    bool active() => generation == _generation && (!continuous || isPlaying);
    try {
      await setAwaitOptions();
      if (!active()) return;
      final initial = content ??
          _currentVoiceText ??
          await waitForSpeechInput<dynamic>(() => getHereFunction());
      if (!active()) return;
      _currentVoiceText = initial as String?;
      while (active() && (_currentVoiceText?.trim().isNotEmpty ?? false)) {
        final paragraph = _currentVoiceText!;
        final runs = await _planRuns(paragraph, generation);
        if (!active()) return;
        // Query once per passage, so a newly installed voice is picked up
        // without repeating a platform round trip at every quote.
        final selected = Prefs().getTtsVoiceModel('system');
        final voices = selected.isNotEmpty ||
                runs.any((run) => run.voice?.isNotEmpty == true)
            ? await _installedVoices()
            : const [];
        var searchFrom = 0;
        for (final run in runs) {
          if (!active()) return;
          final found = paragraph.indexOf(run.text, searchFrom);
          final runOffset = found >= 0 ? found : searchFrom;
          if (found >= 0) searchFrom = found + run.text.length;
          await _applyRunSettings(run, selected, voices);
          if (!active()) return;
          final result = await _speakNative(run.text,
              progressText: paragraph, progressOffset: runOffset);
          if (!active()) return;
          if (result == 0) throw StateError('System speech failed');
        }
        if (!continuous) return;
        final advancing =
            waitForSpeechInput<dynamic>(() => getNextTextFunction());
        _pendingAdvance = advancing;
        final next = await advancing;
        if (identical(_pendingAdvance, advancing)) _pendingAdvance = null;
        if (!active()) return;
        _currentVoiceText = next as String?;
      }
      if (active() && continuous) updateTtsState(TtsStateEnum.stopped);
    } catch (error) {
      if (active()) {
        AnxLog.warning(
            'TTS system playback failed: provider=system reason=${error is TimeoutException ? "timeout" : "native"} type=${error.runtimeType} retained=true');
        _pendingAdvance = null;
        _playbackError = error is PlatformException &&
                error.code == 'windows_tts_unavailable'
            ? 'Windows 系统朗读不可用，请检查或安装系统语音包，或切换在线朗读。已保留当前位置。'
            : error is TimeoutException
                ? '系统语音未开始播放，已保留当前位置。请检查语音引擎和网络后重试 / System speech did not start; check the engine and network, then retry.'
                : '朗读失败，已保留当前位置，请重试 / Speech failed; retry from this sentence.';
        updateTtsState(TtsStateEnum.paused);
      }
      if (!continuous) rethrow;
    }
  }

  /// Applies the per-role voice and effective speed right before one utterance.
  Future<void> _applyRunSettings(
      TtsSentence run, String selected, List voices) async {
    final config = roleConfig;
    var effectiveRate = rate;
    if (config.enabled && run.role != null) {
      effectiveRate = (rate * config.rateFor(run.role!))
          .clamp(_minRate, _maxRate)
          .toDouble();
    }
    await flutterTts.setVolume(volume);
    await flutterTts.setSpeechRate(_nativeRate(effectiveRate));
    await flutterTts.setPitch(pitch);
    await _applyRunVoice((run.voice ?? '').trim(), selected, voices);
  }

  /// Splits one reader passage into narration/dialogue runs for this backend.
  /// A disabled configuration returns the untouched single-voice utterance.
  Future<List<TtsSentence>> _planRuns(String paragraph, int generation) async {
    final config = roleConfig;
    final sentence = TtsSentence(text: paragraph);
    if (!config.enabled) return [sentence];
    final plan = TtsRolePlan(
      config: config,
      fallbackVoice: Prefs().getTtsVoiceModel('system'),
    );
    if (!plan.active) return plan.expand(sentence);
    Map<String, TtsSpeakerRole>? aiRoles;
    if (config.aiPreprocess) {
      aiRoles = await _aiRolesFor(config, paragraph, generation);
      if (generation != _generation) return const [];
    }
    return plan.expand(sentence, aiRoles: aiRoles);
  }

  /// Optional AI pre-pass for the text about to be spoken. Labels are cached
  /// across the upcoming batch; any failure returns null so the quote-stack
  /// splitter takes over for that passage.
  Future<Map<String, TtsSpeakerRole>?> _aiRolesFor(
      TtsRoleConfig config, String paragraph, int generation) async {
    final override = aiRoleOverride;
    if (override != null) {
      try {
        return await override(config, paragraph);
      } catch (_) {
        return null;
      }
    }
    if (pageSource != null) return null;
    final reader = epubPlayerKey.currentState;
    if (reader == null || !reader.mounted) return null;
    final chapterKey = '${reader.book.id}|${reader.chapterHref}';
    if (_aiChapterKey != chapterKey) {
      _aiChapterKey = chapterKey;
      _aiRoles.clear();
      _aiContext.clear();
    }
    if (_aiRolesCover(paragraph)) return _aiRoles;
    final request = CancelableLangchainRunner();
    _roleRequest = request;
    try {
      final collected =
          await reader.ttsCollectDetails(count: 6, includeCurrent: true);
      if (generation != _generation || request.isCancelled) return null;
      final collectedTexts = collected
          .map((sentence) => sentence.text)
          .where((text) => text.trim().isNotEmpty)
          .toList(growable: false);
      final normalized = AiRolePreprocessor.normalize(paragraph);
      final hasParagraph = collectedTexts
          .any((text) => AiRolePreprocessor.normalize(text) == normalized);
      final joined = [
        ..._aiContext,
        if (!hasParagraph) paragraph,
        ...collectedTexts,
      ].join('\n');
      final roles = await AiRolePreprocessor(
        maxChunkCharacters: config.aiPreprocessMaxChars,
        preprocessProviderEnabled: config.aiPreprocessProviderEnabled,
        preprocessProviderId: config.aiPreprocessProviderId,
      )
          .preprocess(
        bookKey: reader.book.id.toString(),
        chapterKey: reader.chapterHref,
        chapterText: joined,
        request: request,
      )
          .timeout(const Duration(seconds: 15), onTimeout: () {
        unawaited(request.cancel().catchError((Object _) {}));
        return null;
      });
      if (generation != _generation || request.isCancelled) return null;
      if (roles != null) {
        // Replace the labels with this freshly labelled window. Keeping very
        // old labels around could answer a repeated sentence from a previous
        // batch with the role it had in an unrelated context.
        _aiRoles
          ..clear()
          ..addAll(roles);
        _aiContext
          ..clear()
          ..addAll(AiRolePreprocessor.splitSentences(joined)
              .reversed
              .take(AiRolePreprocessor.overlapSentences)
              .toList()
              .reversed);
      }
      return _aiRolesCover(paragraph) ? _aiRoles : null;
    } catch (error) {
      AnxLog.warning('AI role preprocessing failed: ${error.runtimeType}');
      return null;
    } finally {
      if (identical(_roleRequest, request)) _roleRequest = null;
    }
  }

  bool _aiRolesCover(String paragraph) {
    final fragments = AiRolePreprocessor.splitSentences(paragraph);
    if (fragments.isEmpty) return false;
    return fragments.every((fragment) =>
        _aiRoles.containsKey(AiRolePreprocessor.normalize(fragment)));
  }

  @override
  Future<dynamic> stop({bool forNavigation = false}) async {
    pageSource?.cancelAdvance();
    clearBuffering();
    ++_generation;
    _cancelRoleRequest();
    _cancelNativeSpeech?.call();
    _running = null;
    _pendingAdvance = null;
    _resumeAfterAdvance = null;
    _currentVoiceText = null;
    _playbackError = null;
    updateTtsState(forNavigation ? TtsStateEnum.paused : TtsStateEnum.stopped);
    return isSupported ? await flutterTts.stop() : 1;
  }

  @override
  Future<void> pause() async {
    _resumeAfterAdvance = _pendingAdvance;
    ++_generation;
    _cancelRoleRequest();
    _cancelNativeSpeech?.call();
    _running = null;
    updateTtsState(TtsStateEnum.paused);
    if (isSupported) await flutterTts.stop();
  }

  @override
  Future<void> resume() async {
    final generation = _generation;
    final advancing = _resumeAfterAdvance;
    if (advancing != null) {
      try {
        final next = await advancing;
        if (generation != _generation) return;
        _currentVoiceText = next as String?;
        _resumeAfterAdvance = null;
      } catch (_) {
        if (generation != _generation) return;
        _resumeAfterAdvance = null;
        updateTtsState(TtsStateEnum.paused);
        return;
      }
    }
    updateTtsState(TtsStateEnum.playing);
    await speak(content: _currentVoiceText);
  }

  Future<void> _navigate(Function move, {bool forward = false}) async {
    if (restarting) return;
    restarting = true;
    final wasPlaying = isPlaying;
    final previousText = _currentVoiceText;
    int? navigationGeneration;
    try {
      final advancing = _pendingAdvance;
      final stopping = stop(forNavigation: true);
      final generation = _generation;
      navigationGeneration = generation;
      await stopping;
      if (generation != _generation) return;
      if (advancing != null && !forward) await advancing;
      final text =
          forward && advancing != null ? await advancing : await move();
      if (generation != _generation) return;
      if (text is! String || text.trim().isEmpty) {
        _currentVoiceText = previousText;
        return;
      }
      _currentVoiceText = text;
      if (wasPlaying) {
        updateTtsState(TtsStateEnum.playing);
        unawaited(speak(content: text));
      }
    } catch (_) {
      if (navigationGeneration != null && navigationGeneration != _generation) {
        return;
      }
      _playbackError = '朗读定位失败，请重试 / Reader navigation failed; retry.';
      updateTtsState(TtsStateEnum.paused);
    } finally {
      restarting = false;
    }
  }

  @override
  Future<void> prev({FutureOr<dynamic> Function()? locate}) =>
      _navigate(locate ?? getPrevTextFunction);

  @override
  Future<void> next({FutureOr<dynamic> Function()? locate}) =>
      _navigate(locate ?? getNextTextFunction, forward: locate == null);

  @override
  Future<void> restart() async {
    if (restarting || !isPlaying) return;
    restarting = true;
    final text = _currentVoiceText;
    final advancing = _pendingAdvance;
    try {
      await stop();
      final generation = _generation;
      final resumedText = advancing != null ? await advancing as String? : text;
      if (generation != _generation) return;
      updateTtsState(TtsStateEnum.playing);
      unawaited(speak(content: resumedText));
    } finally {
      restarting = false;
    }
  }

  @override
  Future<List<TtsVoice>> getVoices() async {
    if (!isSupported) return [];
    try {
      dynamic voices = await flutterTts.getVoices;
      if (voices is List) {
        final saved = Prefs().getTtsVoiceModel('system');
        final selected = findSystemVoice(voices, saved);
        if (saved.isNotEmpty &&
            selected != null &&
            saved != systemVoiceId(selected)) {
          Prefs().setTtsVoiceModel('system', systemVoiceId(selected));
        }
        final seen = <String>{};
        return voices
            .whereType<Map>()
            .map((e) {
              final map = Map<String, dynamic>.from(e);
              return TtsVoice(
                  shortName: systemVoiceId(map),
                  name: map['name'] ?? '',
                  locale: map['locale']?.replaceAll('_', '-') ?? '',
                  gender: map['gender']?.toString().toLowerCase() ?? '',
                  rawData: map);
            })
            .where((voice) => seen.add(voice.shortName))
            .toList();
      }
      return [];
    } catch (e) {
      return [];
    }
  }

  @override
  Future<void> dispose() async {
    await stop();
  }
}
