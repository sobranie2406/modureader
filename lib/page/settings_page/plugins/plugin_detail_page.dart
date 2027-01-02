import 'dart:async';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/models/plugin_manifest.dart';
import 'package:modu_reader/models/plugin_permissions.dart';
import 'package:modu_reader/models/plugin_state.dart';
import 'package:modu_reader/models/selection_toolbar.dart';
import 'package:modu_reader/page/settings_page/plugins/plugin_labels.dart';
import 'package:modu_reader/page/settings_page/plugins/plugins_page.dart';
import 'package:modu_reader/page/settings_page/private_library_page.dart';
import 'package:modu_reader/service/private_library.dart';
import 'package:modu_reader/service/config/config_item.dart';
import 'package:modu_reader/widgets/markdown/styled_markdown.dart';
import 'package:modu_reader/widgets/settings/setting_help_title.dart';
import 'package:modu_reader/service/plugins/handlers/selection_action_handler.dart';
import 'package:modu_reader/service/plugins/plugin_config.dart';
import 'package:modu_reader/service/plugins/plugin_host.dart';
import 'package:modu_reader/widgets/settings/service_config_form.dart';
import 'package:modu_reader/widgets/settings/settings_section.dart';
import 'package:modu_reader/widgets/settings/settings_tile.dart';
import 'package:modu_reader/widgets/plugins/plugin_script_action.dart';
import 'package:flutter/material.dart';

class PluginDetailPage extends StatelessWidget {
  const PluginDetailPage({
    super.key,
    required this.pluginId,
    required this.host,
    this.onRunScriptAction,
  });

