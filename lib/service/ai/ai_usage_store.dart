import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:modu_reader/service/ai/ai_usage_record.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:path/path.dart' as p;

typedef AiUsageFileProvider = Future<File> Function();

/// Local, private store for AI call usage. Details are capped at [maxRecords];
/// older details are dropped while [lifetime] keeps the cumulative totals.
///
/// Only metadata is stored (provider, model, token counts, price snapshot).
/// Prompts, responses, API keys and endpoints are never written here.
class AiUsageStore extends ChangeNotifier {
  AiUsageStore({AiUsageFileProvider? fileProvider, this.maxRecords = 2000})
      : _fileProvider = fileProvider ?? _defaultFile,
        _inMemory = false;

  /// Test-only store that keeps everything in memory and never touches disk.
  @visibleForTesting
  AiUsageStore.inMemory({this.maxRecords = 2000})
      : _fileProvider = null,
        _inMemory = true;

  static final AiUsageStore instance = AiUsageStore();

  final AiUsageFileProvider? _fileProvider;
  final bool _inMemory;
  final int maxRecords;

  final List<AiUsageRecord> _records = [];
  final Map<String, AiUsageSummary> _monthly = {};
  AiUsageSummary _lifetime = const AiUsageSummary();
  bool _loaded = false;
  Future<void> _pending = Future<void>.value();

  List<AiUsageRecord> get records => List.unmodifiable(_records);

  AiUsageSummary get lifetime => _lifetime;

  /// Cumulative usage for a local-time calendar month. Kept even after old
  /// details are pruned so budget checks stay accurate.
  AiUsageSummary monthlySummary(DateTime month) =>
      _monthly[aiMonthKey(month)] ?? const AiUsageSummary();

  Map<String, AiUsageSummary> get monthly => Map.unmodifiable(_monthly);

  bool get isLoaded => _loaded;

  /// Loads records from disk once. Concurrent callers share the same queue.
  Future<void> ensureLoaded() {
    if (_inMemory) {
      if (!_loaded) {
        _loaded = true;
        notifyListeners();
      }
      return Future<void>.value();
    }
    if (_loaded) return _pending;
    return _serialize(_loadLocked);
  }

  /// Drops the in-memory copy and reads the file again.
  Future<void> reload() => _serialize(() async {
        _loaded = false;
        await _loadLocked();
      });

  Future<void> add(AiUsageRecord record) {
    if (_inMemory) {
      _addRecordLocked(record);
      notifyListeners();
      return Future<void>.value();
    }
    return _serialize(() async {
      await _loadLocked();
      _addRecordLocked(record);
      await _writeLocked();
      notifyListeners();
    });
  }

  Future<void> clear() {
    if (_inMemory) {
      _records.clear();
      _lifetime = const AiUsageSummary();
      notifyListeners();
      return Future<void>.value();
    }
    return _serialize(() async {
      await _loadLocked();
      _records.clear();
      _lifetime = const AiUsageSummary();
      await _writeLocked();
      notifyListeners();
    });
  }

  void _addRecordLocked(AiUsageRecord record) {
    _records.insert(0, record);
    _lifetime = _lifetime.addRecord(record);
    final monthKey = aiMonthKey(record.dateTime);
    _monthly[monthKey] =
        (_monthly[monthKey] ?? const AiUsageSummary()).addRecord(record);
    _pruneMonthly();
    if (_records.length > maxRecords) {
      _records.removeRange(maxRecords, _records.length);
    }
  }

  void _pruneMonthly() {
    if (_monthly.length <= 24) return;
    final keys = _monthly.keys.toList()..sort();
    for (final key in keys.take(_monthly.length - 24)) {
      _monthly.remove(key);
    }
  }

  Future<T> _serialize<T>(Future<T> Function() action) {
    final operation = _pending.then((_) => action());
    _pending =
        operation.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return operation;
  }

  Future<void> _loadLocked() async {
    if (_loaded) return;
    if (!_inMemory) {
      try {
        final file = await _fileProvider!();
        if (await file.exists()) {
          await _readFile(file);
        }
      } catch (error) {
        // Storage may be unavailable (for example a missing documents path).
        // Keep the in-memory view usable rather than breaking AI calls.
        debugPrint('AiUsageStore load failed: $error');
      }
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _readFile(File file) async {
    final raw = await file.readAsString();
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      decoded = null;
    }
    if (decoded is! Map) {
      await _backupCorrupt(file);
      _records.clear();
      _lifetime = const AiUsageSummary();
      _monthly.clear();
      return;
    }
    final map = Map<String, dynamic>.from(decoded);
    final loaded = <AiUsageRecord>[];
    final rawRecords = map['records'];
    if (rawRecords is List) {
      for (final item in rawRecords) {
        if (item is! Map) continue;
        try {
          final record =
              AiUsageRecord.fromJson(Map<String, dynamic>.from(item));
          if (record.id.isNotEmpty) loaded.add(record);
        } catch (_) {
          // Skip only the damaged entry; keep the rest of the history.
        }
      }
    }
    loaded.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    _records
      ..clear()
      ..addAll(loaded.take(maxRecords));
    final rawLifetime = map['lifetime'];
    if (rawLifetime is Map) {
      _lifetime =
          AiUsageSummary.fromJson(Map<String, dynamic>.from(rawLifetime));
    } else {
      _lifetime = AiUsageSummary.fromRecords(_records);
    }
    _monthly.clear();
    final rawMonthly = map['monthly'];
    if (rawMonthly is Map) {
      for (final entry in rawMonthly.entries) {
        if (entry.value is! Map) continue;
        try {
          _monthly[entry.key.toString()] = AiUsageSummary.fromJson(
              Map<String, dynamic>.from(entry.value as Map));
        } catch (_) {
          // Skip only the damaged month bucket; keep the rest.
        }
      }
    }
    if (_monthly.isEmpty) {
      // Older files have no monthly buckets; rebuild them from the retained
      // details (bounded by maxRecords).
      for (final record in _records) {
        final key = aiMonthKey(record.dateTime);
        _monthly[key] =
            (_monthly[key] ?? const AiUsageSummary()).addRecord(record);
      }
    }
    _pruneMonthly();
  }

  Future<void> _backupCorrupt(File file) async {
    try {
      await file.copy(
          '${file.path}.corrupt-${DateTime.now().millisecondsSinceEpoch}');
    } catch (_) {
      // Best effort only; the next successful write replaces the bad file.
    }
  }

  Future<void> _writeLocked() async {
    if (_inMemory) return;
    final file = await _fileProvider!();
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(
      jsonEncode({
        'version': 1,
        'lifetime': _lifetime.toJson(),
        'monthly': {
          for (final entry in _monthly.entries)
            entry.key: entry.value.toJson(),
        },
        'records':
            _records.map((record) => record.toJson()).toList(growable: false),
      }),
      flush: true,
    );
    await temporary.rename(file.path);
  }

  static Future<File> _defaultFile() async {
    final root =
        documentPath.isEmpty ? await getAnxDocumentsPath() : documentPath;
    final directory = Directory(p.join(root, 'ai'));
    await directory.create(recursive: true);
    return File(p.join(directory.path, 'ai_usage_log.json'));
  }
}
