import 'package:modu_reader/widgets/settings/setting_help_title.dart';
import 'package:modu_reader/service/translate/classical_translation.dart';
import 'package:modu_reader/widgets/settings/translation_api_settings.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'package:modu_reader/widgets/settings/classical_translation_settings.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/enums/lang_list.dart';
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/service/translate/deepl.dart';
import 'package:modu_reader/service/translate/index.dart';
import 'package:modu_reader/widgets/settings/settings_section.dart';
import 'package:modu_reader/widgets/settings/settings_tile.dart';
import 'package:modu_reader/widgets/settings/settings_title.dart';
import 'package:flutter/material.dart';
import 'package:modu_reader/page/settings_page/settings_page.dart';
import 'package:modu_reader/widgets/settings/translation_text_style_settings.dart';
import 'package:modu_reader/widgets/reading_page/classical_translation_icon.dart';

class TranslateSetting extends StatelessWidget {
  const TranslateSetting({super.key});
  @override
  Widget build(BuildContext context) => settingsSections(sections: [
        SettingsSection(
          title:
              Text(ModuStrings.text(context, '翻译设置', 'Translation settings')),
          tiles: [
            for (final classical in [false, true])
              SettingsTile.navigation(
                key: ValueKey(classical
                    ? 'translation-settings-classical'
                    : 'translation-settings-language'),
                leading: classical
                    ? const ClassicalTranslationIcon()
                    : const Icon(Icons.translate_outlined),
                title: Text(ModuStrings.text(
                    context,
                    classical ? '文言文翻译' : '语种翻译',
                    classical
                        ? 'Classical Chinese translation'
                        : 'Language translation')),
                description: Text(ModuStrings.text(
                    context,
                    classical
                        ? '文白互译 · 翻译服务 · 译文外观'
                        : '翻译引擎 · 目标语言 · 选词翻译 · 译文外观',
                    classical
                        ? 'Classical / modern Chinese · Services · Output style'
                        : 'Engine · Target language · Selection translation · Output style')),
                onPressed: (context) => Navigator.of(context).push(
                    MaterialPageRoute(
                        builder: (_) => SettingsPageBody(
                            title: ModuStrings.text(
                                context,
                                classical ? '文言文翻译' : '语种翻译',
                                classical
                                    ? 'Classical Chinese translation'
                                    : 'Language translation'),
                            isMobile: true,
                            sections: classical
                                ? const ClassicalTranslateSetting()
                                : const LanguageTranslateSetting()))),
              ),
          ],
        )
      ]);
}

class ClassicalTranslateSetting extends StatelessWidget {
  const ClassicalTranslateSetting({super.key});
  @override
  Widget build(BuildContext context) => settingsSections(sections: [
        SettingsSection.content(
            title:
                Text(ModuStrings.text(context, '翻译服务', 'Translation service')),
            child: const ClassicalTranslationSettings()),
        const CustomSettingsSection(child: TranslationTextStyleSettings()),
      ]);
}

class LanguageTranslateSetting extends StatefulWidget {
  const LanguageTranslateSetting({super.key});

  @override
  State<LanguageTranslateSetting> createState() => _TranslateSettingState();
}

class _TranslateSettingState extends State<LanguageTranslateSetting> {
  late final TextEditingController _deepLApiKeyController;
  late final TextEditingController _deepLBaseUrlController;
  bool _obscureDeepLKey = true;

  @override
  void initState() {
    super.initState();
    final config = TranslateService.deepl.provider.getConfig();
    _deepLApiKeyController = TextEditingController(
      text: config['api_key']?.toString() ?? '',
    );
    _deepLBaseUrlController = TextEditingController(
      text: config['api_url']?.toString() ?? 'https://api-free.deepl.com/v2',
    );
  }

  @override
  void dispose() {
    _deepLApiKeyController.dispose();
    _deepLBaseUrlController.dispose();
    super.dispose();
  }

  void _selectService(TranslateService service, {bool fullTextOnly = false}) {
    if (!fullTextOnly) Prefs().translateService = service;
    if (!service.isWebView) Prefs().fullTextTranslateService = service;
    setState(() {});
  }

