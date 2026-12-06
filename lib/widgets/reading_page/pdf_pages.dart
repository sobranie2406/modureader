import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/models/pdf_page_numbering.dart';
import 'package:modu_reader/page/book_player/epub_player.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import 'pdf_page_dialogs.dart';

class PdfPages extends StatefulWidget {
  const PdfPages({super.key, required this.player, required this.onNavigate});
  final EpubPlayerState player;
  final VoidCallback onNavigate;

  @override
  State<PdfPages> createState() => _PdfPagesState();
}

class _PdfPagesState extends State<PdfPages> {
  final _scroll = ItemScrollController();
  Future<void> _thumbnailQueue = Future.value();

  EpubPlayerState get player => widget.player;
  int get _total => player.totalChapters;
  int get _current => _total > 0 ? player.currentChapter.clamp(1, _total) : 1;
  String t(String zh, String en) => ModuStrings.text(context, zh, en);

  Future<Uint8List?> _thumbnail(int page, bool Function() visible) {
    final result = _thumbnailQueue.then((_) async {
      if (!mounted || !visible() || !player.mounted) return null;
      try {
        final result = await player
            .renderPdfRegion({'page': page - 1, 'source': 'pdf-thumbnail'});
        final url = result['dataUrl'];
        if (!mounted || !visible() || url is! String) return null;
        return UriData.parse(url).contentAsBytes();
      } catch (_) {
        return null;
      }
    });
    _thumbnailQueue = result.then((_) {});
    return result;
  }

  void _go(int page) {
    widget.onNavigate();
    player.goToHref('pdf-page:${page - 1}');
  }

  Future<void> _jump() async {
    final page = await showPdfPageJump(context,
        numbering: player.pdfNumbering.value, page: _current, total: _total);
    if (mounted && page != null) _go(page);
  }

  Future<void> _edit() async {
    final saved = await showPdfNumberingEditor(context,
        saved: player.pdfPageBreaks,
        automatic:
            player.pdfAutomaticNumbering.value ?? const PdfPageNumbering(),
        page: _current,
        total: _total);
    if (!mounted || saved == null) return;
    try {
      await player.savePdfPageBreaks(saved.breaks);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(t('页码保存失败，请重试', 'Could not save page numbering')),
        ));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const columns = 3;
    return ListenableBuilder(
      listenable: Listenable.merge([
        player.readingProgress,
        player.pdfNumbering,
        player.pdfAutomaticNumbering,
      ]),
      builder: (context, _) {
        final numbering = player.pdfNumbering.value;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text(_total == 0
                    ? ''
                    : t('PDF 第 $_current / $_total 页',
                        'PDF page $_current / $_total'))),
            IconButton(
              icon: const Icon(Icons.my_location),
              tooltip: t('定位当前页', 'Locate current page'),
              onPressed: _total == 0
                  ? null
                  : () {
                      if (_scroll.isAttached) {
                        _scroll.jumpTo(index: (_current - 1) ~/ columns);
                      }
                    },
            ),
            IconButton(
              icon: const Icon(Icons.tag),
              tooltip: t('跳转页码', 'Go to page'),
              onPressed: _total == 0 ? null : _jump,
            ),
            IconButton(
              icon: const Icon(Icons.settings_outlined),
              tooltip: t('本书页码', 'Book page numbering'),
              onPressed: _total == 0 ? null : _edit,
            ),
          ]),
          if (player.pdfPageBreaks == null && numbering.breaks.isNotEmpty)
            Text(t('正文从 PDF 第 ${numbering.breaks.last.page} 页开始',
                'Main text starts on PDF page ${numbering.breaks.last.page}')),
          Expanded(
            child: ScrollablePositionedList.builder(
              key: ValueKey(_total),
              itemScrollController: _scroll,
              initialScrollIndex: (_current - 1) ~/ columns,
              itemCount: (_total + columns - 1) ~/ columns,
              itemBuilder: (context, row) =>
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (var column = 0; column < columns; column++)
                  Expanded(child: _tile(row * columns + column + 1, numbering)),
              ]),
            ),
          ),
        ]);
      },
    );
  }

  Widget _tile(int page, PdfPageNumbering numbering) {
    if (page > _total) return const SizedBox.shrink();
    final label = numbering.labelAt(page);
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(3),
      child: Semantics(
        selected: page == _current,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _go(page),
          child: Column(children: [
            AspectRatio(
              aspectRatio: 0.74,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: page == _current
                      ? colors.primaryContainer
                      : colors.surfaceContainerHigh,
                  border: page == _current
                      ? Border.all(color: colors.primary, width: 2)
                      : null,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: _PdfThumbnail(
                    key: ValueKey(page),
                    load: (visible) => _thumbnail(page, visible)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(t('第 $label 页', 'Page $label'),
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis),
            ),
          ]),
        ),
      ),
    );
  }
}

class _PdfThumbnail extends StatefulWidget {
  const _PdfThumbnail({super.key, required this.load});
  final Future<Uint8List?> Function(bool Function()) load;

  @override
  State<_PdfThumbnail> createState() => _PdfThumbnailState();
}

class _PdfThumbnailState extends State<_PdfThumbnail> {
  late final _data = widget.load(() => mounted);

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
        future: _data,
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          return bytes == null
              ? const Center(child: Icon(Icons.description_outlined, size: 18))
              : Padding(
                  padding: const EdgeInsets.all(3),
                  child: Image.memory(bytes,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stack) =>
                          const SizedBox.shrink()),
                );
        },
      );
}