  final String pluginId;
  final PluginHost host;
  final Future<void> Function(String pluginId, ScriptActionContribution action)?
      onRunScriptAction;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([host, Prefs(), PrivateLibrary.instance]),
      builder: (context, _) {
        final record = host.byId(pluginId);
        return Scaffold(
          appBar: AppBar(
            title: Text(record == null
                ? ModuStrings.text(context, '插件详情', 'Plugin details')
                : record.name
                    .resolve(Localizations.localeOf(context).toLanguageTag())),
          ),
          body: record == null
              ? Center(
                  child: Text(ModuStrings.text(context, '插件已被卸载。',
                      'This plugin is no longer installed.')),
                )
              : ListView(
                  key: const ValueKey('plugin-details-scroll'),
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    _basicSection(context, record),
                    _permissionSection(context),
                    _contributionSection(context, record),
                    if (host.manifestFor(pluginId)?.settings.isNotEmpty ??
                        false)
                      _settingsSection(context),
                    if (record.status == PluginStatus.enabled &&
                        PrivateLibrary.instance.active &&
                        (host
                                .manifestFor(pluginId)
                                ?.capabilities
                                .contains(kLibraryPrivateCapability) ??
                            false))
                      SettingsSection.content(
                        key: const ValueKey('plugin-private-library-settings'),
                        title: Text(ModuStrings.text(
                            context, '私密书籍设置', 'Private book settings')),
                        padding: EdgeInsets.zero,
                        child: PrivateLibrarySettings(
                            library: PrivateLibrary.instance,
                            embedded: true,
                            optionsOwner: host.development ? host : null,
                            showPolicyOptions: !(host
                                    .manifestFor(pluginId)
                                    ?.settings
                                    .any((s) => s.binding != null) ??
                                false)),
                      ),
                    _readmeSection(context),
                    _diagnosticSection(context, record),
                  ],
                ),
        );
      },
    );
  }

  Widget _basicSection(BuildContext context, PluginRecord record) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    return SettingsSection(
      title: Text(ModuStrings.text(context, '基本信息', 'Information')),
      tiles: [
        _valueTile(context, 'ID', record.id),
        _valueTile(context, ModuStrings.text(context, '版本', 'Version'),
            'v${record.version}'),
        _valueTile(context, ModuStrings.text(context, '许可证', 'License'),
            record.license),
        if (record.author != null)
          _valueTile(context, ModuStrings.text(context, '作者', 'Author'),
              record.author!),
        _valueTile(context, ModuStrings.text(context, '安装时间', 'Installed'),
            record.installedAt.toLocal().toString().split('.').first),
        _valueTile(context, 'SHA-256', record.sha256),
        _valueTile(context, ModuStrings.text(context, '包内名称', 'Package name'),
            record.name.resolve(locale)),
        _valueTile(context, ModuStrings.text(context, '状态', 'Status'),
            pluginStatusLabel(context, record.status)),
      ],
    );
  }

  Widget _permissionSection(BuildContext context) {
    final manifest = host.manifestFor(pluginId);
    final capabilities = manifest?.capabilities ?? const <String>{};
    final record = host.byId(pluginId);
    final enabled = record?.status == PluginStatus.enabled;
    // Runtime grants are the ones the user controls; install-tier ones are
    // listed lower as information, exactly like a store permission screen.
    final runtimeByGroup =
        <PluginPermissionGroup, List<PluginPermissionSpec>>{};
    final installOnly = <String>[];
    for (final capability in capabilities) {
      final spec = pluginPermissionSpec(capability);
      if (spec == null || !spec.isRuntime) {
        installOnly.add(capability);
        continue;
      }
      runtimeByGroup.putIfAbsent(spec.group, () => []).add(spec);
    }
    final orderedGroups = [
      for (final group in PluginPermissionGroup.values)
        if (runtimeByGroup.containsKey(group)) group,
    ];
    return SettingsSection(
      title: Text(ModuStrings.text(context, '权限', 'Permissions')),
      tiles: [
        if (capabilities.isEmpty)
          CustomSettingsTile(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(ModuStrings.text(context, '没有声明额外权限，或插件包已不可用。',
                  'No additional permissions declared, or the package is unavailable.')),
            ),
          )
        else ...[
          if (orderedGroups.isNotEmpty)
            CustomSettingsTile(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(
                  !enabled
                      ? ModuStrings.text(context, '启用插件后可以授权这些权限。',
                          'Enable the plugin to grant these permissions.')
                      : ModuStrings.text(
                          context,
                          '以下权限默认关闭。插件只有在你开启后才能使用对应能力，撤回后正在运行的任务会立即停止。',
                          'These permissions are off by default. A plugin can use them only after you switch them on, and revoking one stops its running task.'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
          for (final group in orderedGroups) ...[
            CustomSettingsTile(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(
                  pluginPermissionGroupLabel(context, group),
                  style: Theme.of(context)
                      .textTheme
                      .labelLarge
                      ?.copyWith(color: Theme.of(context).colorScheme.primary),
                ),
              ),
            ),
            for (final spec in runtimeByGroup[group]!)
              _permissionSwitch(context, spec, enabled: enabled),
          ],
          for (final capability in installOnly)
            _valueTile(context, pluginCapabilityLabel(context, capability),
                capability),
        ],
      ],
    );
  }

  /// One runtime grant. Turning [PluginPermissionSpec.danger] on asks first,
  /// because these are the ones that cost money or read the clipboard.
  AbstractSettingsTile _permissionSwitch(
      BuildContext context, PluginPermissionSpec spec,
      {required bool enabled}) {
    final granted = host.hasPermission(pluginId, spec.token);
    return CustomSettingsTile(
      child: SwitchListTile(
        key: ValueKey('plugin-permission-${spec.token}'),
        secondary: Icon(
            spec.danger ? Icons.warning_amber_outlined : Icons.shield_outlined,
            color: spec.danger && granted
                ? Theme.of(context).colorScheme.error
                : null),
        title: Text(pluginCapabilityLabel(context, spec.token)),
        subtitle: Text(spec.token),
        value: granted,
        onChanged: !enabled ? null : (value) => _toggle(context, spec, value),
      ),
    );
  }

  Future<void> _toggle(
      BuildContext context, PluginPermissionSpec spec, bool value) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (value && spec.danger) {
      final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
                title: Text(pluginCapabilityLabel(context, spec.token)),
                content: Text(ModuStrings.text(
                  context,
                  '开启后该插件可以使用此能力，你随时可以在本页关闭。',
                  'The plugin will be able to use this capability. You can switch it off here at any time.',
                )),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialog, false),
                      child: Text(ModuStrings.text(context, '取消', 'Cancel'))),
                  FilledButton(
                      onPressed: () => Navigator.pop(dialog, true),
                      child: Text(ModuStrings.text(context, '开启', 'Turn on'))),
                ],
              ));
      if (confirmed != true) return;
    }
    try {
      // Granting must not cancel work in flight — the package may be running
      // right now and the user is deliberately giving it this capability.
      // Revoking still goes through the cancelling path.
      if (value) {
        await host.grantPermissions(pluginId, [spec.token]);
      } else {
        await host.setPermission(pluginId, spec.token, false);
      }
    } on PluginInstallError catch (error) {
      messenger?.showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Widget _contributionSection(BuildContext context, PluginRecord record) {
    final scripts = host
            .manifestFor(pluginId)
            ?.contributions
            .whereType<ScriptActionContribution>()
            .toList() ??
        const <ScriptActionContribution>[];
    final bookActions = host
            .manifestFor(pluginId)
            ?.contributions
            .whereType<BookActionContribution>()
            .toList() ??
        const <BookActionContribution>[];
    final toolbarItems = Prefs().selectionToolbar.items;
    final usedSlots = toolbarItems
        .where((item) =>
            item.isCustom &&
            !SelectionToolbarConfig.templateItems
                .any((preset) => preset.id == item.id))
        .length;
    final hasActions = record.applied
        .any((entry) => entry.kind == kSelectionActionContributionKind);
    return SettingsSection(
      title: Text(ModuStrings.text(context, '贡献内容', 'Contributions')),
      tiles: [
        if (record.applied.isEmpty && scripts.isEmpty && bookActions.isEmpty)
          CustomSettingsTile(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(ModuStrings.text(context, "启用插件后，可在 AI 提示词列表中使用。",
                  "Enable the plugin to use its AI prompts.")),
            ),
          )
        else
          for (final applied in record.applied.where((entry) =>
              entry.kind != kScriptActionContributionKind &&
              entry.kind != kBookActionContributionKind))
            CustomSettingsTile(
              child: ListTile(
                leading: Icon(
                    applied.kind == kSelectionActionContributionKind
                        ? Icons.ads_click
                        : applied.kind == kAiPricingContributionKind
                            ? Icons.calculate_outlined
                            : Icons.chat_bubble_outline),
                title: Text(_appliedLabel(context, applied, toolbarItems)),
                subtitle: Text('${applied.kind} · ${applied.id}'),
              ),
            ),
        for (final action in scripts)
          CustomSettingsTile(
            child: ListTile(
              key: ValueKey('plugin-script-action-${action.id}'),
              leading: const Icon(Icons.extension_outlined),
              title: Text(action.name
                  .resolve(Localizations.localeOf(context).toLanguageTag())),
              subtitle: switch (action.surface) {
                PluginScriptSurface.selection => Text(ModuStrings.text(context,
                    '在阅读界面划词后使用', 'Use after selecting text in a book')),
                PluginScriptSurface.dictionary => Text(ModuStrings.text(context,
                    '查词未命中时自动尝试', 'Used when an exact lookup has no match')),
                PluginScriptSurface.article => Text(ModuStrings.text(
                    context, '在网页稍后阅读中使用', 'Used by Web clipper')),
                PluginScriptSurface.bookImport => Text(ModuStrings.text(
                    context, '导入书籍时使用', 'Used when importing books')),
                PluginScriptSurface.readerOpen => Text(ModuStrings.text(
                    context, '打开书籍时运行', 'Runs when opening a book')),
                PluginScriptSurface.reader => Text(ModuStrings.text(
                    context, '在阅读菜单的“更多”中使用', 'Use from the reader More menu')),
                PluginScriptSurface.library => null,
              },
              trailing: action.surface == PluginScriptSurface.library
                  ? const Icon(Icons.chevron_right)
                  : null,
              enabled: record.status == PluginStatus.enabled,
              onTap: record.status == PluginStatus.enabled &&
                      action.surface == PluginScriptSurface.library
                  ? () async {
                      final run = onRunScriptAction;
                      if (run != null) {
                        await run(pluginId, action);
                      } else {
                        await runPluginAction(context,
                            pluginId: pluginId, action: action);
                      }
                    }
                  : null,
            ),
          ),
        for (final action in bookActions)
          CustomSettingsTile(
            child: ListTile(
              key: ValueKey('plugin-book-action-${action.id}'),
              leading: const Icon(Icons.menu_book_outlined),
              title: Text(action.name
                  .resolve(Localizations.localeOf(context).toLanguageTag())),
              subtitle: Text(ModuStrings.text(
                  context, '在书籍长按操作菜单中使用', 'Use from the book actions menu')),
              enabled: record.status == PluginStatus.enabled,
            ),
          ),
        if (hasActions)
          CustomSettingsTile(
            child: ListTile(
              leading: const Icon(Icons.space_dashboard_outlined),
              title: Text(ModuStrings.text(
                  context, '划词工具栏名额', 'Selection toolbar slots')),
              subtitle: Text(ModuStrings.text(
                  context,
                  '已用 $usedSlots / ${SelectionActionContributionHandler.maxToolbarSlots}，剩余 ${SelectionActionContributionHandler.maxToolbarSlots - usedSlots} 个',
                  '$usedSlots of ${SelectionActionContributionHandler.maxToolbarSlots} used, ${SelectionActionContributionHandler.maxToolbarSlots - usedSlots} free')),
            ),
          ),
      ],
    );
  }

  String _appliedLabel(BuildContext context, AppliedContribution applied,
      List<SelectionToolbarItem> toolbarItems) {
    if (applied.kind == kAiPricingContributionKind) {
      return ModuStrings.text(context, 'AI 计费规则', 'AI pricing rules');
    }
    if (applied.kind == kSelectionActionContributionKind) {
      for (final item in toolbarItems) {
        if (item.id == applied.id) {
          return item.name.trim().isEmpty ? applied.id : item.name.trim();
        }
      }
      return applied.id;
    }
    for (final prompt in Prefs().userPrompts) {
      if (prompt.id == applied.id) return prompt.name;
    }
    return applied.id;
  }

  Widget _settingsSection(BuildContext context) {
    final manifest = host.manifestFor(pluginId);
    if (manifest == null || manifest.settings.isEmpty) {
      return const SizedBox.shrink();
    }
    return SettingsSection(
      title: Text(ModuStrings.text(context, '插件设置', 'Settings')),
      tiles: [
        CustomSettingsTile(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: _PluginSettingsForm(
              key: ObjectKey(manifest),
              pluginId: manifest.id,
              manifest: manifest,
              host: host,
            ),
          ),
        ),
      ],
    );
  }

  Widget _readmeSection(BuildContext context) {
    final record = host.byId(pluginId);
    if (record == null || !record.isUsable) return const SizedBox.shrink();
    return SettingsSection(
      title: Text(ModuStrings.text(context, '包内 README', 'Package README')),
      tiles: [
        CustomSettingsTile(
          child: FutureBuilder<String?>(
            future: host.readmeFor(pluginId),
            builder: (context, snapshot) {
              final readme = snapshot.data;
              if (readme == null || readme.trim().isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(ModuStrings.text(context, '插件包没有提供 README。',
                      'This package has no README.')),
                );
              }
              return Padding(
                padding: const EdgeInsets.all(16),
                // Match the install preview: README.md is Markdown, not a
                // plain-text log. Malformed input still renders as text.
                child: StyledMarkdown(data: readme),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _diagnosticSection(BuildContext context, PluginRecord record) {
    final raw = host.manifestTextFor(pluginId);
    return SettingsSection(
      title: Text(ModuStrings.text(context, '诊断', 'Diagnostics')),
      tiles: [
        if (record.lastError != null)
          _valueTile(context, ModuStrings.text(context, '最近错误', 'Last error'),
              record.lastError!),
        if (raw != null)
          CustomSettingsTile(
            child: ExpansionTile(
              title: Text(ModuStrings.text(
                  context, 'manifest.json 原文', 'manifest.json')),
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: SelectableText(
                    raw.length > 8192 ? '${raw.substring(0, 8192)}…' : raw,
                    style:
                        const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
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
}

class _PluginSettingsForm extends StatefulWidget {
  const _PluginSettingsForm({
    super.key,
    required this.pluginId,
    required this.manifest,
    required this.host,
  });

  final String pluginId;
  final PluginManifest manifest;
  final PluginHost host;

  @override
  State<_PluginSettingsForm> createState() => _PluginSettingsFormState();
}

class _PluginSettingsFormState extends State<_PluginSettingsForm> {
  late Map<String, dynamic> _config;
  Timer? _saveTimer;
  bool _dirty = false;
  bool _saveFailed = false;
  int? _bindingSession;
  bool _unlocking = false;
  int _editRevision = 0;
  bool _disposing = false;

  @override
  void initState() {
    super.initState();
    _config = PluginConfig.sanitize(
        widget.manifest, widget.host.configFor(widget.pluginId));
  }

  @override
  void didUpdateWidget(covariant _PluginSettingsForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dirty) {
      _config = PluginConfig.sanitize(
          widget.manifest, widget.host.configFor(widget.pluginId));
    }
  }

  @override
  void dispose() {
    _disposing = true;
    _saveTimer?.cancel();
    if (_saveTimer != null || _dirty) unawaited(_save());
    super.dispose();
  }

  void _onChanged(Map<String, dynamic> values) {
    _editRevision++;
    _config = values;
    _dirty = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), () {
      unawaited(_save());
    });
  }

  Future<void> _save() async {
    _saveTimer = null;
    if (!_dirty) return;
    final revision = _editRevision;
    if (!identical(widget.host.manifestFor(widget.pluginId), widget.manifest)) {
      _dirty = false;
      return;
    }
    if (_bindingSession != null &&
        !PrivateLibrary.instance.isAuthenticationCurrent(_bindingSession!)) {
      _dirty = false;
      if (mounted && !_disposing) {
        setState(() {
          _config = widget.host.configFor(widget.pluginId);
          _saveFailed = true;
        });
      }
      return;
    }
    try {
      await widget.host.saveConfig(widget.pluginId, _config);
      if (revision == _editRevision) {
        _dirty = false;
        _bindingSession = null;
      }
      if (mounted && !_disposing && _saveFailed) {
        setState(() => _saveFailed = false);
      }
    } catch (_) {
      if (mounted && !_disposing) setState(() => _saveFailed = true);
    }
  }

  List<ConfigItem> _items(String locale) {
    return [
      for (final spec in widget.manifest.settings)
        if (spec.binding == null && !_isRequestSecret(spec))
          _configItem(spec, locale),
    ];
  }

  bool _isRequestSecret(PluginSettingSpec spec) =>
      spec.isSecret &&
      (widget.manifest.network?.request?.headers.values
              .contains('{secret.${spec.key}}') ??
          false);

  bool _hasRequestSecret(PluginSettingSpec spec) {
    try {
      final settings = widget.host.requestSettingsFor(widget.pluginId);
      return widget.host
              .requestSecretFor(widget.pluginId, spec.key, settings) !=
          null;
    } on FormatException {
      return false;
    }
  }

  Future<void> _editRequestSecret(PluginSettingSpec spec, String title) async {
    _saveTimer?.cancel();
    await _save();
    if (!mounted || _saveFailed) return;
    String t(String zh, String en) => ModuStrings.text(context, zh, en);
    try {
      final host = widget.host;
      final id = widget.pluginId;
      final settings = host.requestSettingsFor(id);
      final configured = host.requestSecretFor(id, spec.key, settings) != null;
      final address = settings.base.toString();
      var input = '';
      final value = await showDialog<String>(
        context: context,
        builder: (dialog) => StatefulBuilder(
          builder: (_, update) => AlertDialog(
            title: Text(title),
            content: TextField(
              autofocus: true,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              maxLength: 512,
              decoration: InputDecoration(
                helperText: t('用于连接 $address', 'Used to connect to $address'),
                helperMaxLines: 4,
                labelText: title,
              ),
              onChanged: (value) => update(() => input = value),
            ),
            actions: [
              if (configured)
                TextButton(
                  onPressed: () => Navigator.pop(dialog, ''),
                  child: Text(t('清除', 'Clear')),
                ),
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: Text(t('取消', 'Cancel')),
              ),
              FilledButton(
                onPressed:
                    input.isEmpty ? null : () => Navigator.pop(dialog, input),
                child: Text(t('保存', 'Save')),
              ),
            ],
          ),
        ),
      );
      if (!mounted || value == null) return;
      await host.saveRequestSecret(id, spec.key, value,
          expectedScope: settings.scope);
      if (mounted) setState(() {});
    } on FormatException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(t('请检查服务器地址、账号和密码。',
              'Check the server address, account, and password.')),
        ));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(t('无法保存凭据。', 'Could not save the credential.')),
        ));
      }
    }
  }

  Future<void> _changeBinding(PluginSettingSpec spec, bool value) async {
    if (_unlocking || !widget.host.isScriptRunnable(widget.pluginId)) return;
    _unlocking = true;
    try {
      bool current() =>
          mounted &&
          !_disposing &&
          identical(
              widget.host.manifestFor(widget.pluginId), widget.manifest) &&
          widget.host.isScriptRunnable(widget.pluginId);
      if (!await PrivateLibrary.instance.requestUnlock(context,
          isCurrent: current, invalidation: widget.host)) {
        return;
      }
      if (!mounted ||
          !identical(
              widget.host.manifestFor(widget.pluginId), widget.manifest) ||
          !widget.host.isScriptRunnable(widget.pluginId)) {
        return;
      }
      _bindingSession = PrivateLibrary.instance.authenticationSession;
      setState(() => _onChanged({..._config, spec.key: value}));
    } finally {
      _unlocking = false;
    }
  }

  ConfigItem _configItem(PluginSettingSpec spec, String locale) {
    final label = spec.label?.resolve(locale).trim();
    final description = spec.description?.resolve(locale).trim();
    final resolvedLabel = label == null || label.isEmpty ? spec.key : label;
    switch (spec.type) {
      case PluginSettingType.text:
        return ConfigItem(
          key: spec.key,
          label: resolvedLabel,
          description: description,
          type: ConfigItemType.text,
          defaultValue: spec.defaultValue,
          maxLength: PluginConfig.maxTextLength,
        );
      case PluginSettingType.number:
        return ConfigItem(
          key: spec.key,
          label: resolvedLabel,
          description: description,
          type: ConfigItemType.number,
          defaultValue: spec.defaultValue,
        );
      case PluginSettingType.toggle:
        return ConfigItem(
          key: spec.key,
          label: resolvedLabel,
          description: description,
          type: ConfigItemType.toggle,
          defaultValue: spec.defaultValue,
        );
      case PluginSettingType.select:
        return ConfigItem(
          key: spec.key,
          label: resolvedLabel,
          description: description,
          type: ConfigItemType.select,
          defaultValue: spec.defaultValue,
          options: [
            for (final option in spec.options)
              {'value': option, 'label': option},
          ],
        );
      case PluginSettingType.tip:
        return ConfigItem(
          key: spec.key,
          label: resolvedLabel,
          type: ConfigItemType.tip,
          defaultValue: description == null || description.isEmpty
              ? resolvedLabel
              : description,
        );
      case PluginSettingType.secret:
        // Secrets are never edited through the ordinary config form: that map
        // is exported and backed up. Until P3c adds the device-only entry field,
        // the row states what is required instead of pretending to store it.
        return ConfigItem(
          key: spec.key,
          label: resolvedLabel,
          type: ConfigItemType.tip,
          defaultValue: ModuStrings.text(
            context,
            "此配置需要密钥。",
            "This setting requires a key.",
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ServiceConfigForm(
          configItems: _items(locale),
          initialConfig: _config,
          onConfigChanged: _onChanged,
        ),
        for (final spec in widget.manifest.settings.where(_isRequestSecret))
          SettingsTile.navigation(
            key: ValueKey('plugin-secret-${spec.key}'),
            title: Text(spec.label?.resolve(locale) ?? spec.key),
            value: Text(_hasRequestSecret(spec)
                ? ModuStrings.text(context, '已设置', 'Set')
                : ModuStrings.text(context, '未设置', 'Not set')),
            onPressed: (_) => unawaited(_editRequestSecret(
                spec, spec.label?.resolve(locale) ?? spec.key)),
          ),
        for (final spec
            in widget.manifest.settings.where((s) => s.binding != null))
          SwitchListTile(
            key: ValueKey('plugin-binding-${spec.key}'),
            title: spec.description == null
                ? Text(spec.label?.resolve(locale) ?? spec.key)
                : SettingHelpTitle(
                    title: spec.label?.resolve(locale) ?? spec.key,
                    description: spec.description!.resolve(locale)),
            value: _config[spec.key] as bool? ??
                spec.defaultValue as bool? ??
                false,
            onChanged: widget.host.isScriptRunnable(widget.pluginId)
                ? (value) => unawaited(_changeBinding(spec, value))
                : null,
          ),
        if (_saveFailed)
          Text(
            ModuStrings.text(
                context, '插件设置保存失败。', 'Could not save plugin settings.'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }
}
