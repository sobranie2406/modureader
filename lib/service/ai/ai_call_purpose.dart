/// The feature that triggered an AI call. Stored with each usage record so the
/// usage page can show where tokens were spent.
enum AiCallPurpose {
  chat('chat'),
  dictionary('dictionary'),
  translation('translation'),
  classicalTranslation('classicalTranslation'),
  ttsRolePreprocess('ttsRolePreprocess'),
  plugin('plugin'),
  connectionTest('connectionTest');

  const AiCallPurpose(this.code);

  final String code;

  static AiCallPurpose fromCode(String? code) {
    for (final value in values) {
      if (value.code == code) return value;
    }
    return AiCallPurpose.chat;
  }
}
