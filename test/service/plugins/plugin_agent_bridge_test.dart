import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/service/plugins/plugin_agent_bridge.dart';
import 'package:modu_reader/service/plugins/plugin_script_runtime.dart';

class _Host implements PluginAgentHost {
  bool available = true;
  final calls = <String>[];
  Object? failure;

  @override
  bool get agentAvailable => available;

  @override
  List<Map<String, Object?>> agentPlugins() {
    calls.add('list');
    return [
      {
        'id': 'dev.example.echo',
        'version': '1.0.0',
        'status': 'enabled',
        'actions': [
          {'id': 'echo', 'name': 'Echo', 'surface': 'library'}
        ],
      }
    ];
  }

  @override
  Future<Map<String, Object?>> agentPack(String directory) async {
    calls.add('pack:$directory');
    if (failure != null) throw failure!;
    return {'ok': true, 'name': 'echo-1.0.0.moduplugin'};
  }

  @override
  Future<Map<String, Object?>> agentInstall(String path) async {
    calls.add('install:$path');
    if (failure != null) throw failure!;
    return {'ok': true, 'id': 'dev.example.echo', 'version': '1.0.0'};
  }

  @override
  Future<Map<String, Object?>> agentUninstall(String id) async {
    calls.add('uninstall:$id');
    return {'ok': true, 'id': id};
  }

  @override
  Future<Map<String, Object?>> agentRun(String id, String actionId,
      {String selection = '', String context = ''}) async {
    calls.add('run:$id:$actionId:$selection:$context');
    if (failure != null) throw failure!;
    return {'ok': true, 'title': 'Echo', 'text': selection};
  }

  @override
  List<Map<String, Object?>> agentLogs() {
    calls.add('logs');
    return [
      {
        'id': 'dev.example.echo',
        'action': 'echo',
        'stage': 'result',
        'code': 'completed'
      }
    ];
  }
}

