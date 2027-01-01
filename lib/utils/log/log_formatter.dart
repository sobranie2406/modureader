import 'package:flutter/widgets.dart';
import 'package:logging/logging.dart';

/// Turns recognized machine-oriented log text into a readable, localized form.
/// Only the page display uses this; the log file and its export/share keep
/// the original raw text.
abstract final class LogFormatter {
  static bool _isChinese(Locale locale) => locale.languageCode == 'zh';

  static String levelLabel(Level level, Locale locale) {
    final zh = _isChinese(locale);
    if (level == Level.SEVERE) return zh ? '错误' : 'Error';
    if (level == Level.WARNING) return zh ? '警告' : 'Warning';
    if (level == Level.INFO) return zh ? '信息' : 'Info';
    return level.name;
  }

  /// Display-friendly timestamp without [DateTime.toString]'s microseconds.
  static String timeLabel(DateTime time) {
    final local = time.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }

  static String message(String raw, Locale locale) {
    var text = raw.trim();
    if (text.length >= 2 && text.startsWith('[') && text.endsWith(']')) {
      text = text.substring(1, text.length - 1).trim();
    }
    final zh = _isChinese(locale);
    String finish(String value) =>
        _explainStatus(_applyTerms(_applyLabels(value, zh), zh), zh);

    if (text.startsWith('HTTP ')) {
      final http = _formatHttp(text, zh);
      if (http != null) return finish(http);
    }
    if (text.startsWith('Navigation: ')) {
      final navigation = _formatNavigation(text, zh);
      if (navigation != null) return finish(navigation);
    }
    if (text.startsWith('Lifecycle: ')) {
      final state = text.substring('Lifecycle: '.length).trim();
      final label = zh ? _lifecycleZh[state] : _lifecycleEn[state];
      if (label != null) return finish(label);
    }
    for (final rule in _rules) {
      final match = rule.pattern.firstMatch(text);
      if (match != null) {
        text = _render(rule, match, zh);
        break;
      }
    }
    return finish(text);
  }

  static String _render(_Rule rule, RegExpMatch match, bool zh) {
    final template = zh ? rule.zh : rule.en;
    return template.replaceAllMapped(RegExp(r'\{(\d+)\}'), (placeholder) {
      final index = int.parse(placeholder[1]!);
      return index <= match.groupCount
          ? (match.group(index) ?? '')
          : placeholder[0]!;
    });
  }

  static final _httpSuccess =
      RegExp(r'^HTTP (\S+) (\w+) (\S+) -> (\d+) \((\d+) ms\)$');
  static final _httpFailedStatus =
      RegExp(r'^HTTP (\S+) (\w+) (\S+) failed -> (\d+) \((\d+) ms\): (.+)$');
  static final _httpFailed =
      RegExp(r'^HTTP (\S+) (\w+) (\S+) failed \((\d+) ms\): (.+)$');
  static final _navigationPattern =
      RegExp(r'^Navigation: (push|pop|replace) (.+)$');

  static String? _formatHttp(String text, bool zh) {
    var match = _httpSuccess.firstMatch(text);
    if (match != null) {
      final feature = _featureLabel(match.group(1)!, zh);
      final status = int.tryParse(match.group(4)!) ?? 0;
      final outcomeZh = status >= 200 && status < 300
          ? '成功'
          : status >= 300 && status < 400
              ? '收到重定向'
              : '请求完成，但服务器返回了错误状态';
      final outcomeEn = status >= 200 && status < 300
          ? 'succeeded'
          : status >= 300 && status < 400
              ? 'received a redirect'
              : 'completed with a server error';
      return zh
          ? '网络请求 · $feature：${match.group(2)} ${match.group(3)} $outcomeZh，状态码 $status，耗时 ${match.group(5)} 毫秒'
          : 'Network request · $feature: ${match.group(2)} ${match.group(3)} $outcomeEn — status $status, ${match.group(5)} ms';
    }
    match = _httpFailedStatus.firstMatch(text);
    if (match != null) {
      final feature = _featureLabel(match.group(1)!, zh);
      final reason = _dioReason(match.group(6)!, zh);
      return zh
          ? '网络请求 · $feature：${match.group(2)} ${match.group(3)} 失败，状态码 ${match.group(4)}，耗时 ${match.group(5)} 毫秒，原因：$reason'
          : 'Network request · $feature: ${match.group(2)} ${match.group(3)} failed — status ${match.group(4)}, ${match.group(5)} ms; reason: $reason';
    }
    match = _httpFailed.firstMatch(text);
    if (match != null) {
      final feature = _featureLabel(match.group(1)!, zh);
      final reason = _dioReason(match.group(5)!, zh);
      return zh
          ? '网络请求 · $feature：${match.group(2)} ${match.group(3)} 失败，耗时 ${match.group(4)} 毫秒，原因：$reason'
          : 'Network request · $feature: ${match.group(2)} ${match.group(3)} failed after ${match.group(4)} ms; reason: $reason';
    }
    return null;
  }

