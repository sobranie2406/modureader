import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/models/plugin_manifest.dart';
import 'package:modu_reader/service/ai/ai_tokenizer_registry.dart';
import 'package:modu_reader/service/plugins/handlers/ai_tokenizer_handler.dart';
import 'package:modu_reader/service/plugins/plugin_paths.dart';

import 'plugin_test_utils.dart';

Map<String, Object?> _tokenizer({List<Map<String, Object?>>? tokenizers}) {
  return {
    'kind': 'ai:tokenizer',
    'schema': 1,
    'id': 'deepseek',
    'name': {'en': 'DeepSeek tokenizer'},
    'tokenizers': tokenizers ??
        [
          {
            'name': 'DeepSeek V3',
            'models': ['deepseek-*'],
            'provider': 'deepseek',
            'vocab': 'assets/deepseek.tiktoken',
          }
        ],
  };
}

PluginManifest _manifest({
  List<String> capabilities = const ['ai:tokenizer'],
  List<Map<String, Object?>>? contributes,
}) {
  return PluginManifest.parse(manifestJson(
      id: 'com.example.tokenizer',
      capabilities: capabilities,
      contributes: contributes ?? [_tokenizer()]));
}

void main() {
  test('manifest parses ai:tokenizer contributions as declarative data', () {
    final manifest = _manifest();
    expect(manifest.contributions.single, isA<AiTokenizerContribution>());
    final contribution =
        manifest.contributions.single as AiTokenizerContribution;
    expect(contribution.tokenizers, hasLength(1));
    expect(contribution.name?.resolve('en'), 'DeepSeek tokenizer');
  });

  test('tokenizer contributions require the ai:tokenizer capability', () {
    final manifest = _manifest(capabilities: const []);
    final handler =
        AiTokenizerContributionHandler(registry: AiTokenizerRegistry());
    expect(
        () => handler.validate(manifest, manifest.contributions),
        throwsA(isA<PluginInstallError>().having((error) => error.code, 'code',
            PluginErrorCode.capabilityUnavailable)));
  });

  test('vocabulary paths must stay inside the plugin package', () {
    final manifest = _manifest(contributes: [
      _tokenizer(tokenizers: [
        {
          'models': ['m'],
          'vocab': '../secret.tiktoken'
        }
      ])
    ]);
    final handler =
        AiTokenizerContributionHandler(registry: AiTokenizerRegistry());
    expect(
        () => handler.validate(manifest, manifest.contributions),
        throwsA(isA<PluginInstallError>().having((error) => error.code, 'code',
            PluginErrorCode.invalidContribution)));
  });

  test('apply registers rules and remove unregisters them', () async {
    final directory = Directory.systemTemp.createTempSync('modu-tok-contrib-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final registry = AiTokenizerRegistry();
    final handler = AiTokenizerContributionHandler(
        registry: registry, paths: PluginPaths(rootPath: directory.path));
    final manifest = _manifest();
    handler.validate(manifest, manifest.contributions);
    final applied = await handler.apply(manifest, manifest.contributions);
    final rules = registry.rulesForPlugin('com.example.tokenizer');
    expect(rules, hasLength(1));
    expect(rules.single.models, ['deepseek-*']);
    expect(rules.single.providerId, 'deepseek');
    expect(
        rules.single.vocabPath,
        endsWith('com.example.tokenizer${Platform.pathSeparator}assets'
            '${Platform.pathSeparator}deepseek.tiktoken'));
    await handler.remove(applied);
    expect(registry.rulesForPlugin('com.example.tokenizer'), isEmpty);
  });

  test('plugin file limit is large enough for tokenizer vocabularies', () {
    expect(PluginLimits.maxFileBytes, 16 * 1024 * 1024);
    expect(PluginLimits.maxPackageBytes, 32 * 1024 * 1024);
    expect(PluginLimits.maxExtractedBytes, 64 * 1024 * 1024);
  });
}
