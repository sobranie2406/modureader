import 'dart:async';

import 'package:flutter/material.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/bangumi/bangumi_api.dart';
import 'package:modu_reader/service/bangumi/bangumi_store.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_common.dart';

/// Collapsible, paginated public short comments (短评/吐槽). The first page is
/// fetched only after the user expands the section; later pages append to the
/// cached section and travel with the public sidecar. Only whitelisted text,
/// nickname, optional score and timestamp are stored, never avatars or tokens.
class BangumiCommentsPanel extends StatefulWidget {
  const BangumiCommentsPanel({
    super.key,
    required this.data,
    required this.store,
    required this.onChanged,
    this.apiFactory,
    this.pageSize = bangumiDefaultCommentPageSize,
  });

  final Map<String, dynamic> data;
  final BangumiStore store;
  final ValueChanged<Map<String, dynamic>> onChanged;
  final BangumiApi Function()? apiFactory;
  final int pageSize;

  @override
  State<BangumiCommentsPanel> createState() => _BangumiCommentsPanelState();
}

class _BangumiCommentsPanelState extends State<BangumiCommentsPanel> {
  bool _expanded = false, _busy = false;
  String? _error;
  int _epoch = 0;
  int _filter = 0; // 0 all, 1 rated, 2 high (>=8)
  bool _sortByRating = false;
  BangumiApi? _api;

  @override
  void dispose() {
    _epoch++;
    _api?.close();
    super.dispose();
  }

  Map<String, dynamic> get _section {
    final raw = BangumiData.content(widget.data, 'comments');
    return raw.isEmpty ? bangumiEmptyComments() : raw;
  }

  void _toggle() {
    final next = !_expanded;
    setState(() {
      _expanded = next;
      _error = null;
    });
    if (next && (_section['items'] as List? ?? const []).isEmpty) {
      unawaited(_load(reset: true));
    }
  }

  Future<void> _load({required bool reset}) async {
    if (_busy) return;
    final revision = BangumiData.revision(widget.data);
    final subjectId = BangumiData.bookId(widget.data);
    if (revision == null || subjectId == null) return;
    final offset = reset ? 0 : (_section['nextOffset'] as int? ?? 0);
    final epoch = ++_epoch;
    setState(() {
      _busy = true;
      _error = null;
    });
    BangumiApi? api;
    try {
      api = widget.apiFactory?.call() ?? await createBangumiApi();
      if (!mounted || epoch != _epoch) return;
      _api = api;
      final page =
          await api.comments(subjectId, offset: offset, limit: widget.pageSize);
      if (!mounted || epoch != _epoch) return;
      final saved =
          await widget.store.saveComments(revision, page, reset: reset);
      if (!mounted || epoch != _epoch) return;
      widget.onChanged(saved);
    } on BangumiException catch (e) {
      if (mounted && epoch == _epoch) {
        setState(() => _error = bangumiError(context, e));
      }
    } on Exception {
      if (mounted && epoch == _epoch) {
        setState(() => _error = ModuStrings.text(
            context,
            'Bangumi 短评暂不可用，请稍后重试。',
            'Bangumi comments are unavailable. Try again later.'));
      }
    } finally {
      api?.close();
      if (identical(_api, api)) _api = null;
      if (mounted && epoch == _epoch) setState(() => _busy = false);
    }
  }

  String _date(int? seconds) {
    if (seconds == null || seconds <= 0) return '';
    final value = DateTime.fromMillisecondsSinceEpoch(seconds * 1000).toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${value.year}-${two(value.month)}-${two(value.day)}';
  }

  Widget _comment(BuildContext context, Map<String, dynamic> item) {
    final theme = Theme.of(context);
    final user = bangumiText(item['user']);
    final rate = item['rate'];
    final date = _date(item['updatedAt'] as int?);
    return Padding(
      key: ValueKey('bangumi-comment-${item['id']}'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(
              user.isEmpty
                  ? ModuStrings.text(context, 'Bangumi 用户', 'Bangumi user')
                  : user,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600),
            ),
          ),
          if (rate is int && rate > 0)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text('★ $rate',
                  semanticsLabel:
                      ModuStrings.text(context, '$rate 分', '$rate points'),
                  style: theme.textTheme.bodySmall),
            ),
          if (date.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(date, style: theme.textTheme.bodySmall),
            ),
        ]),
        const SizedBox(height: 4),
        SelectableText(bangumiText(item['comment']),
            style: theme.textTheme.bodyMedium),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final section = _section;
    final all = (section['items'] as List? ?? const [])
        .whereType<Map>()
        .map((raw) => Map<String, dynamic>.from(raw))
        .toList();
    final filtered = switch (_filter) {
      1 => all.where((item) => item['rate'] is int).toList(),
      2 => all.where((item) => (item['rate'] as int? ?? 0) >= 8).toList(),
      _ => all,
    };
    final items = _sortByRating
        ? ([...filtered]..sort((a, b) => (b['rate'] as int? ?? 0)
            .compareTo(a['rate'] as int? ?? 0)))
        : filtered;
    final total = section['total'] as int? ?? 0;
    final count = total > all.length ? total : all.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ModuStrings.text(context, '公开短评', 'Public reviews'),
                    style: theme.textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(
                  count > 0
                      ? ModuStrings.text(context, '共 $count 条 · 来自 Bangumi 用户',
                          '$count in total · from Bangumi users')
                      : ModuStrings.text(context, '来自 Bangumi 用户的公开短评与吐槽',
                          'Public short reviews from Bangumi users'),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          TextButton.icon(
            key: const ValueKey('bangumi-comments-toggle'),
            onPressed: _toggle,
            icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more,
                size: 18),
            label: Text(_expanded
                ? ModuStrings.text(context, '收起', 'Collapse')
                : ModuStrings.text(context, '展开', 'Expand')),
          ),
        ]),
        if (_expanded) ...[
          if (all.isNotEmpty)
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (final entry in const {
                0: ['全部', 'All'],
                1: ['有评分', 'Rated'],
                2: ['8 分及以上', '8 and above'],
              }.entries)
                ChoiceChip(
                  key: ValueKey('bangumi-comments-filter-${entry.key}'),
                  label: Text(ModuStrings.text(
                      context, entry.value[0], entry.value[1])),
                  selected: _filter == entry.key,
                  onSelected: (_) => setState(() => _filter = entry.key),
                ),
              FilterChip(
                key: const ValueKey('bangumi-comments-sort-rating'),
                label: Text(ModuStrings.text(context, '按评分排序', 'Sort by rating')),
                selected: _sortByRating,
                onSelected: (value) => setState(() => _sortByRating = value),
              ),
            ]),
          if (_busy && items.isEmpty) const LinearProgressIndicator(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(_error!),
            ),
          if (items.isEmpty && !_busy && _error == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                  ModuStrings.text(
                      context, '暂无公开短评。', 'No public reviews yet.'),
                  style: theme.textTheme.bodyMedium),
            ),
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            _comment(context, items[i]),
          ],
          Wrap(spacing: 8, children: [
            if (section['hasMore'] == true)
              TextButton(
                key: const ValueKey('bangumi-comments-more'),
                onPressed: _busy ? null : () => _load(reset: false),
                child: Text(
                    ModuStrings.text(context, '加载更多短评', 'Load more reviews')),
              ),
            TextButton(
              key: const ValueKey('bangumi-comments-refresh'),
              onPressed: _busy ? null : () => _load(reset: true),
              child: Text(ModuStrings.text(context, '刷新短评', 'Refresh reviews')),
            ),
          ]),
        ],
      ],
    );
  }
}