  static String? _formatNavigation(String text, bool zh) {
    final match = _navigationPattern.firstMatch(text);
    if (match == null) return null;
    final action = match.group(1)!;
    final target = match.group(2)!;
    if (target.contains('PopupMenuRoute')) {
      if (action == 'pop') return zh ? '关闭了菜单' : 'Closed a menu';
      return zh ? '打开了菜单' : 'Opened a menu';
    }
    if (target == '/') {
      return zh ? '打开首页' : 'Opened the home page';
    }
    final looksLikeRouteClass =
        target.endsWith('>') || target.contains('Route');
    if (looksLikeRouteClass) {
      if (action == 'pop') return zh ? '返回上一页' : 'Went back';
      if (action == 'replace') return zh ? '切换了页面' : 'Switched to another page';
      return zh ? '打开了一个新页面' : 'Opened a new page';
    }
    if (action == 'pop') return zh ? '关闭了页面：$target' : 'Closed page: $target';
    if (action == 'replace') {
      return zh ? '切换了页面：$target' : 'Switched to page: $target';
    }
    return zh ? '打开了页面：$target' : 'Opened page: $target';
  }

  static const _lifecycleZh = {
    'resumed': '应用回到前台',
    'inactive': '应用暂时失去焦点',
    'paused': '应用切到后台',
    'hidden': '应用窗口已隐藏',
    'detached': '应用正在关闭',
  };
  static const _lifecycleEn = {
    'resumed': 'App returned to the foreground',
    'inactive': 'App lost focus (another window may be active)',
    'paused': 'App moved to the background',
    'hidden': 'App window hidden',
    'detached': 'App is detaching',
  };

  static const _featuresZh = {
    'updates': '检查更新',
    's3': 'S3 云存储',
    'webdav_sync': 'WebDAV 同步',
    'webdav_library': 'WebDAV 远程书库',
    'tts': '朗读',
    'tts_openai': 'OpenAI 朗读',
    'tts_deepseek': 'DeepSeek 朗读',
    'tts_edge': 'Edge 朗读',
    'ai': 'AI 对话',
    'ai_models': 'AI 模型列表',
    'translate_api': '翻译',
    'translate_google': 'Google 翻译',
    'translate_microsoft': 'Microsoft 翻译',
    'translate_deepl': 'DeepL 翻译',
    'translate_deeplx': 'DeepLX 翻译',
    'dictionary': '在线词典',
    'ocr_model': 'OCR 模型下载',
    'fonts': '字体下载',
    'fonts_mirror': '字体镜像检查',
    'embedding_models': '向量模型下载',
    'bangumi_api': 'Bangumi',
    'bangumi': 'Bangumi',
    'bangumi_oauth': 'Bangumi 登录',
    'weread': '微信读书',
  };
  static const _featuresEn = {
    'updates': 'check for updates',
    's3': 'S3 cloud storage',
    'webdav_sync': 'WebDAV sync',
    'webdav_library': 'WebDAV library',
    'tts': 'narration',
    'tts_openai': 'OpenAI narration',
    'tts_deepseek': 'DeepSeek narration',
    'tts_edge': 'Edge narration',
    'ai': 'AI chat',
    'ai_models': 'AI model list',
    'translate_api': 'translation',
    'translate_google': 'Google translation',
    'translate_microsoft': 'Microsoft translation',
    'translate_deepl': 'DeepL translation',
    'translate_deeplx': 'DeepLX translation',
    'dictionary': 'online dictionary',
    'ocr_model': 'OCR model download',
    'fonts': 'font download',
    'fonts_mirror': 'font mirror check',
    'embedding_models': 'embedding model download',
    'bangumi_api': 'Bangumi',
    'bangumi': 'Bangumi',
    'bangumi_oauth': 'Bangumi sign-in',
    'weread': 'WeRead',
  };

