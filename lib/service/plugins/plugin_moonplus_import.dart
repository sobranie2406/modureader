import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:modu_reader/dao/book.dart';
import 'package:modu_reader/dao/database.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/service/book.dart' as bookshelf;
import 'package:modu_reader/service/book_formats.dart';
import 'package:modu_reader/service/md5_service.dart';
import 'package:modu_reader/service/plugins/plugin_script_runtime.dart';
import 'package:modu_reader/service/private_library.dart';
import 'package:modu_reader/service/remote_library/moonplus_webdav_source.dart';
import 'package:modu_reader/service/sync/row_sync_record.dart';
import 'package:modu_reader/service/sync/row_sync_store.dart';
import 'package:modu_reader/utils/get_path/get_temp_dir.dart';
import 'package:path/path.dart' as p;

class PluginMoonplusImport {
  PluginMoonplusImport(this.source, {required this.isCurrent});

  final MoonplusWebdavSource source;
  final bool Function() isCurrent;
  final _cancel = CancelToken();
  bool _importRequested = false;

  void close() {
    _cancel.cancel();
    source.close();
  }

  void _check() {
    if (!isCurrent() || _cancel.isCancelled) {
      throw const PluginScriptFailure('cancelled');
    }
  }

  Future<Object> read(Map<String, dynamic> args) async {
    _check();
    final kind = args['kind'];
    final path = args['path'];
    final offset = args['offset'];
    if (args.keys
            .any((key) => !const {'kind', 'path', 'offset'}.contains(key)) ||
        kind is! String ||
        (path != null && path is! String) ||
        offset is! int ||
        offset < 0 ||
        offset > 256 * 1024) {
      throw const PluginScriptFailure('permission');
    }
    if (kind != 'index' && path is String) _checkBookPath(path);
    final page = await source.read(
        kind: kind, path: path as String?, offset: offset, cancel: _cancel);
    _check();
    return page;
  }

