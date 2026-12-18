import 'dart:async';

import 'package:flutter/material.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/bangumi/bangumi_api.dart';
import 'package:modu_reader/service/bangumi/bangumi_oauth.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_common.dart';

/// Per-episode collection states on Bangumi: 0 none, 1 wish, 2 done, 3 dropped.
const int bangumiEpisodeTypeNone = 0;
const int bangumiEpisodeTypeWish = 1;
const int bangumiEpisodeTypeDone = 2;
const int bangumiEpisodeTypeDropped = 3;

String bangumiEpisodeStateLabel(BuildContext context, int type) => switch (type) {
      bangumiEpisodeTypeWish => ModuStrings.text(context, '想看', 'Wish'),
      bangumiEpisodeTypeDone => ModuStrings.text(context, '看过', 'Done'),
      bangumiEpisodeTypeDropped => ModuStrings.text(context, '抛弃', 'Dropped'),
      _ => ModuStrings.text(context, '未收藏', 'Not collected'),
    };

/// Collapsible list of the subject's episodes with per-episode state buttons.
/// Requires a signed-in account (PAT or OAuth); without one the panel explains
/// what to do. States live in the Bangumi account only and are never cached.
class BangumiEpisodesPanel extends StatefulWidget {
  const BangumiEpisodesPanel({
    super.key,
    required this.subjectId,
    this.apiFactory,
    this.enabled = true,
  });

  final int subjectId;
  final BangumiApi Function()? apiFactory;

  /// False when the subject is not collected yet: Bangumi rejects episode
  /// states for subjects the account does not collect.
  final bool enabled;

  @override
  State<BangumiEpisodesPanel> createState() => _BangumiEpisodesPanelState();
}

