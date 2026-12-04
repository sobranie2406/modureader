import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:modu_reader/models/plugin_manifest.dart';
import 'package:modu_reader/service/plugins/plugin_developer_session.dart';
import 'package:modu_reader/service/plugins/plugin_host_api.dart';
import 'package:modu_reader/service/plugins/plugin_packer.dart';
import 'package:modu_reader/service/plugins/plugin_script_runtime.dart';
import 'package:modu_reader/service/plugins/plugin_ui_driver.dart';

/// Everything the agent bridge needs from the running application.
///
/// Deliberately an interface rather than a call into the widget tree: the
/// bridge must be testable without a running app, and the developer session is
/// the only object allowed to own plugin lifetime.
abstract class PluginAgentHost {
  /// False once the developer session closed; every call then fails closed.
  bool get agentAvailable;

  /// Temporary packages installed in this session, with their callable actions.
  List<Map<String, Object?>> agentPlugins();

  /// Packs a directory without installing anything.
  Future<Map<String, Object?>> agentPack(String directory);

  /// Installs a plugin directory or an already packed `.moduplugin` file.
  ///
  /// Installing the same version again replaces it in place, which is what a
  /// reload is; there is deliberately no separate flag.
  Future<Map<String, Object?>> agentInstall(String path);

  Future<Map<String, Object?>> agentUninstall(String id);

  Future<Map<String, Object?>> agentRun(
    String id,
    String actionId, {
    String selection = '',
    String context = '',
  });

  List<Map<String, Object?>> agentLogs();
}

/// The optional half of the host that can see and drive the running UI.
///
/// Kept separate from [PluginAgentHost] because `implements` inherits no
/// default bodies: a packaging-only host — a test stub, or a build with no
/// widget tree — would otherwise have to stub four UI methods it can never
/// honour. The bridge asks for this interface with `is`.
abstract class PluginAgentUiHost {
  /// The live screen as a semantics tree an agent can read and act on.
  ///
  /// No depth argument: the tree bounds itself (6 levels, 400 nodes) so every
  /// caller gets a payload a model can actually read.
  Future<Map<String, Object?>> agentUi();

  /// Drives one semantic action on an on-screen node.
  Future<Map<String, Object?>> agentUiAct(int nodeId, String action,
      {String? text});

  /// Waits for the UI to settle, then reports how much is on screen.
  Future<Map<String, Object?>> agentUiSettle();

  /// A PNG screenshot of the app surface, base64 encoded.
  Future<Map<String, Object?>> agentScreenshot({double pixelRatio = 1});
}

/// A loopback-only Model Context Protocol endpoint for plugin development.
///
/// Plugin authors otherwise repeat a manual loop for every change: pack, import
/// through the file picker, confirm the manifest, press the action, read the
/// log. A coding agent cannot reach any of that, so it can only guess. This
/// bridge exposes that same loop as MCP tools so an agent — ours or a third
/// party's — works against the real application instead of a mock.
///
/// It is deliberately narrow:
///
/// * it binds to the loopback address on an ephemeral port, and refuses any
///   request without the per-session token;
/// * it exists only while `插件 → 开发者调试` is open and dies with the session;
/// * it can only touch the temporary development session, never the official
///   plugin list, user settings or review proofs;
/// * it never grants a capability: one the user has not switched on still
///   fails as `denied`, so an agent cannot widen its own access.
class PluginAgentBridge {
  PluginAgentBridge({
    required this.host,
    String? token,
    this.maxBodyBytes = 256 * 1024,
    this.maxRequestsPerMinute = 240,
  }) : secret = token ?? _generateToken();

  final PluginAgentHost host;
  final int maxBodyBytes;
  final int maxRequestsPerMinute;

  /// Generated per session and shown on the developer page so a person can
  /// paste it into a client. Never logged and never written to preferences.
  final String secret;

  HttpServer? _server;
  StreamSubscription<HttpRequest>? _subscription;
  final _requestTimes = <DateTime>[];

  bool get isRunning => _server != null;
  int? get port => _server?.port;

