import 'package:modu_reader/widgets/settings/setting_help_title.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/selection_search.dart';
import 'package:modu_reader/widgets/settings/settings_section.dart';
import 'package:flutter/material.dart';

class SelectionSearchSettings extends StatefulWidget {
  const SelectionSearchSettings({super.key});
  @override
  State<SelectionSearchSettings> createState() =>
      _SelectionSearchSettingsState();
}

class _SelectionSearchSettingsState extends State<SelectionSearchSettings> {
  bool _busy = false;
  String? _error;
  String t(String zh, String en) =>
      Localizations.localeOf(context).languageCode == 'zh' ? zh : en;

  Future<void> _save(SelectionSearchConfig config) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Prefs().saveSelectionSearchSettings(config);
    } catch (_) {
      if (mounted) {
        setState(() => _error = ModuStrings.text(
            context, '保存失败，请检查搜索配置后重试。', 'Could not save search settings.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit([SelectionSearchEngine? engine]) async {
    final result = await showDialog<SelectionSearchEngine>(
        animationStyle: AppMotion.style,
        context: context,
        builder: (_) => _EngineEditor(engine: engine));
    if (result == null || !mounted) return;
    final config = Prefs().selectionSearchSettings;
    await _save(SelectionSearchConfig(selectedId: config.selectedId, custom: [
      for (final item in config.custom)
        if (item.id != result.id) item,
      result,
    ]));
  }

  Future<void> _delete(SelectionSearchEngine engine) async {
    final confirmed = await showDialog<bool>(
        animationStyle: AppMotion.style,
        context: context,
        builder: (context) => AlertDialog(
              title: Text(t('删除“${engine.name}”？', 'Delete “${engine.name}”?')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(ModuStrings.text(context, '取消', 'Cancel'))),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(ModuStrings.text(context, '删除', 'Delete'))),
              ],
            ));
    if (confirmed != true || !mounted) return;
    final config = Prefs().selectionSearchSettings;
    await _save(SelectionSearchConfig(
        selectedId: config.selectedId == engine.id ? 'bing' : config.selectedId,
        custom: config.custom.where((item) => item.id != engine.id).toList()));
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: Prefs(),
      builder: (context, _) {
        final config = Prefs().selectionSearchSettings;
        final zh = Localizations.localeOf(context).languageCode == 'zh';
        return ListView(padding: const EdgeInsets.only(bottom: 120), children: [
          SettingsSection.content(
            key: const ValueKey('selection-default-engine'),
            title: Text(ModuStrings.text(context, '搜索引擎', 'Search engines')),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(ModuStrings.text(context, "选择默认搜索引擎，也可在搜索窗口中切换。",
                      "Choose a default search engine, or switch engines in the search window.")),
                  const SizedBox(height: 16),
                  for (final engine in config.engines)
                    ListTile(
                      leading: Icon(engine.id == config.selectedId
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off),
                      title: Text(engine.label(zh)),
                      subtitle: Text(engine.template),
                      onTap: _busy
                          ? null
                          : () => _save(SelectionSearchConfig(
                              selectedId: engine.id, custom: config.custom)),
                      trailing: config.custom.any((e) => e.id == engine.id)
                          ? Row(mainAxisSize: MainAxisSize.min, children: [
                              IconButton(
                                  tooltip:
                                      ModuStrings.text(context, '编辑', 'Edit'),
                                  onPressed: _busy ? null : () => _edit(engine),
                                  icon: const Icon(Icons.edit_outlined)),
                              IconButton(
                                  tooltip:
                                      ModuStrings.text(context, '删除', 'Delete'),
                                  onPressed:
                                      _busy ? null : () => _delete(engine),
                                  icon: const Icon(Icons.delete_outline)),
                            ])
                          : null,
                    ),
                  FilledButton.icon(
                      key: const ValueKey('selection-add-engine'),
                      onPressed: _busy || config.custom.length >= 20
                          ? null
                          : () => _edit(),
                      icon: const Icon(Icons.add),
                      label: Text(ModuStrings.text(
                          context, '添加自定义搜索引擎', 'Add custom search engine'))),
                  const SizedBox(height: 12),
                  SettingHelp(
                      title:
                          Text(ModuStrings.text(context, "网址格式", "URL format")),
                      description: Text(ModuStrings.text(
                          context,
                          "网址中用 {query} 表示选中文字，例如 https://www.baidu.com/s?wd={query}。",
                          "Use {query} for selected text in the URL, for example https://www.baidu.com/s?wd={query}."))),
                  if (_error != null)
                    Text(_error!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                ]),
          ),
        ]);
      });
}

class _EngineEditor extends StatefulWidget {
  const _EngineEditor({this.engine});
  final SelectionSearchEngine? engine;
  @override
  State<_EngineEditor> createState() => _EngineEditorState();
}

class _EngineEditorState extends State<_EngineEditor> {
  late final _name = TextEditingController(text: widget.engine?.name);
  late final _url = TextEditingController(text: widget.engine?.template);
  String? _error;
  String t(String zh, String en) =>
      Localizations.localeOf(context).languageCode == 'zh' ? zh : en;
  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    super.dispose();
  }

  void _save() {
    final engine = SelectionSearchEngine(
        widget.engine?.id ?? 'custom-${DateTime.now().microsecondsSinceEpoch}',
        _name.text.trim(),
        _url.text.trim());
    try {
      engine.validate();
    } catch (_) {
      setState(() => _error = ModuStrings.text(
          context,
          '请填写名称和含 {query} 的 HTTP(S) 地址；占位符不能放在域名中，地址不能含账号密码。',
          'Enter a name and an HTTP(S) URL containing {query} in its path or query, without credentials.'));
      return;
    }
    Navigator.pop(context, engine);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title:
            Text(ModuStrings.text(context, '自定义搜索引擎', 'Custom search engine')),
        content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  controller: _name,
                  maxLength: 60,
                  decoration: InputDecoration(
                      labelText: ModuStrings.text(context, '名称', 'Name'))),
              TextField(
                  controller: _url,
                  maxLength: 2048,
                  minLines: 2,
                  maxLines: 4,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                      labelText: ModuStrings.text(context, '搜索地址（含 {query}）',
                          'Search URL (with {query})'))),
              if (_error != null)
                Text(_error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
            ]))),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(ModuStrings.text(context, '取消', 'Cancel'))),
          FilledButton(
              onPressed: _save,
              child: Text(ModuStrings.text(context, '保存', 'Save')))
        ],
      );
}
