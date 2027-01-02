import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/models/plugin_manifest.dart';
import 'package:modu_reader/page/settings_page/plugins/plugin_labels.dart';
import 'package:modu_reader/service/plugins/plugin_host.dart';
import 'package:modu_reader/widgets/markdown/styled_markdown.dart';
import 'package:modu_reader/widgets/settings/settings_section.dart';
import 'package:modu_reader/widgets/settings/settings_tile.dart';
import 'package:flutter/material.dart';

/// Confirmation shown before a package writes anything.
///
/// The package is already validated (trust, schema, compatibility); this page
/// answers "what will this add and what does it get access to" so the user can
/// cancel without leaving state behind.
class PluginInstallPreviewPage extends StatelessWidget {
  const PluginInstallPreviewPage(
      {super.key, required this.preview, this.temporary = false});

  final PluginPreview preview;
  final bool temporary;

  static Future<bool> show(BuildContext context, PluginPreview preview,
      {bool temporary = false}) async {
    final confirmed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) =>
          PluginInstallPreviewPage(preview: preview, temporary: temporary),
    ));
    return confirmed ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    final manifest = preview.manifest;
    final description = manifest.description.resolve(locale).trim();
    return Scaffold(
      appBar: AppBar(
        title: Text(temporary
            ? ModuStrings.text(context, '临时导入插件', 'Import temporary plugin')
            : ModuStrings.text(context, '安装插件', 'Install plugin')),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (temporary)
            Padding(
                padding: const EdgeInsets.all(16),
                child: Text(ModuStrings.text(context, '仅用于本机调试，关闭开发者调试或重启后清除。',
                    'For local testing only. Cleared when debugging is disabled or the app restarts.'))),
          SettingsSection(
            title: Text(ModuStrings.text(context, '基本信息', 'Package')),
            tiles: [
              CustomSettingsTile(
                child: ListTile(
                  title: Text(manifest.name.resolve(locale)),
                  subtitle: description.isEmpty ? null : Text(description),
                ),
              ),
              _valueTile(context, 'ID', manifest.id),
              _valueTile(context, ModuStrings.text(context, '版本', 'Version'),
                  manifest.version),
              _valueTile(context, ModuStrings.text(context, '许可证', 'License'),
                  manifest.license),
              if (manifest.author != null)
                _valueTile(context, ModuStrings.text(context, '作者', 'Author'),
                    manifest.author!.name),
              _valueTile(
                  context,
                  ModuStrings.text(context, '包大小', 'Package size'),
                  _formatBytes(preview.compressedBytes)),
              _valueTile(context, 'SHA-256', preview.sha256),
              if (preview.installedVersion != null)
                _valueTile(
                    context,
                    ModuStrings.text(context, '将替换', 'Replaces'),
                    'v${preview.installedVersion}'),
            ],
          ),
          SettingsSection(
            title: Text(ModuStrings.text(context, '权限', 'Permissions')),
            tiles: [
              if (manifest.capabilities.isEmpty)
                _notice(
                    context,
                    ModuStrings.text(context, '没有声明额外权限。',
                        'No extra permissions declared.')),
              for (final capability in manifest.capabilities)
                _valueTile(context, pluginCapabilityLabel(context, capability),
                    capability),
              if (manifest.network != null)
                _valueTile(
                    context,
                    ModuStrings.text(context, '访问网站', 'Websites'),
                    manifest.network!.domains.join('\n')),
            ],
          ),
          SettingsSection(
            title:
                Text(ModuStrings.text(context, '将添加的内容', 'What will be added')),
            tiles: _contributionTiles(context, manifest),
          ),
          if (preview.warnings.isNotEmpty)
            SettingsSection(
              title: Text(ModuStrings.text(context, '将被跳过', 'Skipped items')),
              tiles: [
                for (final warning in preview.warnings)
                  _notice(context, warning),
              ],
            ),
          if (preview.readme != null)
            SettingsSection(
              title: const Text('README'),
              tiles: [
                CustomSettingsTile(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    // README.md is Markdown; render it like the other document
                    // previews in the app instead of showing raw markers.
                    child: StyledMarkdown(data: preview.readme!),
                  ),
                ),
              ],
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('plugin-install-cancel'),
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(ModuStrings.text(context, '取消', 'Cancel')),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  key: const ValueKey('plugin-install-confirm'),
                  onPressed: () => Navigator.of(context).pop(true),
                  child: Text(temporary
                      ? ModuStrings.text(context, '临时导入', 'Import temporarily')
                      : ModuStrings.text(context, '安装', 'Install')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<AbstractSettingsTile> _contributionTiles(
      BuildContext context, PluginManifest manifest) {
    final prompts =
        manifest.contributions.whereType<AiSkillContribution>().length;
    final actions =
        manifest.contributions.whereType<SelectionActionContribution>().length;
    final skipped =
        manifest.contributions.whereType<UnknownContribution>().length;
    final scripts =
        manifest.contributions.whereType<ScriptActionContribution>().toList();
    final bookActions =
        manifest.contributions.whereType<BookActionContribution>().toList();
    final pricingRules = manifest.contributions
        .whereType<AiPricingContribution>()
        .fold<int>(0, (sum, contribution) => sum + contribution.rules.length);
    return [
      if (prompts > 0)
        _valueTile(context, ModuStrings.text(context, 'AI 提示词', 'AI prompts'),
            '$prompts'),
      if (actions > 0)
        _valueTile(
            context,
            ModuStrings.text(context, '划词工具栏动作', 'Selection toolbar actions'),
            '$actions'),
      for (final action in scripts)
        _valueTile(
            context,
            action.name
                .resolve(Localizations.localeOf(context).toLanguageTag()),
            action.surface == PluginScriptSurface.library
                ? ModuStrings.text(context, '插件功能', 'Plugin action')
                : action.surface == PluginScriptSurface.readerOpen
                    ? ModuStrings.text(
                        context, '打开书籍时运行', 'Runs when opening a book')
                    : action.surface == PluginScriptSurface.reader
                        ? ModuStrings.text(
                            context, '阅读菜单动作', 'Reader menu action')
                        : action.surface == PluginScriptSurface.dictionary
                            ? ModuStrings.text(
                                context, '查词文字', 'Dictionary query')
                            : action.surface == PluginScriptSurface.bookImport
                                ? ModuStrings.text(context, '导入书籍时自动运行',
                                    'Runs when importing books')
                                : action.surface == PluginScriptSurface.article
                                    ? ModuStrings.text(context, '离线处理网页正文',
                                        'Process article HTML offline')
                                    : action.scope ==
                                            PluginSelectionScope.context
                                        ? ModuStrings.text(context, '划词与上下文',
                                            'Selection and context')
                                        : ModuStrings.text(context, '仅划词文字',
                                            'Selected text only')),
      for (final action in bookActions)
        _valueTile(
            context,
            action.name
                .resolve(Localizations.localeOf(context).toLanguageTag()),
            ModuStrings.text(
                context, '在书籍长按操作菜单中使用', 'Use from the book actions menu')),
      if (pricingRules > 0)
        _valueTile(
            context,
            ModuStrings.text(context, 'AI 计费规则', 'AI pricing rules'),
            '$pricingRules'),
      if (manifest.settings.isNotEmpty)
        _valueTile(
            context,
            ModuStrings.text(context, '插件设置', 'Plugin settings'),
            '${manifest.settings.length}'),
      if (skipped > 0)
        _notice(
            context,
            ModuStrings.text(context, '未知的贡献类型会被跳过，不影响其余内容。',
                'Unknown contribution kinds are skipped; the rest still installs.')),
      if (prompts == 0 &&
          actions == 0 &&
          scripts.isEmpty &&
          bookActions.isEmpty &&
          pricingRules == 0 &&
          skipped == 0)
        _notice(
            context,
            ModuStrings.text(
                context, '这个包不添加任何内容。', 'This package adds nothing.')),
    ];
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

AbstractSettingsTile _valueTile(
    BuildContext context, String label, String value) {
  return CustomSettingsTile(
    child: ListTile(
      title: Text(label),
      subtitle: SelectableText(value),
    ),
  );
}

AbstractSettingsTile _notice(BuildContext context, String text) {
  return CustomSettingsTile(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
    ),
  );
}