class _BangumiEpisodesPanelState extends State<BangumiEpisodesPanel> {
  bool _expanded = false, _busy = false, _loaded = false;
  String? _error;
  List<Map<String, dynamic>> _episodes = const [];
  Map<int, int> _states = const {};
  int _total = 0, _epoch = 0;
  final Set<int> _pending = {};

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
      final page = await api.episodes(widget.subjectId, limit: 100);
      final states = await api.myEpisodeStates(widget.subjectId, token);
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _episodes = page.items;
        _total = page.total;
        _states = states;
        _loaded = true;
      });
    } on BangumiException catch (e) {
      if (mounted && epoch == _epoch) {
        setState(() => _error = bangumiPersonalError(context, e));
      }
    } on Exception {
      if (mounted && epoch == _epoch) {
        setState(() => _error = ModuStrings.text(context,
            '章节状态暂不可用，请稍后重试。',
            'Episode states are unavailable. Try again later.'));
      }
    } finally {
      api?.close();
      if (mounted && epoch == _epoch) setState(() => _busy = false);
    }
  }

  /// Writes one episode state, then reloads the server state so the list
  /// always shows what Bangumi actually stored.
  Future<void> _setEpisode(int episodeId, int type) async {
    if (_busy || _pending.contains(episodeId)) return;
    final confirmed = await confirmBangumi(
      context,
      ModuStrings.text(context, '标记章节状态？', 'Mark this episode?'),
      Text(ModuStrings.text(
          context,
          '将把该章节标记为「${bangumiEpisodeStateLabel(context, type)}」。',
          'This episode will be marked as "${bangumiEpisodeStateLabel(context, type)}".')),
    );
    if (!confirmed || !mounted) return;
    final epoch = ++_epoch;
    setState(() {
      _busy = true;
      _error = null;
      _pending.add(episodeId);
    });
    BangumiApi? api;
    try {
      final token = await bangumiWriteToken();
      if (token.isEmpty) {
        throw const BangumiException('notAuthenticated');
      }
      api = widget.apiFactory?.call() ?? await createBangumiApi();
      await api.setEpisodeState(episodeId, token, type);
      final states = await api.myEpisodeStates(widget.subjectId, token);
      if (!mounted || epoch != _epoch) return;
      setState(() => _states = states);
    } on BangumiException catch (e) {
      if (mounted && epoch == _epoch) {
        setState(() => _error = _writeError(context, e));
      }
    } on Exception {
      if (mounted && epoch == _epoch) {
        setState(() => _error = _writeError(context, null));
      }
    } finally {
      api?.close();
      if (mounted && epoch == _epoch) {
        setState(() {
          _busy = false;
          _pending.remove(episodeId);
        });
      }
    }
  }

  /// Write failures keep the previous state, so the message says that
  /// explicitly instead of the generic read failure text.
  String _writeError(BuildContext context, BangumiException? error) {
    if (error != null && error.code == 'unauthorized') {
      return bangumiPersonalError(context, error);
    }
    return ModuStrings.text(context,
        '章节状态保存失败，原有状态未改变，请稍后重试。',
        'Saving the episode state failed; nothing was changed. Try again later.');
  }

  /// Marks every loaded episode at once, which is what a reader usually wants
  /// after finishing a batch of chapters.
  Future<void> _markAll(int type) async {
    if (_busy || _episodes.isEmpty) return;
    final ids = _episodes.map((e) => e['id']).whereType<int>().toList();
    if (ids.isEmpty) return;
    final confirmed = await confirmBangumi(
      context,
      ModuStrings.text(context, '批量标记章节？', 'Mark all listed episodes?'),
      Text(ModuStrings.text(
          context,
          '将把当前显示的 ${ids.length} 个章节全部标记为「${bangumiEpisodeStateLabel(context, type)}」。',
          'All ${ids.length} listed episodes will be marked as "${bangumiEpisodeStateLabel(context, type)}".')),
    );
    if (!confirmed || !mounted) return;
    final epoch = ++_epoch;
    setState(() {
      _busy = true;
      _error = null;
      _pending.addAll(ids);
    });
    BangumiApi? api;
    try {
      final token = await bangumiWriteToken();
      if (token.isEmpty) {
        throw const BangumiException('notAuthenticated');
      }
      api = widget.apiFactory?.call() ?? await createBangumiApi();
      await api.setEpisodeStates(widget.subjectId, token, ids, type);
      final states = await api.myEpisodeStates(widget.subjectId, token);
      if (!mounted || epoch != _epoch) return;
      setState(() => _states = states);
    } on BangumiException catch (e) {
      if (mounted && epoch == _epoch) {
        setState(() => _error = _writeError(context, e));
      }
    } on Exception {
      if (mounted && epoch == _epoch) {
        setState(() => _error = _writeError(context, null));
      }
    } finally {
      api?.close();
      if (mounted && epoch == _epoch) {
        setState(() {
          _busy = false;
          _pending.removeAll(ids);
        });
      }
    }
  }

  String _episodeTitle(Map<String, dynamic> item) {
    final cn = bangumiText(item['name_cn']);
    final name = bangumiText(item['name']);
    if (cn.isNotEmpty) return cn;
    if (name.isNotEmpty) return name;
    return ModuStrings.text(context, '未命名', 'Untitled');
  }

  String _episodeNumber(Map<String, dynamic> item) {
    final sort = item['sort'];
    if (sort is num && sort > 0) {
      return sort == sort.roundToDouble() ? '${sort.round()}' : '$sort';
    }
    return '${item['id']}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final states = _states;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(
            child: Text(
                ModuStrings.text(context, '章节标记', 'Episode states'),
                style: theme.textTheme.titleMedium),
          ),
          TextButton.icon(
            key: const ValueKey('bangumi-episodes-toggle'),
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
          if (!widget.enabled)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(ModuStrings.text(context,
                  '请先把这个条目加入你的收藏，才能逐话标记。',
                  'Add this entry to your collection first to mark episodes.')),
            ),
          if (_loaded && _episodes.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(ModuStrings.text(context, '这个条目没有可标记的章节。',
                  'This entry has no episodes to mark.')),
            ),
          if (_episodes.isNotEmpty) ...[
            Text(
              ModuStrings.text(
                  context,
                  '共 $_total 话，显示前 ${_episodes.length} 话',
                  '$_total in total, showing first ${_episodes.length}'),
              style: theme.textTheme.bodySmall),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('bangumi-episodes-all-done'),
                onPressed: _busy ? null : () => _markAll(bangumiEpisodeTypeDone),
                icon: const Icon(Icons.done_all, size: 18),
                label: Text(ModuStrings.text(context, '全部标记为看过', 'Mark all as done')),
              ),
            ),
            for (final item in _episodes.take(50))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_episodeNumber(item)}. ${_episodeTitle(item)}',
                        style: theme.textTheme.bodySmall),
                    ),
                    for (final type in const [
                      bangumiEpisodeTypeDone,
                      bangumiEpisodeTypeWish,
                      bangumiEpisodeTypeDropped
                    ])
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: _StateButton(
                          key: ValueKey(
                              'bangumi-episode-${item['id']}-$type'),
                          label: bangumiEpisodeStateLabel(context, type),
                          selected: states[item['id']] == type,
                          busy: _pending.contains(item['id']),
                          onPressed: _busy
                              ? null
                              : () => _setEpisode(item['id'] as int, type),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ],
      ],
    );
  }
}

class _StateButton extends StatelessWidget {
  const _StateButton({
    super.key,
    required this.label,
    required this.selected,
    required this.busy,
    required this.onPressed,
  });

  final String label;
  final bool selected, busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(4),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            border: Border.all(
                color: selected
                    ? theme.colorScheme.primary
                    : theme.dividerColor),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            busy
                ? ModuStrings.text(context, '…', '…')
                : label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: selected ? theme.colorScheme.primary : null,
            ),
          ),
        ),
      ),
    );
  }
}
