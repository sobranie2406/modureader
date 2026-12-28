import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:langchain_core/chat_models.dart';
import 'package:langchain_core/tools.dart';
import 'package:modu_reader/service/ai/ai_bpe_tokenizer.dart';
import 'package:modu_reader/service/ai/ai_tokenizer_registry.dart';

String _entry(String bytes, int rank) =>
    '${base64.encode(utf8.encode(bytes))} $rank';

String _vocab() {
  final lines = <String>[];
  for (var b = 0; b < 256; b++) {
    lines.add(_entry(String.fromCharCode(b), b));
  }
  lines.add(_entry('he', 300));
  lines.add(_entry('ll', 301));
  lines.add(_entry('lo', 302));
  return lines.join('\n');
}

void main() {
  test('byte-level BPE merges pairs by rank', () {
    final tokenizer = AiBpeTokenizer.parseTiktoken(_vocab());
    expect(tokenizer.vocabularySize, 256 + 3);
    expect(tokenizer.count(''), 0);
    // h e l l o -> he + ll + o
    expect(tokenizer.count('hello'), 3);
    expect(tokenizer.count('he'), 1);
    expect(tokenizer.count('xyz'), 3);
  });

  test('malformed vocabulary lines are skipped', () {
    final tokenizer =
        AiBpeTokenizer.parseTiktoken('not-a-rank\n!!! 5\n${_entry('a', 1)}\n');
    expect(tokenizer.vocabularySize, 1);
    expect(tokenizer.count('aa'), 2);
  });

  test('a plugin update replaces a vocabulary at the same path', () async {
    final dir = Directory.systemTemp.createTempSync('modu-bpe-update');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/vocab.tiktoken')
      ..writeAsStringSync(_vocab());
    final registry = AiTokenizerRegistry();
    final rule = AiTokenizerRule(
        id: 'p/a',
        name: 'A',
        pluginId: 'p',
        models: ['model'],
        vocabPath: file.path);
    registry.registerPluginTokenizers('p', [rule]);
    await registry.warmUp(registry.rules.single);
    int? count() =>
        registry.countTokens('he', providerId: 'example', model: 'model');
    expect(count(), 1);
    registry.unregisterPlugin('p');
    file.writeAsStringSync(_entry('h', 1));
    registry.registerPluginTokenizers('p', [rule]);
    expect(count(), isNull);
    await registry.warmUp(registry.rules.single);
    expect(count(), 2);
  });

  test('a forced tokenizer rule applies only to its matching models', () async {
    final directory =
        Directory.systemTemp.createTempSync('modu-tokenizer-forced-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final vocab = File('${directory.path}/a.tiktoken')
      ..writeAsStringSync(_vocab());
    final registry = AiTokenizerRegistry();
    registry.registerPluginTokenizers('p', [
      AiTokenizerRule(
        id: 'p/a',
        name: 'A',
        pluginId: 'p',
        models: ['model-a-*'],
        providerId: 'deepseek',
        vocabPath: vocab.path,
      ),
    ]);
    await registry.warmUp(registry.rules.single);
    expect(
        registry.countTokens('hello',
            providerId: 'deepseek', model: 'model-a-1', forcedRuleId: 'p/a'),
        3);
    expect(
        registry.countTokens('hello',
            providerId: 'deepseek', model: 'model-b-1', forcedRuleId: 'p/a'),
        isNull);
    expect(
        registry.countTokens('hello',
            providerId: 'other', model: 'model-a-1', forcedRuleId: 'p/a'),
        isNull);
  });
  test('a missing vocabulary is retried and loaded by a later warmUp',
      () async {
    final directory =
        Directory.systemTemp.createTempSync('modu-tokenizer-retry-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final vocab = File('${directory.path}/late.tiktoken');
    final registry = AiTokenizerRegistry();
    registry.registerPluginTokenizers('plugin', [
      AiTokenizerRule(
        id: 'plugin/rules/0',
        name: 'Test',
        pluginId: 'plugin',
        models: ['deepseek-*'],
        providerId: 'deepseek',
        vocabPath: vocab.path,
      ),
    ]);
    await registry.warmUp(registry.rules.single);
    expect(
        registry.hasLoadedTokenizer(
            providerId: 'deepseek', model: 'deepseek-flash'),
        isFalse);
    vocab.writeAsStringSync(_vocab());
    await registry.warmUp(registry.rules.single);
    expect(
        registry.hasLoadedTokenizer(
            providerId: 'deepseek', model: 'deepseek-flash'),
        isTrue);
    expect(
        registry.countTokens('hello',
            providerId: 'deepseek', model: 'deepseek-flash'),
        3);
  });
  test('registry resolves provider and wildcard models and loads a vocabulary',
      () async {
    final directory = Directory.systemTemp.createTempSync('modu-tokenizer-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final vocab = File('${directory.path}/test.tiktoken')
      ..writeAsStringSync(_vocab());
    final registry = AiTokenizerRegistry();
    registry.registerPluginTokenizers('plugin', [
      AiTokenizerRule(
        id: 'plugin/rules/0',
        name: 'Test',
        pluginId: 'plugin',
        models: ['deepseek-*'],
        providerId: 'deepseek',
        vocabPath: vocab.path,
      ),
    ]);
    await registry.warmUp(registry.rules.single);
    expect(
        registry.countTokens('hello',
            providerId: 'deepseek', model: 'deepseek-flash'),
        3);
    expect(
        registry.countTokens('hello',
            providerId: 'other', model: 'deepseek-flash'),
        isNull);
    expect(
        registry.countTokens('hello', providerId: 'deepseek', model: 'other'),
        isNull);
    expect(
        registry.hasLoadedTokenizer(
            providerId: 'deepseek', model: 'deepseek-flash'),
        isTrue);
  });

  test('message count includes the system prompt and tool definitions',
      () async {
    final registry = AiTokenizerRegistry();
    final tokenizer = AiBpeTokenizer.parseTiktoken(_vocab());
    final rule = AiTokenizerRule(
      id: 'p/a',
      name: 'A',
      pluginId: 'p',
      models: ['model'],
      providerId: 'deepseek',
      vocabPath: 'unused',
    );
    registry.registerPluginTokenizers('p', [rule]);
    registry.registerTokenizerForTest(rule, tokenizer);
    final messages = [ChatMessage.humanText('hello')];
    int? count({ChatMessage? systemMessage, List<ToolSpec>? tools}) =>
        registry.countMessages(
          messages,
          providerId: 'deepseek',
          model: 'model',
          systemMessage: systemMessage,
          tools: tools,
        );
    final base = count();
    expect(base, 3 + 4 + tokenizer.count('hello'));
    expect(
        count(systemMessage: ChatMessage.system('hello')),
        base! + 4 + tokenizer.count('hello'));
    const tool = ToolSpec(
      name: 'lookup',
      description: 'find a book',
      inputJsonSchema: <String, dynamic>{
        'type': 'object',
        'properties': {
          'query': {'type': 'string'},
        },
      },
    );
    expect(
        count(tools: const [tool]),
        base +
            tokenizer.count(jsonEncode({
              'type': 'function',
              'function': {
                'name': tool.name,
                'description': tool.description,
                'parameters': tool.inputJsonSchema,
              },
            })));
    // Reasoning content is counted only for requests carrying tools.
    expect(
        registry.countMessages(
          [AIChatMessage(content: 'hello', reasoningContent: 'secret')],
          providerId: 'deepseek',
          model: 'model',
        ),
        registry.countMessages(
          [const AIChatMessage(content: 'hello')],
          providerId: 'deepseek',
          model: 'model',
        ));
    expect(
        registry.countMessages(
          [AIChatMessage(content: 'hello', reasoningContent: 'secret')],
          providerId: 'deepseek',
          model: 'model',
          includeReasoning: true,
        ),
        registry.countMessages(
              [const AIChatMessage(content: 'hello')],
              providerId: 'deepseek',
              model: 'model',
            )! +
            tokenizer.count('secret'));
  });
}
