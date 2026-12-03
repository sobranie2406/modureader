import 'package:modu_reader/widgets/settings/setting_help_title.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/enums/ai_prompts.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/models/user_prompt.dart';
import 'package:modu_reader/providers/user_prompts.dart';
import 'package:modu_reader/service/ai/readany_skills.dart';
import 'package:modu_reader/service/ai/reading_skill_prompt_store.dart';
import 'package:modu_reader/service/ai/reading_skill_layout.dart';
import 'package:modu_reader/widgets/settings/settings_section.dart';
import 'package:modu_reader/widgets/settings/settings_tile.dart';
import 'package:modu_reader/widgets/ai/skill_template_draft_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AiReadingSkillsSettings extends ConsumerStatefulWidget {
  const AiReadingSkillsSettings(
      {super.key, this.draftScreen = 'reader', this.draftDefault});
  final String draftScreen;
  final bool? draftDefault;

  @override
  ConsumerState<AiReadingSkillsSettings> createState() =>
      _AiReadingSkillsSettingsState();
}

class _AiReadingSkillsSettingsState
    extends ConsumerState<AiReadingSkillsSettings> {
  static const _featurePrompts = <_FeaturePrompt>[
    _FeaturePrompt(
      prompt: AiPrompts.test,
      name: 'AI 配置测试',
      description: '用于检查模型服务是否能正常回答',
      variables: ['language_locale'],
    ),
    _FeaturePrompt(
      prompt: AiPrompts.summaryThePreviousContent,
      name: '回忆前文',
      description: '继续阅读时自动概括之前的内容',
      variables: ['previous_content'],
    ),
    _FeaturePrompt(
      prompt: AiPrompts.translate,
      name: '翻译与词典',
      description: '用于阅读页选词翻译和语境解释',
      variables: ['text', 'to_locale', 'from_locale', 'contextText'],
    ),
    _FeaturePrompt(
      prompt: AiPrompts.fullTextTranslate,
      name: '全文翻译',
      description: '用于阅读页的全文翻译功能',
      variables: ['text', 'to_locale', 'from_locale'],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final customSkills = ref.watch(userPromptsProvider);
    final entries =
        orderedReadingSkills(customSkills, Prefs().readAnySkillOrder);
    return ReorderableListView.builder(
      key: const ValueKey('reading-skills-order-list'),
      buildDefaultDragHandles: false,
      padding: const EdgeInsets.symmetric(vertical: 12),
      header: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SettingsSection.content(
          title: Text(ModuStrings.text(context, '技能设置', 'Skill settings')),
          padding: EdgeInsets.zero,
          child: Column(children: [
            SwitchListTile(
              key: const ValueKey('reading-skills-visible-switch'),
              title: Text(ModuStrings.value(Localizations.localeOf(context),
                  'reading_skills_visible', 'Show reading skills by default')),
              value: Prefs().aiReadingSkillsVisible,
              onChanged: (value) =>
                  setState(() => Prefs().aiReadingSkillsVisible = value),
            ),
            SkillTemplateDraftTile(
                screen: widget.draftScreen, legacyDefault: widget.draftDefault),
            _hint(ModuStrings.value(
                Localizations.localeOf(context),
                'reading_skills_layout_help',
                'Reorder built-in and custom skills together and enable each independently.')),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(spacing: 12, runSpacing: 8, children: [
                FilledButton.icon(
                  key: const ValueKey('add-custom-reading-skill'),
                  onPressed: () => _showCustomSkillDialog(),
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(ModuStrings.text(context, '新建技能', '新建技能')),
                ),
                TextButton.icon(
                  key: const ValueKey('reset-reading-skill-order'),
                  onPressed: () =>
                      setState(() => Prefs().readAnySkillOrder = []),
                  icon: const Icon(Icons.sort),
                  label: Text(ModuStrings.value(Localizations.localeOf(context),
                      'reading_skills_reset_order', 'Restore default order')),
                ),
              ]),
            ),
          ]),
        ),
        SettingsSectionTitle(
            child: Text(ModuStrings.text(context, '阅读技能', 'Reading skills'))),
      ]),
      itemCount: entries.length,
      onReorderItem: (oldIndex, newIndex) {
        final moved = entries.removeAt(oldIndex);
        entries.insert(newIndex, moved);
        setState(() =>
            Prefs().readAnySkillOrder = entries.map((e) => e.id).toList());
      },
      itemBuilder: (context, index) {
        final entry = entries[index];
        return Card(
          key: ValueKey('reading-skill-entry-${entry.id}'),
          margin: const EdgeInsets.symmetric(horizontal: 9),
          color: Theme.of(context).cardTheme.color,
          elevation: Theme.of(context).cardTheme.elevation ?? 0,
          shadowColor: Theme.of(context).cardTheme.shadowColor,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side:
                BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
          ),
          child: Row(children: [
            ReorderableDragStartListener(
              key: ValueKey('reading-skill-drag-${entry.id}'),
              index: index,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Icon(Icons.drag_handle,
                    semanticLabel: ModuStrings.value(
                        Localizations.localeOf(context),
                        'reading_skills_reorder',
                        'Drag to reorder')),
              ),
            ),
            Expanded(
                child: ReorderableDelayedDragStartListener(
              index: index,
              child: entry.builtIn != null
                  ? _builtInSkillTile(entry.builtIn!, index, entries.length)
                  : _customSkillTile(entry.custom!, index, entries.length),
            )),
          ]),
        );
      },
      footer: SettingsSection(
        title: Text(ModuStrings.text(context, '功能提示词', '功能提示词')),
        tiles: [
          CustomSettingsTile(
            child: Material(
              color: Colors.transparent,
              child: Column(
                children: [
                  _hint(ModuStrings.text(context, "自动回忆、翻译等内置功能使用的提示词。",
                      "Prompts used by built-in features such as recall and translation.")),
                  for (final item in _featurePrompts)
                    ListTile(
                      key: ValueKey('reading-feature-${item.prompt.name}'),
                      leading: const Icon(Icons.code_outlined),
                      title: SettingHelpTitle(
                        title: ModuStrings.text(context, item.name, item.name),
                        description: ModuStrings.text(
                            context, item.description, item.description),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _showFeaturePromptDialog(item),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _moveSkill(String id, bool up) {
    final entries = orderedReadingSkills(
        ref.read(userPromptsProvider), Prefs().readAnySkillOrder);
    final index = entries.indexWhere((e) => e.id == id);
    final target = index + (up ? -1 : 1);
    if (index < 0 || target < 0 || target >= entries.length) return;
    entries.insert(target, entries.removeAt(index));
    setState(
        () => Prefs().readAnySkillOrder = entries.map((e) => e.id).toList());
  }

  Widget _hint(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: SettingHelpTitle(
            title: ModuStrings.text(context, '说明', 'Help'), description: text),
      );

  Widget _builtInSkillTile(ReadAnySkill skill, int index, int count) {
    final enabled = Prefs().isReadAnySkillEnabled(skill.id);
    return ListTile(
      key: ValueKey('reading-skill-${skill.id}'),
      leading: Icon(_skillIcon(skill.id)),
      title: SettingHelp(
          title: Text(skill.localizedName(Localizations.localeOf(context))),
          description: Text(
              skill.localizedDescription(Localizations.localeOf(context)))),
      onTap: () => _showBuiltInSkillDialog(skill),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Switch(
            key: ValueKey('reading-skill-switch-${skill.id}'),
            value: enabled,
            onChanged: (value) {
              Prefs().setReadAnySkillEnabled(skill.id, value);
              setState(() {});
            },
          ),
          PopupMenuButton<_CustomSkillAction>(
            popUpAnimationStyle: AppMotion.style,
            tooltip: ModuStrings.text(context, '更多操作', '更多操作'),
            onSelected: (action) {
              if (action == _CustomSkillAction.edit) {
                _showBuiltInSkillDialog(skill);
              }
              if (action == _CustomSkillAction.moveUp) {
                _moveSkill('builtin:${skill.id}', true);
              }
              if (action == _CustomSkillAction.moveDown) {
                _moveSkill('builtin:${skill.id}', false);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                  value: _CustomSkillAction.edit,
                  child: Text(ModuStrings.text(context, '编辑提示词', '编辑提示词'))),
              PopupMenuItem(
                  value: _CustomSkillAction.moveUp,
                  enabled: index > 0,
                  child: Text(ModuStrings.text(context, '上移', '上移'))),
              PopupMenuItem(
                  value: _CustomSkillAction.moveDown,
                  enabled: index < count - 1,
                  child: Text(ModuStrings.text(context, '下移', '下移'))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _customSkillTile(UserPrompt skill, int index, int count) {
    final notifier = ref.read(userPromptsProvider.notifier);
    return ListTile(
      key: ValueKey('custom-reading-skill-${skill.id}'),
      leading: const Icon(Icons.person_outline),
      title: SettingHelp(
          title: Text(skill.name),
          description: Text(
            skill.content,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          )),
      onTap: () => _showCustomSkillDialog(skill: skill),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Switch(
            key: ValueKey('custom-reading-skill-switch-${skill.id}'),
            value: skill.enabled,
            onChanged: (_) => notifier.toggleEnabled(skill.id),
          ),
          PopupMenuButton<_CustomSkillAction>(
            popUpAnimationStyle: AppMotion.style,
            tooltip: ModuStrings.text(context, '更多操作', '更多操作'),
            onSelected: (action) {
              switch (action) {
                case _CustomSkillAction.edit:
                  _showCustomSkillDialog(skill: skill);
                  break;
                case _CustomSkillAction.moveUp:
                  _moveSkill('custom:${skill.id}', true);
                  break;
                case _CustomSkillAction.moveDown:
                  _moveSkill('custom:${skill.id}', false);
                  break;
                case _CustomSkillAction.delete:
                  _confirmDeleteCustomSkill(skill);
                  break;
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: _CustomSkillAction.edit,
                child: Text(ModuStrings.text(context, '编辑提示词', '编辑提示词')),
              ),
              PopupMenuItem(
                value: _CustomSkillAction.moveUp,
                enabled: index > 0,
                child: Text(ModuStrings.text(context, '上移', '上移')),
              ),
              PopupMenuItem(
                value: _CustomSkillAction.moveDown,
                enabled: index < count - 1,
                child: Text(ModuStrings.text(context, '下移', '下移')),
              ),
              PopupMenuItem(
                value: _CustomSkillAction.delete,
                child: Text(ModuStrings.text(context, '删除', '删除')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showEditorDialog({
    required WidgetBuilder builder,
    required List<TextEditingController> controllers,
  }) async {
    ModalRoute<dynamic>? route;
    try {
      await showDialog<void>(
        animationStyle: AppMotion.style,
        context: context,
        builder: (dialogContext) {
          route = ModalRoute.of(dialogContext);
          return builder(dialogContext);
        },
      );
    } finally {
      // showDialog completes at pop, before its reverse transition ends.
      // Keep the controllers alive until the editor has left the widget tree.
      await route?.completed;
      for (final controller in controllers) {
        controller.dispose();
      }
    }
  }

  Future<void> _showBuiltInSkillDialog(ReadAnySkill skill) async {
    final controller = TextEditingController(
      text: ReadingSkillPromptStore.promptFor(skill,
          locale: Localizations.localeOf(context)),
    );
    await _showEditorDialog(
      controllers: [controller],
      builder: (dialogContext) => AlertDialog(
        title: Text(
            '${skill.localizedName(Localizations.localeOf(context))} · ${ModuStrings.text(context, '提示词', 'Prompt')}'),
        content: _promptEditor(controller),
        actions: [
          TextButton(
            onPressed: () {
              ReadingSkillPromptStore.reset(skill);
              controller.text =
                  skill.localizedPrompt(Localizations.localeOf(context)).trim();
              setState(() {});
            },
            child: Text(ModuStrings.text(context, '恢复默认', '恢复默认')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(ModuStrings.text(context, '取消', '取消')),
          ),
          FilledButton(
            onPressed: () {
              final prompt = controller.text.trim();
              if (!_validatePrompt(prompt)) return;
              ReadingSkillPromptStore.save(skill, prompt);
              Navigator.pop(dialogContext);
              setState(() {});
            },
            child: Text(ModuStrings.text(context, '保存', '保存')),
          ),
        ],
      ),
    );
  }

  Future<void> _showFeaturePromptDialog(_FeaturePrompt item) async {
    final controller = TextEditingController(
        text: Prefs()
            .getAiPrompt(item.prompt, locale: Localizations.localeOf(context)));
    await _showEditorDialog(
      controllers: [controller],
      builder: (dialogContext) => AlertDialog(
        title: Text(
            '${ModuStrings.text(context, item.name, item.name)} · ${ModuStrings.text(context, '提示词', 'Prompt')}'),
        content: _promptEditor(controller, variables: item.variables),
        actions: [
          TextButton(
            onPressed: () {
              Prefs().deleteAiPrompt(item.prompt);
              controller.text = item.prompt
                  .localizedPrompt(Localizations.localeOf(context))
                  .trim();
            },
            child: Text(ModuStrings.text(context, '恢复默认', '恢复默认')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(ModuStrings.text(context, '取消', '取消')),
          ),
          FilledButton(
            onPressed: () {
              final prompt = controller.text.trim();
              if (!_validatePrompt(prompt)) return;
              Prefs().saveAiPrompt(item.prompt, prompt);
              Navigator.pop(dialogContext);
            },
            child: Text(ModuStrings.text(context, '保存', '保存')),
          ),
        ],
      ),
    );
  }

  Widget _promptEditor(
    TextEditingController controller, {
    List<String> variables = const [],
  }) {
    return SizedBox(
      width: 620,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const ValueKey('reading-skill-prompt-editor'),
              controller: controller,
              minLines: 8,
              maxLines: 16,
              decoration: InputDecoration(
                labelText: ModuStrings.text(context, '提示词', '提示词'),
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
            if (variables.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(ModuStrings.text(context, '可用变量', '可用变量')),
              Wrap(
                spacing: 8,
                children: [
                  for (final variable in variables)
                    ActionChip(
                      label: Text('{{$variable}}'),
                      onPressed: () => _insertVariable(controller, variable),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _insertVariable(TextEditingController controller, String variable) {
    final selection = controller.selection;
    final start = selection.isValid ? selection.start : controller.text.length;
    final end = selection.isValid ? selection.end : controller.text.length;
    final token = '{{$variable}}';
    controller.value = controller.value.copyWith(
      text: controller.text.replaceRange(start, end, token),
      selection: TextSelection.collapsed(offset: start + token.length),
    );
  }

  Future<void> _showCustomSkillDialog({UserPrompt? skill}) async {
    final nameController = TextEditingController(text: skill?.name ?? '');
    final promptController = TextEditingController(text: skill?.content ?? '');
    var enabled = skill?.enabled ?? true;
    var textEdited = false;
    await _showEditorDialog(
      controllers: [nameController, promptController],
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(skill == null
              ? ModuStrings.text(context, '新建技能', 'New skill')
              : ModuStrings.text(context, '编辑提示词', 'Edit prompt')),
          content: SizedBox(
            width: 620,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    key: const ValueKey('custom-skill-name-editor'),
                    controller: nameController,
                    onChanged: (_) => setDialogState(() => textEdited = true),
                    maxLength: 50,
                    decoration: InputDecoration(
                      labelText: ModuStrings.text(context, '技能名称', '技能名称'),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('custom-skill-prompt-editor'),
                    controller: promptController,
                    onChanged: (_) => setDialogState(() => textEdited = true),
                    minLines: 8,
                    maxLines: 16,
                    maxLength: 4000,
                    decoration: InputDecoration(
                      labelText: ModuStrings.text(context, '提示词', '提示词'),
                      alignLabelWithHint: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(ModuStrings.text(
                        context, '在阅读 AI 面板中启用', '在阅读 AI 面板中启用')),
                    value: enabled,
                    onChanged: (value) {
                      setDialogState(() => enabled = value);
                      if (skill != null) {
                        final current = ref
                            .read(userPromptsProvider)
                            .where((p) => p.id == skill.id)
                            .firstOrNull;
                        if (current != null) {
                          ref
                              .read(userPromptsProvider.notifier)
                              .updatePrompt(current.copyWith(enabled: value));
                        }
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(skill != null && !textEdited
                  ? ModuStrings.text(context, '关闭', 'Close')
                  : ModuStrings.text(context, '取消', 'Cancel')),
            ),
            if (skill == null || textEdited)
              FilledButton(
                onPressed: () {
                  final name = nameController.text.trim();
                  final prompt = promptController.text.trim();
                  if (name.isEmpty || prompt.isEmpty) {
                    _showRequiredFieldsMessage();
                    return;
                  }
                  final notifier = ref.read(userPromptsProvider.notifier);
                  if (skill == null) {
                    notifier.addPrompt(name: name, content: prompt);
                    if (!enabled) {
                      final added = ref.read(userPromptsProvider).last;
                      notifier.toggleEnabled(added.id);
                    }
                  } else {
                    notifier.updatePrompt(
                      skill.copyWith(
                        name: name,
                        content: prompt,
                        enabled: enabled,
                      ),
                    );
                  }
                  Navigator.pop(dialogContext);
                },
                child: Text(ModuStrings.text(context, '保存', '保存')),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDeleteCustomSkill(UserPrompt skill) async {
    final confirmed = await showDialog<bool>(
      animationStyle: AppMotion.style,
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(ModuStrings.text(context, '删除自定义技能', '删除自定义技能')),
        content: Text(
            '${ModuStrings.text(context, '确认删除此技能吗？', 'Delete this skill?')}\n${skill.name}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(ModuStrings.text(context, '取消', '取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(ModuStrings.text(context, '删除', '删除')),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      ref.read(userPromptsProvider.notifier).deletePrompt(skill.id);
    }
  }

  bool _validatePrompt(String prompt) {
    if (prompt.isNotEmpty) return true;
    _showRequiredFieldsMessage();
    return false;
  }

  void _showRequiredFieldsMessage() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content:
              Text(ModuStrings.text(context, '技能名称和提示词不能为空', '技能名称和提示词不能为空'))),
    );
  }

  IconData _skillIcon(String skillId) {
    return switch (skillId) {
      'smart_summary' => Icons.summarize_outlined,
      'book_summary' => Icons.menu_book_rounded,
      'concept_explainer' => Icons.lightbulb_outline,
      'argument_analyzer' => Icons.account_tree_outlined,
      'character_tracker' => Icons.groups_outlined,
      'quote_collector' => Icons.format_quote_outlined,
      'reading_guide' => Icons.explore_outlined,
      'smart_translator' => Icons.translate_outlined,
      'vocabulary_helper' => Icons.spellcheck_outlined,
      'ai_dictionary' => Icons.menu_book_outlined,
      'mindmap' => Icons.hub_outlined,
      _ => Icons.extension_outlined,
    };
  }
}

class _FeaturePrompt {
  const _FeaturePrompt({
    required this.prompt,
    required this.name,
    required this.description,
    required this.variables,
  });

  final AiPrompts prompt;
  final String name;
  final String description;
  final List<String> variables;
}

enum _CustomSkillAction { edit, moveUp, moveDown, delete }
