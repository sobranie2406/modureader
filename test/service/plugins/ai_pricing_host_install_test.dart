import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/plugin_state.dart';
import 'package:modu_reader/service/ai/ai_pricing.dart';
import 'package:modu_reader/service/ai/ai_pricing_registry.dart';
import 'package:modu_reader/service/plugins/plugin_host.dart';
import 'package:modu_reader/service/plugins/plugin_paths.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'plugin_test_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late PluginPaths paths;
  late PluginHost host;

  PluginHost createHost() => PluginHost(
        trust: FixturePluginTrust(),
        paths: paths,
        appVersionResolver: () async => '1.3.1+10152',
      );

  setUp(() async {
    AiPricingRegistry.instance.resetForTest();
    SharedPreferences.setMockInitialValues({'experimentalPluginsEnabled': true});
    await Prefs().initPrefs();
    await Prefs().savePluginState(PluginState.empty);
    temp = await Directory.systemTemp.createTemp('modu_plugin_pricing_');
    paths = PluginPaths(rootPath: p.join(temp.path, 'plugins'));
    host = createHost();
    await host.initialize();
  });

  tearDown(() async {
    host.dispose();
    AiPricingRegistry.instance.resetForTest();
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  String manifest() => manifestJson(
        id: 'com.example.pricing',
        name: {'zh-CN': '示例计费规则', 'en': 'Example pricing'},
        capabilities: ['ai:pricing'],
        contributes: [
          {
            'kind': 'ai:pricing',
            'schema': 1,
            'id': 'rules',
            'name': {'zh-CN': '示例模型价格', 'en': 'Example model prices'},
            'rules': [
              {
                'id': 'demo-model',
                'name': 'Demo model',
                'currency': 'USD',
                'match': {'models': ['demo-model']},
                'pricing': {
                  'inputPerMillion': 1.0,
                  'outputPerMillion': 4.0,
                },
              }
            ],
          }
        ],
      );

  Future<File> package() => writePluginZip(
        temp,
        samplePackageFiles(manifest: manifest()),
        name: 'pricing-plugin.moduplugin',
      );

  test(
      'PluginHost install registers pricing rules and disable/uninstall removes them',
      () async {
    final result = await host.install(await package());
    expect(result.record.status, PluginStatus.enabled);
    expect(AiPricingRegistry.instance.pluginRules, hasLength(1));
    final rule = AiPricingRegistry.instance.pluginRules.single;
    expect(rule.id, 'plugin:com.example.pricing:rules:demo-model');
    expect(rule.source, AiPricingSource.plugin);
    final resolved = const AiPricingEngine().resolveRule(
      providerId: 'custom',
      protocol: 'openai',
      model: 'demo-model',
      pluginRules: AiPricingRegistry.instance.pluginRules,
    );
    expect(resolved?.id, 'plugin:com.example.pricing:rules:demo-model');

    await host.disable('com.example.pricing');
    expect(AiPricingRegistry.instance.pluginRules, isEmpty);

    await host.enable('com.example.pricing');
    expect(AiPricingRegistry.instance.pluginRules, hasLength(1));

    await host.uninstall('com.example.pricing');
    expect(AiPricingRegistry.instance.pluginRules, isEmpty);
  });

  test('enabled pricing plugin rules are rebuilt after a restart', () async {
    await host.install(await package());
    expect(AiPricingRegistry.instance.pluginRules, hasLength(1));
    host.dispose();
    AiPricingRegistry.instance.resetForTest();

    final restarted = createHost();
    await restarted.initialize();
    host = restarted;
    expect(AiPricingRegistry.instance.pluginRules, hasLength(1));
    expect(AiPricingRegistry.instance.pluginRules.single.id,
        'plugin:com.example.pricing:rules:demo-model');
  });
}
