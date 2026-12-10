import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/plugin_manifest.dart';
import 'package:modu_reader/service/plugins/handlers/script_action_handler.dart';
import 'package:modu_reader/service/plugins/plugin_host.dart';
import 'package:modu_reader/service/plugins/plugin_host_api.dart';
import 'package:modu_reader/service/plugins/plugin_http_client.dart';
import 'package:modu_reader/service/plugins/plugin_reader_marks.dart';
import 'package:modu_reader/service/plugins/plugin_script_runtime.dart';
import 'package:modu_reader/service/private_library.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'package:path/path.dart' as p;

/// Whether the action's own toggle is on, counting the manifest default.
///
/// [PluginHost.configFor] returns only values the user actually changed, so a
/// toggle left at its default is absent from the map. Comparing the map alone
/// treated a default-true switch as off, which silently disabled the automatic
/// run on every chapter change.
bool _toggleOn(
    PluginHost host, String pluginId, ScriptActionContribution action) {
  final key = action.enabledSetting;
  if (key == null) return false;
  final config = host.configFor(pluginId);
  if (config.containsKey(key)) return config[key] == true;
  final manifest = host.manifestFor(pluginId);
  for (final spec in manifest?.settings ?? const <PluginSettingSpec>[]) {
    if (spec.key == key) return spec.defaultValue == true;
  }
  return false;
}

Future<void> runReaderOpenPlugins({
  required Book book,
  required bool Function() isCurrent,
  required Future<PluginReadingPosition> Function() readingPosition,
  required PluginReadingPositionApplier applyReadingPosition,
  PluginChapterSegmentsFetcher? segments,
  Future<List<PluginTocEntry>> Function()? toc,
  Future<int?> Function()? locateCharacter,
  void Function(PluginMarkTable table)? publishMarks,
  String Function()? currentChapterHref,
  PluginCancelToken? cancel,
  PluginScriptRuntime Function(String) resolveRuntime = PluginHost.runtimeFor,

  /// Which surface to run. `readerOpen` fires once per book; `reader` with an
  /// enabledSetting fires again on every chapter change, which is what an
  /// automatic mark table needs.
  PluginScriptSurface surface = PluginScriptSurface.readerOpen,
}) async {
  final registry = PluginScriptActionRegistry.instance;
  final format = p.extension(book.filePath).replaceFirst('.', '').toLowerCase();
  final privacy = PrivateLibrary.instance;
  for (final item in registry.forSurface(surface)) {
    final action = item.action;
    if (!action.supportsFormat(format)) continue;
    final id = item.pluginId;
    final runtime = resolveRuntime(id);
    final host = runtime.host;
    bool current() =>
        isCurrent() &&
        cancel?.isCancelled != true &&
        !book.isDeleted &&
        !privacy.corrupt &&
        !privacy.isPrivate(book) &&
        host.isScriptRunnable(id) &&
        identical(registry.byId(item.id), item) &&
        _toggleOn(host, id, action);
    if (!current()) continue;
    final api = PluginHostApi(
        pluginId: id,
        storageRoot: host.paths.dataDir(id),
        automaticReader: surface == PluginScriptSurface.reader,
        services: PluginHostServices(
            grantedPermissions: (id) async => host.grantedPermissions(id),
            reader: PluginReaderSnapshot(
                book: book,
                chapter: '',
                isCurrent: current,
                readingPosition: readingPosition,
                applyReadingPosition: applyReadingPosition,
                segments: segments,
                toc: toc,
                locateCharacter: locateCharacter,
                publishMarks: publishMarks,
                currentChapterHref: currentChapterHref)));
    try {
      await runtime.run(
          pluginId: id,
          action: action,
          hostApi: api,
          isContextValid: current,
          cancel: cancel);
    } on PluginScriptFailure {
      // The runtime logs the stage and error code. Opening the book continues.
    } catch (error) {
      AnxLog.warning('Reader-open plugin failed: ${error.runtimeType}');
    }
  }
}
