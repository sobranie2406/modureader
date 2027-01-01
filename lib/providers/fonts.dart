import 'dart:convert';
import 'dart:io';

import 'package:modu_reader/providers/font_list.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:modu_reader/service/installed_fonts.dart';
import 'package:modu_reader/service/open_fonts.dart';
import 'package:modu_reader/utils/font_parser.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:http/http.dart' as http;
import 'package:modu_reader/service/network/http_log.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show FutureProvider, StateProvider;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'fonts.g.dart';
part 'fonts.freezed.dart';

const String fontBaseUrl = 'https://fonts.anxcye.com/';
const String fontManifestUrl = '${fontBaseUrl}fonts-manifest.json';

@freezed
abstract class LicenseModel with _$LicenseModel {
  const factory LicenseModel({
    required String name,
    required String url,
  }) = _LicenseModel;

  factory LicenseModel.fromJson(Map<String, dynamic> json) =>
      _$LicenseModelFromJson(json);
}

@freezed
abstract class RemoteFontModel with _$RemoteFontModel {
  const factory RemoteFontModel({
    required String id,
    required String name,
    required List<String> files,
    required int size,
    required String preview,
    required String desc,
    required String official,
    required LicenseModel license,
  }) = _RemoteFontModel;

  factory RemoteFontModel.fromJson(Map<String, dynamic> json) =>
      _$RemoteFontModelFromJson(json);
}

enum DownloadStatus {
  none,
  downloading,
  paused,
  completed,
  failed,
}

@freezed
abstract class FontDownloadState with _$FontDownloadState {
  const factory FontDownloadState({
    required String fontId,
    required String filePath,
    required DownloadStatus status,
    @Default(0.0) double progress,
    String? error,
    CancelToken? cancelToken,
  }) = _FontDownloadState;
}

const _raw = 'https://raw.githubusercontent.com/';
const _mirror =
    'https://gitee.com/sobranie2406/modu-models/releases/download/fonts-v1';

// Never take file paths or digests from the mirror. Only offer it when it
// advertises the same pinned files as the bundled catalog.
final fontMirrorAvailableProvider =
    FutureProvider.autoDispose<bool>((ref) async {
  final client = loggedHttpClient('fonts_mirror');
  ref.onDispose(client.close);
  try {
    final response = await client
        .get(Uri.parse('$_mirror/manifest.json'))
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) return false;
    final files = jsonDecode(utf8.decode(response.bodyBytes)) as List;
    return openFonts.entries.every((entry) => files.any((file) =>
        file is Map &&
        file['file'] == entry.key &&
        file['size'] == entry.value.size &&
        file['sha256'] == entry.value.sha256));
  } catch (_) {
    return false;
  }
});

final useFontMirrorProvider = StateProvider<bool>((ref) => false);

final openFontDownloads = [
  for (final entry in openFonts.entries)
    RemoteFontModel(
      id: entry.key,
      name: entry.value.en,
      files: [entry.key],
      size: entry.value.size,
      preview: '',
      desc: '${(entry.value.size / 1048576).toStringAsFixed(1)} MiB',
      official: entry.value.official,
      license:
          LicenseModel(name: 'SIL OFL 1.1', url: '$_raw${entry.value.license}'),
    ),
];

bool _canDownloadExternalFile(String path) {
  final name = path.split('/').last;
  return isLocalFontFilename(name) &&
      name.toLowerCase() != bundledFontFilename.toLowerCase() &&
      !openFonts.keys.any((key) => key.toLowerCase() == name.toLowerCase());
}

@Riverpod(keepAlive: true)
class Fonts extends _$Fonts {
  @override
  Future<List<RemoteFontModel>> build() async {
    final response = await http
        .get(Uri.parse(fontManifestUrl))
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw const FormatException('Font manifest unavailable');
    }
    final jsonList = jsonDecode(utf8.decode(response.bodyBytes)) as List;
    return [
      ...openFontDownloads,
      for (final font in jsonList.map((item) => RemoteFontModel.fromJson(item)))
        if (!openFonts.containsKey(font.id) &&
            font.files.isNotEmpty &&
            font.files.every(_canDownloadExternalFile))
          font,
    ];
  }
}