void main() {
  uiTests();

  // No widget binding here on purpose: it replaces HttpClient with a stub, and
  // this suite is about the real loopback server.
  late _Host host;
  late PluginAgentBridge bridge;

  setUp(() async {
    host = _Host();
    bridge = PluginAgentBridge(host: host, token: 'test-token-value');
    await bridge.start();
  });
  tearDown(() => bridge.stop());

  Future<HttpClientResponse> send(Object? payload,
      {String? token, String method = 'POST'}) async {
    final client = HttpClient();
    try {
      final request =
          await client.openUrl(method, Uri.parse(bridge.endpointUrl!));
      if (token != null) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      final bytes = utf8.encode(jsonEncode(payload));
      request.headers.contentType = ContentType.json;
      request.headers.contentLength = bytes.length;
      request.add(bytes);
      final response = await request.close();
      // Drain so the client can be reused and the socket is released.
      await response.drain<void>();
      return response;
    } finally {
      client.close();
    }
  }

  Future<Map<String, dynamic>> rpc(String method,
      [Object? params, Object? id = 1]) async {
    final client = HttpClient();
    try {
      final request = await client.postUrl(Uri.parse(bridge.endpointUrl!));
      request.headers
          .set(HttpHeaders.authorizationHeader, 'Bearer test-token-value');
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

  test('binds to loopback and needs the session token', () async {
    expect(
        bridge.endpointUrl, matches(RegExp(r'^http://127\.0\.0\.1:\d+/mcp$')));
    expect(bridge.secret, 'test-token-value');
    expect(
        (await send({'jsonrpc': '2.0', 'id': 1, 'method': 'ping'})).statusCode,
        HttpStatus.unauthorized);
    expect(
        (await send({'jsonrpc': '2.0', 'id': 1, 'method': 'ping'},
                token: 'wrong-token-value'))
            .statusCode,
        HttpStatus.unauthorized);
    final ok = await send({'jsonrpc': '2.0', 'id': 1, 'method': 'ping'},
        token: 'test-token-value');
    expect(ok.statusCode, HttpStatus.ok);
  });

  test('initialize advertises tools and a protocol version', () async {
    final reply = await rpc('initialize', {
      'protocolVersion': '2025-06-18',
      'capabilities': {},
      'clientInfo': {'name': 'test', 'version': '1'},
    });
    final result = reply['result'] as Map<String, dynamic>;
    expect(result['protocolVersion'], isNotEmpty);
    expect((result['capabilities'] as Map)['tools'], isNotNull);
    expect((result['serverInfo'] as Map)['name'], 'modu-plugin-debug');
  });

  test('tools/list exposes only the developer-loop tools', () async {
    final reply = await rpc('tools/list');
    final tools = (reply['result'] as Map)['tools'] as List;
    final names = tools.map((tool) => (tool as Map)['name']).toSet();
    expect(
        names,
        containsAll(<String>{
          'modu_plugin_list',
          'modu_plugin_pack',
          'modu_plugin_install',
          'modu_plugin_uninstall',
          'modu_plugin_run',
          'modu_plugin_logs',
        }));
    for (final tool in tools) {
      final schema = (tool as Map)['inputSchema'] as Map;
      expect(schema['type'], 'object');
      expect(schema['additionalProperties'], isFalse);
    }
  });

  test('a tool call reaches the host and returns text content', () async {
    final reply = await rpc('tools/call', {
      'name': 'modu_plugin_run',
      'arguments': {
        'id': 'dev.example.echo',
        'action': 'echo',
        'selection': 'hello'
      }
    });
    final result = reply['result'] as Map;
    expect(result['isError'], isFalse);
    final content = (result['content'] as List).single as Map;
    expect(content['type'], 'text');
    expect(content['text'] as String, contains('hello'));
    expect(host.calls, contains('run:dev.example.echo:echo:hello:'));
  });

  test('a failing tool reports isError instead of breaking the protocol',
      () async {
    host.failure = const FormatException('bad package');
    final reply = await rpc('tools/call', {
      'name': 'modu_plugin_pack',
      'arguments': {'directory': '/tmp/plugin'}
    });
    final result = reply['result'] as Map;
    expect(result['isError'], isTrue);
    expect(reply.containsKey('error'), isFalse);
  });

  test('unknown methods and tools are protocol errors, not crashes', () async {
    final method = await rpc('resources/list');
    expect((method['error'] as Map)['code'], -32601);
    final tool = await rpc('tools/call', {'name': 'modu_shell'});
    expect((tool['error'] as Map)['code'], -32602);
    final missing =
        await rpc('tools/call', {'name': 'modu_plugin_run', 'arguments': {}});
    expect((missing['result'] as Map)['isError'], isTrue);
  });

  test('closing the developer session fails closed', () async {
    host.available = false;
    expect(
        (await send({'jsonrpc': '2.0', 'id': 1, 'method': 'ping'},
                token: 'test-token-value'))
            .statusCode,
        HttpStatus.serviceUnavailable);
  });

  test('rejects oversized bodies and non-POST methods', () async {
    final client = HttpClient();
    try {
      final request = await client.postUrl(Uri.parse(bridge.endpointUrl!));
      request.headers
          .set(HttpHeaders.authorizationHeader, 'Bearer test-token-value');
      final bytes = utf8.encode(jsonEncode({'pad': 'x' * (300 * 1024)}));
      request.headers.contentLength = bytes.length;
      request.add(bytes);
      final response = await request.close();
      await response.drain<void>();
      expect(response.statusCode, HttpStatus.requestEntityTooLarge);
    } finally {
      client.close();
    }
    expect(
        (await send({'jsonrpc': '2.0', 'id': 1, 'method': 'ping'},
                token: 'test-token-value', method: 'GET'))
            .statusCode,
        HttpStatus.methodNotAllowed);
  });
}

class _UiHost extends _Host implements PluginAgentUiHost {
  int acts = 0;

  @override
  Future<Map<String, Object?>> agentUi({int depth = 6}) async => {
        'nodes': 1,
        'tree': [
          {
            'id': 7,
            'label': '插件',
            'actions': ['tap']
          }
        ],
      };

  @override
  Future<Map<String, Object?>> agentUiAct(int nodeId, String action,
      {String? text}) async {
    acts++;
    return {'ok': true, 'node': nodeId, 'action': action};
  }

  @override
  Future<Map<String, Object?>> agentUiSettle() async =>
      {'ok': true, 'nodes': 1};

  @override
  Future<Map<String, Object?>> agentScreenshot({double pixelRatio = 1}) async =>
      {'mimeType': 'image/png', 'bytes': 3, 'base64': 'AAA='};
}

void uiTests() {
  late _UiHost host;
  late PluginAgentBridge bridge;

  setUp(() async {
    host = _UiHost();
    bridge = PluginAgentBridge(host: host, token: 'test-token-value');
    await bridge.start();
  });
  tearDown(() => bridge.stop());

  Future<Map<String, dynamic>> call(String name,
      [Map<String, Object?> arguments = const {}]) async {
    final client = HttpClient();
    try {
      final request = await client.postUrl(Uri.parse(bridge.endpointUrl!));
      request.headers
          .set(HttpHeaders.authorizationHeader, 'Bearer test-token-value');
      final bytes = utf8.encode(jsonEncode({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'tools/call',
        'params': {'name': name, 'arguments': arguments},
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

  test('lists the UI tools alongside the packaging ones', () async {
    final client = HttpClient();
    try {
      final request = await client.postUrl(Uri.parse(bridge.endpointUrl!));
      request.headers
          .set(HttpHeaders.authorizationHeader, 'Bearer test-token-value');
      final bytes = utf8.encode(
          jsonEncode({'jsonrpc': '2.0', 'id': 1, 'method': 'tools/list'}));
      request.headers.contentLength = bytes.length;
      request.add(bytes);
      final response = await request.close();
      final body = jsonDecode(await response.transform(utf8.decoder).join())
          as Map<String, dynamic>;
      final names = [
        for (final tool in (body['result'] as Map)['tools'] as List)
          (tool as Map)['name']
      ];
      expect(
          names,
          containsAll([
            'modu_ui_snapshot',
            'modu_ui_act',
            'modu_ui_settle',
            'modu_ui_screenshot'
          ]));
    } finally {
      client.close();
    }
  });

  test('a UI snapshot and an action reach the host', () async {
    final snapshot = await call('modu_ui_snapshot');
    expect((snapshot['result'] as Map)['isError'], isFalse);
    expect((snapshot['result'] as Map)['content'], isNotEmpty);

    final acted = await call('modu_ui_act', {'node': 7, 'action': 'tap'});
    expect((acted['result'] as Map)['isError'], isFalse);
    expect(host.acts, 1);
  });

  test('a screenshot comes back as base64 PNG', () async {
    final shot = await call('modu_ui_screenshot');
    final text = ((shot['result'] as Map)['content'] as List).first as Map;
    expect(text['text'], contains('AAA='));
  });

  test('a screenshot backs its density off instead of overflowing the client',
      () async {
    final tried = <double>[];
    final (bytes, ratio) = await captureScreenshotWithin(3, (value) async {
      tried.add(value);
      // Behave like a real frame: smaller density, smaller PNG.
      return List<int>.filled((value * 400000).round(), 7);
    });
    expect(ratio, lessThan(3));
    expect(bytes.length, lessThanOrEqualTo(1 << 20));
    expect(tried.first, 3, reason: 'it must try what was asked for first');
    expect(tried.length, greaterThan(1), reason: 'it must back off');
  });

  test('a screenshot that already fits is captured once at full density',
      () async {
    final tried = <double>[];
    final (bytes, ratio) = await captureScreenshotWithin(2, (value) async {
      tried.add(value);
      return List<int>.filled(100, 7);
    });
    expect(tried, [2.0]);
    expect(ratio, 2);
    expect(bytes, hasLength(100));
  });

  test('the bridge reports the grants so a plugin can check before acting',
      () async {
    // A plugin that asks for its grants first — as the shipped examples do —
    // failed with `permission` on its very first line when the bridge passed
    // an empty service set, which read as a broken package.
    final host = _Host();
    final bridge = PluginAgentBridge(host: host, token: 'test-token-value');
    await bridge.start();
    addTearDown(bridge.stop);
    final client = HttpClient();
    try {
      final request = await client.postUrl(Uri.parse(bridge.endpointUrl!));
      request.headers
          .set(HttpHeaders.authorizationHeader, 'Bearer test-token-value');
      final bytes = utf8.encode(jsonEncode({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'tools/call',
        'params': {
          'name': 'modu_plugin_run',
          'arguments': {'id': 'x', 'action': 'y'},
        },
      }));
      request.headers.contentLength = bytes.length;
      request.add(bytes);
      final response = await request.close();
      final body = jsonDecode(await response.transform(utf8.decoder).join())
          as Map<String, dynamic>;
      expect((body['result'] as Map)['isError'], isFalse);
    } finally {
      client.close();
    }
  });

  test('a script failure reports its code, detail and console to the author',
      () async {
    host.failure = const PluginScriptFailure('execution',
        detail: 'TypeError: bad input',
        console: [('log', 'loading'), ('error', 'boom')]);
    final failed = await call('modu_plugin_run', {'id': 'x', 'action': 'y'});
    final content = ((failed['result'] as Map)['content'] as List).first as Map;
    final text = content['text'] as String;
    expect(text, contains('execution'));
    expect(text, contains('TypeError: bad input'));
    expect(text, contains('[log] loading'));
    expect(text, contains('[error] boom'));
    expect((failed['result'] as Map)['isError'], isTrue);
  });

  test('the packaging tools keep working when the host cannot see a UI',
      () async {
    // A host that is not a PluginAgentUiHost must still answer the packaging
    // tools, and refuse a UI tool with a clear message rather than crashing.
    final packagingOnly =
        PluginAgentBridge(host: _Host(), token: 'test-token-value');
    await packagingOnly.start();
    addTearDown(packagingOnly.stop);
    final client = HttpClient();
    try {
      final request =
          await client.postUrl(Uri.parse(packagingOnly.endpointUrl!));
      request.headers
          .set(HttpHeaders.authorizationHeader, 'Bearer test-token-value');
      final bytes = utf8.encode(jsonEncode({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'tools/call',
        'params': {
          'name': 'modu_ui_snapshot',
          'arguments': <String, Object?>{}
        },
      }));
      request.headers.contentLength = bytes.length;
      request.add(bytes);
      final response = await request.close();
      final body = jsonDecode(await response.transform(utf8.decoder).join())
          as Map<String, dynamic>;
      expect((body['result'] as Map)['isError'], isTrue);
      expect(jsonEncode(body), contains('cannot see the running UI'));
    } finally {
      client.close();
    }
  });
}
