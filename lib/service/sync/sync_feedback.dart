import 'package:flutter/services.dart';
import 'dart:io';
import 'package:modu_reader/l10n/generated/L10n.dart';

import 'package:dio/dio.dart';
import 'package:sqflite/sqflite.dart';
import 'package:modu_reader/service/sync/ai_settings_sync.dart';
import 'package:modu_reader/service/sync/local_book_download.dart';
import 'package:modu_reader/service/sync/sync_preflight.dart';
import 'package:modu_reader/service/sync/webdav_request_policy.dart';

String bookDownloadSummary(L10n l10n,
        {required int success, required int failed}) =>
    l10n.webdavBatchDownloadFinishedReport(failed, success);

String bookIntegrityFailureMessage({
  required bool chinese,
  BookDownloadFailure reason = BookDownloadFailure.checksum,
}) {
  switch (reason) {
    case BookDownloadFailure.empty:
      return chinese
          ? '下载的书籍为空，请检查云端文件大小后重试。请勿删除原书。'
          : 'The download was empty. Check the cloud file size and retry. Keep the original book.';
    case BookDownloadFailure.html:
      return chinese
          ? '下载内容疑似网页，请检查同步地址和登录权限后重试。请勿删除原书。'
          : 'The download looks like a web page. Check the sync address and sign-in permissions. Keep the original book.';
    case BookDownloadFailure.checksum:
      return chinese
          ? '下载文件与书架记录的校验值不符。请在保留本地书籍的设备上核对原书并同步后重试。请勿删除或释放原书。'
          : 'The download does not match the library checksum. Verify and sync the original on the source device, then retry. Do not delete or release that copy.';
  }
}

enum SyncFailureCode {
  disabled,
  notConfigured,
  wifiRequired,
  encryptionFailed,
  newerDatabase
}

class SyncFeedbackFailure implements Exception {
  const SyncFeedbackFailure(this.code);
  final SyncFailureCode code;
}

String syncSuccessMessage({required bool chinese}) =>
    chinese ? '同步成功' : 'Sync successful';

/// Classify failures without logging SQL arguments, paths or server responses.
String syncFailureDiagnostic(Object error) {
  if (error is PlatformException && error.code.startsWith('icloud_')) {
    return error.code;
  }
  if (error is DioException) {
    final status = error.response?.statusCode;
    final method = error.requestOptions.method;
    const known = {
      'OPTIONS',
      'PROPFIND',
      'MKCOL',
      'HEAD',
      'PUT',
      'GET',
      'DELETE'
    };
    return 'DioException, type=${error.type.name}, '
        '${known.contains(method) ? 'httpMethod=$method, ' : ''}'
        '${status == null ? 'cause=${error.error.runtimeType}' : 'HTTP $status'}';
  }
  if (error is BookFileIntegrityException) {
    return 'BookFileIntegrityException, reason=${error.reason.name}';
  }
  if (error is! DatabaseException) return error.runtimeType.toString();
  final reason = error.isOpenFailedError()
      ? 'open_failed'
      : error.isNoSuchTableError()
          ? 'missing_table'
          : error.isReadOnlyError()
              ? 'read_only'
              : error.isDatabaseClosedError()
                  ? 'closed'
                  : error.isSyntaxError()
                      ? 'syntax'
                      : error.isUniqueConstraintError() ||
                              error.isNotNullConstraintError()
                          ? 'constraint'
                          : 'unknown';
  int? code;
  try {
    code = error.getResultCode();
  } catch (_) {
    // Some plugins omit the native error message/code entirely.
  }
  final result = error.result;
  final sql = result is Map ? result['sql'] : null;
  final operation = sql is String
      ? RegExp(
              r'^\s*(SELECT|INSERT|UPDATE|DELETE|CREATE|ALTER|DROP|PRAGMA|BEGIN|COMMIT|ROLLBACK|VACUUM)\b',
              caseSensitive: false)
          .firstMatch(sql)
          ?.group(1)
          ?.toUpperCase()
      : null;
  return 'DatabaseException, reason=$reason, code=${code ?? 'unknown'}, '
      'operation=${operation ?? 'unknown'}';
}

