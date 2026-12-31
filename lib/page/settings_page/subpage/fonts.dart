import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/open_fonts.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'package:modu_reader/widgets/common/container/filled_container.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:modu_reader/providers/fonts.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';

class FontsSettingPage extends ConsumerWidget {
  const FontsSettingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fontList = ref.watch(fontsProvider);
    final downloads = ref.watch(fontDownloadsProvider);
    final available =
        ref.watch(fontMirrorAvailableProvider).asData?.value == true;
    final mirror = available && ref.watch(useFontMirrorProvider);
    final fonts = fontList.asData?.value ?? openFontDownloads;

    return Scaffold(
      appBar: AppBar(
        title: Text(L10n.of(context).downloadFonts),
        actions: [
          if (available)
            PopupMenuButton<bool>(
              tooltip: ModuStrings.text(
                  context, '开源字体下载源', 'Open font download source'),
              initialValue: mirror,
              onSelected: (value) =>
                  ref.read(useFontMirrorProvider.notifier).state = value,
              itemBuilder: (_) => [
                CheckedPopupMenuItem(
                    value: false,
                    checked: !mirror,
                    child: const Text('GitHub')),
                CheckedPopupMenuItem(
                    value: true, checked: mirror, child: const Text('Gitee')),
              ],
              child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(mirror ? 'Gitee' : 'GitHub'),
                    const Icon(Icons.arrow_drop_down),
                  ])),
            ),
        ],
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: ListView.builder(
              itemCount: fonts.length + (fontList.hasError ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == fonts.length) {
                  return Center(
                      child: TextButton.icon(
                    onPressed: () => ref.invalidate(fontsProvider),
                    icon: const Icon(Icons.refresh),
                    label: Text(ModuStrings.text(
                        context, '重新加载更多字体', 'Retry loading more fonts')),
                  ));
                }
                final font = fonts[index];
                final source = openFonts[font.id];
                return FilledContainer(
                  margin: const EdgeInsets.all(8.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // This upstream specimen contains missing CJK glyphs.
                      // Use the actual bundled face, not a system-font stand-in.
                      if (font.name.trim().toLowerCase() ==
                          'atkinson hyperlegible next')
                        const Padding(
                          padding: EdgeInsets.all(20),
                          child: Center(
                            child: Text(
                              'ABCDEFGHIJK abcdefghijk\n0123456789',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'AtkinsonPreview',
                                fontSize: 28,
                                height: 1.4,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ),
                        )
                      else if (font.preview.isNotEmpty)
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 480),
                            child: LayoutBuilder(
                                builder: (context, constraints) =>
                                    CachedNetworkImage(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface,
                                      imageUrl: '$fontBaseUrl${font.preview}',
                                      width: constraints.maxWidth,
                                      height: (constraints.maxWidth * 0.28)
                                          .clamp(96.0, 140.0),
                                      fit: BoxFit.contain,
                                      placeholder: (context, url) =>
                                          const Center(
                                        child: EinkStaticIndicator(
                                            child: CircularProgressIndicator()),
                                      ),
                                      errorWidget: (context, url, error) =>
                                          const Icon(Icons.error),
                                    )),
                          ),
                        ),
                      if (source == null) const Divider(),
                      Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              source == null
                                  ? font.name
                                  : ModuStrings.text(
                                      context, source.zh, source.en),
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(font.desc),
                            const SizedBox(height: 8),
                            Wrap(
                              alignment: WrapAlignment.end,
                              spacing: 8,
                              children: [
                                TextButton.icon(
                                  onPressed: () {
                                    launchUrlString(
                                      font.official,
                                      mode: LaunchMode.externalApplication,
                                    );
                                  },
                                  icon: const Icon(Icons.link),
                                  label: Text(
                                    L10n.of(context).fontOfficialWebsite,
                                    style: TextStyle(
                                      color: Theme.of(context).primaryColor,
                                      decoration: TextDecoration.underline,
                                    ),
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: () {
                                    launchUrlString(
                                      font.license.url,
                                      mode: LaunchMode.externalApplication,
                                    );
                                  },
                                  icon: const Icon(Icons.link),
                                  label: Text(
                                    font.license.name,
                                    style: TextStyle(
                                      color: Theme.of(context).primaryColor,
                                      decoration: TextDecoration.underline,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            _buildDownloadButton(
                                context, ref, font, downloads[font.id]),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDownloadButton(
    BuildContext context,
    WidgetRef ref,
    RemoteFontModel font,
    FontDownloadState? downloadState,
  ) {
    final fontDownloads = ref.read(fontDownloadsProvider.notifier);
    final isAllFilesDownloaded =
        font.files.every((file) => fontDownloads.isDownloaded(font.id, file));

    if (isAllFilesDownloaded) {
      return ElevatedButton.icon(
          onPressed: null,
          icon: const Icon(Icons.check),
          label: Text(L10n.of(context).fontDownloaded));
    }

    if (downloadState != null) {
      switch (downloadState.status) {
        case DownloadStatus.downloading:
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              EinkStaticIndicator(
                  child:
                      LinearProgressIndicator(value: downloadState.progress)),
              const SizedBox(height: 8),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text(
                      '${L10n.of(context).fontDownloading((downloadState.progress * 100).toStringAsFixed(1))}%'),
                  TextButton.icon(
                    onPressed: () => ref
                        .read(fontDownloadsProvider.notifier)
                        .pauseDownload(font.id),
                    icon: const Icon(Icons.pause),
                    label: Text(L10n.of(context).commonPause),
                  ),
                  TextButton.icon(
                    onPressed: () => ref
                        .read(fontDownloadsProvider.notifier)
                        .cancelDownload(font.id),
                    icon: const Icon(Icons.cancel),
                    label: Text(L10n.of(context).commonCancel),
                  ),
                ],
              ),
            ],
          );

        case DownloadStatus.paused:
          return Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text(
                  '${L10n.of(context).fontCancelled((downloadState.progress * 100).toStringAsFixed(1))}%'),
              TextButton.icon(
                onPressed: () => ref
                    .read(fontDownloadsProvider.notifier)
                    .resumeDownload(font),
                icon: const Icon(Icons.play_arrow),
                label: Text(L10n.of(context).commonResume),
              ),
              TextButton.icon(
                onPressed: () => ref
                    .read(fontDownloadsProvider.notifier)
                    .cancelDownload(font.id),
                icon: const Icon(Icons.cancel),
                label: Text(L10n.of(context).commonCancel),
              ),
            ],
          );

        case DownloadStatus.failed:
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  '${L10n.of(context).commonDownloadFailed}: ${downloadState.error}',
                  style: const TextStyle(color: Colors.red)),
              const SizedBox(height: 8),
              ElevatedButton.icon(
                onPressed: () => ref
                    .read(fontDownloadsProvider.notifier)
                    .startDownload(font),
                icon: const Icon(Icons.refresh),
                label: Text(L10n.of(context).commonRetry),
              ),
            ],
          );

        default:
          break;
      }
    }

    return ElevatedButton.icon(
      onPressed: () =>
          ref.read(fontDownloadsProvider.notifier).startDownload(font),
      icon: const Icon(Icons.download),
      label: Text(L10n.of(context).commonDownload),
    );
  }
}
