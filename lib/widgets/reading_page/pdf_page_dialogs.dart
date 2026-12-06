import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/models/pdf_page_numbering.dart';

import 'reader_menu_appearance.dart';

Future<int?> showPdfPageJump(BuildContext context,
    {required PdfPageNumbering numbering,
    required int page,
    required int total}) {
  var physical = !numbering.hasLabels;
  var input = numbering.labelAt(page);
  List<int>? matches;
  return showReaderDialog<int>(
    context: context,
    builder: (context) => StatefulBuilder(builder: (context, refresh) {
      String t(String zh, String en) => ModuStrings.text(context, zh, en);
      void submit() {
        final pages = (physical ? const PdfPageNumbering() : numbering)
            .findPages(input, total);
        if (pages.length == 1) {
          Navigator.pop(context, pages.single);
        } else {
          FocusScope.of(context).unfocus();
          refresh(() => matches = pages);
        }
      }

      return AlertDialog(
        title: Text(t('跳转页码', 'Go to page')),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if (numbering.hasLabels)
            DropdownButtonFormField<bool>(
              initialValue: physical,
              items: [
                DropdownMenuItem(
                    value: false, child: Text(t('书内页码', 'Book page label'))),
                DropdownMenuItem(
                    value: true,
                    child: Text(t('PDF 实际页', 'Physical PDF page'))),
              ],
              onChanged: (value) => refresh(() {
                physical = value!;
                input = physical ? '$page' : numbering.labelAt(page);
                matches = null;
              }),
            ),
          TextFormField(
            key: ValueKey(physical),
            initialValue: input,
            autofocus: true,
            keyboardType: physical ? TextInputType.number : TextInputType.text,
            textInputAction: TextInputAction.go,
            onChanged: (value) => refresh(() {
              input = value;
              matches = null;
            }),
            onFieldSubmitted: (_) => submit(),
            decoration: InputDecoration(
              labelText: physical
                  ? t('PDF 实际页', 'Physical PDF page')
                  : t('页码', 'Page label'),
              helperText: physical ? '1–$total' : null,
              errorText: matches?.isEmpty == true
                  ? t('找不到此页码', 'Page label not found')
                  : null,
            ),
          ),
          if ((matches?.length ?? 0) > 1) ...[
            const SizedBox(height: 12),
            Text(t('有多页使用此页码，请选择', 'Choose a page with this label')),
            SizedBox(
              height: 150,
              width: 260,
              child: ListView.builder(
                itemCount: matches!.length,
                itemBuilder: (context, index) {
                  final target = matches![index];
                  return ListTile(
                    title: Text(t('PDF 第 $target 页', 'PDF page $target')),
                    onTap: () => Navigator.pop(context, target),
                  );
                },
              ),
            ),
          ],
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(t('取消', 'Cancel'))),
          FilledButton(onPressed: submit, child: Text(t('跳转', 'Go'))),
        ],
      );
    }),
  );
}

enum _NumberingMode { automatic, physical, manual }

/// A non-null record distinguishes the automatic choice from a cancelled dialog.
Future<({List<PdfPageBreak>? breaks})?> showPdfNumberingEditor(
  BuildContext context, {
  required List<PdfPageBreak>? saved,
  required PdfPageNumbering automatic,
  required int page,
  required int total,
}) =>
    showReaderDialog<({List<PdfPageBreak>? breaks})>(
      context: context,
      builder: (context) => _PdfNumberingEditor(
          saved: saved, automatic: automatic, page: page, total: total),
    );

class _PdfNumberingEditor extends StatefulWidget {
  const _PdfNumberingEditor(
      {required this.saved,
      required this.automatic,
      required this.page,
      required this.total});

  final List<PdfPageBreak>? saved;
  final PdfPageNumbering automatic;
  final int page, total;

  @override
  State<_PdfNumberingEditor> createState() => _PdfNumberingEditorState();
}

class _PdfNumberingEditorState extends State<_PdfNumberingEditor> {
  late var mode = widget.saved == null
      ? _NumberingMode.automatic
      : widget.saved!.isEmpty
          ? _NumberingMode.physical
          : _NumberingMode.manual;
  late final rows = (widget.saved?.isNotEmpty == true
          ? widget.saved!
          : widget.automatic.breaks)
      .map(_DraftBreak.new)
      .toList();
  bool invalid = false;

  void save() {
    List<PdfPageBreak>? breaks;
    if (mode == _NumberingMode.physical) breaks = const [];
    if (mode == _NumberingMode.manual) {
      breaks = PdfPageBreak.read([
        for (final row in rows)
          {
            'page': int.tryParse(row.page),
            'start': int.tryParse(row.start),
            'style': row.style.name
          }
      ], widget.total);
      if (breaks == null || breaks.isEmpty) {
        setState(() => invalid = true);
        return;
      }
    }
    Navigator.pop(context, (breaks: breaks));
  }

