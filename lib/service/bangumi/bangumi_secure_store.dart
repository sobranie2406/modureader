import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Device-local secrets for Bangumi (personal access token, OAuth tokens and
/// the OAuth client secret). Uses the platform secure store (Keychain,
/// Android Keystore, Windows DPAPI, libsecret) when available. On platforms
/// where the plugin is unavailable the caller falls back to the existing
/// local app preferences, so the integration keeps working everywhere.
class BangumiSecureStore {
  BangumiSecureStore._();

  // The ad-hoc macOS build has no signed data protection access group.
  static FlutterSecureStorage storage = const FlutterSecureStorage(
    mOptions: MacOsOptions(
      accountName: 'com.modu.reader.bangumi',
      usesDataProtectionKeychain: false,
    ),
  );

  /// Flutter widget/unit tests do not register platform plugins; the secure
  /// store calls would never complete there. Tests that exercise the secure
  /// path inject a mock through [storage] and set this to true.
  static bool enabled = Platform.operatingSystem != 'ohos' &&
      !Platform.environment.containsKey('FLUTTER_TEST');

  static Future<String?> read(String key) async {
    if (!enabled) return null;
    try {
      return await storage.read(key: key);
    } catch (_) {
      return null;
    }
  }

  // A transient storage error must not silently switch accounts on restart.
  static Future<void> save(String key, String value) async {
    try {
      if (value.isEmpty) {
        await storage.delete(key: key);
      } else {
        await storage.write(key: key, value: value);
      }
    } catch (_) {
      throw StateError('Could not update the Bangumi credential');
    }
  }
}
