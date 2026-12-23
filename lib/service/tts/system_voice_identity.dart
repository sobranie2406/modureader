import 'dart:convert';

/// Engine names are not unique: Huawei may return "zh" for several locales.
String systemVoiceId(Map<dynamic, dynamic> voice) => 'system:${jsonEncode([
          voice['name']?.toString() ?? '',
          (voice['locale']?.toString() ?? '')
              .replaceAll('_', '-')
              .toLowerCase(),
        ])}';

/// Reads the engine name back out of a saved [systemVoiceId].
///
/// Settings may show a saved voice before the installed-voice list has been
/// loaded (or when listing voices fails). Decoding the ID keeps the UI readable
/// instead of exposing the encoded `system:[...]` form. Returns null for IDs
/// that are not encoded system voices.
String? systemVoiceDisplayName(String id) {
  const prefix = 'system:';
  if (!id.startsWith(prefix)) return null;
  try {
    final decoded = jsonDecode(id.substring(prefix.length));
    if (decoded is List && decoded.isNotEmpty) {
      final name = decoded.first?.toString() ?? '';
      if (name.isNotEmpty) return name;
    }
  } catch (_) {
    // Not an encoded system voice ID; let the caller use its own fallback.
  }
  return null;
}

Map<dynamic, dynamic>? findSystemVoice(List voices, String selected) {
  final candidates = voices.whereType<Map>().toList();
  for (final voice in candidates) {
    if (systemVoiceId(voice) == selected) return voice;
  }
  // Migrate legacy name-only selections to the same first match the old
  // player used. Once saved, list ordering can no longer change the voice.
  for (final voice in candidates) {
    if (voice['name'] == selected) return voice;
  }
  return null;
}