  @override
  Widget build(BuildContext context) {
    String t(String zh, String en) => ModuStrings.text(context, zh, en);
    final automatic = widget.automatic;
    final label = automatic.embedded.isNotEmpty
        ? t('已读取 PDF 自带页码', 'Using embedded PDF labels')
        : automatic.breaks.isNotEmpty
            ? t('正文从 PDF 第 ${automatic.breaks.last.page} 页开始',
                'Main text starts on PDF page ${automatic.breaks.last.page}')
            : t('未识别到目录边界，可添加手动断点',
                'Table of contents not detected. You can add manual breaks.');
    return AlertDialog(
      title: Text(t('本书页码', 'Book page numbering')),
      scrollable: true,
      content: SizedBox(
        width: 380,
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<_NumberingMode>(
                initialValue: mode,
                isExpanded: true,
                items: [
                  DropdownMenuItem(
                      value: _NumberingMode.automatic,
                      child: Text(t('自动识别', 'Automatic'))),
                  DropdownMenuItem(
                      value: _NumberingMode.physical,
                      child: Text(t('PDF 实际页', 'Physical PDF pages'))),
                  DropdownMenuItem(
                      value: _NumberingMode.manual,
                      child: Text(t('自定义断点', 'Custom page breaks'))),
                ],
                onChanged: (value) => setState(() {
                  mode = value!;
                  invalid = false;
                  if (mode == _NumberingMode.manual && rows.isEmpty) {
                    rows.add(_DraftBreak(
                        PdfPageBreak(widget.page, PdfPageNumberStyle.decimal)));
                  }
                }),
              ),
              if (mode == _NumberingMode.automatic)
                Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(label)),
              if (mode == _NumberingMode.manual) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(t(
                      '从指定 PDF 实际页开始重新编号。当前实际页 ${widget.page}/${widget.total}。',
                      'Start a new sequence at a physical PDF page. Current page ${widget.page}/${widget.total}.')),
                ),
                for (final row in rows)
                  Padding(
                    key: ObjectKey(row),
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(children: [
                      Row(children: [
                        Expanded(
                            child: _number(
                                row.page,
                                t('PDF 实际页', 'Physical page'),
                                (value) => row.page = value)),
                        const SizedBox(width: 8),
                        Expanded(
                            child: _number(row.start, t('起始值', 'First number'),
                                (value) => row.start = value)),
                        IconButton(
                          tooltip: t('移除断点', 'Remove break'),
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => setState(() {
                            rows.remove(row);
                            invalid = false;
                          }),
                        ),
                      ]),
                      DropdownButtonFormField<PdfPageNumberStyle>(
                        initialValue: row.style,
                        decoration: InputDecoration(
                            labelText: t('编号样式', 'Numbering style')),
                        items: [
                          for (final style in PdfPageNumberStyle.values)
                            DropdownMenuItem(
                                value: style, child: Text(style.example)),
                        ],
                        onChanged: (value) => row.style = value!,
                      ),
                    ]),
                  ),
                TextButton.icon(
                  icon: const Icon(Icons.add),
                  label: Text(t('添加断点', 'Add break')),
                  onPressed: () => setState(() {
                    final used =
                        rows.map((row) => int.tryParse(row.page)).toSet();
                    for (var offset = 0; offset < widget.total; offset++) {
                      final page =
                          (widget.page - 1 + offset) % widget.total + 1;
                      if (used.contains(page)) continue;
                      rows.add(_DraftBreak(
                          PdfPageBreak(page, PdfPageNumberStyle.decimal)));
                      break;
                    }
                    invalid = false;
                  }),
                ),
                if (invalid)
                  Text(
                      t('请使用不同的有效实际页，起始值须大于 0，罗马数字最多 3999。',
                          'Use distinct physical pages and positive starting values. Roman labels are limited to 3999.'),
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
              ],
            ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(t('取消', 'Cancel'))),
        FilledButton(onPressed: save, child: Text(t('保存', 'Save'))),
      ],
    );
  }

  Widget _number(String value, String label, ValueChanged<String> onChanged) =>
      TextFormField(
        initialValue: value,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: label),
        onChanged: onChanged,
      );
}

class _DraftBreak {
  _DraftBreak(PdfPageBreak entry)
      : page = entry.page.toString(),
        start = entry.start.toString(),
        style = entry.style;
  String page, start;
  PdfPageNumberStyle style;
}