  static const _dioReasonsZh = {
    'badResponse': '服务器返回了异常状态',
    'connectionTimeout': '连接服务器超时',
    'sendTimeout': '发送请求超时',
    'receiveTimeout': '接收响应超时',
    'connectionError': '网络连接失败',
    'badCertificate': '安全证书无效',
    'cancel': '请求已取消',
    'unknown': '未知错误',
  };
  static const _dioReasonsEn = {
    'badResponse': 'the server returned an error status',
    'connectionTimeout': 'connecting to the server timed out',
    'sendTimeout': 'sending the request timed out',
    'receiveTimeout': 'receiving the response timed out',
    'connectionError': 'network connection failed',
    'badCertificate': 'the security certificate is invalid',
    'cancel': 'the request was cancelled',
    'unknown': 'unknown error',
  };

  static String _featureLabel(String scope, bool zh) =>
      (zh ? _featuresZh[scope] : _featuresEn[scope]) ?? scope;

  static String _dioReason(String raw, bool zh) {
    final key = raw.trim();
    final zhReason = _dioReasonsZh[key];
    if (zhReason == null) return raw;
    return zh ? '$zhReason（$key）' : '${_dioReasonsEn[key]} ($key)';
  }

  static String _applyLabels(String text, bool zh) {
    if (!zh) return text;
    var result = text;
    for (final entry in _labelsZh.entries) {
      result = result.replaceAll(entry.key, entry.value);
    }
    result = result
        .replaceAll('平台：windows', '平台：Windows')
        .replaceAll('平台：android', '平台：Android')
        .replaceAll('平台：ios', '平台：iOS')
        .replaceAll('平台：macos', '平台：macOS')
        .replaceAll('平台：linux', '平台：Linux')
        .replaceAll('平台：ohos', '平台：HarmonyOS');
    return result;
  }

  static const _labelsZh = <String, String>{
    'Android WebView provider: ': 'Android WebView 组件：',
    'Modu version: ': 'Modu 版本：',
    'Device environment: ': '设备环境：',
    'Process ABI: ': '进程架构：',
    'productName: ': '产品名称：',
    'displayVersion: ': '显示版本：',
    'buildNumber: ': '构建号：',
    'systemMemoryInMegabytes: ': '系统内存（MB）：',
    'numberOfCores: ': 'CPU 核心数：',
    'Platform: ': '平台：',
  };

  static String _applyTerms(String text, bool zh) {
    for (final term in _terms) {
      if (!text.contains(term.token)) continue;
      text = text.replaceAll(term.token,
          zh ? '${term.zh}（${term.token}）' : '${term.en} (${term.token})');
    }
    return text;
  }

  static String _explainStatus(String text, bool zh) {
    return text.replaceAllMapped(RegExp(r'(状态码 |status )(\d{3})'), (match) {
      final code = int.parse(match[2]!);
      final note = zh ? _statusZh[code] : _statusEn[code];
      if (note == null) return match[0]!;
      return zh ? '${match[1]}$code（$note）' : '${match[1]}$code ($note)';
    });
  }

