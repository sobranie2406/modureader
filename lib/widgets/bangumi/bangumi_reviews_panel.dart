import 'dart:async';

import 'package:flutter/material.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/bangumi/bangumi_api.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_common.dart';

/// Collapsible long reviews (书评) for a linked subject. Fetched on demand and
/// kept in memory only: summaries page through the public reviews endpoint and
/// each full text is loaded from its blog entry when the user opens it.
class BangumiReviewsPanel extends StatefulWidget {
  const BangumiReviewsPanel({
    super.key,
    required this.subjectId,
    this.apiFactory,
    this.pageSize = 10,
  });
  final int subjectId;
  final BangumiApi Function()? apiFactory;
  final int pageSize;

  @override
  State<BangumiReviewsPanel> createState() => _BangumiReviewsPanelState();
}

class _BangumiReviewsPanelState extends State<BangumiReviewsPanel> {
  bool _expanded = false, _busy = false, _hasMore = false;
  int _nextOffset = 0, _total = 0;
  String? _error;
  final List<Map<String, dynamic>> _items = [];
  int? _opening;
  int _epoch = 0;
  BangumiApi? _api;

  @override
  void dispose() {
    _epoch++;
    _api?.close();
    super.dispose();
  }

  void _toggle() {
    final next = !_expanded;
    setState(() {
      _expanded = next;
      _error = null;
    });
    if (next && _items.isEmpty) unawaited(_load(reset: true));
  }

  Future<void> _load({required bool reset}) async {
    if (_busy) return;
    final epoch = ++_epoch;
    final offset = reset ? 0 : _nextOffset;
    setState(() {
      _busy = true;
      _error = null;
    });
    BangumiApi? api;
    try {
      api = _api = widget.apiFactory?.call() ?? await createBangumiApi();
      final page = await api.reviews(widget.subjectId,
          offset: offset, limit: widget.pageSize);
      if (!mounted || epoch != _epoch) return;
      setState(() {
        if (reset) {
          _items.clear();
          _items.addAll(page.items);
        } else {
          final seen = _items.map((e) => e['id']).toSet();
          _items.addAll(page.items.where((e) => seen.add(e['id'])));
        }
        _nextOffset = page.nextOffset;
        _hasMore = page.hasMore;
        _total = page.total;
      });
    } on BangumiException catch (e) {
      if (mounted && epoch == _epoch) {
        setState(() => _error = bangumiError(context, e));
      }
    } on Exception {
      if (mounted && epoch == _epoch) {
        setState(() => _error = ModuStrings.text(context,
            'Bangumi 书评暂不可用，请稍后重试。',
            'Bangumi reviews are unavailable. Try again later.'));
      }
    } finally {
      api?.close();
      if (identical(_api, api)) _api = null;
      if (mounted && epoch == _epoch) setState(() => _busy = false);
    }
  }

  Future<void> _open(Map<String, dynamic> item) async {
    if (_opening != null) return;
    final entryId = item['entry_id'] as int;
    setState(() {
      _opening = entryId;
      _error = null;
    });
    BangumiApi? api;
    try {
      api = widget.apiFactory?.call() ?? await createBangumiApi();
      final blog = await api.blog(entryId);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(bangumiText(blog['title']).isEmpty
              ? bangumiText(item['title'])
              : bangumiText(blog['title'])),
          content: SizedBox(
            width: 640,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    ModuStrings.text(
                      context,
                      '作者：${bangumiText(blog['user'])}',
                      'Author: ${bangumiText(blog['user'])}',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  SelectableText(
                    bangumiText(blog['content']).isEmpty
                        ? ModuStrings.text(context, '正文为空或已被删除。',
                            'The review body is empty or removed.')
                        : bangumiText(blog['content']),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(ModuStrings.text(context, '关闭', 'Close')),
            ),
          ],
        ),
      );
    } on BangumiException catch (e) {
      if (mounted) setState(() => _error = bangumiError(context, e));
    } on Exception {
      if (mounted) {
        setState(() => _error = ModuStrings.text(context,
            'Bangumi 书评暂不可用，请稍后重试。',
            'Bangumi reviews are unavailable. Try again later.'));
      }
    } finally {
      api?.close();
      if (mounted) setState(() => _opening = null);
    }
  }

  String _date(int? seconds) {
    if (seconds == null || seconds <= 0) return '';
    final value = DateTime.fromMillisecondsSinceEpoch(seconds * 1000).toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${value.year}-${two(value.month)}-${two(value.day)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ModuStrings.text(context, '长篇书评', 'Long reviews'),
                    style: theme.textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(
                  _total > 0
                      ? ModuStrings.text(
                          context, '共 $_total 篇 · 来自 Bangumi 用户',
                          '$_total in total · from Bangumi users')
                      : ModuStrings.text(context, '来自 Bangumi 用户的长评与书评',
                          'Long reviews from Bangumi users'),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          TextButton.icon(
            key: const ValueKey('bangumi-reviews-toggle'),
            onPressed: _toggle,
            icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more, size: 18),
            label: Text(_expanded
                ? ModuStrings.text(context, '收起', 'Collapse')
                : ModuStrings.text(context, '展开', 'Expand')),
          ),
        ]),
        if (_expanded) ...[
          if (_busy && _items.isEmpty) const LinearProgressIndicator(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(_error!),
            ),
          if (_items.isEmpty && !_busy && _error == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                  ModuStrings.text(context, '暂无长篇书评。', 'No long reviews yet.'),
                  style: theme.textTheme.bodyMedium),
            ),
          for (final item in _items)
            Padding(
              key: ValueKey('bangumi-review-${item['id']}'),
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(bangumiText(item['title']),
                      style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (bangumiText(item['user']).isNotEmpty)
                        bangumiText(item['user']),
                      if (_date(item['createdAt'] as int?).isNotEmpty)
                        _date(item['createdAt'] as int?),
                      if ((item['replies'] as int? ?? 0) > 0)
                        ModuStrings.text(context, '${item['replies']} 回复',
                            '${item['replies']} replies'),
                    ].join(' · '),
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 4),
                  Text(bangumiText(item['summary']),
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      key: ValueKey('bangumi-review-open-${item['id']}'),
                      onPressed: _opening == null ? () => _open(item) : null,
                      child: Text(_opening == item['entry_id']
                          ? ModuStrings.text(context, '读取中…', 'Loading…')
                          : ModuStrings.text(context, '阅读全文', 'Read full text')),
                    ),
                  ),
                  const Divider(height: 1),
                ],
              ),
            ),
          Wrap(spacing: 8, children: [
            if (_hasMore)
              TextButton(
                key: const ValueKey('bangumi-reviews-more'),
                onPressed: _busy ? null : () => _load(reset: false),
                child: Text(ModuStrings.text(context, '加载更多书评', 'Load more reviews')),
              ),
            TextButton(
              key: const ValueKey('bangumi-reviews-refresh'),
              onPressed: _busy ? null : () => _load(reset: true),
              child: Text(ModuStrings.text(context, '刷新书评', 'Refresh reviews')),
            ),
          ]),
        ],
      ],
    );
  }
}
