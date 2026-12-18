import 'dart:async';

import 'package:flutter/material.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/bangumi/bangumi_api.dart';
import 'package:modu_reader/service/bangumi/bangumi_oauth.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_common.dart';
import 'package:url_launcher/url_launcher.dart';

/// The signed-in user's Bangumi book collection, filterable by status and
/// paged with the server total. Read-only list; tapping a row opens the entry
/// on bgm.tv. Personal data stays in memory and is never cached to disk.
class BangumiCollectionsPage extends StatefulWidget {
  const BangumiCollectionsPage({super.key, this.apiFactory});
  final BangumiApi Function()? apiFactory;

  @override
  State<BangumiCollectionsPage> createState() => _BangumiCollectionsPageState();
}

class _BangumiCollectionsPageState extends State<BangumiCollectionsPage> {
  static const _pageSize = 20;
  int? _type;
  bool _busy = false, _loaded = false, _hasMore = false;
  int _nextOffset = 0, _total = 0, _epoch = 0;
  String? _error;
  final List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    unawaited(_load(reset: true));
  }

  @override
  void dispose() {
    _epoch++;
    super.dispose();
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
      final token = await bangumiWriteToken();
      if (token.isEmpty) {
        if (mounted && epoch == _epoch) {
          setState(() {
            _error = ModuStrings.text(context,
                '需要先在设置中登录 Bangumi 账号或填写个人访问令牌。',
                'Sign in with Bangumi or enter a personal access token in settings first.');
            _loaded = true;
          });
        }
        return;
      }
      api = widget.apiFactory?.call() ?? await createBangumiApi();
      final page = await api.myCollections(token,
          type: _type, offset: offset, limit: _pageSize);
      if (!mounted || epoch != _epoch) return;
      setState(() {
        if (reset) _items.clear();
        final seen = _items.map((e) => e['subject_id']).toSet();
        _items.addAll(page.items.where((e) => seen.add(e['subject_id'])));
        _nextOffset = page.nextOffset;
        _hasMore = page.hasMore;
        _total = page.total;
        _loaded = true;
      });
    } on BangumiException catch (e) {
      if (mounted && epoch == _epoch) {
        setState(() {
          _error = bangumiPersonalError(context, e);
          _loaded = true;
        });
      }
    } on Exception {
      if (mounted && epoch == _epoch) {
        setState(() {
          _error = ModuStrings.text(context,
              '我的收藏暂不可用，请稍后重试。',
              'Your collection is unavailable. Try again later.');
          _loaded = true;
        });
      }
    } finally {
      api?.close();
      if (mounted && epoch == _epoch) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(ModuStrings.text(
            context, '我的 Bangumi 收藏', 'My Bangumi collection')),
        actions: [
          IconButton(
            key: const ValueKey('bangumi-collections-refresh'),
            tooltip: ModuStrings.text(context, '刷新', 'Refresh'),
            onPressed: _busy ? null : () => _load(reset: true),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Wrap(spacing: 6, runSpacing: 6, children: [
                ChoiceChip(
                  key: const ValueKey('bangumi-collections-type-all'),
                  label: Text(ModuStrings.text(context, '全部', 'All')),
                  selected: _type == null,
                  onSelected: (_) => _selectType(null),
                ),
                for (var type = 1; type <= 5; type++)
                  ChoiceChip(
                    key: ValueKey('bangumi-collections-type-$type'),
                    label: Text(bangumiStatusLabel(context, type)),
                    selected: _type == type,
                    onSelected: (_) => _selectType(type),
                  ),
              ]),
              const SizedBox(height: 8),
              if (_busy && _items.isEmpty) const LinearProgressIndicator(),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(_error!),
                ),
              if (_loaded && !_busy && _error == null && _items.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(ModuStrings.text(context,
                      '这里还没有收藏的书籍。', 'No collected books here yet.')),
                ),
              if (_items.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                      ModuStrings.text(context, '共 $_total 条', '$_total in total'),
                      style: theme.textTheme.bodySmall),
                ),
              for (final item in _items) _row(context, item),
              if (_hasMore)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Center(
                    child: TextButton(
                      key: const ValueKey('bangumi-collections-more'),
                      onPressed: _busy ? null : () => _load(reset: false),
                      child: Text(ModuStrings.text(
                          context, '加载更多', 'Load more')),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _selectType(int? type) {
    if (_busy || _type == type) return;
    setState(() => _type = type);
    unawaited(_load(reset: true));
  }

  String _date(String? raw) {
    if (raw == null || raw.length < 10) return '';
    return raw.substring(0, 10);
  }

  Widget _row(BuildContext context, Map<String, dynamic> item) {
    final theme = Theme.of(context);
    final meta = <String>[
      bangumiStatusLabel(context, item['type'] as int),
      if ((item['rate'] as int? ?? 0) > 0) '${item['rate']} / 10',
      if ((item['ep_status'] as int? ?? 0) > 0)
        ModuStrings.text(context, '第 ${item['ep_status']} 话',
            'chapter ${item['ep_status']}'),
      if ((item['vol_status'] as int? ?? 0) > 0)
        ModuStrings.text(context, '第 ${item['vol_status']} 册',
            'volume ${item['vol_status']}'),
      if (_date(item['updated_at'] as String?).isNotEmpty)
        _date(item['updated_at'] as String?),
    ];
    return InkWell(
      key: ValueKey('bangumi-collection-${item['subject_id']}'),
      onTap: () => launchUrl(
          Uri.https('bgm.tv', '/subject/${item['subject_id']}'),
          mode: LaunchMode.externalApplication),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Text(bangumiText(item['title']),
                    style: theme.textTheme.titleSmall),
              ),
              if (item['private'] == true)
                Icon(Icons.lock_outline,
                    size: 16, semanticLabel: ModuStrings.text(context, '仅自己可见', 'Private')),
              const Icon(Icons.open_in_new, size: 16),
            ]),
            const SizedBox(height: 2),
            Text(meta.join(' · '), style: theme.textTheme.bodySmall),
            if (bangumiText(item['comment']).isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(bangumiText(item['comment']),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium),
            ],
            const Divider(height: 20),
          ],
        ),
      ),
    );
  }
}
