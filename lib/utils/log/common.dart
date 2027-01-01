import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:collection';
import 'dart:typed_data';
import 'package:modu_reader/utils/log/environment.dart';
import 'package:modu_reader/service/feedback/detailed_runtime_log.dart';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/utils/log/string_to_level.dart';
import 'package:modu_reader/utils/get_path/log_file.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:logging/logging.dart';

class AnxLog {
  static final log = Logger('Modu');
  static File? logFile;

  /// Records emitted before the storage path is ready are kept in memory and
  /// flushed by [init], so early startup failures are not silently dropped.
  static const int _maxPendingLines = 2000;
  static const maxFileBytes = 2 * 1024 * 1024;
  static const _maxPendingChars = 256 * 1024;
  static final _pending = Queue<String>();
  static int _pendingChars = 0;
  static Timer? _timer;
  static Future<void>? _io;
  static int _generation = 0;
  static bool _installed = false;
  static bool _initialized = false;

  Level level;
  DateTime time;
  String message;

  AnxLog(this.level, this.time, this.message);

  get color => level == Level.SEVERE
      ? Colors.red
      : level == Level.WARNING
          ? Colors.orange
          : Colors.grey;

  static AnxLog parse(String log) {
    try {
      final logParts = log.split('^*^');
      if (logParts.length < 3) {
        throw const FormatException('Missing log fields');
      }
      final level = stringToLevel(logParts[0]);
      final time = DateTime.parse(logParts[1].trim());
      final field = logParts.sublist(2).join('^*^').trimLeft();
      // Older records started with '[' and kept Windows paths literally.
      final message =
          field.startsWith('"') ? jsonDecode(field) as String : field;
      return AnxLog(level, time, message);
    } catch (e) {
      return AnxLog(Level.SEVERE, DateTime.now(), 'Parse log error: $e');
    }
  }

  /// Installs the root listener and starts buffering records even before the
  /// log file path is known. Safe to call more than once.
  static void bootstrap() {
    if (_installed) return;
    _installed = true;
    Logger.root.level = Level.ALL;
    Logger.root.onRecord.listen(_onRecord);
  }

  static void _onRecord(LogRecord record) {
    try {
      DetailedRuntimeLog.record(record);
    } catch (_) {
      // Diagnostic extraction must not interrupt ordinary logging/app work.
    }
    if (kDebugMode) {
      String colorCode = '';
      if (record.level == Level.SEVERE) {
        colorCode = '\x1B[31m';
      } else if (record.level == Level.WARNING) {
        colorCode = '\x1B[33m';
      } else if (record.level == Level.INFO) {
        colorCode = '\x1B[34m';
      }
      print(
          '$colorCode${record.level.name}: ${record.time}: ${record.message} \x1B[0m');
      if (record.error != null) {
        print('$colorCode${record.error} \x1B[0m');
      }
      if (record.stackTrace != null) {
        print('$colorCode${record.stackTrace} \x1B[0m');
      }
    }
    _buffer(formatRecord(record));
    if (logFile == null) return;
    if (record.level >= Level.SEVERE) {
      unawaited(flush());
    } else {
      _timer ??= Timer(const Duration(milliseconds: 350), flush);
    }
  }

  /// Serializes one record as a single line. Newlines in messages, errors and
  /// stack traces are escaped so the reader can restore their structure.
  static String formatRecord(LogRecord record) {
    final error = record.error == null ? '' : ' : ${record.error}';
    final stack = record.stackTrace == null ? '' : ',${record.stackTrace}';
    var message = '[${record.message}]$error$stack';
    if (message.length > 16384) {
      message = '${message.substring(0, 16384)}… [truncated]';
    }
    if (message.contains('\n') ||
        message.contains('\r') ||
        message.contains('\\')) {
      message = jsonEncode(message);
    }
    return '${record.level.name}^*^ ${record.time}^*^ $message';
  }

  static void _buffer(String line) {
    _pending.add(line);
    _pendingChars += line.length;
    while (_pending.length > _maxPendingLines ||
        _pendingChars > _maxPendingChars) {
      _pendingChars -= _pending.removeFirst().length;
    }
  }

  // Keep the recent half of the file, starting on a complete record boundary.
  static Future<void> _append(File file, List<int> bytes) async {
    final length = await file.exists() ? await file.length() : 0;
    if (length + bytes.length <= maxFileBytes) {
      await file.writeAsBytes(bytes, mode: FileMode.append);
      return;
    }
    final buffer = BytesBuilder(copy: false);
    await file.openRead(length - maxFileBytes ~/ 2).forEach(buffer.add);
    final tail = buffer.takeBytes();
    final newline = tail.indexOf(10);
    final temp = File('${file.path}.rotate');
    try {
      if (newline >= 0) buffer.add(Uint8List.sublistView(tail, newline + 1));
      buffer.add(bytes);
      await temp.writeAsBytes(buffer.takeBytes());
      await temp.rename(file.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  static Future<void> _serialize(Future<void> Function() operation) {
    final next = (_io ?? Future<void>.value()).then((_) => operation());
    _io = next;
    return next.whenComplete(() {
      if (identical(_io, next)) _io = null;
    });
  }

  static Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    final file = logFile;
    if (file == null || _pending.isEmpty) return _io ?? Future<void>.value();
    final generation = _generation;
    return _serialize(() async {
      if (_pending.isEmpty || generation != _generation) return;
      final batch = _pending.toList();
      _pending.clear();
      _pendingChars = 0;
      try {
        await _append(file, utf8.encode('${batch.join('\n')}\n'));
      } on FileSystemException {
        if (generation != _generation) return;
        final newer = _pending.toList();
        _pending.clear();
        _pendingChars = 0;
        batch.forEach(_buffer);
        newer.forEach(_buffer);
      }
    });
  }

  static Future<void> init() async {
    bootstrap();
    final file = await getLogFile();
    final firstInit = !_initialized;
    if (firstInit && Prefs().clearLogWhenStart) {
      try {
        await file.writeAsString('');
      } on FileSystemException {
        // A read-only log file must not prevent startup.
      }
    }
    logFile = file;
    _initialized = true;
    await flush();
    info('Log file: ${file.path}');
    if (firstInit) {
      unawaited(LogEnvironment.collect().then((environment) {
        for (final line in environment.split('\n')) {
          info('Environment: $line');
        }
      }));
    }
  }

  static Future<void> clear() {
    _timer?.cancel();
    _timer = null;
    _generation++;
    _pending.clear();
    _pendingChars = 0;
    DetailedRuntimeLog.clear();
    final file = logFile;
    return _serialize(() async {
      if (file == null) return;
      try {
        await file.writeAsString('');
      } on FileSystemException {
        // The page reloads the actual contents if clearing failed.
      }
    });
  }

  static void info(String message, [Object? error, StackTrace? stackTrace]) {
    log.info(message, error, stackTrace);
  }

  static void warning(String message, [Object? error, StackTrace? stackTrace]) {
    log.warning(message, error, stackTrace);
  }

  static void severe(String message, [Object? error, StackTrace? stackTrace]) {
    stackTrace ??= StackTrace.current;
    log.severe(message, error, stackTrace);
  }
}
