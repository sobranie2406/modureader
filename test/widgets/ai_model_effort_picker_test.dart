import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:langchain_core/chat_models.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/enums/ai_reasoning_effort.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/providers/ai_chat.dart';
import 'package:modu_reader/providers/ai_providers.dart';
import 'package:modu_reader/service/ai/langchain_runner.dart';
import 'package:modu_reader/widgets/ai/ai_chat_stream.dart';
import 'package:modu_reader/widgets/ai/model_picker_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _deepSeek = AiProvider(
  id: 'deepseek',
  title: 'DeepSeek',
  url: 'https://api.deepseek.com/v1',
  protocol: AiProtocol.openai,
  model: 'deepseek-flash',
  apiKeys: [AiApiKey(id: 'fixture', key: 'not-a-real-key')],
);

class _IdleChat extends AiChat {
  @override
  Stream<List<ChatMessage>> sendMessageStream(
    String message,
    WidgetRef widgetRef,
    bool isRegenerate, {
    String? skillId,
    String? sourceText,
    String? sourceContext,
    bool selectionRequest = false,
    bool webSearch = false,
    String? homePromptId,
    String? historyKey,
    String? serviceIdentifier,
    String Function(String)? responseFilter,
    CancelableLangchainRunner? requestRunner,
  }) async* {}
}

Widget _app(Widget home) => MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: L10n.supportedLocales,
      localizationsDelegates: const [
        L10n.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: home,
    );

void main() {
  testWidgets('model picker dialog returns the chosen reasoning effort',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    AiModelPickerResult? result;
    await tester.pumpWidget(_app(Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () async {
            result = await showModelPickerDialog(
              context: context,
              provider: _deepSeek,
              currentModel: _deepSeek.model,
              currentEffort: AiReasoningEffort.auto,
            );
          },
          child: const Text('open'),
        ),
      ),
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final dropdown = find.byKey(const ValueKey('ai-model-picker-effort'));
    expect(dropdown, findsOneWidget);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('高').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.model, 'deepseek-flash');
    expect(result!.reasoningEffort, AiReasoningEffort.high);
  });

  testWidgets('chat model row switches effort and the dialog saves both',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    Prefs().saveAiProviders([_deepSeek]);
    Prefs().selectedAiService = _deepSeek.id;
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(aiProvidersProvider);
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: ProviderScope(
        overrides: [
          aiChatProvider(AiChatScope.library).overrideWith(_IdleChat.new),
        ],
        child: _app(const AiChatStream(scope: AiChatScope.library)),
      ),
    ));
    await tester.pumpAndSettle();
    final effortButton = find.byKey(const ValueKey('ai-model-effort-menu'));
    expect(effortButton, findsOneWidget);
    await tester.tap(effortButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('高').last);
    await tester.pumpAndSettle();
    expect(container.read(aiProvidersProvider).first.reasoningEffort,
        AiReasoningEffort.high);
    expect(container.read(aiProvidersProvider).first.model, 'deepseek-flash');

    await tester.tap(find.byKey(const ValueKey('ai-model-picker-button')));
    await tester.pumpAndSettle();
    final dropdown = find.byKey(const ValueKey('ai-model-picker-effort'));
    expect(dropdown, findsOneWidget);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('中').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(container.read(aiProvidersProvider).first.reasoningEffort,
        AiReasoningEffort.medium);
    expect(container.read(aiProvidersProvider).first.model, 'deepseek-flash');
    expect(tester.takeException(), isNull);
  });
}