  Future<Map<String, Object>> importBook(
    Map<String, dynamic> args, {
    required Future<bool> Function(String filename) confirm,
  }) async {
    _check();
    if (_importRequested) throw const PluginScriptFailure('quota');
    _importRequested = true;
    final path = args['path'];
    final times = args['readingTimes'];
    if (args.keys.any((key) => !const {
              'path',
              'title',
              'author',
              'progress',
              'readingTimes'
            }.contains(key)) ||
        path is! String ||
        times is! List ||
        times.length > 128 ||
        !_metadata(args['title']) ||
        !_metadata(args['author'])) {
      throw const PluginScriptFailure('permission');
    }
    _checkBookPath(path);
    final history = <int, ({int seconds, int clock})>{};
    final latest = DateTime.now().toUtc().millisecondsSinceEpoch + 300000;
    for (final entry in times) {
      if (entry is! Map ||
          entry.length != 3 ||
          entry['startedAtMs'] is! int ||
          entry['seconds'] is! int ||
          entry['updatedAtMs'] is! int) {
        throw const PluginScriptFailure('permission');
      }
      final started = entry['startedAtMs'] as int;
      final clock = entry['updatedAtMs'] as int;
      final seconds = entry['seconds'] as int;
      if (started <= 0 ||
          clock < started ||
          clock > latest ||
          seconds <= 0 ||
          seconds > const Duration(days: 366).inSeconds) {
        throw const PluginScriptFailure('permission');
      }
      final previous = history[started];
      if (previous == null ||
          previous.clock < clock ||
          (previous.clock == clock && previous.seconds < seconds)) {
        history[started] = (seconds: seconds, clock: clock);
      }
    }
    final progress = args['progress'];
    final fraction = progress is Map ? progress['fraction'] : null;
    final clock = progress is Map ? progress['updatedAtMs'] : null;
    if (progress != null &&
        (progress is! Map ||
            progress.keys.any((key) => !const {
                  'fraction',
                  'updatedAtMs',
                  'chapterIndex',
                  'volume',
                  'offset'
                }.contains(key)) ||
            fraction is! num ||
            !fraction.isFinite ||
            fraction < 0 ||
            fraction > 1 ||
            clock is! int ||
            clock <= 0 ||
            clock > latest)) {
      throw const PluginScriptFailure('permission');
    }

    final filename = path.split('/').last;
    if (!await confirm(filename)) return {'status': 'cancelled'};
    _check();
    final staging = await (await getAnxTempDir()).createTemp('moonplus-');
    try {
      final temporary = File(
          p.join(staging.path, 'book${p.extension(filename).toLowerCase()}'));
      await source.downloadBook(path, temporary, _cancel);
      final hash = await MD5Service.calculateFileMd5(temporary.path);
      _check();
      if (hash == null) throw const PluginScriptFailure('unavailable');
      var book = await bookDao.getBookByMd5(hash);
      final privacy = PrivateLibrary.instance;
      if (privacy.corrupt || (book != null && !_public(book, privacy))) {
        return {'status': 'unchanged'};
      }
      final added = book == null;
      if (added) {
        await bookshelf.importBook(temporary, null,
            sourceName: filename,
            canCommit: () =>
                isCurrent() && !_cancel.isCancelled && !privacy.corrupt);
        book = await bookDao.getBookByMd5(hash);
        if (book == null) throw const PluginScriptFailure('unavailable');
      }
      if (!_public(book, privacy) || (progress == null && history.isEmpty)) {
        return {'status': added ? 'imported' : 'unchanged'};
      }
      _check();
      final db = await DBHelper().database;
      final before = await RowSyncStore(db).snapshot();
      final bookId = book.id;
      final identity = before
          .where((record) => record.kind == 'book' && record.localId == bookId)
          .firstOrNull;
      final key = identity?.id;
      if (key == null) throw const PluginScriptFailure('unavailable');
      String timeId(int start) =>
          'moonplus:${sha256.convert(utf8.encode(jsonEncode([key, start])))}';
      final existingRecords = {for (final record in before) record.key: record};
      final priorPosition = existingRecords['position/$key'];
      final records = <RowSyncRecord>[
        if (fraction is num &&
            fraction > 0 &&
            clock is int &&
            (priorPosition == null ||
                clock > priorPosition.clock ||
                (priorPosition.data['last_read_position'] == '' &&
                    priorPosition.data['reading_percentage'] == 0 &&
                    !priorPosition.revision
                        .startsWith(syncPositionResetPrefix))))
          RowSyncRecord('position', key, clock, 'moonplus', false, {
            'last_read_position':
                'modu-fraction:${fraction.toStringAsFixed(12)}',
            'reading_percentage': fraction.toDouble(),
          }),
      ];
      for (final entry in history.entries) {
        final id = timeId(entry.key);
        final prior = existingRecords['time/$id'];
        final seconds = entry.value.seconds;
        if (prior != null &&
            (prior.deleted ||
                entry.value.clock < prior.clock ||
                seconds <= (prior.data['reading_time'] as int? ?? 0))) {
          continue;
        }
        final revision = 'moonplus-${seconds.toString().padLeft(8, '0')}';
        records
            .add(RowSyncRecord('time', id, entry.value.clock, revision, false, {
          'book_id': key,
          'date':
              DateTime.fromMillisecondsSinceEpoch(entry.key).toIso8601String(),
          'reading_time': seconds,
          'round': 1,
        }));
      }
      _check();
      if (records.isNotEmpty) {
        await RowSyncStore(db).merge(records, protectPrivateBooks: true);
      }
      return {
        'status': added
            ? 'imported'
            : records.isEmpty
                ? 'unchanged'
                : 'updated'
      };
    } finally {
      await staging.delete(recursive: true);
    }
  }

  static bool _metadata(Object? value) =>
      value is String && value.length <= 200;

  static bool _public(Book book, PrivateLibrary privacy) =>
      !book.isDeleted && !privacy.corrupt && !privacy.isPrivate(book);

  static void _checkBookPath(String path) {
    if (path.length > 1024 ||
        path.split('/').any((part) =>
            part.isEmpty ||
            part == '.' ||
            part == '..' ||
            part.startsWith('.') ||
            part.contains(RegExp(r'[\\\x00-\x1f\x7f]'))) ||
        !allowBookExtensions
            .contains(p.extension(path).toLowerCase().replaceFirst('.', ''))) {
      throw const PluginScriptFailure('permission');
    }
  }
}
