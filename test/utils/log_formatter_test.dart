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
    expect(LogFormatter.message('[Lifecycle: resumed]', zh), '应用回到前台');
    expect(LogFormatter.message('[Lifecycle: resumed]', en),
        'App returned to the foreground');
    expect(LogFormatter.message('[Lifecycle: inactive]', zh), '应用暂时失去焦点');
  });

  test('navigation renders as user-facing actions', () {
    expect(
        LogFormatter.message(
            '[Navigation: push MotionCupertinoPageRoute<dynamic>]', zh),
        '打开了一个新页面');
    expect(
        LogFormatter.message(
            '[Navigation: push _PopupMenuRoute<_LogAction?>]', zh),
        '打开了菜单');
    expect(
        LogFormatter.message(
            '[Navigation: pop _PopupMenuRoute<_LogAction?>]', zh),
        '关闭了菜单');
    expect(LogFormatter.message('[Navigation: push /]', zh), '打开首页');
    expect(
        LogFormatter.message(
            '[Navigation: push MotionCupertinoPageRoute<dynamic>]', en),
        'Opened a new page');
  });

  test('startup environment details are localized', () {
    expect(LogFormatter.message('[Window position valid: (1188.0, 292.0)]', zh),
        '窗口位置有效：(1188.0, 292.0)');
    expect(
        LogFormatter.message(
            '[Version check result: VersionCheckType.normal]', zh),
        '版本检查结果：正常');
    expect(LogFormatter.message('[Normal startup, proceeding to main app]', zh),
        '正常启动，正在进入主界面');
    expect(
        LogFormatter.message('[Server: Serving at http://127.0.0.1:14056]', zh),
        '本地服务已启动：http://127.0.0.1:14056');
    expect(
        LogFormatter.message('[WebView2 environment ready: 159.0.4402.78]', zh),
        'WebView2 环境已就绪：版本 159.0.4402.78');
    expect(LogFormatter.message('[Environment: Platform: windows]', zh),
        '运行环境：平台：Windows');
    expect(
        LogFormatter.message(
            '[Environment: systemMemoryInMegabytes: 32768]', zh),
        '运行环境：系统内存（MB）：32768');
    expect(
        LogFormatter.message(
            '[Environment: Device environment: Process ABI: windows_x64]', zh),
        '运行环境：设备环境：进程架构：windows_x64');
    expect(LogFormatter.message('[Database: database path: /data/modu]', zh),
        '数据库路径：/data/modu');
    expect(LogFormatter.message('[onWindowClose: Offset: x, Size: y]', zh),
        '窗口正在关闭');
    expect(LogFormatter.message('[Webview: "book.js"]', zh),
        '阅读页面脚本已加载（book.js）');
    expect(LogFormatter.message('[Webview: "ModuUA Mozilla/5.0"]', zh),
        '网页 User-Agent：Mozilla/5.0');
    expect(LogFormatter.message('[Webview: "AnxUA" "Mozilla/5.0 Edge"]', zh),
        '网页 User-Agent：Mozilla/5.0 Edge');
    expect(
        LogFormatter.message('[ReadingPage: poped: Book]', zh), '离开阅读页：Book');
    expect(LogFormatter.message('[CurrentReading: finish reading Book]', zh),
        '读完了：Book');
    expect(LogFormatter.message('[Pop successfully ReadingPage: Book]', zh),
        '成功返回阅读页：Book');
  });

  test('HTTP success records keep method, url, status and duration', () {
    const raw =
        '[HTTP ai POST https://api.example.com/v1/chat -> 401 (230 ms)]';
    final text = LogFormatter.message(raw, zh);
    expect(text, contains('AI 对话'));
    expect(text, contains('POST'));
    expect(text, contains('https://api.example.com/v1/chat'));
    expect(text, contains('401'));
    expect(text, contains('未授权'));
    expect(text, contains('230'));
    expect(text, isNot(contains('成功')));
  });

  test('HTTP failure with a status code maps dio reasons', () {
    const raw =
        '[HTTP updates GET https://api.github.com/repos/sobranie2406/modureader/releases/latest failed -> 403 (259 ms): badResponse]';
    final text = LogFormatter.message(raw, zh);
    expect(text, contains('检查更新'));
    expect(text, contains('失败'));
    expect(text, contains('403'));
    expect(text, contains('拒绝访问'));
    expect(text, contains('服务器返回了异常状态'));
    expect(text, contains('badResponse'));
    expect(text, contains('259'));
    expect(text, isNot(contains('failed')));
    final english = LogFormatter.message(raw, en);
    expect(english, contains('check for updates'));
    expect(english, contains('server returned an error status'));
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

  test('common HTTP scopes get friendly feature names', () {
    expect(
        LogFormatter.message(
            '[HTTP s3 GET https://cn-nb1.rains3.com/19216811 -> 200 (125 ms)]',
            zh),
        allOf(contains('S3 云存储'), contains('成功')));
    expect(
        LogFormatter.message(
            '[HTTP tts_openai POST https://api.openai.com/v1/audio/speech -> 200 (10 ms)]',
            zh),
        contains('OpenAI 朗读'));
    expect(
        LogFormatter.message(
            '[HTTP webdav_library PROPFIND https://example.com/dav -> 207 (5 ms)]',
            zh),
        contains('WebDAV 远程书库'));
  });

  test('HTTP redirects and unknown status codes remain readable', () {
    final redirect = LogFormatter.message(
        '[HTTP updates GET https://example.com/latest -> 302 (312 ms)]', zh);
    expect(redirect, contains('收到重定向'));
    expect(redirect, contains('临时重定向'));
  });

  test('time label drops microseconds', () {
    expect(LogFormatter.timeLabel(DateTime(2027, 1, 1, 17, 50, 52, 616, 510)),
        '2027-01-01 17:50:52');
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