  static const _statusZh = {
    301: '永久重定向',
    302: '临时重定向',
    303: '临时跳转',
    304: '内容未变化',
    307: '临时重定向（保留请求方法）',
    308: '永久重定向（保留请求方法）',
    400: '请求有误',
    401: '未授权，请检查密钥或登录状态',
    403: '拒绝访问，权限不足',
    404: '资源不存在',
    405: '请求方法不被允许',
    408: '请求超时',
    409: '冲突',
    413: '内容过大',
    415: '不支持的内容格式',
    422: '数据校验失败',
    429: '请求过于频繁，请稍后重试',
    500: '服务器内部错误',
    502: '网关错误',
    503: '服务暂不可用',
    504: '网关超时',
  };

  static const _statusEn = {
    301: 'permanent redirect',
    302: 'temporary redirect',
    303: 'temporary redirect',
    304: 'not modified',
    307: 'temporary redirect keeping the request method',
    308: 'permanent redirect keeping the request method',
    400: 'bad request',
    401: 'unauthorized; check the key or sign-in state',
    403: 'access denied; insufficient permission',
    404: 'not found',
    405: 'method not allowed',
    408: 'request timeout',
    409: 'conflict',
    413: 'content too large',
    415: 'unsupported content type',
    422: 'validation failed',
    429: 'too many requests; retry later',
    500: 'internal server error',
    502: 'bad gateway',
    503: 'service unavailable',
    504: 'gateway timeout',
  };

  static const _terms = <_Term>[
    _Term('SqfliteDatabaseException', '数据库异常', 'Database error'),
    _Term('LateInitializationError', '对象尚未初始化',
        'object used before initialization'),
    _Term('MissingPluginException', '系统功能不可用',
        'feature unavailable on this platform'),
    _Term('UnsupportedError', '操作不受支持', 'unsupported operation'),
    _Term('HandshakeException', '安全连接握手失败', 'TLS handshake failed'),
    _Term('FileSystemException', '文件读写异常', 'file system error'),
    _Term('SocketException', '网络连接异常', 'network connection error'),
    _Term('TimeoutException', '操作超时', 'operation timed out'),
    _Term('DioException', '网络请求异常', 'HTTP request error'),
    _Term('DatabaseException', '数据库异常', 'database error'),
    _Term('PlatformException', '系统接口异常', 'platform error'),
    _Term('ArgumentError', '参数错误', 'invalid argument'),
    _Term('FormatException', '数据格式错误', 'invalid data format'),
    _Term('RangeError', '数值超出范围', 'value out of range'),
    _Term('StateError', '状态错误', 'invalid state'),
    _Term('UNIQUE constraint failed', '唯一性约束冲突', 'unique constraint failed'),
    _Term('NOT NULL constraint failed', '非空约束冲突', 'not-null constraint failed'),
    _Term('No space left on device', '设备存储空间不足', 'not enough storage space'),
    _Term('Connection refused', '连接被拒绝', 'connection refused'),
    _Term('Connection timed out', '连接超时', 'connection timed out'),
    _Term('Connection reset by peer', '连接被对端重置', 'connection reset by peer'),
    _Term('Permission denied', '没有访问权限', 'permission denied'),
    _Term('database is locked', '数据库被锁定', 'database is locked'),
    _Term('database is closed', '数据库已关闭', 'database is closed'),
    _Term('no such table', '数据表不存在', 'table does not exist'),
    _Term('channel-error', '系统通道错误', 'platform channel error'),
    _Term('Failed host lookup', '域名解析失败', 'host lookup failed'),
    _Term('Network is unreachable', '网络不可用', 'network unreachable'),
    _Term('Certificate verify failed', '安全证书校验失败',
        'certificate verification failed'),
  ];

