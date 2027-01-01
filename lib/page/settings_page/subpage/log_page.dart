import 'package:modu_reader/utils/app_motion.dart';
import 'dart:io';
import 'dart:convert';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/service/feedback/runtime_diagnostics.dart';
import 'package:modu_reader/service/tts/media_diagnostics.dart';

import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/utils/save_file_to_download.dart';
import 'package:modu_reader/utils/get_path/log_file.dart';
import 'package:modu_reader/utils/log/log_formatter.dart';
import 'package:modu_reader/utils/share_file.dart';
import 'package:modu_reader/utils/toast/common.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'package:modu_reader/utils/log/environment.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

enum _LogAction { share, export, toggleFormat, clear }

class _LogExport {
  const _LogExport(this.fileName, this.content);
  final String fileName;
  final String content;
}

class LogPage extends StatefulWidget {
  const LogPage({super.key, this.shareFileOverride});

  /// Test seam for the platform share sheet.
  final Future<void> Function(File file)? shareFileOverride;

  @override
  State<LogPage> createState() => _LogPageState();
}

class _LogPageState extends State<LogPage> {
  List<String> logs = [];
  bool _exporting = false;
  int _loadId = 0;

  @override
  void initState() {
    super.initState();
    initData();
  }

  Future<void> initData() async {
    final id = ++_loadId;
    try {
      await AnxLog.flush();
      final logFile = await getLogFile();
      final lines = (await logFile.readAsLines()).reversed.toList();
      if (!mounted || id != _loadId) return;
      setState(() {
        logs = lines;
      });
    } catch (error) {
      AnxLog.warning('Log read failed: ${error.runtimeType}');
      if (!mounted || id != _loadId) return;
      setState(() => logs = []);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(L10n.of(context).settingsAdvancedLog),
        actions: [
          IconButton(
            key: const ValueKey('log-refresh'),
            icon: const Icon(Icons.refresh),
            onPressed: () {
              initData();
            },
          ),
          PopupMenuButton<_LogAction>(
            key: const ValueKey('log-menu'),
            popUpAnimationStyle: AppMotion.style,
            onSelected: (action) {
              switch (action) {
                case _LogAction.share:
                  shareLog();
                case _LogAction.export:
                  exportLog();
                case _LogAction.toggleFormat:
                  setState(() {
                    final prefs = Prefs();
                    prefs.logFormatEnabled = !prefs.logFormatEnabled;
                  });
                case _LogAction.clear:
                  clearLog();
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: _LogAction.share,
                enabled: !_exporting,
                child: Row(children: [
                  const Icon(Icons.share_outlined),
                  const SizedBox(width: 12),
                  Text(L10n.of(context).settingsAdvancedLogShareLog),
                ]),
              ),
              PopupMenuItem(
                value: _LogAction.export,
                enabled: !_exporting,
                child: Row(children: [
                  const Icon(Icons.file_upload_outlined),
                  const SizedBox(width: 12),
                  Text(L10n.of(context).settingsAdvancedLogExportLog),
                ]),
              ),
              PopupMenuItem(
                value: _LogAction.toggleFormat,
                child: Row(children: [
                  Icon(Prefs().logFormatEnabled
                      ? Icons.check_box
                      : Icons.check_box_outline_blank),
                  const SizedBox(width: 12),
                  Text(L10n.of(context).settingsAdvancedLogFormatLog),
                ]),
              ),
              PopupMenuItem(
                value: _LogAction.clear,
                enabled: !_exporting,
                child: Row(children: [
                  const Icon(Icons.delete),
                  const SizedBox(width: 12),
                  Text(L10n.of(context).settingsAdvancedLogClearLog),
                ]),
              ),
            ],
          ),
        ],
      ),
      body: ListView.builder(
        itemCount: logs.length,
        itemBuilder: (context, index) => logItem(
          logs[index],
          context,
          formatEnabled: Prefs().logFormatEnabled,
        ),
      ),
    );
  }

  Future<void> clearLog() async {
    await AnxLog.clear();
    await initData();
  }

  Future<_LogExport> _buildExport({required bool share}) async {
    final redacted = share || MediaDiagnostics.enabled;
    final date = DateTime.now();
    final name = MediaDiagnostics.enabled
        ? 'Modu-iQOO-Log'
        : share
            ? 'Modu-Diagnostics'
            : 'Modu-Log';
    final fileName = '$name-${date.year}-${date.month}-${date.day}.txt';
    final environment = await LogEnvironment.collect();
    if (!redacted) await AnxLog.flush();
    final content = redacted
        ? RuntimeDiagnostics.preview()
        : await (await getLogFile()).readAsString();
    return _LogExport(
        fileName,
        'Current export environment / 当前导出环境 (${date.toIso8601String()})\n'
        '$environment\n\n--- Log / 日志 ---\n$content');
  }

  Future<void> exportLog() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final export = await _buildExport(share: false);
      final filePath = await saveFileToDownload(
          // Diagnostic test builds share only the current-session allowlisted
          // projection, not existing raw logs containing book names/addresses.
          bytes: Uint8List.fromList(utf8.encode(export.content)),
          fileName: export.fileName,
          mimeType: 'text/plain');
      if (mounted && filePath != null && filePath.isNotEmpty) {
        AnxToast.show(
            '${L10n.of(context).commonSaveSuccess}: ${export.fileName}',
            context: context);
      }
    } catch (error) {
      AnxLog.warning('Log export failed: ${error.runtimeType}');
      if (mounted) {
        AnxToast.show(
            ModuStrings.text(context, '日志导出失败，请重试。原日志已保留。',
                'Could not export logs. Please retry; the original log is unchanged.'),
            context: context);
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  /// Only the current session’s allowlisted diagnostics may leave via sharing.
  Future<void> shareLog() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final export = await _buildExport(share: true);
      if (!mounted) return;
      final directory = await getTemporaryDirectory();
      final file =
          File('${directory.path}${Platform.pathSeparator}${export.fileName}');
      await file.writeAsString(export.content, flush: true);
      final override = widget.shareFileOverride;
      if (override != null) {
        await override(file);
      } else {
        await shareFile(file: file, title: export.fileName);
      }
    } catch (error) {
      AnxLog.warning('Log share failed: ${error.runtimeType}');
      if (mounted) {
        AnxToast.show(L10n.of(context).settingsAdvancedLogShareFailed,
            context: context);
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }
}

Widget logItem(String logStr, BuildContext context,
    {bool formatEnabled = true}) {
  final log = AnxLog.parse(logStr);
  final locale = Localizations.localeOf(context);
  final theme = Theme.of(context);
  final levelLabel = formatEnabled
      ? LogFormatter.levelLabel(log.level, locale)
      : log.level.name;
  final message =
      formatEnabled ? LogFormatter.message(log.message, locale) : log.message;
  final timeLabel =
      formatEnabled ? LogFormatter.timeLabel(log.time) : log.time.toString();
  return SelectionArea(
    child: Container(
      padding: const EdgeInsets.fromLTRB(16, 6, 4, 8),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: theme.dividerColor.withValues(alpha: 0.4)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  color: log.color,
                  borderRadius: BorderRadius.circular(100),
                ),
                child: Text(
                  levelLabel,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    height: 1.5,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  timeLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              TextButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: logStr));
                },
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 28),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(
                  L10n.of(context).commonCopy,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Text(message),
          ),
        ],
      ),
    ),
  );
}
