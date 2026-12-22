import 'dart:convert';
import 'package:modu_reader/models/tts_buffer_settings.dart';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/service/tts/deepseek_websocket.dart';
import 'package:modu_reader/service/tts/tts_service.dart';

/// A complete, versioned snapshot. Parsing never changes preferences or starts TTS.
class TtsConfigTransfer {
  /// The built-in providers in the fixed order an export writes them so
  /// an older build can read a backup produced by a newer one. Sourced from the
  /// registry so adding a provider cannot silently drop its configuration.
  static List<String> get services => TtsRegistry.transferOrder;

  /// True when [id] is a built-in provider this build can configure. Unknown
  /// ids keep their stored shape instead of being validated or dropped.
  static bool isKnownProvider(String id) => services.contains(id);

  /// Providers every snapshot must carry. Providers added after the snapshot
  /// format was published are optional so a backup written by an older build
  /// still imports without overwriting settings it does not contain.
  static const Set<String> requiredProviders = {
    'system',
    'edge',
    'dashscope',
    'xiaomi',
    'openai',
  };

  static Map<String, dynamic> defaults() => {
        'version': 1,
        'service': 'system',
        'volume': 1.0,
        'pitch': 1.0,
        'rate': 0.6,
        'allowMixWithOtherAudio': false,
        'buffer': const TtsBufferSettings().toMap(),
        'providers': {
          for (final id in services)
            id: {'config': <String, dynamic>{}, 'voice': ''},
        },
      };

  static Map<String, dynamic> snapshot(Prefs prefs) => {
        'version': 1,
        'service': prefs.ttsService,
        'volume': prefs.ttsVolume,
        'pitch': prefs.ttsPitch,
        'rate': prefs.ttsRate,
        'allowMixWithOtherAudio': prefs.allowMixWithOtherAudio,
        'buffer': prefs.ttsBufferSettings.toMap(),
        'providers': {
          for (final id in services)
            id: {
              'config': prefs.getOnlineTtsConfig(id),
              'voice': prefs.getTtsVoiceModel(id),
            },
        },
      };

