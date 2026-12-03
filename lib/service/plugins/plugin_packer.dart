import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:modu_reader/models/plugin_manifest.dart';
import 'package:path/path.dart' as p;

/// A plugin directory packed into the bytes the installer expects.
class PackedPlugin {
  const PackedPlugin({
    required this.name,
    required this.bytes,
    required this.manifest,
    required this.files,
    required this.sha256,
  });

  /// Suggested file name, `<directory>-<version>.moduplugin`.
  final String name;
  final Uint8List bytes;
  final PluginManifest manifest;

  /// Reviewed entry name to digest, using forward slashes.
  final Map<String, String> files;

  /// Digest of [bytes], the value the install call must be given.
  final String sha256;
}

/// The one implementation of "directory to .moduplugin".
///
/// The developer CLI and the on-device agent bridge both pack packages, and
/// they must agree byte for byte: a bridge that packed differently would make
/// every agent install look like a changed package to the trust layer.
///
/// Entries are sorted, timestamps are fixed, and nothing is written to disk.
class PluginPacker {
  const PluginPacker._();

  static Future<PackedPlugin> pack(Directory source) async {
    if (!await source.exists()) {
      throw const PluginPackError('Plugin directory not found.');
    }
    final manifestFile = File(p.join(source.path, 'manifest.json'));
    if (!await manifestFile.exists()) {
      throw const PluginPackError(
          'manifest.json is required at the plugin root.');
    }
    if (await manifestFile.length() > PluginLimits.maxManifestBytes) {
      throw const PluginPackError('manifest.json exceeds its size limit.');
    }
    final manifest = PluginManifest.parse(await manifestFile.readAsString());

    final files = <File>[];
    await for (final entity
        in source.list(recursive: true, followLinks: false)) {
      if (entity is Link) {
        throw const PluginPackError(
            'The plugin directory contains a symbolic link.');
      }
      if (entity is! File) continue;
      final relative =
          p.relative(entity.path, from: source.path).replaceAll('\\', '/');
      if (relative.startsWith('..')) {
        throw PluginPackError(
            'Refusing to pack a file outside the plugin directory: $relative');
      }
      if (p.basename(entity.path) == 'manifest.json.orig') continue;
      files.add(entity);
    }
    files.sort((a, b) => a.path.compareTo(b.path));
    if (files.length > PluginLimits.maxEntries) {
      throw PluginPackError(
          'The plugin directory has more than ${PluginLimits.maxEntries} files.');
    }

    final archive = Archive();
    final modified = DateTime.utc(1980, 1, 1);
    final digests = <String, String>{};
    var total = 0;
    for (final file in files) {
      final relative =
          p.relative(file.path, from: source.path).replaceAll('\\', '/');
      final bytes = await file.readAsBytes();
      if (bytes.length > PluginLimits.maxFileBytes) {
        throw PluginPackError('$relative exceeds the per-file size limit.');
      }
      total += bytes.length;
      if (total > PluginLimits.maxExtractedBytes) {
        throw const PluginPackError(
            'The plugin directory exceeds the size limit.');
      }
      digests[relative] = sha256.convert(bytes).toString();
      archive.addFile(
          ArchiveFile(relative, bytes.length, Uint8List.fromList(bytes))
            ..lastModTime = modified.millisecondsSinceEpoch ~/ 1000);
    }

    final encoded = ZipEncoder().encode(archive, modified: modified);
    if (encoded == null) {
      throw const PluginPackError('Failed to encode the package.');
    }
    final bytes = Uint8List.fromList(encoded);
    if (bytes.length > PluginLimits.maxPackageBytes) {
      throw const PluginPackError('The packed package exceeds the size limit.');
    }
    return PackedPlugin(
      name: '${p.basename(source.path)}-${manifest.version}.moduplugin',
      bytes: bytes,
      manifest: manifest,
      files: Map.unmodifiable(digests),
      sha256: sha256.convert(bytes).toString(),
    );
  }
}

/// A packing failure with a message meant for a developer, not a user.
class PluginPackError implements Exception {
  const PluginPackError(this.message);
  final String message;
  @override
  String toString() => message;
}
