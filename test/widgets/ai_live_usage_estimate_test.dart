import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:langchain_core/chat_models.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/providers/ai_chat.dart';
import 'package:modu_reader/service/ai/ai_builtin_pricing.dart';
import 'package:modu_reader/service/ai/ai_estimate_calibrator.dart';
import 'package:modu_reader/service/ai/ai_tokenizer_registry.dart';
import 'package:modu_reader/service/ai/ai_pricing.dart';
import 'package:modu_reader/service/ai/ai_provider_usage.dart';
import 'package:modu_reader/service/ai/ai_usage_estimator.dart';
import 'package:modu_reader/service/ai/ai_usage_record.dart';
import 'package:modu_reader/service/ai/langchain_runner.dart';
import 'package:modu_reader/widgets/ai/ai_chat_stream.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationCachePath() async => path;
  @override
  Future<String?> getApplicationDocumentsPath() async => path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _StreamingChat extends AiChat {
  final streams = <StreamController<List<ChatMessage>>>[];
  int? inputTokens;
  int cachedTokens = 0;

  @override
  int? get liveInputTokens => inputTokens;

  @override
  int get liveCachedInputTokens => cachedTokens;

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
  }) {
    final controller = StreamController<List<ChatMessage>>();
    streams.add(controller);
    final initial = [ChatMessage.humanText(message), ChatMessage.ai('')];
    state = AsyncData(initial);
    controller.add(initial);
    return controller.stream;
  }

  void emit(String content) {
    final messages = [
      ChatMessage.humanText('问题'),
      ChatMessage.ai(content),
    ];
    state = AsyncData(messages);
    streams.last.add(messages);
  }
}