  /// The endpoint to paste into an MCP client that speaks streamable HTTP.
  String? get endpointUrl {
    final bound = _server;
    return bound == null ? null : 'http://127.0.0.1:${bound.port}/mcp';
  }

  static String _generateToken() {
    final random = Random.secure();
    return base64Url
        .encode(List<int>.generate(24, (_) => random.nextInt(256)))
        .replaceAll('=', '');
  }

  Future<void> start() async {
    if (_server != null) return;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    _subscription = server.listen(_serve, onError: (Object _) {});
  }

  Future<void> stop() async {
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  static const protocolVersion = '2025-06-18';

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    try {
      response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      response.headers.set('X-Content-Type-Options', 'nosniff');
      if (!host.agentAvailable) {
        response.statusCode = HttpStatus.serviceUnavailable;
        return;
      }
      if (!_authorised(request)) {
        response.statusCode = HttpStatus.unauthorized;
        _json(response, {'error': 'unauthorised'});
        return;
      }
      // A streamable-HTTP client may probe the endpoint with GET; there is no
      // server-initiated stream, so the only supported method is POST.
      if (request.method != 'POST') {
        response.statusCode = HttpStatus.methodNotAllowed;
        response.headers.set(HttpHeaders.allowHeader, 'POST');
        return;
      }
      if (!_withinBudget()) {
        response.statusCode = HttpStatus.tooManyRequests;
        _json(response, {'error': 'rateLimited'});
        return;
      }
      final body = await _readBody(request);
      if (body == null) {
        response.statusCode = HttpStatus.requestEntityTooLarge;
        return;
      }
      Object? decoded;
      try {
        decoded = jsonDecode(body);
      } on FormatException {
        _json(response, _errorResponse(null, -32700, 'Parse error'));
        return;
      }
      if (decoded is! Map) {
        _json(response, _errorResponse(null, -32600, 'Invalid Request'));
        return;
      }
      final id = decoded['id'];
      final method = decoded['method'];
      if (method is! String) {
        _json(response, _errorResponse(id, -32600, 'Invalid Request'));
        return;
      }
      if (id == null && method.startsWith('notifications/')) {
        response.statusCode = HttpStatus.accepted;
        return;
      }
      final outcome = await _dispatch(method, decoded['params']);
      _json(
          response,
          outcome.failure == null
              ? {'jsonrpc': '2.0', 'id': id, 'result': outcome.value}
              : _errorResponse(
                  id, outcome.failure!, outcome.message ?? 'Failed'));
    } catch (_) {
      // A bridge fault must never take the application down with it.
      try {
        response.statusCode = HttpStatus.internalServerError;
      } catch (_) {}
    } finally {
      try {
        await response.close();
      } catch (_) {}
    }
  }

  bool _authorised(HttpRequest request) {
    final header = request.headers.value(HttpHeaders.authorizationHeader);
    final value = header != null && header.startsWith('Bearer ')
        ? header.substring(7).trim()
        : request.uri.queryParameters['token'];
    if (value == null || value.length != secret.length) return false;
    // Constant time: this token is the only thing between a browser tab and a
    // plugin install.
    var difference = 0;
    for (var i = 0; i < value.length; i++) {
      difference |= value.codeUnitAt(i) ^ secret.codeUnitAt(i);
    }
    return difference == 0;
  }

  bool _withinBudget() {
    final now = DateTime.now();
    _requestTimes.removeWhere(
        (time) => now.difference(time) > const Duration(minutes: 1));
    if (_requestTimes.length >= maxRequestsPerMinute) return false;
    _requestTimes.add(now);
    return true;
  }