  static final List<_Rule> _rules = <_Rule>[
    // Application / startup / environment
    _Rule(
        RegExp(r'^App main start$'), '应用启动流程开始', 'Application startup begins'),
    _Rule(RegExp(r'^App start; version=(.+)$'), '应用开始启动；版本：{1}',
        'Application start; version: {1}'),
    _Rule(RegExp(r'^Window position valid: (.+)$'), '窗口位置有效：{1}',
        'Window position valid: {1}'),
    _Rule(RegExp(r'^AnxError init$'), '全局错误捕获已初始化',
        'Global error handling initialized'),
    _Rule(RegExp(r'^Log file: (.+)$'), '日志文件：{1}', 'Log file: {1}'),
    _Rule(RegExp(r'^Environment: (.+)$'), '运行环境：{1}', 'Environment: {1}'),
    _Rule(RegExp(r'^Database: database path: (.+)$'), '数据库路径：{1}',
        'Database path: {1}'),
    _Rule(RegExp(r'^Server: Serving at (.+)$'), '本地服务已启动：{1}',
        'Local server listening at {1}'),
    _Rule(RegExp(r'^WebView2 environment ready: (.+)$'),
        'WebView2 环境已就绪：版本 {1}', 'WebView2 environment ready: version {1}'),
    _Rule(RegExp(r'^WebView2 environment: ready$'), 'WebView2 环境：已就绪',
        'WebView2 environment: ready'),
    _Rule(RegExp(r'^WebView2 environment: unavailable$'), 'WebView2 环境：不可用',
        'WebView2 environment: unavailable'),
    _Rule(RegExp(r'^WebView2 environment: (.+)$'), 'WebView2 环境：{1}',
        'WebView2 environment: {1}'),
    _Rule(RegExp(r'^onWindowClose: .*$'), '窗口正在关闭', 'Window is closing'),
    _Rule(RegExp(r'^Version check result: VersionCheckType\.normal$'),
        '版本检查结果：正常', 'Version check result: normal'),
    _Rule(RegExp(r'^Version check result: (.+)$'), '版本检查结果：{1}',
        'Version check result: {1}'),
    _Rule(RegExp(r'^Normal startup, proceeding to main app$'), '正常启动，正在进入主界面',
        'Normal startup; opening the main interface'),
    _Rule(RegExp(r'^Startup: configuring application$'), '启动：正在初始化应用',
        'Startup: configuring application'),
    _Rule(RegExp(r'^Startup: base path ready$'), '启动：基础路径已就绪',
        'Startup: base path ready'),
    _Rule(RegExp(r'^Startup: book sources ready$'), '启动：书籍来源已就绪',
        'Startup: book sources ready'),
    _Rule(RegExp(r'^Startup: database ready$'), '启动：数据库已就绪',
        'Startup: database ready'),
    _Rule(RegExp(r'^Startup: database ready after migration$'),
        '启动：数据迁移后数据库已就绪', 'Startup: database ready after migration'),
    _Rule(RegExp(r'^Startup: plugin host ready$'), '启动：插件宿主已就绪',
        'Startup: plugin host ready'),
    _Rule(RegExp(r'^Startup: local server started$'), '启动：本地服务已启动',
        'Startup: local server started'),
    _Rule(
        RegExp(r'^Startup: UI attached$'), '启动：界面已加载', 'Startup: UI attached'),
    // Sync
    _Rule(RegExp(r'^Sync already in progress, skipping$'), '同步已在进行中，已跳过',
        'Sync already in progress; skipped'),
    _Rule(RegExp(r"^Sync cancelled before merge at the user's request$"),
        '用户取消，未合并同步', 'Sync cancelled before merge at the user request'),
    _Rule(RegExp(r'^Sync ping success$'), '同步连接测试成功',
        'Sync connection test succeeded'),
    _Rule(RegExp(r'^No sync client configured$'), '未配置同步服务',
        'No sync service configured'),
    _Rule(RegExp(r'^Sync: syncFiles$'), '同步：同步文件', 'Sync: syncing files'),
    _Rule(RegExp(r'^Sync network check unavailable: (.+)$'), '同步网络检查不可用：{1}',
        'Sync network check unavailable: {1}'),
    _Rule(RegExp(r'^Sync progress save failed: (.+)$'), '同步进度保存失败：{1}',
        'Saving sync progress failed: {1}'),
    _Rule(RegExp(r'^Lifecycle sync failed: (.+)$'), '前后台切换同步失败：{1}',
        'Lifecycle sync failed: {1}'),
    _Rule(RegExp(r'^Lifecycle progress save failed: (.+)$'), '前后台切换进度保存失败：{1}',
        'Lifecycle progress save failed: {1}'),
    _Rule(RegExp(r'^Sync incomplete: (.+)$'), '同步未完成：{1}',
        'Sync incomplete: {1}'),
    _Rule(RegExp(r'^Sync metadata: (.+)$'), '同步元数据：{1}', 'Sync metadata: {1}'),
    _Rule(RegExp(r'^Sync journal maintenance deferred: (.+)$'), '同步日志维护已延后：{1}',
        'Sync journal maintenance deferred: {1}'),
    _Rule(
        RegExp(r'^WebDAV: Starting download for (\d+) remote books\.$'),
        'WebDAV：开始下载 {1} 本远程书籍',
        'WebDAV: starting download of {1} remote books'),
    _Rule(RegExp(r'^WebDAV: Downloading book ID (\S+): (.*)$'),
        'WebDAV：正在下载书籍（ID {1}）：{2}', 'WebDAV: downloading book ID {1}: {2}'),
    _Rule(
        RegExp(r'^WebDAV: Failed to download book ID (\S+): (.*)$'),
        'WebDAV：下载书籍失败（ID {1}）：{2}',
        'WebDAV: downloading book ID {1} failed: {2}'),
    _Rule(RegExp(r'^Failed to upload book:? (.*)$'), '上传书籍失败：{1}',
        'Uploading book failed: {1}'),
    _Rule(RegExp(r'^Failed to download book:? (.*)$'), '下载书籍失败：{1}',
        'Downloading book failed: {1}'),
    _Rule(RegExp(r'^Failed to restore from backup:? (.*)$'), '从备份恢复失败：{1}',
        'Restoring from backup failed: {1}'),
    _Rule(RegExp(r'^Database restored from backup:? (.*)$'), '已从备份恢复数据库：{1}',
        'Database restored from backup: {1}'),
    _Rule(RegExp(r'^Sync connectivity monitor failed: (.+)$'), '同步网络状态监听失败：{1}',
        'Sync connectivity monitor failed: {1}'),
    // Import / export / backup
    _Rule(RegExp(r'^exportData: start$'), '导出数据：开始', 'Export data: started'),
    _Rule(RegExp(r'^exportData: Saved to: (.+)$'), '导出数据：已保存到 {1}',
        'Export data: saved to {1}'),
    _Rule(RegExp(r'^exportData: Cancelled$'), '导出数据：已取消',
        'Export data: cancelled'),
    _Rule(RegExp(r'^importData: start$'), '导入数据：开始', 'Import data: started'),
    _Rule(RegExp(r'^importData: import success$'), '导入数据：导入成功',
        'Import data: succeeded'),
    _Rule(RegExp(r'^importData: cannot get file path$'), '导入数据：无法获取文件路径',
        'Import data: unable to get the file path'),
    _Rule(RegExp(r'^importData: zip file not found$'), '导入数据：找不到压缩包文件',
        'Import data: archive not found'),
    _Rule(RegExp(r'^importData: error while unzipping or copying files: (.*)$'),
        '导入数据：解压或复制文件出错：{1}', 'Import data: unzip or copy failed: {1}'),
    // Plugins
    _Rule(RegExp(r'^Plugin host initialization failed:? (.*)$'),
        '插件宿主初始化失败：{1}', 'Plugin host initialization failed: {1}'),
    _Rule(
        RegExp(r'^Plugin host initialization failed after migration:? (.*)$'),
        '迁移后插件宿主初始化失败：{1}',
        'Plugin host initialization failed after migration: {1}'),
    _Rule(RegExp(r'^Could not restore plugin permissions: (.*)$'),
        '无法恢复插件权限：{1}', 'Could not restore plugin permissions: {1}'),
    _Rule(RegExp(r'^Could not persist reconciled plugin state: (.*)$'),
        '无法保存插件状态：{1}', 'Could not persist plugin state: {1}'),
    _Rule(RegExp(r'^Reader-open plugin failed: (.*)$'), '打开阅读插件失败：{1}',
        'Opening the reader plugin failed: {1}'),
    // TTS
    _Rule(RegExp(r'^TTS initialization; backend=(.*)$'), 'TTS 初始化；后端：{1}',
        'TTS initialization; backend: {1}'),
    _Rule(RegExp(r'^TTS network transport: unavailable$'), 'TTS 网络传输：不可用',
        'TTS network transport: unavailable'),
    _Rule(RegExp(r'^TTS transport pause$'), 'TTS 播放传输：暂停',
        'TTS transport: paused'),
    _Rule(RegExp(r'^TTS transport play rejected: audio focus denied$'),
        'TTS 播放被拒绝：音频焦点被占用', 'TTS play rejected: audio focus denied'),
    _Rule(RegExp(r'^TTS transport preparation failed: (.*)$'), 'TTS 播放准备失败：{1}',
        'TTS transport preparation failed: {1}'),
    _Rule(RegExp(r'^TTS playback command failed: (.*)$'), 'TTS 播放命令失败：{1}',
        'TTS playback command failed: {1}'),
    _Rule(RegExp(r'^TTS player control failed: (.*)$'), 'TTS 播放器控制失败：{1}',
        'TTS player control failed: {1}'),
    _Rule(RegExp(r'^TTS system waiting for native audio start$'),
        'TTS：等待系统原生音频开始', 'TTS is waiting for native audio to start'),
    _Rule(RegExp(r'^TTS volume update failed: (.*)$'), 'TTS 音量更新失败：{1}',
        'TTS volume update failed: {1}'),
    _Rule(RegExp(r'^TTS player cleanup failed: (.*)$'), 'TTS 播放器清理失败：{1}',
        'TTS player cleanup failed: {1}'),
    _Rule(RegExp(r'^TTS service cleanup failed: (.*)$'), 'TTS 服务清理失败：{1}',
        'TTS service cleanup failed: {1}'),
    _Rule(RegExp(r'^TTS navigation failed: (.*)$'), 'TTS 导航失败：{1}',
        'TTS navigation failed: {1}'),
    _Rule(RegExp(r'^TTS interruption failed: (.*)$'), 'TTS 中断操作失败：{1}',
        'TTS interruption failed: {1}'),
    _Rule(RegExp(r'^AI role preprocess: trying the default service$'),
        'AI 角色预处理：尝试默认服务', 'AI role preprocessing: trying the default service'),
    _Rule(RegExp(r'^AI role preprocess(?:ing)? failed: (.*)$'),
        'AI 角色预处理失败：{1}', 'AI role preprocessing failed: {1}'),
    _Rule(RegExp(r'^Playback error: (.*)$'), '播放错误：{1}', 'Playback error: {1}'),
    _Rule(RegExp(r'^Player loop error: (.*)$'), '播放器循环错误：{1}',
        'Player loop error: {1}'),
    _Rule(RegExp(r'^Prefetcher error: (.*)$'), '预取错误：{1}',
        'Prefetcher error: {1}'),
    _Rule(RegExp(r'^Collect sentences error: (.*)$'), '收集句子错误：{1}',
        'Sentence collection error: {1}'),
    // Reader / AI / miscellaneous
    _Rule(RegExp(r'^Reader initial load failed$'), '阅读器初始加载失败',
        'Reader initial load failed'),
    _Rule(RegExp(r'^Webview: "(?:ModuUA|AnxUA)"? ?"?(.*?)"?$'),
        '网页 User-Agent：{1}', 'Web User-Agent: {1}'),
    _Rule(RegExp(r'^Webview: "book\.js"$'), '阅读页面脚本已加载（book.js）',
        'Reader page script loaded (book.js)'),
    _Rule(RegExp(r'^Webview: (.*)$'), '网页脚本消息：{1}', 'Web content message: {1}'),
    _Rule(RegExp(r'^ReadingPage: poped: (.+)$'), '离开阅读页：{1}',
        'Left the reader: {1}'),
    _Rule(RegExp(r'^CurrentReading: finish reading (.+)$'), '读完了：{1}',
        'Finished reading: {1}'),
    _Rule(RegExp(r'^Pop successfully ReadingPage: (.+)$'), '成功返回阅读页：{1}',
        'Returned from the reader: {1}'),
    _Rule(RegExp(r'^Reader sync refresh failed: (.*)$'), '阅读器同步刷新失败：{1}',
        'Reader sync refresh failed: {1}'),
    _Rule(RegExp(r'^Reader rotation restore failed: (.*)$'), '阅读器旋转恢复失败：{1}',
        'Reader rotation restore failed: {1}'),
    _Rule(RegExp(r'^Reader wake sync failed: (.*)$'), '阅读器唤醒同步失败：{1}',
        'Reader wake sync failed: {1}'),
    _Rule(RegExp(r'^Reading timed sync: (.*)$'), '阅读定时同步：{1}',
        'Reading timed sync: {1}'),
    _Rule(RegExp(r'^Error decoding image: (.*)$'), '图片解码错误：{1}',
        'Image decoding error: {1}'),
    _Rule(RegExp(r'^StorageInfo clearCache error: (.*)$'), '清理缓存出错：{1}',
        'Clearing cache failed: {1}'),
    _Rule(RegExp(r'^Log export failed: (.*)$'), '日志导出失败：{1}',
        'Log export failed: {1}'),
    _Rule(RegExp(r'^Log share failed: (.*)$'), '日志分享失败：{1}',
        'Log share failed: {1}'),
    _Rule(RegExp(r'^AI estimate prompt overhead failed: (.*)$'),
        'AI 用量预估失败：{1}', 'AI estimate overhead failed: {1}'),
    _Rule(RegExp(r'^AI estimate calibration update failed: (.*)$'),
        'AI 预估校准更新失败：{1}', 'AI estimate calibration update failed: {1}'),
    _Rule(
        RegExp(r'^AI settings sync skipped: encryption password missing$'),
        'AI 设置同步已跳过：缺少加密密码',
        'AI settings sync skipped: encryption password missing'),
    _Rule(
        RegExp(r'^Reading skill index unavailable; using reader source$'),
        '阅读技能索引不可用，改用阅读器来源',
        'Reading skill index unavailable; using reader source'),
    _Rule(
        RegExp(r'^Recovered (\d+) books into the vectorization queue$'),
        '已将 {1} 本书恢复到向量化队列',
        'Recovered {1} books into the vectorization queue'),
    _Rule(RegExp(r'^Replaced-book cleanup: reclaimed=(\d+)$'),
        '已替换书籍清理：回收 {1} 项', 'Replaced-book cleanup: reclaimed={1}'),
    _Rule(RegExp(r'^Failed to refresh book list: (.*)$'), '刷新书籍列表失败：{1}',
        'Refreshing the book list failed: {1}'),
    _Rule(RegExp(r'^Ignored invalid external link: (.*)$'), '已忽略无效的外部链接：{1}',
        'Ignored invalid external link: {1}'),
    _Rule(RegExp(r'^Failed to open external link: (.*)$'), '打开外部链接失败：{1}',
        'Failed to open external link: {1}'),
    // Generic fallbacks
    _Rule(RegExp(r'^Failed to (.+)$'), '操作失败：{1}', 'Failed: {1}'),
    _Rule(RegExp(r'^Could not (.+)$'), '无法完成：{1}', 'Could not complete: {1}'),
  ];
}

class _Rule {
  const _Rule(this.pattern, this.zh, this.en);
  final RegExp pattern;
  final String zh;
  final String en;
}

class _Term {
  const _Term(this.token, this.zh, this.en);
  final String token;
  final String zh;
  final String en;
}