@Riverpod(keepAlive: true)
class FontDownloads extends _$FontDownloads {
  final dio = loggedDio(
      'fonts',
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 30),
      ));

  @override
  Map<String, FontDownloadState> build() {
    ref.onDispose(() => dio.close(force: true));
    return {};
  }

  Future<void> startDownload(RemoteFontModel font) async {
    final fontId = font.id;
    if (state[fontId]?.status == DownloadStatus.downloading) return;
    final fontDir = getFontDir();
    final source = openFonts[fontId];
    final mirror = source != null &&
        ref.read(useFontMirrorProvider) &&
        ref.read(fontMirrorAvailableProvider).asData?.value == true;
    for (final filePath in font.files) {
      final fileName = filePath.split('/').last;
      if (source == null
          ? !_canDownloadExternalFile(filePath)
          : filePath != fontId) {
        throw const FormatException('Invalid font filename');
      }
      if (isDownloaded(fontId, filePath)) continue;
      final finalFile = File('${fontDir.path}/$fileName');
      final knownFileSize = font.size;
      Directory? staging;
      final cancelToken = CancelToken();

      state = {
        ...state,
        fontId: FontDownloadState(
          fontId: fontId,
          filePath: filePath,
          status: DownloadStatus.downloading,
          progress: 0.0,
          cancelToken: cancelToken,
        )
      };

      try {
        await fontDir.create(recursive: true);
        staging = await fontDir.createTemp('.font-download-');
        final tempFile = File('${staging.path}/font.part');
        await dio.download(
          source == null
              ? '$fontBaseUrl$filePath'
              : mirror
                  ? '$_mirror/$fontId'
                  : '$_raw${source.path}',
          tempFile.path,
          cancelToken: cancelToken,
          options: Options(
            headers: {
              HttpHeaders.acceptEncodingHeader: 'identity',
            },
          ),
          lengthHeader: 'Content-Length',
          onReceiveProgress: (received, total) {
            if (total == -1) {
              total = knownFileSize;
            }

            if (total > 0 && !cancelToken.isCancelled) {
              final progress = (received / total).clamp(0.0, 1.0);
              state = {
                ...state,
                fontId: state[fontId]!.copyWith(progress: progress)
              };
            }
          },
        );

        if (source != null &&
            (await tempFile.length() != source.size ||
                (await sha256.bind(tempFile.openRead()).first).toString() !=
                    source.sha256)) {
          throw const FormatException('Font checksum mismatch');
        }
        getFontNameFromFile(tempFile, requireNameTable: true);
        if (cancelToken.isCancelled) return;
        await tempFile.rename(finalFile.path);
        ref.invalidate(fontListProvider);
        state = {
          ...state,
          fontId: state[fontId]!.copyWith(
            status: DownloadStatus.completed,
            progress: 1.0,
          )
        };
      } catch (e) {
        if (cancelToken.isCancelled) return;
        state = {
          ...state,
          fontId: state[fontId]!.copyWith(
            status: DownloadStatus.failed,
            error: e.toString(),
          )
        };
        return;
      } finally {
        if (staging != null && await staging.exists()) {
          await staging.delete(recursive: true);
        }
      }
    }
  }

  void pauseDownload(String fontId) {
    final download = state[fontId];
    if (download != null && download.status == DownloadStatus.downloading) {
      download.cancelToken?.cancel('Download paused');
      state = {
        ...state,
        fontId: download.copyWith(status: DownloadStatus.paused)
      };
    }
  }

  void resumeDownload(RemoteFontModel font) {
    final fontId = font.id;
    final download = state[fontId];
    if (download != null && download.status == DownloadStatus.paused) {
      startDownload(font);
    }
  }

  void cancelDownload(String fontId) {
    final download = state[fontId];
    if (download != null &&
        (download.status == DownloadStatus.downloading ||
            download.status == DownloadStatus.paused)) {
      download.cancelToken?.cancel('Download canceled');
      state = {
        ...state,
        fontId: download.copyWith(status: DownloadStatus.none, progress: 0.0)
      };
    }
  }

  bool isDownloaded(String fontId, String filePath) {
    final fontDir = getFontDir();
    final fileName = filePath.split('/').last;
    final finalFilePath = '${fontDir.path}${Platform.pathSeparator}$fileName';
    return File(finalFilePath).existsSync();
  }
}