  Future<String?> _readBody(HttpRequest request) async {
    if (request.contentLength > maxBodyBytes) return null;
    final bytes = <int>[];
    await for (final chunk in request) {
      bytes.addAll(chunk);
      if (bytes.length > maxBodyBytes) return null;
    }
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return null;
    }
  }

  static void _json(HttpResponse response, Object value) {
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(value));
  }

  static Map<String, Object?> _errorResponse(
          Object? id, int code, String message) =>
      <String, Object?>{
        'jsonrpc': '2.0',
        'id': id,
        'error': {'code': code, 'message': message},
      };

  Future<_Outcome> _dispatch(String method, Object? params) async {
    switch (method) {
      case 'initialize':
        return _Outcome({
          'protocolVersion': protocolVersion,
          'capabilities': {
            'tools': {'listChanged': false},
          },
          'serverInfo': {'name': 'modu-plugin-debug', 'version': '1'},
          'instructions': 'Local Modu plugin debugging. Packages installed '
              'through this endpoint are temporary and never reach the '
              'official plugin list.',
        });
      case 'ping':
        return const _Outcome({});
      case 'tools/list':
        return _Outcome({'tools': _toolDefinitions});
      case 'tools/call':
        if (params is! Map || params['name'] is! String) {
          return const _Outcome.failed(-32602, 'Invalid params');
        }
        final arguments = params['arguments'];
        return _callTool(
            params['name'] as String,
            arguments is Map
                ? {
                    for (final entry in arguments.entries)
                      entry.key.toString(): entry.value
                  }
                : const <String, Object?>{});
      default:
        return const _Outcome.failed(-32601, 'Method not found');
    }
  }

  Future<_Outcome> _callTool(
      String name, Map<String, Object?> arguments) async {
    try {
      switch (name) {
        case 'modu_plugin_list':
          return _Outcome.fine(host.agentPlugins());
        case 'modu_plugin_pack':
          return _Outcome.fine(
              await host.agentPack(_required(arguments, 'directory')));
        case 'modu_plugin_install':
          return _Outcome.fine(
              await host.agentInstall(_required(arguments, 'package')));
        case 'modu_plugin_uninstall':
          return _Outcome.fine(
              await host.agentUninstall(_required(arguments, 'id')));
        case 'modu_plugin_run':
          return _Outcome.fine(await host.agentRun(
            _required(arguments, 'id'),
            _required(arguments, 'action'),
            selection: _optional(arguments, 'selection'),
            context: _optional(arguments, 'context'),
          ));
        case 'modu_plugin_logs':
          return _Outcome.fine(host.agentLogs());
        case 'modu_ui_snapshot':
          return _Outcome.fine(await _uiHost().agentUi());
        case 'modu_ui_act':
          return _Outcome.fine(await _uiHost().agentUiAct(
            _requiredInt(arguments, 'node'),
            _required(arguments, 'action'),
            text: arguments['text'] is String
                ? arguments['text'] as String
                : null,
          ));
        case 'modu_ui_settle':
          return _Outcome.fine(await _uiHost().agentUiSettle());
        case 'modu_ui_screenshot':
          final ratio = arguments['pixelRatio'];
          return _Outcome.fine(await _uiHost().agentScreenshot(
              pixelRatio: ratio is num ? ratio.toDouble() : 1.0));
        default:
          return const _Outcome.failed(-32602, 'Unknown tool');
      }
    } on PluginPackError catch (error) {
      return _Outcome.problem(error.message);
    } on PluginScriptFailure catch (error) {
      // The code is what the UI shows; detail and console are what the author
      // needs. Without them a failing action is an unactionable 'execution'.
      final detail = error.detail;
      final lines = error.console;
      return _Outcome.problem([
        error.code,
        if (detail != null && detail.trim().isNotEmpty) detail,
        if (lines.isNotEmpty) ...[
          'console:',
          for (final line in lines) '  [${line.$1}] ${line.$2}',
        ],
      ].join('\n'));
    } on PluginInstallError catch (error) {
      return _Outcome.problem('${error.code.name}: ${error.message}');
    } catch (error) {
      return _Outcome.problem(error.toString());
    }
  }

  static String _required(Map<String, Object?> arguments, String key) {
    final value = arguments[key];
    if (value is! String || value.isEmpty || value.length > 4096) {
      throw PluginPackError('Argument "$key" must be a non-empty path or ID.');
    }
    return value;
  }

  /// The UI half of the host, or a clear refusal when this build has none.
  PluginAgentUiHost _uiHost() {
    // The two interfaces are unrelated, so no promotion is implied; the cast
    // is what states the runtime check above.
    final host = this.host;
    return host is PluginAgentUiHost
        ? host as PluginAgentUiHost
        : throw UnsupportedError('This host cannot see the running UI.');
  }

  static int _requiredInt(Map<String, Object?> arguments, String key) {
    final value = arguments[key];
    if (value is! int) {
      throw PluginPackError('Argument "$key" must be an integer.');
    }
    return value;
  }

  static String _optional(Map<String, Object?> arguments, String key) {
    final value = arguments[key];
    return value is String ? value : '';
  }

  static final List<Map<String, Object?>> _toolDefinitions = [
    _tool(
      'modu_plugin_list',
      'List the temporary plugins in the running Modu developer session, with '
          'every callable action and the capabilities the user granted.',
      const {},
    ),
    _tool(
      'modu_plugin_pack',
      'Pack a plugin directory into a .moduplugin in memory and report its '
          'digest, version, capabilities and file list. Nothing is installed.',
      const {
        'directory': {
          'type': 'string',
          'description': 'Absolute path to the plugin source directory.'
        }
      },
      required: const ['directory'],
    ),
    _tool(
      'modu_plugin_install',
      'Install a plugin into the temporary developer session, replacing the '
          'same ID and version in place. Pass the source directory or an '
          'already packed .moduplugin file. The user opened developer '
          'debugging, so no signed catalog is involved, but runtime '
          'permissions stay exactly as the user left them.',
      const {
        'package': {
          'type': 'string',
          'description':
              'Absolute path to the plugin directory or .moduplugin file.'
        },
      },
      required: const ['package'],
    ),
    _tool(
      'modu_plugin_uninstall',
      'Remove a temporary plugin from the developer session.',
      const {
        'id': {'type': 'string', 'description': 'Plugin ID.'}
      },
      required: const ['id'],
    ),
    _tool(
      'modu_plugin_run',
      'Run one script action of an installed temporary plugin and return its '
          'title and text, or the fixed failure code the UI would show.',
      const {
        'id': {'type': 'string', 'description': 'Plugin ID.'},
        'action': {'type': 'string', 'description': 'Action ID.'},
        'selection': {
          'type': 'string',
          'description': 'Selected text passed as input.selection.'
        },
        'context': {
          'type': 'string',
          'description': 'Surrounding text passed as input.context.'
        },
      },
      required: const ['id', 'action'],
    ),
    _tool(
      'modu_plugin_logs',
      'Read the developer page diagnostics: plugin, action, stage, fixed error '
          'code and elapsed milliseconds.',
      const {},
    ),
    _tool(
      'modu_ui_snapshot',
      'Read the live screen as a semantics tree: every node that has text or '
          'accepts an action, with a stable id, its screen rectangle, its label '
          'and the actions it takes. Use this instead of guessing coordinates; '
          'node ids stay valid until the next rebuild.',
      const {},
    ),
    _tool(
      'modu_ui_act',
      'Perform an action on an on-screen node from modu_ui_snapshot. Only the '
          'actions the node advertised are accepted, so an unsupported gesture '
          'fails instead of silently doing nothing. setText requires text.',
      const {
        'node': {
          'type': 'integer',
          'description': 'Node id from the snapshot.'
        },
        'action': {
          'type': 'string',
          'description': 'tap, longPress, scrollUp, scrollDown, scrollLeft, '
              'scrollRight, increase, decrease or setText.'
        },
        'text': {
          'type': 'string',
          'description': 'Text to enter when action is setText.'
        },
      },
      required: const ['node', 'action'],
    ),
    _tool(
      'modu_ui_settle',
      'Wait for pending frames and animations, then report how many nodes are '
          'on screen. Call after an action that starts navigation or a load.',
      const {},
    ),
    _tool(
      'modu_ui_screenshot',
      'Capture the whole app surface as base64 PNG. Confirmation only: prefer '
          'modu_ui_snapshot for driving, because pixel positions drift with DPI '
          'and scroll offset while node ids do not.',
      const {
        'pixelRatio': {
          'type': 'number',
          'description': 'Density, 0.5 to 3. Defaults to 1.'
        }
      },
    ),
  ];

  static Map<String, Object?> _tool(
    String name,
    String description,
    Map<String, Object?> properties, {
    List<String> required = const [],
  }) =>
      <String, Object?>{
        'name': name,
        'description': description,
        'inputSchema': {
          'type': 'object',
          'properties': properties,
          'required': required,
          'additionalProperties': false,
        },
      };
}