/// Never put raw exceptions, URLs, filenames or server response bodies in a toast.
String syncFailureMessage(Object error, {required bool chinese}) {
  String text(String zh, String en) => chinese ? zh : en;
  String reason;
  if (error is DioException && error.error is WebdavRequestBudgetExceeded) {
    final seconds =
        int.tryParse(error.response?.headers.value('retry-after') ?? '') ?? 60;
    final minutes = (seconds / 60).ceil();
    return text('同步已暂缓：本机坚果云请求预算已用完，请约 $minutes 分钟后重试。本机改动已保留；重启或立即同步不会跳过保护。',
        'Sync deferred: this device\'s Jianguoyun request budget is exhausted. Retry in about $minutes minute(s). Local changes are retained; restarting or Sync now does not bypass this protection.');
  }
  if (error is DioException && error.error is WebdavCoolingDown) {
    final seconds =
        int.tryParse(error.response?.headers.value('retry-after') ?? '') ?? 60;
    final minutes = (seconds / 60).ceil();
    return text('同步已暂缓：服务器限流或暂时不可用，请约 $minutes 分钟后再试。本机改动已保留。',
        'Sync deferred: the server is rate-limited or unavailable. Retry in about $minutes minute(s). Local changes are retained.');
  }
  if (error is PlatformException && error.code.startsWith('icloud_')) {
    reason = switch (error.code) {
      'icloud_account' => text('请在系统设置中登录 iCloud，并确认默读可以使用 iCloud。',
          'Sign in to iCloud in System Settings and allow Modu to use iCloud.'),
      'icloud_unavailable' => text('此安装版本未启用 iCloud，请使用具备 iCloud 权限的签名版本。',
          'This build needs to be signed with the iCloud capability.'),
      'icloud_quota' => text('iCloud 存储空间不足。', 'Your iCloud storage is full.'),
      'icloud_conflict' => text('其他设备正在更新阅读记录，请稍后重试。',
          'Another device is updating reading history. Try again shortly.'),
      _ => text('暂时无法读写 iCloud 书库，请检查网络及 iCloud 服务后重试。',
          'Could not access the iCloud library. Check your connection and iCloud service, then retry.'),
    };
  } else if (error is DatabaseException) {
    reason = text('同步数据库读写失败，请更新客户端后重试；请勿清除本机书库或删除云端数据。',
        'Sync database access failed. Update the app and retry; do not clear the local library or delete cloud data.');
  } else if (error is SyncFeedbackFailure) {
    reason = switch (error.code) {
      SyncFailureCode.disabled => text('云端同步未开启。', 'Cloud sync is turned off.'),
      SyncFailureCode.notConfigured => text('尚未配置同步服务，请检查同步设置。',
          'No sync service configured. Check sync settings.'),
      SyncFailureCode.wifiRequired => text('已设置仅 Wi-Fi 同步，请连接 Wi-Fi 后重试。',
          'Wi-Fi-only sync is enabled. Connect to Wi-Fi and retry.'),
      SyncFailureCode.encryptionFailed => text('服务配置加密失败，请检查加密设置。',
          'Could not encrypt service settings. Check encryption settings.'),
      SyncFailureCode.newerDatabase => text('云端数据库版本较新，请升级本设备的默读。',
          'The remote database is newer. Update Modu on this device.'),
    };
  } else if (error is AiSyncPasswordMissingException) {
    reason = text('未设置同步加密密码，请在同步设置中补充。',
        'The sync encryption password is missing. Set it in sync settings.');
  } else if (error is AiSyncDecryptionException) {
    reason = text('加密数据无法解密，请确认各设备使用相同同步密码。',
        'Could not decrypt settings. Use the same sync password on all devices.');
  } else if (error is HandshakeException ||
      error is DioException && error.type == DioExceptionType.badCertificate) {
    reason = text('服务器安全证书或加密连接校验失败，请检查服务地址及证书。',
        'Server certificate or TLS validation failed. Check the address and certificate.');
  } else if (error is SyncNetworkUnavailable) {
    reason = text('当前网络不可用或不满足仅 Wi-Fi 条件，请检查网络后重试。',
        'Network unavailable or Wi-Fi-only requirements unmet. Check your connection.');
  } else if (error is DioException && error.response?.statusCode != null) {
    final status = error.response!.statusCode!;
    reason = switch (status) {
      >= 300 && < 400 => text('服务器返回了无法安全跟随的重定向，请检查服务地址、区域及目录路径；不要删除云端数据。',
          'The server returned a redirect that cannot be followed safely. Check the endpoint, region and directory path; do not delete remote data.'),
      403
          when RegExp(r'流量|transfer quota|bandwidth|traffic limit',
                  caseSensitive: false)
              .hasMatch(error.response?.data?.toString() ?? '') =>
        text('云端流量受限，请检查服务商配额或等待重置。本机改动已保留。',
            'Cloud transfer limit reached. Check your quota or wait for a reset. Local changes are retained.'),
      401 || 403 => text('账号或目录访问被拒绝，请检查账号、密码和权限。',
          'Account or directory access denied. Check credentials and permissions.'),
      404 => text('远程目录或文件不存在，请检查同步路径。',
          'Remote directory or file not found. Check the sync path.'),
      405 when error.requestOptions.method == 'PUT' => text(
          '服务器拒绝上传，请检查同步地址和目录写入权限。本机改动已保留。',
          'The server refused the upload. Check the sync URL and folder write permissions. Local changes are retained.'),
      408 => text('服务器请求超时，请检查网络后重试。',
          'The server request timed out. Check your connection and retry.'),
      409 || 412 => text('云端数据发生并发变化，请稍后重新同步。',
          'Remote data changed concurrently. Retry sync shortly.'),
      423 =>
        text('远程文件被锁定，请稍后重试。', 'The remote file is locked. Retry shortly.'),
      429 => text('服务器请求频率受限，请稍后重试或延长同步间隔。',
          'Server rate limit reached. Retry later or increase the sync interval.'),
      509 => text('云端流量额度已用尽，请检查服务商配额或等待重置。本机改动已保留。',
          'Cloud transfer quota exhausted. Check your plan or wait for a reset. Local changes are retained.'),
      507 => text('服务器存储空间不足，请释放云端空间。',
          'The server has insufficient storage. Free remote space.'),
      >= 500 => text('服务器暂时不可用，请稍后重试。',
          'The server is temporarily unavailable. Retry later.'),
      _ => text('服务器请求未成功，请检查同步服务配置。',
          'The server request failed. Check sync configuration.'),
    };
    reason = '$reason (HTTP $status)';
  } else if (isTemporarySyncError(error)) {
    reason = text('网络连接失败或超时，请检查网络后重试；本机改动已保留。',
        'Connection failed or timed out. Check your network and retry; local changes are retained.');
  } else if (error is FileSystemException) {
    reason = text('本地文件读写失败，请检查存储空间和文件权限。',
        'Local file access failed. Check free space and file permissions.');
  } else if (error is FormatException) {
    final message = error.message;
    if (message.contains('WebDAV 重定向')) {
      reason = text('WebDAV 重定向后的目录不可用，已停止同步；请检查服务地址，不要删除云端数据。',
          'The redirected WebDAV directory is unavailable. Sync stopped; check the server address and do not delete remote data.');
    } else if (message.contains('阅读位置')) {
      reason = text('阅读位置数据无效，请更新所有设备后重试。',
          'Invalid reading-position data. Update all devices and retry.');
    } else if (message.contains('分页') ||
        message.contains('截断') ||
        message.contains('S3 listing')) {
      reason = text('服务器目录列表不完整或分页异常，已停止以避免遗漏数据。',
          'The server directory listing is incomplete or pagination is invalid. Sync stopped to avoid missing data.');
    } else if (message.contains('安全限制') || message.contains('过大')) {
      reason = text('同步数据超过安全限制，请检查同步历史和数据大小。',
          'Sync data exceeds safety limits. Check sync history and data size.');
    } else if (message.contains('版本') || message.contains('不支持')) {
      reason = text('同步数据版本或格式不兼容，请更新所有设备。',
          'Incompatible sync version or format. Update all devices.');
    } else {
      reason = text('同步数据格式或完整性校验失败，请稍后重试；不要删除云端数据。',
          'Sync data format or integrity validation failed. Retry later; do not delete remote data.');
    }
  } else if (error is UnsupportedError) {
    reason = text('服务器不支持所需同步操作，请检查服务兼容性。',
        'The server does not support a required sync operation. Check backend compatibility.');
  } else {
    reason = text('处理同步数据时发生错误，请重试或提交脱敏诊断日志。',
        'An error occurred while processing sync data. Retry or submit sanitized diagnostics.');
  }
  return chinese ? '同步失败：$reason' : 'Sync failed: $reason';
}