void main() {
  const deepSeek = AiProvider(
    id: 'deepseek',
    title: 'DeepSeek',
    url: 'https://api.deepseek.com/v1',
    protocol: AiProtocol.openai,
    model: 'deepseek-flash',
    apiKeys: [AiApiKey(id: 'fixture', key: 'not-a-real-key')],
  );

  Future<_StreamingChat> mount(
    WidgetTester tester, {
    String? liveMode,
    double textScale = 1.0,
    double chatFontSize = 14,
    bool configureProvider = false,
    String providerModel = 'deepseek-flash',
  }) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    AiEstimateCalibrator.instance.resetForTest();
    AiTokenizerRegistry.instance.resetForTest();
    if (liveMode != null) Prefs().aiLiveEstimateMode = liveMode;
    Prefs().aiChatFontSize = chatFontSize;
    if (configureProvider) {
      Prefs().saveAiProviders([deepSeek.copyWith(model: providerModel)]);
      Prefs().selectedAiService = deepSeek.id;
    }
    final directory = Directory.systemTemp.createTempSync('modu-ai-live-');
    final oldPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(directory.path);
    addTearDown(() {
      PathProviderPlatform.instance = oldPaths;
      try {
        directory.deleteSync(recursive: true);
      } catch (_) {}
    });
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final chat = _StreamingChat();
    await tester.pumpWidget(ProviderScope(
      overrides: [aiChatProvider(AiChatScope.library).overrideWith(() => chat)],
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: const [
          L10n.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const AiChatStream(scope: AiChatScope.library),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '问题');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    return chat;
  }

  test('live estimate mode defaults to tokens and persists cost', () async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    expect(Prefs().aiLiveEstimateMode, 'tokens');
    Prefs().aiLiveEstimateMode = 'cost';
    expect(Prefs().aiLiveEstimateMode, 'cost');
    Prefs().aiLiveEstimateMode = 'bogus';
    expect(Prefs().aiLiveEstimateMode, 'tokens');
  });

  testWidgets('streaming shows estimated thinking and reply tokens',
      (tester) async {
    final chat = await mount(tester);
    expect(
        find.byKey(const ValueKey('ai-live-usage-estimate')), findsOneWidget);
    expect(find.text('正在思考... ~0 token'), findsOneWidget);

    chat.emit('<think>内部思考过程。</think>');
    await tester.pump();
    final thinking = AiTokenEstimator.estimateText('内部思考过程。');
    expect(find.text('正在思考... ~$thinking token'), findsOneWidget);

    chat.emit('<think>内部思考过程。</think>这是回答。');
    await tester.pump();
    final replying = AiTokenEstimator.estimateText('这是回答。');
    expect(find.text('正在回复... ~$replying token'), findsOneWidget);

    await chat.streams.last.close();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-live-usage-estimate')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cost mode includes input, output and prompt-cache reuse',
      (tester) async {
    final chat = await mount(tester, liveMode: 'cost', configureProvider: true);
    chat.inputTokens = 1000;
    chat.cachedTokens = 0;
    chat.emit('<think>想一想。</think>这是回答。');
    await tester.pump();

    const engine = AiPricingEngine();
    final rule = engine.resolveRule(
      providerId: deepSeek.id,
      protocol: deepSeek.protocol.code,
      model: deepSeek.model,
      baseUrl: deepSeek.url,
      builtinRules: aiBuiltinPricingRules,
    )!;
    String costText(int input, int cached, String reasoning, String answer) {
      final tokens = AiTokenBreakdown(
        uncachedInputTokens: input - cached,
        cacheReadTokens: cached,
        cacheWriteTokens: const {},
        outputTokens: AiTokenEstimator.estimateText(answer),
        reasoningTokens: AiTokenEstimator.estimateText(reasoning),
        totalTokens: input +
            AiTokenEstimator.estimateText(reasoning) +
            AiTokenEstimator.estimateText(answer),
      );
      final cost = engine.price(
        tokens: tokens,
        requestTime: DateTime.now(),
        rule: rule,
      );
      return '~${formatAiCost(cost!.total, cost.currency)}';
    }

    final firstCost = costText(1000, 0, '想一想。', '这是回答。');
    expect(firstCost, contains('~¥'));
    expect(find.text('正在回复... $firstCost'), findsOneWidget);

    chat.inputTokens = 1500;
    chat.cachedTokens = 1000;
    chat.emit('<think>想一想。</think>这是回答。');
    await tester.pump();
    final secondCost = costText(1500, 1000, '想一想。', '这是回答。');
    expect(secondCost, isNot(firstCost));
    expect(find.text('正在回复... $secondCost'), findsOneWidget);

    await chat.streams.last.close();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('cost mode falls back when no price matches', (tester) async {
    final chat = await mount(
      tester,
      liveMode: 'cost',
      configureProvider: true,
      providerModel: 'no-such-model-xyz',
    );
    chat.emit('这是回答。');
    await tester.pump();
    expect(find.text('正在回复... ~未定价'), findsOneWidget);
    await chat.streams.last.close();
    await tester.pumpAndSettle();
  });

  testWidgets('large system font scale caps the rendered reply size',
      (tester) async {
    final chat = await mount(tester, textScale: 1.7, chatFontSize: 20);
    chat.emit('回复正文内容。');
    await tester.pump();
    final paragraphs = find.byType(RichText).evaluate().map((element) {
      return element.renderObject! as RenderParagraph;
    }).where((paragraph) {
      return paragraph.text.toPlainText().contains('回复正文内容');
    }).toList();
    expect(paragraphs, isNotEmpty);
    for (final paragraph in paragraphs) {
      final span = paragraph.text as TextSpan;
      final fontSize = span.style?.fontSize ?? 14.0;
      final scaled = paragraph.textScaler.scale(fontSize);
      expect(scaled, lessThanOrEqualTo(21.01));
    }
    await chat.streams.last.close();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('default reply size is capped at 1.5x under 1.7x system scale',
      (tester) async {
    final chat = await mount(tester, textScale: 1.7);
    chat.emit('回复正文内容。');
    await tester.pump();
    final paragraphs = find.byType(RichText).evaluate().map((element) {
      return element.renderObject! as RenderParagraph;
    }).where((paragraph) {
      return paragraph.text.toPlainText().contains('回复正文内容');
    }).toList();
    expect(paragraphs, isNotEmpty);
    for (final paragraph in paragraphs) {
      final span = paragraph.text as TextSpan;
      final fontSize = span.style?.fontSize ?? 14.0;
      expect(paragraph.textScaler.scale(fontSize), closeTo(21.0, 0.01));
    }
    await chat.streams.last.close();
    await tester.pumpAndSettle();
  });
}
