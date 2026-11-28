import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/service/kosync/epub_spine.dart';
import 'package:modu_reader/service/kosync/kosync_client.dart';
import 'package:modu_reader/service/kosync/kosync_position.dart';
import 'package:modu_reader/service/kosync/partial_md5.dart';

class KosyncSettings {
  const KosyncSettings({
    required this.enabled,
    required this.server,
    required this.username,
    required this.userKey,
    required this.deviceName,
    required this.deviceId,
    required this.matchByName,
  });

  final bool enabled;
  final String server;
  final String username;
  final String userKey;
  final String deviceName;
  final String deviceId;
  final bool matchByName;

  bool get configured =>
      enabled && server.isNotEmpty && username.isNotEmpty && userKey.isNotEmpty;
}

/// 打开书时从其他设备接续到的位置。
class KosyncJump {
  const KosyncJump({required this.cfi, required this.percentage, required this.device});

  final String? cfi;
  final double percentage;
  final String device;
}

class KosyncService {
  KosyncService._();

  static final KosyncService instance = KosyncService._();

  static const _kEnabled = 'kosyncEnabled';
  static const _kServer = 'kosyncServer';
  static const _kUsername = 'kosyncUsername';
  static const _kUserKey = 'kosyncUserKey';
  static const _kDeviceName = 'kosyncDeviceName';
  static const _kDeviceId = 'kosyncDeviceId';
  static const _kMatchByName = 'kosyncMatchByName';

  static const _minPushInterval = Duration(seconds: 8);

  DateTime? _lastPushAt;
  String? _lastPushKey;
  double? _lastPercentage;
  String? _lastError;

  String? _cachedBookPath;
  Uint8List? _cachedBookBytes;
  final Map<String, String> _xpointerCache = {};

  String? get lastError => _lastError;

  KosyncSettings get settings {
    final prefs = Prefs().prefs;
    var deviceId = prefs.getString(_kDeviceId) ?? '';
    if (deviceId.isEmpty) {
      deviceId = 'modu-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
      prefs.setString(_kDeviceId, deviceId);
    }
    return KosyncSettings(
      enabled: prefs.getBool(_kEnabled) ?? false,
      server: prefs.getString(_kServer) ?? '',
      username: prefs.getString(_kUsername) ?? '',
      userKey: prefs.getString(_kUserKey) ?? '',
      deviceName: prefs.getString(_kDeviceName) ?? _defaultDeviceName(),
      deviceId: deviceId,
      matchByName: prefs.getBool(_kMatchByName) ?? false,
    );
  }

  Future<void> saveSettings({
    bool? enabled,
    String? server,
    String? username,
    String? userKey,
    String? deviceName,
    bool? matchByName,
  }) async {
    final prefs = Prefs().prefs;
    if (enabled != null) await prefs.setBool(_kEnabled, enabled);
    if (server != null) await prefs.setString(_kServer, server.trim());
    if (username != null) await prefs.setString(_kUsername, username.trim());
    if (userKey != null) await prefs.setString(_kUserKey, userKey);
    if (deviceName != null && deviceName.trim().isNotEmpty) {
      await prefs.setString(_kDeviceName, deviceName.trim());
    }
    if (matchByName != null) await prefs.setBool(_kMatchByName, matchByName);
    _lastPushAt = null;
    _lastPushKey = null;
    _lastPercentage = null;
    _xpointerCache.clear();
  }

  /// 文档键：与 KOReader 的「文档匹配方式」保持一致。
  Future<String?> documentKey(Book book) async {
    if (settings.matchByName) {
      final name = book.filePath.split(RegExp(r'[/\\]')).last;
      if (name.isEmpty) return null;
      return PartialMd5.ofFileName(name);
    }
    return PartialMd5.ofFile(book.fileFullPath);
  }

  /// 阅读中/退出时上报进度；内部节流，失败静默。
  Future<void> pushProgress({
    required Book book,
    required String position,
    required double percentage,
    bool force = false,
  }) async {
    final config = settings;
    if (!config.configured || position.isEmpty) return;
    final key = '${book.id}|${book.filePath}';
    final now = DateTime.now();
    if (!force && _lastPushKey == key) {
      if (_lastPushAt != null &&
          now.difference(_lastPushAt!) < _minPushInterval) {
        return;
      }
      if (_lastPercentage != null &&
          (percentage - _lastPercentage!).abs() < 0.0005) {
        return;
      }
    }
    try {
      final document = await documentKey(book);
      if (document == null) return;
      final progress = _isPdf(book) ? '' : await _toXpointer(book, position);
      final status = await KosyncClient(config.server).putProgress(
        user: config.username,
        key: config.userKey,
        document: document,
        progress: progress,
        percentage: percentage.clamp(0.0, 1.0).toDouble(),
        device: config.deviceName,
        deviceId: config.deviceId,
      );
      if (status == 200) {
        _lastPushAt = now;
        _lastPushKey = key;
        _lastPercentage = percentage;
        _lastError = null;
      } else {
        _lastError = 'HTTP $status';
      }
    } catch (error) {
      _lastError = '$error';
      debugPrint('Kosync push failed: $error');
    }
  }

