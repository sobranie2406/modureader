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

  static String message(String raw, Locale locale) {
    var text = raw.trim();
    if (text.length >= 2 && text.startsWith('[') && text.endsWith(']')) {
      text = text.substring(1, text.length - 1).trim();
    }
    final zh = _isChinese(locale);
    for (final rule in _rules) {
      final match = rule.pattern.firstMatch(text);
      if (match != null) {
        text = _render(rule, match, zh);
        break;
      }
    }
    text = _applyTerms(text, zh);
    text = _explainStatus(text, zh);
    return text;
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
    400: '请求有误',
    401: '未授权，请检查密钥或登录状态',
    403: '禁止访问，权限不足',
    404: '资源不存在',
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
    400: 'bad request',
    401: 'unauthorized; check the key or sign-in state',
    403: 'forbidden; permission denied',
    404: 'not found',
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
    // Application / startup / lifecycle / navigation
    _Rule(
        RegExp(r'^App main start$'), '应用启动流程开始', 'Application startup begins'),
    _Rule(RegExp(r'^App start; version=(.+)$'), '应用开始启动；版本：{1}',
        'Application start; version: {1}'),
    _Rule(RegExp(r'^AnxError init$'), '全局错误捕获已初始化',
        'Global error handling initialized'),
    _Rule(RegExp(r'^Log file: (.+)$'), '日志文件：{1}', 'Log file: {1}'),
    _Rule(RegExp(r'^Environment: (.+)$'), '运行环境：{1}', 'Environment: {1}'),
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
    _Rule(RegExp(r'^Lifecycle: (.+)$'), '应用生命周期：{1}', 'App lifecycle: {1}'),
    _Rule(RegExp(r'^Navigation: (push|pop|replace) (.+)$'), '页面导航：{1} {2}',
        'Navigation: {1} {2}'),
    // Network
    _Rule(
        RegExp(r'^HTTP (\S+) (\S+) (\S+) -> (\d+) \((\d+) ms\)$'),
        '网络请求 · {1}：{2} {3}，状态码 {4}，耗时 {5} 毫秒',
        'HTTP request · {1}: {2} {3} → status {4}, {5} ms'),
    _Rule(
        RegExp(r'^HTTP (\S+) (\S+) (\S+) failed \((\d+) ms\)(?:: (.+))?$'),
        '网络请求 · {1}：{2} {3} 失败，耗时 {4} 毫秒{5}',
        'HTTP request · {1}: {2} {3} failed after {4} ms{5}'),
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
