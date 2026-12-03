// Packs a plugin directory into a deterministic `.moduplugin` zip.
//
// Usage:
//   dart run scripts/dev/pack_plugin.dart docs/examples/plugins/prompt-pack
//   dart run scripts/dev/pack_plugin.dart <dir> [output-dir]
//
// The packing itself lives in [PluginPacker], because the in-app developer
// bridge packs the same directories for a coding agent and both must produce
// identical bytes.
import 'dart:io';

import 'package:modu_reader/service/plugins/plugin_packer.dart';
import 'package:path/path.dart' as p;

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.length > 2) {
    stderr.writeln(
        'Usage: dart run scripts/dev/pack_plugin.dart <plugin-dir> [output-dir]');
    exitCode = 64;
    return;
  }

  final source = Directory(args[0]);
  if (!await source.exists()) {
    stderr.writeln('Plugin directory not found: ${source.path}');
    exitCode = 66;
    return;
  }

  final PackedPlugin packed;
  try {
    packed = await PluginPacker.pack(source);
  } on PluginPackError catch (error) {
    stderr.writeln(error.message);
    exitCode = 65;
    return;
  }

  final outputDir = Directory(args.length == 2 ? args[1] : source.parent.path);
  await outputDir.create(recursive: true);
  final target = File(p.join(outputDir.path, packed.name));
  await target.writeAsBytes(packed.bytes, flush: true);
  stdout.writeln(target.path);
}