class _Outcome {
  const _Outcome(this.value)
      : failure = null,
        message = null;

  /// A tool-level failure: the call ran, and the answer is "this did not work".
  factory _Outcome.problem(String problem) => _Outcome(<String, Object?>{
        'content': [
          {'type': 'text', 'text': problem}
        ],
        'isError': true,
      });

  /// A successful tool call, with its data rendered for the model.
  factory _Outcome.fine(Object? data) => _Outcome(<String, Object?>{
        'content': [
          {
            'type': 'text',
            'text': const JsonEncoder.withIndent('  ').convert(data),
          }
        ],
        'isError': false,
      });

  /// A protocol-level failure, for an unknown method or a malformed request.
  const _Outcome.failed(int code, this.message)
      : value = null,
        failure = code;

  final Object? value;
  final int? failure;
  final String? message;
}

/// Captures a frame, backing the density off until the PNG fits [limit].
///
/// A full window at 3x can run to several megabytes — more than a model can
/// absorb and more than a client budget allows. Truncating would hand back a
/// half-decoded image, so the density drops instead. Split out from the host
/// so the retry policy is testable without a running application.
Future<(List<int>, double)> captureScreenshotWithin(
  double requested,
  Future<List<int>> Function(double ratio) capture, {
  int limit = 1 << 20,
}) async {
  var ratio = requested.clamp(0.5, 3.0);
  var bytes = await capture(ratio);
  while (bytes.length > limit && ratio > 0.5) {
    ratio = (ratio / 2).clamp(0.5, 3.0);
    bytes = await capture(ratio);
  }
  return (bytes, ratio);
}

