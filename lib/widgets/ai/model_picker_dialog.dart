import 'package:modu_reader/utils/app_motion.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/enums/ai_reasoning_effort.dart';
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/service/ai/ai_model_service.dart';
import 'package:modu_reader/service/ai/provider_brand.dart';
import 'package:modu_reader/widgets/common/anx_button.dart';
import 'package:modu_reader/widgets/ai/ai_provider_logo.dart';
import 'package:flutter/material.dart';

/// A dialog that lets the user either type a model name manually or pick one
/// from the provider's model catalog endpoint.
///
/// Returns the selected/entered model string, or `null` if cancelled.
/// Selected model and reasoning effort from the model picker dialog.
class AiModelPickerResult {
  const AiModelPickerResult({
    required this.model,
    required this.reasoningEffort,
  });

  final String model;
  final AiReasoningEffort reasoningEffort;
}

Future<AiModelPickerResult?> showModelPickerDialog({
  required BuildContext context,
  required AiProvider provider,
  String? currentModel,
  AiReasoningEffort? currentEffort,
}) {
  return showDialog<AiModelPickerResult>(
    animationStyle: AppMotion.style,
    context: context,
    builder: (context) => _ModelPickerDialog(
      provider: provider,
      currentModel: currentModel,
      currentEffort: currentEffort ?? provider.reasoningEffort,
    ),
  );
}

class _ModelPickerDialog extends StatefulWidget {
  const _ModelPickerDialog({
    required this.provider,
    this.currentModel,
    required this.currentEffort,
  });

  final AiProvider provider;
  final String? currentModel;
  final AiReasoningEffort currentEffort;

  @override
  State<_ModelPickerDialog> createState() => _ModelPickerDialogState();
}

class _ModelPickerDialogState extends State<_ModelPickerDialog> {
  late TextEditingController _controller;
  late AiReasoningEffort _effort;
  List<String>? _fetchedModels;
  bool _isFetching = false;
  String? _fetchError;

  bool get _canFetch =>
      widget.provider.hasValidKey && widget.provider.url.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.currentModel ?? '',
    );
    _effort = widget.currentEffort;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _fetchModels() async {
    setState(() {
      _isFetching = true;
      _fetchError = null;
      _fetchedModels = null;
    });

    try {
      final apiKey = widget.provider.currentApiKey ?? '';
      final models = await fetchAiModels(
        url: widget.provider.url,
        apiKey: apiKey,
        protocol: widget.provider.protocol,
        liteLLM: resolveProviderBrand(widget.provider) == ProviderBrand.litellm,
      );
      if (mounted) {
        setState(() {
          _fetchedModels = models;
          _isFetching = false;
          if (models.isEmpty) {
            _fetchError = L10n.of(context).settingsAiProviderNoModelsFound;
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isFetching = false;
          _fetchError = L10n.of(context)
              .settingsAiProviderFetchModelsFailed(e.toString());
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);

    return AlertDialog(
      title: Row(
        children: [
          AiProviderLogo(provider: widget.provider, size: 28),
          const SizedBox(width: 10),
          Expanded(child: Text(l10n.aiModelSwitchTitle)),
        ],
      ),
      contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Manual input row
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    decoration: InputDecoration(
                      labelText: l10n.aiModelEnterManually,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    autofocus: !_canFetch,
                  ),
                ),
                if (_canFetch) ...[
                  const SizedBox(width: 8),
                  AnxButton(
                    onPressed: _isFetching ? null : _fetchModels,
                    isLoading: _isFetching,
                    child: Text(l10n.settingsAiProviderFetchModels),
                  ),
                ],
              ],
            ),

            // Error message
            if (_fetchError != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _fetchError!,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.error),
                ),
              ),

            // Fetched model list
            if (_fetchedModels != null && _fetchedModels!.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 4),
                child: Text(
                  l10n.aiModelOrSelectBelow,
                  style: theme.textTheme.bodySmall,
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.35,
                ),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _fetchedModels!.length,
                  itemBuilder: (context, index) {
                    final modelId = _fetchedModels![index];
                    final isSelected = _controller.text == modelId;
                    return ListTile(
                      dense: true,
                      title: Text(modelId),
                      selected: isSelected,
                      selectedColor: theme.colorScheme.primary,
                      onTap: () {
                        setState(() => _controller.text = modelId);
                      },
                    );
                  },
                ),
              ),
            ],
            const SizedBox(height: 16),
            DropdownButtonFormField<AiReasoningEffort>(
              key: const ValueKey('ai-model-picker-effort'),
              initialValue: _effort,
              isDense: true,
              decoration: InputDecoration(
                labelText:
                    ModuStrings.text(context, '思考强度', 'Reasoning effort'),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              items: [
                DropdownMenuItem(
                  value: AiReasoningEffort.auto,
                  child: Text(ModuStrings.text(context, '自动', 'Auto')),
                ),
                DropdownMenuItem(
                  value: AiReasoningEffort.none,
                  child: Text(ModuStrings.text(context, '关闭', 'Off')),
                ),
                DropdownMenuItem(
                  value: AiReasoningEffort.low,
                  child: Text(ModuStrings.text(context, '低', 'Low')),
                ),
                DropdownMenuItem(
                  value: AiReasoningEffort.medium,
                  child: Text(ModuStrings.text(context, '中', 'Medium')),
                ),
                DropdownMenuItem(
                  value: AiReasoningEffort.high,
                  child: Text(ModuStrings.text(context, '高', 'High')),
                ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _effort = value);
              },
            ),
            const SizedBox(height: 6),
            Text(
              ModuStrings.text(
                context,
                '“自动”不指定强度；部分模型可能不支持关闭或调节推理。',
                'Auto leaves the level unset; some models may not support turning reasoning off or changing it.',
              ),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.commonCancel),
        ),
        TextButton(
          onPressed: () {
            final text = _controller.text.trim();
            Navigator.pop(
              context,
              AiModelPickerResult(
                model: text.isEmpty ? (widget.currentModel ?? '') : text,
                reasoningEffort: _effort,
              ),
            );
          },
          child: Text(l10n.commonConfirm),
        ),
      ],
    );
  }
}