  static Map<String, dynamic> validate(Map<String, dynamic> data) {
    // The selected service must be one this build can run; an unknown id is a
    // corrupt or newer snapshot, not a provider to preserve.
    // Retired ids ('aliyun'/'azure') are accepted and normalised to 'system' so
    // an old backup still imports instead of failing the whole snapshot.
    final service = data['service'];
    if (data['version'] != 1 ||
        service is! String ||
        TtsRegistry.current.resolveService(service) == null) {
      throw const FormatException(
          '不支持的朗读配置版本或服务 / Unsupported TTS configuration');
    }
    double number(String key, double min, double max) {
      final value = data[key];
      if (value is! num || !value.isFinite || value < min || value > max) {
        throw const FormatException('朗读参数无效 / Invalid speech parameters');
      }
      return value.toDouble();
    }

    final rawProviders = data['providers'];
    if (data['allowMixWithOtherAudio'] is! bool ||
        rawProviders is! Map ||
        !requiredProviders.every(rawProviders.containsKey)) {
      throw const FormatException('朗读配置不完整 / Incomplete TTS configuration');
    }
    final providers = <String, dynamic>{};
    // Providers this build does not know are validated for shape only and then
    // carried through untouched: they cannot run here, but dropping them would
    // lose a configuration that a newer build (or the plugin that owns it) can
    // still use.
    for (final id in rawProviders.keys) {
      if (services.contains(id)) continue;
      final raw = rawProviders[id];
      if (raw is! Map || raw['voice'] is! String || raw['config'] is! Map) {
        throw const FormatException('语音配置无效 / Invalid voice configuration');
      }
      for (final entry in (raw['config'] as Map).entries) {
        if (entry.key is! String || entry.value is! String) {
          throw const FormatException('接口配置无效 / Invalid service configuration');
        }
      }
      providers[id as String] = {
        'config': Map<String, dynamic>.from(raw['config'] as Map),
        'voice': raw['voice'],
      };
    }
    for (final id in services) {
      if (!rawProviders.containsKey(id)) continue;
      final raw = rawProviders[id];
      if (raw is! Map || raw['voice'] is! String || raw['config'] is! Map) {
        throw const FormatException('语音配置无效 / Invalid voice configuration');
      }
      final config = <String, dynamic>{};
      for (final entry in (raw['config'] as Map).entries) {
        if (entry.key is! String || entry.value is! String) {
          throw const FormatException('接口配置无效 / Invalid service configuration');
        }
        config[entry.key as String] = entry.value;
      }
      for (final key in ['url', 'baseUrl']) {
        final value = config[key] as String?;
        if (value == null || value.trim().isEmpty) continue;
        final uri = Uri.tryParse(value.trim());
        final valid = id == TtsService.deepseekWs.name
            ? isDeepSeekWebSocketUri(uri)
            : uri != null &&
                ['https', 'http'].contains(uri.scheme) &&
                uri.host.isNotEmpty;
        if (!valid) {
          throw const FormatException('接口地址无效 / Invalid service URL');
        }
      }
      final format = config['format'];
      if (format != null && !['mp3', 'wav', 'aac', 'pcm'].contains(format)) {
        throw const FormatException('音频格式无效 / Invalid audio format');
      }
      // Providers with a voice field use it as the authoritative selection.
      providers[id] = {
        'config': config,
        'voice': config['voice'] ?? raw['voice']
      };
    }
    final rawBuffer = data['buffer'];
    if (rawBuffer != null && rawBuffer is! Map<String, dynamic>) {
      throw const FormatException('Invalid speech buffer configuration');
    }
    final buffer = TtsBufferSettings.fromMap(rawBuffer ?? <String, dynamic>{});
    return {
      'version': 1,
      'service': data['service'],
      'volume': number('volume', 0, 1),
      'pitch': number('pitch', 0.5, 2),
      'rate': number('rate', 0, 4),
      'allowMixWithOtherAudio': data['allowMixWithOtherAudio'],
      'buffer': buffer.toMap(),
      'providers': providers,
    };
  }

  /// Validate the entire snapshot before any writes. Never clear unrelated prefs.
  /// The caller stops the player before applying and refreshes it afterwards.
  static Future<void> apply(Prefs prefs, Map<String, dynamic> data) async {
    final valid = validate(data);
    // Normalise a retired id ('aliyun'/'azure') on the way in; keep any id this
    // build does not know, because the snapshot is the user's configuration.
    final service =
        TtsRegistry.current.resolveService(valid['service'] as String);
    final values = <String, Object>{
      'ttsService': service!.name,
      'ttsVolume': valid['volume'],
      'ttsPitch': valid['pitch'],
      'ttsRate': valid['rate'],
      'ttsBufferSettings': jsonEncode(valid['buffer']),
      'allowMixWithOtherAudio': valid['allowMixWithOtherAudio'],
      for (final id in (valid['providers'] as Map<String, dynamic>).keys)
        'onlineTtsConfig_$id': jsonEncode(valid['providers'][id]['config']),
      for (final id in (valid['providers'] as Map<String, dynamic>).keys)
        'ttsVoiceModel_$id': valid['providers'][id]['voice'],
    };
    final previous = {for (final key in values.keys) key: prefs.prefs.get(key)};
    Future<bool> write(String key, Object? value) => switch (value) {
          String v => prefs.prefs.setString(key, v),
          double v => prefs.prefs.setDouble(key, v),
          bool v => prefs.prefs.setBool(key, v),
          null => prefs.prefs.remove(key),
          _ => throw StateError('Unexpected TTS preference type'),
        };
    try {
      for (final entry in values.entries) {
        if (!await write(entry.key, entry.value)) {
          throw StateError('Could not save TTS settings');
        }
      }
    } catch (_) {
      for (final entry in previous.entries) {
        await write(entry.key, entry.value);
      }
      rethrow;
    } finally {
      prefs.notifyExternalChange();
    }
  }
}
