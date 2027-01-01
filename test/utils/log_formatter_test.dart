import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:modu_reader/utils/log/log_formatter.dart';

void main() {
  const zh = Locale('zh');
  const en = Locale('en');

  test('level labels are localized', () {
    expect(LogFormatter.levelLabel(Level.INFO, zh), '信息');
    expect(LogFormatter.levelLabel(Level.WARNING, zh), '警告');
    expect(LogFormatter.levelLabel(Level.SEVERE, zh), '错误');
    expect(LogFormatter.levelLabel(Level.WARNING, en), 'Warning');
  });

  test('known startup and lifecycle messages are localized', () {
    expect(LogFormatter.message('[App main start]', zh), '应用启动流程开始');
    expect(LogFormatter.message('[Startup: database ready]', zh), '启动：数据库已就绪');
    expect(LogFormatter.message('[Lifecycle: resumed]', zh), '应用生命周期：resumed');
    expect(LogFormatter.message('[Lifecycle: resumed]', en),
        'App lifecycle: resumed');
  });

  test('HTTP records keep method, url, status and duration', () {
    const raw =
        '[HTTP ai POST https://api.example.com/v1/chat -> 401 (230 ms)]';
    final text = LogFormatter.message(raw, zh);
    expect(text, contains('网络请求'));
    expect(text, contains('POST'));
    expect(text, contains('https://api.example.com/v1/chat'));
    expect(text, contains('401'));
    expect(text, contains('未授权'));
    expect(text, contains('230'));
  });

  test('failed HTTP records explain well-known error types', () {
    const raw =
        '[HTTP tts GET https://tts.example.com/a failed (1500 ms): SocketException]';
    final text = LogFormatter.message(raw, zh);
    expect(text, contains('失败'));
    expect(text, contains('网络连接异常'));
    expect(text, contains('SocketException'));
    expect(text, contains('1500'));
  });

  test('sync, export/import, tts and plugin templates are localized', () {
    expect(LogFormatter.message('[Sync already in progress, skipping]', zh),
        '同步已在进行中，已跳过');
    expect(LogFormatter.message('[exportData: start]', zh), '导出数据：开始');
    expect(
        LogFormatter.message('[importData: import success]', zh), '导入数据：导入成功');
    expect(LogFormatter.message('[TTS transport pause]', zh), 'TTS 播放传输：暂停');
    expect(
        LogFormatter.message(
            '[Plugin host initialization failed: StateError]', zh),
        contains('插件宿主初始化失败'));
    expect(LogFormatter.message('[Log export failed: FileSystemException]', zh),
        contains('日志导出失败'));
  });

  test('unrecognized messages are preserved apart from outer brackets', () {
    expect(
        LogFormatter.message('[BookDetail: Image path: /private/book.png]', zh),
        'BookDetail: Image path: /private/book.png');
    expect(LogFormatter.message('plain text without brackets', zh),
        'plain text without brackets');
  });

  test('nested error reasons are localized without dropping the raw token', () {
    final text =
        LogFormatter.message('[Database error: database is locked]', zh);
    expect(text, contains('数据库被锁定'));
    expect(text, contains('database is locked'));
  });
}
