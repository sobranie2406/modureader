import 'dart:io';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/ai_quick_prompt_chip.dart';
import 'package:modu_reader/service/ai/ai_history.dart';
import 'package:modu_reader/service/ai/readany_skills.dart';
import 'package:modu_reader/service/ai/skill_message_label.dart';
import 'package:modu_reader/providers/ai_chat.dart';
import 'package:modu_reader/service/ai/home_ai_execution.dart';
import 'package:modu_reader/service/ai/langchain_runner.dart';
import 'package:modu_reader/widgets/ai/ai_chat_stream.dart';
import 'package:modu_reader/widgets/ai/reading_skill_chips.dart';
import 'package:modu_reader/models/user_prompt.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:langchain_core/chat_models.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationCachePath() async => path;
}

class _RecordingAiChat extends AiChat {
  final requests = <({String? id, String text})>[];
  bool showReply = false;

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
  }) async* {
    requests.add((id: homePromptId, text: message));
    // Exercise the UI callbacks without networking or writing real history.
    yield showReply
        ? [ChatMessage.humanText(message), ChatMessage.ai('这里是模型回答')]
        : const [];
  }
}

void main() {
  Future<_RecordingAiChat> mount(WidgetTester tester, Size size,
      {double textScale = 1,
      List<AiQuickPromptChip> chips = const [],
      bool configuredSkills = false,
      bool reader = false}) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    final directory = Directory.systemTemp.createTempSync('modu-home-prompts-');
    final originalPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(directory.path);
    addTearDown(() {
      PathProviderPlatform.instance = originalPaths;
      directory.deleteSync(recursive: true);
    });
    tester.view.reset();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final chat = _RecordingAiChat();
    final scope = configuredSkills || reader || chips.isNotEmpty
        ? AiChatScope.reader
        : AiChatScope.library;
    await tester.pumpWidget(ProviderScope(
      overrides: [aiChatProvider(scope).overrideWith(() => chat)],
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: const [
          L10n.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate
        ],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: AiChatStream(
            scope: scope,
            quickPromptChips: chips,
            quickPromptChipsBuilder: configuredSkills
                ? () => configuredReadingSkillChips(const Locale('zh'))
                : null),
      ),
    ));
    await tester.pumpAndSettle();
    return chat;
  }

  Finder prompt(String id) => find.byKey(ValueKey('home-prompt-$id'));
  Future<void> togglePrompts(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('ai-skill-prompts-toggle')));
    await tester.pumpAndSettle();
  }

  testWidgets('skills stay hidden until toggled, including after new chat',
      (tester) async {
    await mount(tester, const Size(1100, 760));
    final ids = homeAiPromptPolicies.keys.toList();
    expect(find.byTooltip('展开技能标签'), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-skill-picker')), findsNothing);
    await togglePrompts(tester);
    expect(find.byTooltip('收起技能标签'), findsOneWidget);
    for (final id in ids) {
      expect(prompt(id), findsOneWidget);
    }
    for (var i = 1; i < ids.length; i++) {
      expect(tester.getTopLeft(prompt(ids[i])).dy,
          greaterThan(tester.getTopLeft(prompt(ids[i - 1])).dy));
    }
    await togglePrompts(tester);
    expect(find.byKey(const ValueKey('ai-skill-picker')), findsNothing);
    await togglePrompts(tester);
    await tester.tap(find.byIcon(Icons.edit_document));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-skill-picker')), findsNothing);
    expect(find.byTooltip('展开技能标签'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('all twelve prompts retain their own request policy on click',
      (tester) async {
    final chat = await mount(tester, const Size(1100, 760));
    for (final id in homeAiPromptPolicies.keys) {
      await togglePrompts(tester);
      final expectedText = tester
          .widget<Text>(
              find.descendant(of: prompt(id), matching: find.byType(Text)))
          .data;
      await tester.ensureVisible(prompt(id));
      await tester.tap(prompt(id));
      await tester.pumpAndSettle();
      expect(chat.requests.last.id, id);
      expect(chat.requests.last.text, expectedText);
      expect(find.byKey(const ValueKey('ai-skill-picker')), findsNothing);
    }
    expect(chat.requests.length, 12);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'small window and large text scroll to the final prompt without overflow',
      (tester) async {
    final chat = await mount(tester, const Size(360, 640), textScale: 1.5);
    await togglePrompts(tester);
    final last = prompt(homePromptOrganizeByProgress);
    expect(last, findsOneWidget);
    await tester.ensureVisible(last);
    await tester.pumpAndSettle();
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(chat.requests.single.id, homePromptOrganizeByProgress);
    expect(tester.takeException(), isNull);
  });

  testWidgets('skill body is hidden but shortcuts and ordinary messages remain',
      (tester) async {
    final skill = readAnySkills.first;
    final chat = await mount(tester, const Size(390, 800), chips: [
      AiQuickPromptChip(
          icon: Icons.summarize,
          label: skill.name,
          prompt: skill.defaultPrompt,
          skillId: skill.id),
    ]);
    chat.showReply = true;
    // Reader shortcuts are visible immediately, unlike the home AI menu.
    expect(find.byKey(const ValueKey('reader-skill-chips')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reader-skill-0')));
    await tester.pumpAndSettle();
    expect(chat.requests.single.text, skill.defaultPrompt.trim());
    expect(find.byKey(const ValueKey('ai-message-skill-0')), findsOneWidget);
    expect(find.textContaining('你是一名注重准确性'), findsNothing);
    expect(find.byKey(const ValueKey('reader-skill-chips')), findsOneWidget);
    await togglePrompts(tester);
    expect(find.byKey(const ValueKey('ai-message-skill-0')), findsOneWidget);
    await tester.enterText(find.byType(TextField), '我想问一下主角的动机');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-message-skill-0')), findsNothing);
    expect(find.text('我想问一下主角的动机'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'reader skills use a bounded vertical panel without covering input',
      (tester) async {
    await mount(tester, const Size(390, 800), chips: [
      for (final skill in readAnySkills)
        AiQuickPromptChip(
            icon: Icons.auto_awesome,
            label: skill.name,
            prompt: skill.defaultPrompt,
            skillId: skill.id),
    ]);
    final inputRect = tester.getRect(find.byType(TextField));
    final panel = tester.getRect(find.byKey(const ValueKey('ai-skill-picker')));
    expect(tester.getRect(find.byType(TextField)), inputRect);
    for (var i = 0; i < readAnySkills.length; i++) {
      final item = find.byKey(ValueKey('reader-skill-$i'));
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      expect(item.hitTestable(), findsOneWidget);
      final rect = tester.getRect(item);
      expect(rect.left, greaterThanOrEqualTo(panel.left));
      expect(rect.right, lessThanOrEqualTo(panel.right));
      expect(rect.bottom, lessThanOrEqualTo(panel.bottom));
    }
    final scrolls = tester.widgetList<SingleChildScrollView>(find.descendant(
      of: find.byKey(const ValueKey('ai-skill-picker')),
      matching: find.byType(SingleChildScrollView),
    ));
    expect(scrolls.every((scroll) => scroll.scrollDirection == Axis.vertical),
        isTrue);
    expect(panel.height, lessThan(300));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'opening and closing skills keeps the draft and dismisses keyboard',
      (tester) async {
    await mount(tester, const Size(390, 800));
    final input = find.byType(TextField);
    await tester.enterText(input, '保留这段尚未发送的问题');
    final field = tester.widget<TextField>(input);
    expect(field.focusNode!.hasFocus, isTrue);
    await togglePrompts(tester);
    expect(field.focusNode!.hasFocus, isFalse);
    expect(field.controller!.text, '保留这段尚未发送的问题');
    await togglePrompts(tester);
    expect(field.controller!.text, '保留这段尚未发送的问题');
    expect(find.byKey(const ValueKey('ai-skill-picker')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'reader skills remain reachable with large text and a small dialog',
      (tester) async {
    final chat =
        await mount(tester, const Size(360, 500), textScale: 1.5, chips: [
      for (final skill in readAnySkills)
        AiQuickPromptChip(
            icon: Icons.auto_awesome,
            label: '${skill.name}（测试长名称）',
            prompt: skill.defaultPrompt,
            skillId: skill.id),
    ]);
    final last =
        find.byKey(ValueKey('reader-skill-${readAnySkills.length - 1}'));
    await tester.ensureVisible(last);
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(chat.requests.single.text, readAnySkills.last.defaultPrompt.trim());
    expect(find.byKey(const ValueKey('ai-skill-picker')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'reader visibility preference survives new chat and settings changes',
      (tester) async {
    await mount(tester, const Size(390, 800), reader: true);
    expect(find.byKey(const ValueKey('ai-skill-picker')), findsOneWidget);
    await togglePrompts(tester);
    expect(Prefs().aiReadingSkillsVisible, isFalse);
    await tester.tap(find.byIcon(Icons.edit_document));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-skill-picker')), findsNothing);
    Prefs().aiReadingSkillsVisible = true;
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-skill-picker')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-quick-prompts')), findsNothing);
  });

  testWidgets(
      'configured reader chips refresh mixed ordering, toggles and management in place',
      (tester) async {
    await mount(tester, const Size(390, 800), configuredSkills: true);
    Prefs().userPrompts = [
      UserPrompt(
          id: 'first',
          name: '我的技能',
          content: '提示',
          order: 0,
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026))
    ];
    Prefs().readAnySkillOrder = ['custom:first', 'builtin:mindmap'];
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<Text>(find.descendant(
                of: find.byKey(const ValueKey('reader-skill-0')),
                matching: find.byType(Text)))
            .data,
        '我的技能');
    final second = find.byKey(const ValueKey('reader-skill-1'));
    expect(
        tester
            .widget<Text>(
                find.descendant(of: second, matching: find.byType(Text)))
            .data,
        '思维导图');
    Prefs().setReadAnySkillEnabled('mindmap', false);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<Text>(
                find.descendant(of: second, matching: find.byType(Text)))
            .data,
        isNot('思维导图'));
    await tester.tap(find.byKey(const ValueKey('manage-reading-skills')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reading-skills-order-list')),
        findsOneWidget);
    await tester
        .tap(find.byKey(const ValueKey('reading-skills-visible-switch')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-skill-chips')), findsNothing);
    expect(Prefs().aiReadingSkillsVisible, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('all disabled skills show management hint, not home AI tasks',
      (tester) async {
    await mount(tester, const Size(360, 640), configuredSkills: true);
    for (final skill in readAnySkills) {
      Prefs().setReadAnySkillEnabled(skill.id, false);
    }
    await tester.pumpAndSettle();
    expect(find.text('尚未启用阅读技能，可在管理中开启。'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-quick-prompts')), findsNothing);
    expect(find.byKey(const ValueKey('reader-skill-0')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('history retains skill labels without replacing model prompts',
      () async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    final prompt = readAnySkills
        .singleWhere((skill) => skill.id == 'smart_summary')
        .defaultPrompt;
    final entry = AiChatHistoryEntry(
        id: 'test',
        scope: 'reader',
        serviceId: 'test',
        model: 'test',
        createdAt: 1,
        updatedAt: 1,
        completed: true,
        messages: [ChatMessage.humanText(prompt), ChatMessage.ai('answer')],
        skillLabels: const {0: '本章总结'});
    final restored = AiChatHistoryEntry.fromJson(entry.toJson());
    expect(restored.skillLabels, {0: '本章总结'});
    expect(restored.messages.first.contentAsString, prompt);
    expect(restored.copyWith(updatedAt: 2).skillLabels, {0: '本章总结'});
    final legacy = entry.toJson()..remove('skillLabels');
    expect(AiChatHistoryEntry.fromJson(legacy).skillLabels, isEmpty);
    expect(skillMessageLabel(prompt, locale: const Locale('zh', 'CN')), '本章总结');
    expect(skillMessageLabel(prompt, locale: const Locale('en')),
        'Chapter Summary');
    expect(skillMessageLabel('请解释本章总结为什么会失败'), isNull);
  });

  testWidgets('skill shortcuts animate open and closed', (tester) async {
    await mount(tester, const Size(1100, 760));
    expect(find.byKey(const ValueKey('ai-skill-picker')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('ai-skill-prompts-toggle')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.byKey(const ValueKey('ai-skill-picker')), findsOneWidget);
    var factors = tester
        .widgetList<SizeTransition>(find.byType(SizeTransition))
        .map((transition) => transition.sizeFactor.value)
        .toList();
    expect(factors.any((value) => value > 0 && value < 1), isTrue);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-skill-picker')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ai-skill-prompts-toggle')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byKey(const ValueKey('ai-skill-picker')), findsOneWidget);
    factors = tester
        .widgetList<SizeTransition>(find.byType(SizeTransition))
        .map((transition) => transition.sizeFactor.value)
        .toList();
    expect(factors.any((value) => value > 0 && value < 1), isTrue);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-skill-picker')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reader skill panel animates while the composer stays fixed',
      (tester) async {
    await mount(tester, const Size(390, 800), chips: [
      for (final skill in readAnySkills)
        AiQuickPromptChip(
            icon: Icons.auto_awesome,
            label: skill.name,
            prompt: skill.defaultPrompt,
            skillId: skill.id),
    ]);
    expect(find.byKey(const ValueKey('ai-skill-picker')), findsOneWidget);
    final inputRect = tester.getRect(find.byType(TextField));
    final openHeight =
        tester.getSize(find.byKey(const ValueKey('ai-skill-picker'))).height;

    await tester.tap(find.byKey(const ValueKey('ai-skill-prompts-toggle')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byKey(const ValueKey('ai-skill-picker')), findsOneWidget);
    final closingFactors = tester
        .widgetList<SizeTransition>(find.byType(SizeTransition))
        .map((transition) => transition.sizeFactor.value)
        .toList();
    expect(closingFactors.any((value) => value > 0 && value < 1), isTrue);
    expect(tester.getRect(find.byType(TextField)), inputRect);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-skill-picker')), findsNothing);
    expect(tester.getRect(find.byType(TextField)), inputRect);

    await tester.tap(find.byKey(const ValueKey('ai-skill-prompts-toggle')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.byKey(const ValueKey('ai-skill-picker')), findsOneWidget);
    final midHeight = find
        .byType(SizeTransition)
        .evaluate()
        .map((element) => (element.renderObject! as RenderBox).size.height)
        .fold<double>(0, (largest, height) =>
            height > largest ? height : largest);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-skill-picker')), findsOneWidget);
    expect(
        tester.getSize(find.byKey(const ValueKey('ai-skill-picker'))).height,
        closeTo(openHeight, 0.5));
    expect(midHeight, greaterThan(0));
    expect(midHeight, lessThan(openHeight));
    expect(tester.takeException(), isNull);
  });
}