  Future<void> _showServicePicker({bool fullTextOnly = false}) async {
    final selected = await showModalBottomSheet<TranslateService>(
      sheetAnimationStyle: AppMotion.style,
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.7,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      ModuStrings.text(
                          context, '选择翻译引擎', 'Select translation engine'),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ),
                Expanded(
                    child: RadioGroup<TranslateService>(
                        groupValue: fullTextOnly
                            ? Prefs().fullTextTranslateService
                            : Prefs().translateService,
                        onChanged: (value) => Navigator.pop(context, value),
                        child: ListView(shrinkWrap: true, children: [
                          for (final service in fullTextOnly
                              ? TranslateService.readAnyValues
                              : TranslateService.selectionValues)
                            RadioListTile<TranslateService>(
                              key: ValueKey(
                                  'translation-engine-${service.name}'),
                              value: service,
                              title: Text(service.getLabel(context)),
                              subtitle: service.isWebView
                                  ? null
                                  : Text(_serviceDescription(service)),
                            ),
                        ]))),
                const SizedBox(height: 8),
              ],
            )),
      ),
    );
    if (selected != null && mounted) {
      _selectService(selected, fullTextOnly: fullTextOnly);
    }
  }

  String _serviceDescription(TranslateService service) {
    if (service.isWebView) {
      return ModuStrings.text(context, "在划词窗口使用网页翻译。",
          "Use web translation in the selection window.");
    }
    return switch (service) {
      TranslateService.microsoftFree =>
        ModuStrings.text(context, '无需 API 密钥，开箱即用', 'Works without an API key'),
      TranslateService.baiduApi ||
      TranslateService.microsoftApi =>
        ModuStrings.text(context, '官方 API，与文言文翻译共用服务配置',
            'Official API; shares credentials with classical translation'),
      TranslateService.ai => ModuStrings.text(context, '使用 AI 设置中已配置的服务商和模型',
          'Uses a provider and model configured in AI settings'),
      TranslateService.deepl => ModuStrings.text(
          context,
          '支持 DeepL 官方接口和 DeepLX 自定义地址',
          'Supports official DeepL and custom DeepLX endpoints'),
      _ => ModuStrings.text(context, '兼容旧版配置', 'Legacy-compatible provider'),
    };
  }

  List<AiProvider> get _configuredAiModels {
    final providers = <AiProvider>[];
    for (final raw in Prefs().getAiProviders()) {
      try {
        final provider = AiProvider.fromJson(raw as Map<String, dynamic>);
        if (provider.enabled &&
            provider.hasValidKey &&
            provider.model.trim().isNotEmpty) {
          providers.add(provider);
        }
      } catch (_) {
        // Ignore malformed legacy entries; AI settings can repair them.
      }
    }
    return providers;
  }

  AiProvider? _currentTranslationAiModel(List<AiProvider> providers) {
    if (providers.isEmpty) return null;
    final selected = Prefs().translationAiService;
    for (final provider in providers) {
      if (provider.id == selected) return provider;
    }
    return providers.first;
  }

  Future<void> _showAiModelPicker(List<AiProvider> providers) async {
    if (providers.isEmpty) return;
    final selected = await showModalBottomSheet<String>(
      sheetAnimationStyle: AppMotion.style,
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  ModuStrings.text(
                      context, '选择翻译模型', 'Select translation model'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
            Flexible(
              child: RadioGroup<String>(
                  groupValue: Prefs().translationAiService,
                  onChanged: (value) => Navigator.pop(context, value),
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final provider in providers)
                        RadioListTile<String>(
                          value: provider.id,
                          title: Text(provider.model),
                          subtitle: Text(provider.title),
                        ),
                    ],
                  )),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (selected != null) {
      Prefs().translationAiService = selected;
      setState(() {});
    }
  }

  Future<void> _showLanguagePicker() async {
    final languages = LangListEnum.values
        .where((language) => language != LangListEnum.auto)
        .toList(growable: false);
    final selected = await showModalBottomSheet<LangListEnum>(
      sheetAnimationStyle: AppMotion.style,
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.7,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    ModuStrings.text(
                        context, '选择目标语言', 'Select target language'),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ),
              Expanded(
                child: RadioGroup<LangListEnum>(
                    groupValue: Prefs().fullTextTranslateTo,
                    onChanged: (value) => Navigator.pop(context, value),
                    child: ListView.builder(
                      itemCount: languages.length,
                      itemBuilder: (context, index) {
                        final language = languages[index];
                        return RadioListTile<LangListEnum>(
                          value: language,
                          title: Text(language.nativeName),
                        );
                      },
                    )),
              ),
            ],
          ),
        ),
      ),
    );
    if (selected != null) {
      Prefs().translateFrom = LangListEnum.auto;
      Prefs().fullTextTranslateFrom = LangListEnum.auto;
      Prefs().translateTo = selected;
      Prefs().fullTextTranslateTo = selected;
      setState(() {});
    }
  }

  void _saveDeepLConfig() {
    TranslateService.deepl.provider.saveConfig({
      'api_key': _deepLApiKeyController.text.trim(),
      'api_url': normalizeDeepLBaseUrl(_deepLBaseUrlController.text),
    });
  }

  @override
  Widget build(BuildContext context) {
    final service = Prefs().translateService;
    final fullTextService = Prefs().fullTextTranslateService;
    final aiModels = _configuredAiModels;
    final aiModel = _currentTranslationAiModel(aiModels);

    return settingsSections(
      sections: [
        SettingsSection(
          title:
              Text(ModuStrings.text(context, '翻译设置', 'Translation settings')),
          tiles: [
            CustomSettingsTile(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    ModuStrings.text(
                        context, '配置翻译选项', 'Configure translation options'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
            ),
            SettingsTile.navigation(
              key: const ValueKey('selection-translation-engine'),
              leading: const Icon(Icons.translate_outlined),
              title:
                  Text(ModuStrings.text(context, '翻译引擎', 'Translation engine')),
              value: Text(service.getLabel(context)),
              description:
                  service.isWebView ? Text(_serviceDescription(service)) : null,
              onPressed: (_) => _showServicePicker(),
            ),
            if (service.isWebView)
              SettingsTile.navigation(
                key: const ValueKey('fulltext-translation-engine'),
                leading: const Icon(Icons.article_outlined),
                title: Text(ModuStrings.text(
                    context, '全文翻译引擎', 'Full-text translation engine')),
                value: Text(fullTextService.getLabel(context)),
                onPressed: (_) => _showServicePicker(fullTextOnly: true),
              ),
            if (service == TranslateService.ai ||
                (service.isWebView && fullTextService == TranslateService.ai))
              SettingsTile.navigation(
                key: const ValueKey('translation-model'),
                leading: const Icon(Icons.smart_toy_outlined),
                title: Text(
                    ModuStrings.text(context, '翻译模型', 'Translation model')),
                descriptionAsHelp: false,
                description: aiModel == null
                    ? Text(ModuStrings.text(context, '请先在 AI 设置中配置服务商和模型',
                        'Configure a provider and model in AI settings first'))
                    : Text(aiModel.title),
                value: Text(aiModel?.model ??
                    ModuStrings.text(context, '未配置', 'Not configured')),
                enabled: aiModels.isNotEmpty,
                onPressed: (_) => _showAiModelPicker(aiModels),
              ),
            if ([TranslateService.baiduApi, TranslateService.microsoftApi]
                .contains(fullTextService))
              CustomSettingsTile(
                  key: const ValueKey('translation-api-config'),
                  child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
                      child: TranslationApiSettings(
                          key: ValueKey(fullTextService),
                          engine: fullTextService == TranslateService.baiduApi
                              ? ClassicalTranslationEngine.baidu
                              : ClassicalTranslationEngine.microsoft))),
            if (service == TranslateService.deepl ||
                (service.isWebView &&
                    fullTextService == TranslateService.deepl))
              CustomSettingsTile(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        key: const ValueKey('translation-deepl-key'),
                        controller: _deepLApiKeyController,
                        obscureText: _obscureDeepLKey,
                        decoration: InputDecoration(
                          labelText: 'DeepL API Key',
                          hintText: ModuStrings.text(context,
                              '输入 DeepL API Key', 'Enter DeepL API key'),
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscureDeepLKey
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            onPressed: () => setState(
                              () => _obscureDeepLKey = !_obscureDeepLKey,
                            ),
                          ),
                        ),
                        onChanged: (_) => _saveDeepLConfig(),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        key: const ValueKey('translation-deepl-url'),
                        controller: _deepLBaseUrlController,
                        decoration: InputDecoration(
                          labelText: ModuStrings.text(
                              context, 'DeepL 请求地址', 'DeepL request URL'),
                          hintText: 'https://api-free.deepl.com/v2',
                          helper: SettingHelpTitle(
                              title: ModuStrings.text(context, "说明", "Help"),
                              description: ModuStrings.text(
                                  context,
                                  '支持官方 DeepL、DeepLX 基础地址或完整 /translate 地址',
                                  'Supports official DeepL, a DeepLX base URL, or a full /translate URL')),
                          border: const OutlineInputBorder(),
                        ),
                        onChanged: (_) => _saveDeepLConfig(),
                        onEditingComplete: () {
                          final normalized = normalizeDeepLBaseUrl(
                            _deepLBaseUrlController.text,
                          );
                          _deepLBaseUrlController.value = TextEditingValue(
                            text: normalized,
                            selection: TextSelection.collapsed(
                              offset: normalized.length,
                            ),
                          );
                          _saveDeepLConfig();
                        },
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        SettingsSection(
          title: Text(ModuStrings.text(context, '阅读翻译', 'Reader translation')),
          tiles: [
            SettingsTile.navigation(
              key: const ValueKey('translation-target-language'),
              leading: const Icon(Icons.language_outlined),
              title: Text(ModuStrings.text(context, '目标语言', 'Target language')),
              description: Text(ModuStrings.text(context, '阅读器底栏也可以临时切换目标语言',
                  'The target can also be changed from the reader toolbar')),
              value: Text(Prefs().fullTextTranslateTo.nativeName),
              onPressed: (_) => _showLanguagePicker(),
            ),
            SettingsTile.switchTile(
              key: const ValueKey('translation-auto-select'),
              leading: const Icon(Icons.auto_awesome_outlined),
              initialValue: Prefs().autoTranslateSelection,
              title: Text(ModuStrings.text(context, '选中文本后自动翻译',
                  'Translate selected text automatically')),
              description: Text(ModuStrings.text(context, '选择正文后直接打开翻译结果',
                  'Open translation automatically after selecting text')),
              onToggle: (value) {
                Prefs().autoTranslateSelection = value;
                setState(() {});
              },
            ),
            CustomSettingsTile(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 18,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        ModuStrings.text(context, '执行翻译时，当前文字会发送到所选翻译服务。',
                            'When translating, the current text is sent to the selected translation service.'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const CustomSettingsSection(
            child: TranslationTextStyleSettings(classical: false)),
      ],
    );
  }
}
