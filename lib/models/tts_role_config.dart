import 'package:flutter/foundation.dart';

/// Speaker of a synthesized run. Only [narration] and [dialogue] are produced by
/// the automatic splitter; [character] is reserved for explicit book-level
/// assignments added by later releases.
enum TtsSpeakerRole { narration, dialogue, character }

/// Longest run handed to one synthesis request. Kept in line with the online
/// buffer default so a split paragraph cannot exceed the provider limit.
const int ttsRoleMaxRunCharacters = 240;

/// A named speaker the reader can map to its own voice.
///
/// Stored but not yet surfaced: keeping the field in the persisted shape now
/// means later releases can add character voices without a settings migration.
@immutable
class TtsCharacterRole {
  const TtsCharacterRole({
    required this.id,
    required this.name,
    required this.voice,
  });

  final String id;
  final String name;

  /// Provider voice short name; empty means "follow the dialogue voice".
  final String voice;

  Map<String, dynamic> toMap() => {'id': id, 'name': name, 'voice': voice};

  static TtsCharacterRole? fromMap(Object? value) {
    if (value is! Map) return null;
    final id = value['id'];
    final name = value['name'];
    if (id is! String || id.isEmpty || name is! String || name.isEmpty) {
      return null;
    }
    final voice = value['voice'];
    return TtsCharacterRole(
      id: id,
      name: name,
      voice: voice is String ? voice : '',
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TtsCharacterRole &&
          other.id == id &&
          other.name == name &&
          other.voice == voice;

  @override
  int get hashCode => Object.hash(id, name, voice);
}

/// Narration/dialogue voices. Empty voices mean "inherit the existing single
/// voice", so an untouched configuration never changes playback.
@immutable
class TtsRoleConfig {
  const TtsRoleConfig({
    this.enabled = false,
    this.narrationVoice = '',
    this.dialogueVoice = '',
    this.narrationRate = 1.0,
    this.dialogueRate = 1.0,
    this.characters = const [],
    this.aiPreprocess = false,
    this.aiPreprocessMaxChars = defaultAiPreprocessMaxChars,
    this.aiPreprocessProviderEnabled = false,
    this.aiPreprocessProviderId = '',
  });

  static const TtsRoleConfig disabled = TtsRoleConfig();

  /// Range accepted for the per-role speed multipliers.
  static const double minRate = 0.5;
  static const double maxRate = 2.0;

  /// Default and bounds for the per-request AI preprocessing character cap.
  /// A fresh install keeps the original 6000 behaviour; the value is exposed
  /// in settings so readers on slower/expensive providers can lower it.
  static const int defaultAiPreprocessMaxChars = 6000;
  static const int minAiPreprocessMaxChars = 500;
  static const int maxAiPreprocessMaxChars = 100000;

  /// Clamps a stored/entered value into the accepted range. Anything invalid
  /// falls back to the default so a corrupt preference never breaks playback.
  static int clampAiPreprocessMaxChars(Object? value) {
    if (value is! num || !value.isFinite) return defaultAiPreprocessMaxChars;
    return value.round().clamp(minAiPreprocessMaxChars, maxAiPreprocessMaxChars);
  }

  final bool enabled;
  final String narrationVoice;
  final String dialogueVoice;

  /// Speed multiplier on top of the reader's global narration speed. Voices
  /// have different natural tempos, so the same global rate can still sound
  /// different between narration and dialogue; these factors let the two be
  /// matched without changing either voice.
  final double narrationRate;
  final double dialogueRate;
  final List<TtsCharacterRole> characters;

  /// Optional AI pre-pass that labels each passage as dialogue or narration
  /// before synthesis. Off by default; when it fails the reader silently falls
  /// back to the built-in quote-stack splitter. Requires a configured AI
  /// provider key and is only meaningful while [enabled] is true.
  final bool aiPreprocess;

  /// Upper bound on characters sent to the AI in one preprocessing request.
  /// Only read while [aiPreprocess] is on; persisted in the same config map.
  final int aiPreprocessMaxChars;

  /// When true, preprocessing uses the provider selected by
  /// [aiPreprocessProviderId] instead of the default chat AI service. The
  /// selected provider is configured in the AI provider center. If that
  /// provider is unavailable or has no valid key, the reader falls back to the
  /// default AI service for preprocessing.
  final bool aiPreprocessProviderEnabled;

  /// Id of the AI provider dedicated to preprocessing. Empty means "not
  /// chosen yet"; only meaningful while [aiPreprocessProviderEnabled] is true.
  final String aiPreprocessProviderId;

  /// Multiplier for [role]; characters follow the dialogue voice.
  double rateFor(TtsSpeakerRole role) => switch (role) {
        TtsSpeakerRole.narration => narrationRate,
        TtsSpeakerRole.dialogue || TtsSpeakerRole.character => dialogueRate,
      };

  static double clampRate(Object? value) {
    if (value is! num || !value.isFinite) return 1.0;
    return value.toDouble().clamp(minRate, maxRate);
  }

  /// True when the reader actually has to split text into different voices.
  bool get isDistinct {
    if (!enabled) return false;
    final narration = narrationVoice.trim();
    final dialogue = dialogueVoice.trim();
    if (narration.isEmpty && dialogue.isEmpty) return false;
    return narration != dialogue;
  }

  String narrationVoiceFor(String fallback) {
    final value = narrationVoice.trim();
    return value.isEmpty ? fallback : value;
  }

  String dialogueVoiceFor(String fallback) {
    final value = dialogueVoice.trim();
    if (value.isNotEmpty) return value;
    return narrationVoiceFor(fallback);
  }

  TtsRoleConfig copyWith({
    bool? enabled,
    String? narrationVoice,
    String? dialogueVoice,
    double? narrationRate,
    double? dialogueRate,
    List<TtsCharacterRole>? characters,
    bool? aiPreprocess,
    int? aiPreprocessMaxChars,
    bool? aiPreprocessProviderEnabled,
    String? aiPreprocessProviderId,
  }) {
    return TtsRoleConfig(
      enabled: enabled ?? this.enabled,
      narrationVoice: narrationVoice ?? this.narrationVoice,
      dialogueVoice: dialogueVoice ?? this.dialogueVoice,
      narrationRate: clampRate(narrationRate ?? this.narrationRate),
      dialogueRate: clampRate(dialogueRate ?? this.dialogueRate),
      characters: characters ?? this.characters,
      aiPreprocess: aiPreprocess ?? this.aiPreprocess,
      aiPreprocessMaxChars: clampAiPreprocessMaxChars(
          aiPreprocessMaxChars ?? this.aiPreprocessMaxChars),
      aiPreprocessProviderEnabled:
          aiPreprocessProviderEnabled ?? this.aiPreprocessProviderEnabled,
      aiPreprocessProviderId:
          aiPreprocessProviderId ?? this.aiPreprocessProviderId,
    );
  }

  Map<String, dynamic> toMap() => {
        'enabled': enabled,
        'narrationVoice': narrationVoice,
        'dialogueVoice': dialogueVoice,
        if (narrationRate != 1.0) 'narrationRate': narrationRate,
        if (dialogueRate != 1.0) 'dialogueRate': dialogueRate,
        if (characters.isNotEmpty)
          'characters': [for (final character in characters) character.toMap()],
        if (aiPreprocess) 'aiPreprocess': true,
        if (aiPreprocess || aiPreprocessMaxChars != defaultAiPreprocessMaxChars)
          'aiPreprocessMaxChars': aiPreprocessMaxChars,
        if (aiPreprocessProviderEnabled) 'aiPreprocessProviderEnabled': true,
        if (aiPreprocessProviderEnabled && aiPreprocessProviderId.isNotEmpty)
          'aiPreprocessProviderId': aiPreprocessProviderId,
      };

  static TtsRoleConfig fromMap(Object? value) {
    if (value is! Map) return disabled;
    final characters = <TtsCharacterRole>[];
    final rawCharacters = value['characters'];
    if (rawCharacters is List) {
      for (final entry in rawCharacters) {
        final character = TtsCharacterRole.fromMap(entry);
        if (character != null) characters.add(character);
      }
    }
    return TtsRoleConfig(
      enabled: value['enabled'] == true,
      narrationVoice: _string(value['narrationVoice']),
      dialogueVoice: _string(value['dialogueVoice']),
      narrationRate: clampRate(value['narrationRate']),
      dialogueRate: clampRate(value['dialogueRate']),
      characters: List.unmodifiable(characters),
      aiPreprocess: value['aiPreprocess'] == true,
      aiPreprocessMaxChars:
          clampAiPreprocessMaxChars(value['aiPreprocessMaxChars']),
      aiPreprocessProviderEnabled: value['aiPreprocessProviderEnabled'] == true,
      aiPreprocessProviderId: _string(value['aiPreprocessProviderId']),
    );
  }

  static String _string(Object? value) => value is String ? value.trim() : '';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TtsRoleConfig &&
          other.enabled == enabled &&
          other.narrationVoice == narrationVoice &&
          other.dialogueVoice == dialogueVoice &&
          other.narrationRate == narrationRate &&
          other.dialogueRate == dialogueRate &&
          other.aiPreprocess == aiPreprocess &&
          other.aiPreprocessMaxChars == aiPreprocessMaxChars &&
          other.aiPreprocessProviderEnabled == aiPreprocessProviderEnabled &&
          other.aiPreprocessProviderId == aiPreprocessProviderId &&
          listEquals(other.characters, characters);

  @override
  int get hashCode => Object.hash(
        enabled,
        narrationVoice,
        dialogueVoice,
        narrationRate,
        dialogueRate,
        aiPreprocess,
        aiPreprocessMaxChars,
        aiPreprocessProviderEnabled,
        aiPreprocessProviderId,
        Object.hashAll(characters),
      );
}

/// Per-book delta over [TtsRoleConfig]. Null fields follow the global value, so
/// changing the default later still reaches books that only override one voice.
@immutable
class TtsRoleBookOverride {
  const TtsRoleBookOverride({
    this.enabled,
    this.narrationVoice,
    this.dialogueVoice,
  });

  final bool? enabled;
  final String? narrationVoice;
  final String? dialogueVoice;

  bool get isEmpty =>
      enabled == null && narrationVoice == null && dialogueVoice == null;

  /// Merge this override on top of [global].
  TtsRoleConfig resolve(TtsRoleConfig global) {
    if (isEmpty) return global;
    return global.copyWith(
      enabled: enabled,
      narrationVoice: narrationVoice,
      dialogueVoice: dialogueVoice,
    );
  }

  Map<String, dynamic> toMap() => {
        if (enabled != null) 'enabled': enabled,
        if (narrationVoice != null) 'narrationVoice': narrationVoice,
        if (dialogueVoice != null) 'dialogueVoice': dialogueVoice,
      };

  static TtsRoleBookOverride fromMap(Object? value) {
    if (value is! Map) return const TtsRoleBookOverride();
    final enabled = value['enabled'];
    final narration = value['narrationVoice'];
    final dialogue = value['dialogueVoice'];
    return TtsRoleBookOverride(
      enabled: enabled is bool ? enabled : null,
      narrationVoice: narration is String ? narration.trim() : null,
      dialogueVoice: dialogue is String ? dialogue.trim() : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TtsRoleBookOverride &&
          other.enabled == enabled &&
          other.narrationVoice == narrationVoice &&
          other.dialogueVoice == dialogueVoice;

  @override
  int get hashCode => Object.hash(enabled, narrationVoice, dialogueVoice);
}
