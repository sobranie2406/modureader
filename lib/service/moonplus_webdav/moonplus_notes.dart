import 'dart:convert';
import 'dart:typed_data';

/// `.Moon+/Notes/<文件名>.json` 的内容。
///
/// Moon+ 本身没有笔记文件；这是月读自己写的格式：
/// `{ [device_id]: KOReader 注解数组 }`。先原样解析保留，笔记字段到
/// Modu `tb_notes.cfi` 的映射留待用真实文件验证后再启用。
class MoonplusNoteBundle {
 const MoonplusNoteBundle({
    required this.deviceId,
    required this.annotations,
  });

  final String deviceId;
  final List<Map<String, Object?>> annotations;

  static List<MoonplusNoteBundle> decodeBytes(Uint8List bytes) {
    if (bytes.isEmpty) return const [];
    final decoded = jsonDecode(utf8.decode(bytes, allowMalformed: true));
    if (decoded is! Map) {
      throw const FormatException('月读笔记文件不是设备字典');
    }
    final result = <MoonplusNoteBundle>[];
    for (final entry in decoded.entries) {
      final deviceId = entry.key.toString();
      final value = entry.value;
      if (value is! List) continue;
      final annotations = <Map<String, Object?>>[];
      for (final item in value) {
        if (item is! Map) continue;
        annotations.add(Map<String, Object?>.from(item));
      }
      result.add(MoonplusNoteBundle(
        deviceId: deviceId,
        annotations: annotations,
      ));
    }
    return result;
  }
}
