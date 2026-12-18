import 'dart:async';

import 'package:flutter/material.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/bangumi/bangumi_api.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_common.dart';
import 'package:url_launcher/url_launcher.dart';

/// Collapsible related entries, staff, characters and the episode list for a
/// linked subject. Loaded on demand; read-only public information.
class BangumiRelatedPanel extends StatefulWidget {
  const BangumiRelatedPanel({
    super.key,
    required this.subjectId,
    this.apiFactory,
  });
  final int subjectId;
  final BangumiApi Function()? apiFactory;

  @override
  State<BangumiRelatedPanel> createState() => _BangumiRelatedPanelState();
}

class _BangumiRelatedPanelState extends State<BangumiRelatedPanel> {
  bool _expanded = false, _busy = false, _loaded = false;
  String? _error;
  List<Map<String, dynamic>> _related = const [],
      _persons = const [],
      _characters = const [],
      _episodes = const [];
  int _episodeTotal = 0;
  int _epoch = 0;

  void _toggle() {
    final next = !_expanded;
    setState(() {
      _expanded = next;
      _error = null;
    });
    if (next && !_loaded) unawaited(_load());
  }

  Future<void> _load() async {
    if (_busy) return;
    final epoch = ++_epoch;
    setState(() {
      _busy = true;
      _error = null;
    });
    BangumiApi? api;
    try {
      api = widget.apiFactory?.call() ?? await createBangumiApi();
      final related = await api.relatedSubjects(widget.subjectId);
      final characters = await api.subjectCharacters(widget.subjectId);
      final persons = await api.subjectPersons(widget.subjectId);
      final episodes = await api.episodes(widget.subjectId, limit: 30);
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _related = related;
        _characters = characters;
        _persons = persons;
        _episodes = episodes.items;
        _episodeTotal = episodes.total;
        _loaded = true;
      });
    } on BangumiException catch (e) {
      if (mounted && epoch == _epoch) {
        setState(() => _error = bangumiError(context, e));
      }
    } on Exception {
      if (mounted && epoch == _epoch) {
        setState(() => _error = ModuStrings.text(context,
            'Bangumi 关联资料暂不可用，请稍后重试。',
            'Bangumi related information is unavailable. Try again later.'));
      }
    } finally {
      api?.close();
      if (mounted && epoch == _epoch) setState(() => _busy = false);
    }
  }

  Widget _section(BuildContext context, String title, List<Widget> children) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          ...children,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(
            child: Text(
                ModuStrings.text(
                    context, '关联条目、制作人员与章节', 'Related entries, staff and episodes'),
                style: theme.textTheme.titleMedium),
          ),
          TextButton.icon(
            key: const ValueKey('bangumi-related-toggle'),
            onPressed: _toggle,
            icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more, size: 18),
            label: Text(_expanded
                ? ModuStrings.text(context, '收起', 'Collapse')
                : ModuStrings.text(context, '展开', 'Expand')),
          ),
        ]),
        if (_expanded) ...[
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(_error!),
            ),
          if (_loaded &&
              _related.isEmpty &&
              _characters.isEmpty &&
              _persons.isEmpty &&
              _episodes.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(ModuStrings.text(context, '该条目没有更多关联资料。',
                  'No further related information for this entry.')),
            ),
          if (_related.isNotEmpty)
            _section(context, ModuStrings.text(context, '关联条目', 'Related entries'), [
              for (final item in _related)
                ListTile(
                  key: ValueKey('bangumi-related-${item['id']}'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(bangumiTitle(item)),
                  subtitle: bangumiText(item['relation']).isEmpty
                      ? null
                      : Text(bangumiText(item['relation'])),
                  trailing: const Icon(Icons.open_in_new, size: 16),
                  onTap: () => launchUrl(
                      Uri.https('bgm.tv', '/subject/${item['id']}'),
                      mode: LaunchMode.externalApplication),
                ),
            ]),
          if (_persons.isNotEmpty)
            _section(context, ModuStrings.text(context, '制作人员', 'Staff and contributors'), [
              for (final item in _persons)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(
                    [
                      bangumiText(item['name']),
                      if (bangumiText(item['relation']).isNotEmpty)
                        '（${bangumiText(item['relation'])}）',
                    ].join(),
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
            ]),
          if (_characters.isNotEmpty)
            _section(context, ModuStrings.text(context, '角色', 'Characters'), [
              for (final item in _characters)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(
                    [
                      bangumiText(item['name']),
                      if (bangumiText(item['relation']).isNotEmpty)
                        '（${bangumiText(item['relation'])}）',
                      if ((item['actors'] as List? ?? const []).isNotEmpty)
                        ' · ${(item['actors'] as List).join(' / ')}',
                    ].join(),
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
            ]),
          if (_episodes.isNotEmpty)
            _section(context, ModuStrings.text(context, '章节', 'Episodes'), [
              Text(
                  ModuStrings.text(
                      context, '共 $_episodeTotal 话，显示前 ${_episodes.length} 话',
                      '$_episodeTotal in total, showing first ${_episodes.length}'),
                  style: theme.textTheme.bodySmall),
              const SizedBox(height: 4),
              for (final item in _episodes.take(20))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    '${_episodeNumber(item)}. ${bangumiText(item['name_cn']).isEmpty ? (bangumiText(item['name']).isEmpty ? ModuStrings.text(context, '未命名', 'Untitled') : bangumiText(item['name'])) : bangumiText(item['name_cn'])}',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
            ]),
        ],
      ],
    );
  }

  String _episodeNumber(Map<String, dynamic> item) {
    final sort = item['sort'];
    if (sort is num && sort > 0) {
      return sort == sort.roundToDouble() ? '${sort.round()}' : '$sort';
    }
    return '${item['id']}';
  }
}