/// Adapts [PluginDeveloperSession] to the narrow surface the bridge needs.
class DeveloperSessionAgentHost implements PluginAgentHost, PluginAgentUiHost {
  DeveloperSessionAgentHost(this.session);

  final PluginDeveloperSession session;

  @override
  Future<Map<String, Object?>> agentUi() async {
    final nodes = await PluginUiDriver(awaitFrames: true).read();
    return {
      'nodes': nodes.length,
      'capturedAt': DateTime.now().toUtc().toIso8601String(),
      'tree': [for (final node in nodes) node.toJson()],
    };
  }

  @override
  Future<Map<String, Object?>> agentUiAct(int nodeId, String action,
      {String? text}) async {
    await PluginUiDriver(awaitFrames: true).perform(nodeId, action, text: text);
    return {'ok': true, 'node': nodeId, 'action': action};
  }

  @override
  Future<Map<String, Object?>> agentUiSettle() async {
    // Reading the tree already waits for the frames a change scheduled, so a
    // settle is a read whose result the caller discards.
    final nodes = await PluginUiDriver(awaitFrames: true).read();
    return {'ok': true, 'nodes': nodes.length};
  }

  @override
  Future<Map<String, Object?>> agentScreenshot({double pixelRatio = 1}) async {
    final (bytes, ratio) = await captureScreenshotWithin(
        pixelRatio, (ratio) =>
            PluginUiCapture().png(pixelRatio: ratio, awaitFrames: true));
    return {
      'mimeType': 'image/png',
      'pixelRatio': ratio,
      'bytes': bytes.length,
      'base64': base64Encode(bytes),
    };
  }

  @override
  bool get agentAvailable => session.enabled && session.host != null;

  PluginScriptRuntime _runtime() =>
      session.runtime ?? (throw const PluginScriptFailure('unavailable'));

