import 'dart:async';
import 'dart:io';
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
  static final List<String> _pending = <String>[];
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
      final message = _unescape(logParts.sublist(2).join('^*^'));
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
    final line = formatRecord(record);
    final file = logFile;
    if (file == null) {
      _buffer(line);
      return;
    }
    _writeLine(file, line);
  }

  /// Serializes one record as a single line. Newlines in messages, errors and
  /// stack traces are escaped so the reader can restore their structure.
  static String formatRecord(LogRecord record) {
    final error = record.error == null ? '' : ' : ${record.error}';
    final stack = record.stackTrace == null ? '' : ',${record.stackTrace}';
    final raw =
        '${record.level.name}^*^ ${record.time}^*^ [${record.message}]$error$stack';
    return _escape(raw);
  }

  static String _escape(String text) => text
      .replaceAll('\r\n', '\\n')
      .replaceAll('\r', '\\r')
      .replaceAll('\n', '\\n');

  static String _unescape(String text) =>
      text.replaceAll('\\r', '\r').replaceAll('\\n', '\n');

  static void _buffer(String line) {
    if (_pending.length >= _maxPendingLines) {
      _pending.removeAt(0);
    }
    _pending.add(line);
  }

  static void _flushInto(File file) {
    if (_pending.isEmpty) return;
    file.writeAsStringSync('${_pending.join('\n')}\n', mode: FileMode.append);
    _pending.clear();
  }

  static void _writeLine(File file, String line) {
    try {
      _flushInto(file);
      file.writeAsStringSync('$line\n', mode: FileMode.append);
    } catch (_) {
      // Keep the record for a later attempt instead of aborting the listener.
      _buffer(line);
    }
  }

  static Future<void> init() async {
    bootstrap();
    final file = await getLogFile();
    logFile = file;
    final firstInit = !_initialized;
    if (firstInit && Prefs().clearLogWhenStart) {
      // Only discard the previous run's file; records buffered for this
      // session stay available for the first flush below.
      try {
        file.writeAsStringSync('');
      } catch (_) {
        // A read-only log file must not stop the application from starting.
      }
    }
    _initialized = true;
    try {
      _flushInto(file);
    } catch (_) {
      // Leave buffered records pending for the next write attempt.
    }
    info('Log file: ${file.path}');
    if (firstInit) {
      unawaited(LogEnvironment.collect().then((environment) {
        for (final line in environment.split('\n')) {
          info('Environment: $line');
        }
      }));
    }
  }

  static void clear() {
    final file = logFile;
    _pending.clear();
    if (file != null) {
      try {
        file.writeAsStringSync('');
      } catch (_) {
        // Clearing must not crash when the file is temporarily unavailable.
      }
    }
    DetailedRuntimeLog.clear();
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
