import 'dart:async';
import 'dart:io';
import 'package:modu_reader/l10n/generated/L10n_en.dart';
import 'package:modu_reader/l10n/generated/L10n_zh.dart';

import 'package:modu_reader/service/sync/ai_settings_sync.dart';
import 'package:modu_reader/service/sync/sync_feedback.dart';
import 'package:modu_reader/service/sync/sync_preflight.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/src/exception.dart';

void main() {
  test(
      'database diagnostics expose only categories, numeric codes and SQL verbs',
      () {
    for (final entry in {
      'open_failed /private/book.db': 'open_failed',
      'no such table: private_title': 'missing_table',
      'database readonly': 'read_only',
      'database_closed': 'closed',
      'syntax error private_payload': 'syntax',
      'UNIQUE constraint failed: private_title': 'constraint',
      'private_payload': 'unknown',
    }.entries) {
      final error = SqfliteDatabaseException(
          entry.key,
          {
            'sql': 'SELECT private_title FROM private_table',
            'arguments': ['private_key']
          },
          resultCode: 14);
      final summary = syncFailureDiagnostic(error);
      expect(summary, contains('reason=${entry.value}'));
      expect(summary, contains('code=14'));
      expect(summary, contains('operation=SELECT'));
      expect(summary, isNot(contains('private')));
      for (final chinese in [true, false]) {
        final feedback = syncFailureMessage(error, chinese: chinese);
        expect(feedback, isNot(contains('private')));
        expect(feedback, contains(chinese ? '数据库' : 'database'));
      }
    }
    expect(syncFailureDiagnostic(SqfliteDatabaseException(null, null)),
        contains('code=unknown, operation=unknown'));
  });
  test('batch download summaries do not swap successes and failures', () {
    expect(bookDownloadSummary(L10nZhCn(), success: 0, failed: 10),
        '书籍文件下载完成，0成功，10失败');
    expect(bookDownloadSummary(L10nEn(), success: 3, failed: 7),
        'Books downloaded, 3 success, 7 failed');
    expect(bookDownloadSummary(L10nZhCn(), success: 10, failed: 0),
        '书籍文件下载完成，10成功，0失败');
  });
  test('integrity failure explains source-device recovery without deletion',
      () {
    expect(bookIntegrityFailureMessage(chinese: true), contains('保留本地书籍'));
    expect(bookIntegrityFailureMessage(chinese: true), contains('请勿删除'));
    expect(bookIntegrityFailureMessage(chinese: false), contains('then retry'));
  });
  test('closed connection diagnostics omit URLs, headers and exception text',
      () {
    final e = DioException(
        requestOptions: RequestOptions(path: 'https://private.example/book'),
        error: const HttpException('private data'));
    final diagnostic = syncFailureDiagnostic(e);
    expect(diagnostic, contains('HttpException'));
    expect(diagnostic, contains('httpMethod=GET'));
    e.requestOptions.method = 'PRIVATE';
    expect(syncFailureDiagnostic(e), isNot(contains('PRIVATE')));
    expect(diagnostic, isNot(contains('private')));
    expect(diagnostic, isNot(contains('HTTP null')));
    expect(
        isTemporarySyncError(DioException(
            requestOptions: RequestOptions(), error: const FormatException())),
        isFalse);
  });

  const secret = 'private-book-and-api-key';
  DioException httpError(int status) {
    final request = RequestOptions(
      path: 'https://private.example/$secret',
      headers: {'Authorization': secret},
    );
    return DioException(
      requestOptions: request,
      type: DioExceptionType.badResponse,
      message: secret,
      response:
          Response(requestOptions: request, statusCode: status, data: secret),
    );
  }

  test('only PUT 405 reports refused uploads without exposing the URL', () {
    final error = httpError(405);
    expect(syncFailureMessage(error, chinese: true), isNot(contains('拒绝上传')));
    error.requestOptions.method = 'PUT';
    expect(syncFailureMessage(error, chinese: true), contains('目录写入权限'));
    expect(syncFailureMessage(error, chinese: false),
        contains('refused the upload'));
    expect(syncFailureMessage(error, chinese: true), isNot(contains(secret)));
  });

  test('quota response is distinguished from generic access denial', () {
    final error = httpError(403);
    error.response!.data = 'Bandwidth limit exceeded $secret';
    expect(syncFailureMessage(error, chinese: true), contains('流量'));
    expect(syncFailureMessage(error, chinese: false), isNot(contains(secret)));
  });

  test('success is a terminal, concise localized message', () {
    expect(syncSuccessMessage(chinese: true), '同步成功');
    expect(syncSuccessMessage(chinese: false), 'Sync successful');
  });
  test('redirect failures explain the path issue without disclosing addresses',
      () {
    for (final code in [301, 302, 303, 307, 308]) {
      expect(
          syncFailureMessage(httpError(code), chinese: true), contains('重定向'));
      expect(syncFailureMessage(httpError(code), chinese: false),
          isNot(contains(secret)));
    }
    expect(
        syncFailureMessage(const FormatException('WebDAV 重定向后的目录不存在'),
            chinese: true),
        contains('不要删除云端数据'));
  });

  for (final entry in {
    401: '账号',
    403: '权限',
    404: '路径',
    408: '超时',
    409: '并发',
    412: '并发',
    423: '锁定',
    429: '频率',
    500: '暂时不可用',
    507: '空间',
    509: '流量',
    400: '配置',
  }.entries) {
    test('HTTP ${entry.key} has an actionable reason without private data', () {
      final error = httpError(entry.key);
      final message = syncFailureMessage(error, chinese: true);
      expect(message, startsWith('同步失败：'));
      expect(message, contains(entry.value));
      expect(message, contains('HTTP ${entry.key}'));
      for (final chinese in [true, false]) {
        final localized = syncFailureMessage(error, chinese: chinese);
        expect(localized, isNot(contains(secret)));
        expect(localized, isNot(contains('private.example')));
      }
    });
  }

  for (final entry in <Object, String>{
    const SocketException(secret): '网络',
    TimeoutException(secret): '超时',
    const HandshakeException(secret): '证书',
    SyncNetworkUnavailable(): '网络',
    const FileSystemException(secret, secret): '本地文件',
    const FormatException('阅读位置无效', secret): '阅读位置',
    const FormatException('目录分页异常', secret): '目录列表',
    const FormatException('超过安全限制', secret): '安全限制',
    const FormatException('不支持的数据版本', secret): '不兼容',
    const FormatException(secret, secret): '完整性',
    UnsupportedError(secret): '不支持',
    StateError(secret): '处理同步数据',
    const AiSyncPasswordMissingException(): '加密密码',
    const AiSyncDecryptionException(): '无法解密',
  }.entries) {
    test('${entry.key.runtimeType} maps to ${entry.value} safely', () {
      expect(
          syncFailureMessage(entry.key, chinese: true), contains(entry.value));
      for (final chinese in [true, false]) {
        final message = syncFailureMessage(entry.key, chinese: chinese);
        expect(message, isNot(contains(secret)));
        expect(message, startsWith(chinese ? '同步失败：' : 'Sync failed: '));
      }
    });
  }

  for (final code in SyncFailureCode.values) {
    test('configuration failure $code has a localized reason', () {
      final error = SyncFeedbackFailure(code);
      expect(syncFailureMessage(error, chinese: true), startsWith('同步失败：'));
      expect(syncFailureMessage(error, chinese: false),
          startsWith('Sync failed: '));
    });
  }

  test('automatic probe retries emit only one final failure', () async {
    var attempts = 0;
    final messages = <String>[];
    try {
      await SyncPreflight(delay: (_) async {}).run(
        automatic: true,
        enabled: () => true,
        networkReady: () async => true,
        probe: () async {
          attempts++;
          throw const SocketException(secret);
        },
      );
    } catch (error) {
      messages.add(syncFailureMessage(error, chinese: true));
    }
    expect(attempts, 3);
    expect(messages, hasLength(1));
    expect(messages.single, startsWith('同步失败：'));
  });

  test('a cancelled probe does not become a failure notification', () async {
    var enabled = true;
    final completed = await SyncPreflight(delay: (_) async {
      enabled = false;
    }).run(
      automatic: true,
      enabled: () => enabled,
      networkReady: () async => false,
      probe: () async => fail('must not access network'),
    );
    expect(completed, false);
  });

  test('sync entry points do not display intermediate toast messages', () {
    final provider = File('lib/providers/sync.dart').readAsStringSync();
    final sheet = File('lib/widgets/bookshelf/sync_status_bottom_sheet.dart')
        .readAsStringSync();
    expect(provider, isNot(contains('.webdavSyncing')));
    expect(sheet, isNot(contains('AnxToast.show(l10n.webdavSyncing)')));
    expect(provider, contains('AnxToast.show(syncSuccessMessage('));
    expect(provider, contains('AnxToast.show(syncFailureMessage('));
  });
}
