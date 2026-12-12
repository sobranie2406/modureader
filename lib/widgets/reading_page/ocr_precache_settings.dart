import 'package:modu_reader/widgets/settings/setting_help_title.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:flutter/material.dart';
import 'package:modu_reader/service/ocr/document_ocr_precache.dart';
import 'package:modu_reader/service/ocr/document_reflow_loader.dart';
import 'package:modu_reader/service/ocr/local_ocr_service.dart';
import 'page_prefetch_controls.dart';

class OcrPrecacheSettings extends StatefulWidget {
  const OcrPrecacheSettings({super.key, this.cache, this.onVerticalChanged});
  final DocumentOcrPrecache? cache;
  final Future<void> Function()? onVerticalChanged;
  @override
  State<OcrPrecacheSettings> createState() => _OcrPrecacheSettingsState();
}

class _OcrPrecacheSettingsState extends State<OcrPrecacheSettings> {
  bool _saving = false;
  Future<void> _save(
      {bool? enabled, int? pages, bool? vertical, int? timeout}) async {
    setState(() => _saving = true);
    try {
      if (vertical != null) {
        await Prefs().saveOcrVertical(vertical);
        if (mounted) await widget.onVerticalChanged?.call();
      } else if (timeout != null) {
        await Prefs().saveOcrPageTimeout(timeout);
      } else {
        await Prefs().saveOcrPrecache(enabled: enabled, pages: pages);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(ModuStrings.text(
                context, '保存失败，请重试', 'Could not save. Please retry.'))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Prefs(),
      builder: (context, _) =>
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SwitchListTile(
              key: const ValueKey('ocr-vertical'),
              contentPadding: EdgeInsets.zero,
              title: Text(ModuStrings.text(context, '竖排识别', 'Vertical OCR')),
              value: Prefs().ocrVerticalEnabled,
              onChanged: _saving ? null : (v) => _save(vertical: v),
            ),
            ListTile(
              key: const ValueKey('ocr-timeout'),
              contentPadding: EdgeInsets.zero,
              title: SettingHelpTitle(
                title: ModuStrings.text(
                    context, '单页 OCR 超时', 'OCR time limit per page'),
                description: ModuStrings.text(
                    context,
                    '超过时限后停止等待。已识别并保存的页面会保留。',
                    'Stop waiting after this limit. Saved pages are retained.'),
              ),
              trailing: DropdownButton<int>(
                value: Prefs().ocrPageTimeoutSeconds,
                items: [
                  for (final seconds in Prefs.ocrPageTimeoutOptions)
                    DropdownMenuItem(
                      value: seconds,
                      child: Text(ModuStrings.text(
                          context, '$seconds 秒', '$seconds s')),
                    ),
                ],
                onChanged:
                    _saving ? null : (seconds) => _save(timeout: seconds),
              ),
            ),
            PagePrefetchControls(
                key: const ValueKey('ocr-background-cache'),
                title: SettingHelpTitle(
                    title: ModuStrings.text(
                        context, '后台预缓存 OCR', 'Background OCR cache'),
                    description: ModuStrings.text(
                        context,
                        "提前识别当前页及后续页面，加快重排。已缓存的页面自动跳过。",
                        "Recognize the current and following pages in advance for faster reflow. Cached pages are skipped.")),
                enabled: Prefs().ocrPrecacheEnabled,
                pages: Prefs().ocrPrecachePages,
                pagesLabel: ModuStrings.text(context, '缓存页数', 'Cache pages'),
                fewerPagesTooltip:
                    ModuStrings.text(context, '减少缓存页数', 'Fewer pages'),
                morePagesTooltip:
                    ModuStrings.text(context, '增加缓存页数', 'More pages'),
                onEnabledChanged:
                    _saving ? null : (value) => _save(enabled: value),
                onPagesChanged:
                    _saving ? null : (value) => _save(pages: value)),
            if (Prefs().ocrPrecacheEnabled && widget.cache != null)
              ListenableBuilder(
                  listenable: widget.cache!,
                  builder: (context, _) {
                    final cache = widget.cache!;
                    final message = switch (cache.error) {
                      ReflowModelUnavailable() => ModuStrings.text(
                          context,
                          '缺少本地 OCR 模型，请先在设置中下载或导入。',
                          'Install or import the local OCR model in Settings first.'),
                      OcrPageTimeout(:final limit) => ModuStrings.text(
                          context,
                          '单页 OCR 超过 ${limit.inSeconds} 秒，预缓存已暂停。',
                          'OCR exceeded ${limit.inSeconds} s on one page. Precache paused.'),
                      Object() => ModuStrings.text(
                          context,
                          '预缓存失败，返回阅读后重试。已保存结果保留。',
                          'Precache failed. Return to reading to retry. Saved results are kept.'),
                      null when cache.total == 0 || cache.startPage < 0 =>
                        ModuStrings.text(
                            context, '等待原页就绪', 'Waiting for the original page'),
                      null => ModuStrings.text(
                          context,
                          '第 ${cache.startPage + 1}–${cache.startPage + cache.total} 页：已处理 ${cache.processed}/${cache.total} 页',
                          'Pages ${cache.startPage + 1}–${cache.startPage + cache.total}: ${cache.processed}/${cache.total} processed'),
                    };
                    return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                            cache.running
                                ? '$message\n${ModuStrings.text(context, '正在处理第 ${cache.currentPage! + 1} 页${cache.progress == null ? '' : '（${cache.progress!.$1}/${cache.progress!.$2}）'}', 'Processing page ${cache.currentPage! + 1}${cache.progress == null ? '' : ' (${cache.progress!.$1}/${cache.progress!.$2})'}')}'
                                : message,
                            style: Theme.of(context).textTheme.bodySmall));
                  }),
          ]));
}
