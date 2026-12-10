import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/service/plugins/plugin_developer_session.dart';
import 'package:modu_reader/service/plugins/plugin_host.dart';
import 'package:modu_reader/service/plugins/plugin_paths.dart';
import 'package:modu_reader/service/plugins/plugin_script_engine.dart';
import 'package:modu_reader/service/plugins/plugin_trust.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Drives the MCP developer endpoint the way a coding agent would: real HTTP,
/// real JSON-RPC, the real developer session and the real WebView engine.
///
/// The point is the same as the marks e2e test next to it — a fully populated
/// test double proved nothing about the bridge once already, and this exercises
/// the path an agent actually takes.
class _PackTrust extends PluginTrust {
  @override
  Future<void> verify(Directory directory, String id, String version) async {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('an MCP client installs and runs a plugin end to end',
      (tester) async {
    if (!Platform.isWindows) {
      fail('This end-to-end check runs on Windows only.');
    }
    SharedPreferences.setMockInitialValues(
        {'experimentalPluginsEnabled': true});
    await Prefs().initPrefs();

    final root = await Directory.systemTemp.createTemp('modu-mcp-e2e-');
    final workspace = Directory('${root.path}/workspace')
      ..createSync(recursive: true);
    PluginDeveloperSession? session;
    try {
      final official = PluginHost(
          paths: PluginPaths(rootPath: '${root.path}/official'),
          trust: _PackTrust(),
          appVersionResolver: () async => '1.3.15');
      await official.initialize();

      session = PluginDeveloperSession(
        officialHost: official,
        cacheDirectory: () async =>
            Directory('${root.path}/cache')..createSync(recursive: true),
        engineFactory: () => WebViewPluginScriptEngine(),
      );
      await session.setEnabled(true);
      expect(session.enabled, isTrue, reason: 'developer session must open');

      await session.openAgent(workspace);
      final bridge = session.bridge;
      expect(bridge, isNotNull, reason: 'MCP debugging must be listening');
      final endpoint = bridge!.endpointUrl!;
      final token = bridge.secret;
      debugPrint('MCP E2E endpoint $endpoint');

      // A plugin exactly as an author would write it in the workspace.
      final pluginDir = Directory('${workspace.path}/echo')..createSync();
      File('${pluginDir.path}/manifest.json').writeAsStringSync(jsonEncode({
        'schemaVersion': 1,
        'hostApi': 1,
        'id': 'com.modu.mcp-e2e',
        'version': '1.0.0',
        'name': {'zh-CN': 'MCP 回显', 'en': 'MCP echo'},
        'description': {'zh-CN': '集成测试。', 'en': 'Integration fixture.'},
        'author': {'name': 'Modu', 'url': 'https://example.com'},
        'license': 'MIT',
        'capabilities': ['script:run', 'ui:selection-action'],
        'contributes': [
          {
            'kind': 'scriptAction',
            'schema': 1,
            'id': 'echo',
            'name': {'zh-CN': '回显', 'en': 'Echo'},
            'entry': 'main.js',
            'surface': 'selection',
            'scope': 'selection',
          }
        ],
      }));
      File('${pluginDir.path}/main.js').writeAsStringSync(
          'return { title: "echo", text: "MCP_SENTINEL_" + (input.selection || "none") };\n');
      File('${pluginDir.path}/README.md').writeAsStringSync('# echo\n');
      File('${pluginDir.path}/LICENSE').writeAsStringSync('MIT\n');

      Future<Map<String, dynamic>> rpc(String method,
          [Object? params, Object? id = 1]) async {
        final client = HttpClient();
        try {
          final request = await client.postUrl(Uri.parse(endpoint));
          request.headers
              .set(HttpHeaders.authorizationHeader, 'Bearer $token');
          final bytes = utf8.encode(jsonEncode({
            'jsonrpc': '2.0',
            'id': id,
            'method': method,
            if (params != null) 'params': params,
          }));
          request.headers.contentType = ContentType.json;
          request.headers.contentLength = bytes.length;
          request.add(bytes);
          final response = await request.close();
          final body = await response.transform(utf8.decoder).join();
          return jsonDecode(body) as Map<String, dynamic>;
        } finally {
          client.close();
        }
      }

      final init = await rpc('initialize', {
        'protocolVersion': '2025-06-18',
        'capabilities': <String, Object?>{},
        'clientInfo': {'name': 'modu-e2e', 'version': '1.0.0'},
      });
      final initResult = init['result'] as Map<String, dynamic>?;
      expect(initResult, isNotNull, reason: 'initialize failed: $init');
      debugPrint('MCP E2E initialized: ${initResult!['serverInfo']}');

      final list = await rpc('tools/list', {}, 2);
      final tools = ((list['result'] as Map<String, dynamic>)['tools'] as List)
          .map((tool) => (tool as Map)['name'])
          .toList();
      debugPrint('MCP E2E tools: $tools');
      expect(tools, contains('modu_plugin_install'));
      expect(tools, contains('modu_plugin_run'));

      final install = await rpc('tools/call', {
        'name': 'modu_plugin_install',
        'arguments': {'package': pluginDir.path},
      }, 3);
      debugPrint('MCP E2E install: $install');
      expect(install['error'], isNull, reason: 'install failed: $install');

      final run = await rpc('tools/call', {
        'name': 'modu_plugin_run',
        'arguments': {
          'id': 'com.modu.mcp-e2e',
          'action': 'echo',
          'selection': 'hello-mcp',
        },
      }, 4);
      debugPrint('MCP E2E run: $run');
      final runText = jsonEncode(run);
      expect(run['error'], isNull, reason: 'run failed: $run');
      expect(runText, contains('MCP_SENTINEL_hello-mcp'));

      final plugins = await rpc('tools/call', {
        'name': 'modu_plugin_list',
        'arguments': <String, Object?>{},
      }, 5);
      expect(jsonEncode(plugins), contains('com.modu.mcp-e2e'));

      debugPrint('MCP DEBUG E2E PASS');
    } finally {
      await session?.closeAgent();
      session?.dispose();
      try {
        await root.delete(recursive: true);
      } catch (_) {}
    }
  }, timeout: const Timeout(Duration(minutes: 6)));
}