  /// 打开书时拉取其他设备的进度；只有远端更新时才返回。
  Future<KosyncJump?> pullForOpen(Book book) async {
    final config = settings;
    if (!config.configured) return null;
    try {
      final document = await documentKey(book);
      if (document == null) return null;
      final remote = await KosyncClient(config.server).getProgress(
        user: config.username,
        key: config.userKey,
        document: document,
      );
      if (remote == null) return null;
      final percentage = (remote['percentage'] as num?)?.toDouble();
      if (percentage == null || percentage < 0) return null;
      final timestamp = (remote['timestamp'] as num?)?.toInt() ?? 0;
      final local = book.readingPositionClock ??
          book.updateTime.millisecondsSinceEpoch;
      if (timestamp * 1000 <= local + 2000) return null;
      if ((percentage - book.readingPercentage).abs() < 0.002) return null;
      final progress = (remote['progress'] as String?) ?? '';
      String? cfi;
      if (!_isPdf(book) && progress.isNotEmpty) {
        cfi = KosyncPosition.xpointerToCfi(progress);
      }
      return KosyncJump(
        cfi: cfi,
        percentage: percentage.clamp(0.0, 1.0).toDouble(),
        device: (remote['device'] as String?)?.trim().isNotEmpty == true
            ? (remote['device'] as String)
            : 'KOReader',
      );
    } catch (error) {
      debugPrint('Kosync pull failed: $error');
      return null;
    }
  }

  /// 注册：成功返回 null，失败返回错误文案。
  Future<String?> register(String server, String username, String password) async {
    final key = md5.convert(utf8.encode(password)).toString();
    try {
      final status = await KosyncClient(server).register(username, key);
      if (status == 201 || status == 200) {
        await saveSettings(
            enabled: true, server: server, username: username, userKey: key);
        return null;
      }
      if (status == 402) return '用户名已存在，请直接点「登录」';
      return '注册失败（HTTP $status）';
    } catch (error) {
      return '无法连接服务器：$error';
    }
  }

  Future<String?> login(String server, String username, String password) async {
    final key = md5.convert(utf8.encode(password)).toString();
    try {
      final status = await KosyncClient(server).authorize(username, key);
      if (status == 200) {
        await saveSettings(
            enabled: true, server: server, username: username, userKey: key);
        return null;
      }
      if (status == 401) return '用户名或密码不对';
      return '登录失败（HTTP $status）';
    } catch (error) {
      return '无法连接服务器：$error';
    }
  }

  bool _isPdf(Book book) => book.filePath.toLowerCase().endsWith('.pdf');

  String _defaultDeviceName() {
    final platform = switch (defaultTargetPlatform) {
      TargetPlatform.android => 'Android',
      TargetPlatform.windows => 'Windows',
      TargetPlatform.macOS => 'macOS',
      TargetPlatform.iOS => 'iOS',
      TargetPlatform.linux => 'Linux',
      TargetPlatform.fuchsia => 'Fuchsia',
    };
    return 'Modu $platform';
  }

  Future<String> _toXpointer(Book book, String cfi) async {
    final cached = _xpointerCache[cfi];
    if (cached != null) return cached;
    final spine = KosyncPosition.spineIndex(cfi);
    final steps = KosyncPosition.depthSteps(cfi);
    if (spine == null || steps.isEmpty) return '';
    final bytes = await _bookBytes(book);
    if (bytes == null) return '';
    final names = EpubSpine.namesFor(bytes, spine, steps);
    final xpointer = KosyncPosition.cfiToXpointer(cfi, names);
    if (xpointer == null) return '';
    if (_xpointerCache.length > 400) _xpointerCache.clear();
    _xpointerCache[cfi] = xpointer;
    return xpointer;
  }

  Future<Uint8List?> _bookBytes(Book book) async {
    final path = book.fileFullPath;
    if (_cachedBookPath == path && _cachedBookBytes != null) {
      return _cachedBookBytes;
    }
    try {
      final bytes = await File(path).readAsBytes();
      _cachedBookPath = path;
      _cachedBookBytes = bytes;
      return bytes;
    } catch (error) {
      debugPrint('Kosync cannot read book: $error');
      return null;
    }
  }
}