  @override
  List<Map<String, Object?>> agentPlugins() {
    final host = session.host;
    if (host == null) return const [];
    return [
      for (final record in host.plugins)
        if (host.manifestFor(record.id) case final manifest?)
          {
            'id': record.id,
            'version': record.version,
            'status': record.status.name,
            'capabilities': manifest.capabilities.toList()..sort(),
            'granted': host.grantedPermissions(record.id).toList()..sort(),
            'actions': [
              for (final contribution in manifest.contributions)
                if (contribution
                    case final ScriptActionContribution scriptAction)
                  {
                    'id': scriptAction.id,
                    'name': scriptAction.name.resolve('en'),
                    'surface': scriptAction.surface.name,
                  }
                else if (contribution
                    case final BookActionContribution bookAction)
                  {
                    'id': bookAction.id,
                    'name': bookAction.name.resolve('en'),
                    'surface': 'bookAction',
                  },
            ],
          }
    ];
  }

  @override
  Future<Map<String, Object?>> agentPack(String directory) async {
    final packed = await PluginPacker.pack(Directory(directory));
    return _describe(packed);
  }

  Map<String, Object?> _describe(PackedPlugin packed) => {
        'ok': true,
        'id': packed.manifest.id,
        'version': packed.manifest.version,
        'name': packed.name,
        'sha256': packed.sha256,
        'bytes': packed.bytes.length,
        'capabilities': packed.manifest.capabilities.toList()..sort(),
        'files': packed.files.keys.toList()..sort(),
      };

  @override
  Future<Map<String, Object?>> agentInstall(String path) async {
    final type = FileSystemEntity.typeSync(path);
    final FileSystemEntity source = switch (type) {
      // The session packs a directory itself, so the bytes it previews are the
      // bytes it installs.
      FileSystemEntityType.directory => Directory(path),
      // A caller may also point at a package built with pack_plugin.dart.
      FileSystemEntityType.file => File(path),
      _ => throw PluginPackError('Path not found: $path'),
    };
    final result = await session.installFrom(source);
    return {
      'ok': true,
      'id': result.record.id,
      'version': result.record.version,
      'warnings': result.warnings,
    };
  }

  @override
  Future<Map<String, Object?>> agentUninstall(String id) async {
    await session.uninstall(id);
    return {'ok': true, 'id': id};
  }

  @override
  Future<Map<String, Object?>> agentRun(
    String id,
    String actionId, {
    String selection = '',
    String context = '',
  }) async {
    final manifest = session.host?.manifestFor(id);
    if (manifest == null) throw const PluginScriptFailure('unavailable');
    final action = manifest.contributions
        .whereType<ScriptActionContribution>()
        .where((action) => action.id == actionId)
        .firstOrNull;
    if (action == null) throw const PluginScriptFailure('unavailable');
    // The bridge has no widget tree, so it supplies the Dart-side host API and
    // nothing else. Library, note, search, model and storage calls therefore
    // work; anything that needs a live reader or a sheet — chapter text, the
    // private-library picker, dialogs, clipboard and sharing — still fails as
    // `permission`, exactly as an ungranted capability would.
    final console = <(String, String)>[];
    final result = await _runtime().run(
      pluginId: id,
      action: action,
      input: {'selection': selection, 'context': context},
      hostApi: PluginHostApi(
        pluginId: id,
        services: PluginHostServices(
          // Reading the grants needs no widget tree, and without it a plugin
          // that checks before acting — as the shipped examples do — fails on
          // its first line with `permission`, which reads as a broken package
          // rather than a missing service.
          grantedPermissions: (pluginId) async =>
              session.host?.grantedPermissions(pluginId) ?? const <String>{},
        ),
        storageRoot: session.host?.paths.dataDir(id),
      ),
      onConsole: console.addAll,
    );
    return {
      'ok': true,
      'title': result['title'],
      'text': result['text'],
      // A successful run still reports what the script logged: that output is
      // how an author checks a value without forcing a failure first.
      if (console.isNotEmpty)
        'console': [
          for (final line in console) {'level': line.$1, 'text': line.$2}
        ],
    };
  }

  @override
  List<Map<String, Object?>> agentLogs() => [
        for (final log in session.logs)
          {
            'time': log.time.toIso8601String(),
            'id': log.id,
            'action': log.action,
            'stage': log.stage,
            'code': log.code,
            'elapsedMs': log.elapsedMs,
          }
      ];
}
