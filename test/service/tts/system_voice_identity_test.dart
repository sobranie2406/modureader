import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/service/tts/system_voice_identity.dart';

void main() {
  test('systemVoiceDisplayName reads the engine name back from a saved ID', () {
    final id = systemVoiceId({'name': 'Microsoft Yaoyao', 'locale': 'zh_CN'});
    expect(id, 'system:["Microsoft Yaoyao","zh-cn"]');
    expect(systemVoiceDisplayName(id), 'Microsoft Yaoyao');
    expect(
      systemVoiceDisplayName(
          systemVoiceId({'name': 'Microsoft Kangkang', 'locale': 'zh-CN'})),
      'Microsoft Kangkang',
    );
  });

  test('systemVoiceDisplayName ignores non-system and malformed IDs', () {
    for (final value in [
      '',
      'zh-CN-XiaoxiaoNeural',
      'Microsoft Yaoyao',
      'system:',
      'system:{oops',
      'system:{}',
      'system:[]',
      'system:[""]',
      'system:[null]',
    ]) {
      expect(systemVoiceDisplayName(value), isNull, reason: value);
    }
  });
}
