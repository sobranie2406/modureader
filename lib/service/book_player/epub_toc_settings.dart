import 'package:shared_preferences/shared_preferences.dart';

/// Import evidence and a local override are independent of the book's styles.
class EpubTocSettings {
  EpubTocSettings(this.prefs, this.key);

  final SharedPreferences prefs;
  final String key;
  static const modes = ['auto', 'original', 'zh', 'en'];

  String get mode {
    final value = prefs.getString('epubTocMode.$key');
    return modes.contains(value) ? value! : 'auto';
  }

  String? get detected => prefs.getString('epubTocLanguage.$key');

  Future<void> rememberLanguage(Object? language) async {
    if (language == 'zh' || language == 'en') {
      await prefs.setString('epubTocLanguage.$key', language as String);
    }
  }

  Future<bool> select(String value) {
    if (!modes.contains(value)) throw ArgumentError.value(value);
    return value == 'auto'
        ? prefs.remove('epubTocMode.$key')
        : prefs.setString('epubTocMode.$key', value);
  }
}
