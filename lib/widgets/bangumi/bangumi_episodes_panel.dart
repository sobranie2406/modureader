import 'dart:async';

import 'package:flutter/material.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/bangumi/bangumi_api.dart';
import 'package:modu_reader/service/bangumi/bangumi_oauth.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_common.dart';

/// Per-episode collection states on Bangumi: 0 none, 1 wish, 2 done, 3 dropped.
const int bangumiEpisodeTypeNone = 0;
const int bangumiEpisodeTypeWish = 1;
const int bangumiEpisodeTypeDone = 2;
const int bangumiEpisodeTypeDropped = 3;

String bangumiEpisodeStateLabel(BuildContext context, int type) =>
    switch (type) {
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
  static const _pageSize = 50;
  int _total = 0, _epoch = 0, _offset = 0;
  int? _nextOffset;
  final _previousOffsets = <int>[];
  final Set<int> _pending = {};

  @override
  void didUpdateWidget(BangumiEpisodesPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled == widget.enabled &&
        oldWidget.subjectId == widget.subjectId) {
      return;
    }
    _epoch++;
    _busy = _loaded = false;
    _offset = _total = 0;
    _nextOffset = null;
    _previousOffsets.clear();
    _pending.clear();
    _episodes = const [];
    _states = const {};
    _error = null;
    if (_expanded && widget.enabled) unawaited(_load());
  }

  void _toggle() {
    final next = !_expanded;
    setState(() {
      _expanded = next;
    });
    if (next && !_loaded) unawaited(_load());
  }

  Future<void> _load([int offset = 0]) async {
    if (_busy || !widget.enabled) return;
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
            _error = ModuStrings.text(context, '需要先在设置中登录 Bangumi 账号或填写个人访问令牌。',
                'Sign in with Bangumi or enter a personal access token in settings first.');
            _loaded = true;
          });
        }
        return;
      }
      api = widget.apiFactory?.call() ?? await createBangumiApi();
      if (!mounted || epoch != _epoch) return;
      final page = await api.episodes(widget.subjectId,
          offset: offset, limit: _pageSize);
      final states = await api.myEpisodeStates(widget.subjectId, token,
          offset: offset, limit: _pageSize);
      if (!mounted || epoch != _epoch) return;
      setState(() {
        if (offset > _offset) _previousOffsets.add(_offset);
        if (offset < _offset) _previousOffsets.removeLast();
        _offset = offset;
        _episodes = page.items.take(_pageSize).toList();
        _nextOffset = page.items.length > _pageSize
            ? offset + _pageSize
            : page.hasMore && page.nextOffset > offset
                ? page.nextOffset
                : null;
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
        setState(() => _error = ModuStrings.text(context, '章节状态暂不可用，请稍后重试。',
            'Episode states are unavailable. Try again later.'));
      }
    } finally {
      api?.close();
      if (mounted && epoch == _epoch) setState(() => _busy = false);
    }
  }

  Future<void> _mark(int type, {int? episodeId}) async {
    if (_busy || !widget.enabled) return;
    final ids = episodeId == null
        ? _episodes.map((e) => e['id']).whereType<int>().toList()
        : [episodeId];
    if (ids.isEmpty) return;
    final label = bangumiEpisodeStateLabel(context, type);
    final before = _epoch;
    final account = Prefs().bangumiWriteToken;
    final confirmed = await confirmBangumi(
      context,
      episodeId == null
          ? ModuStrings.text(context, '批量标记章节？', 'Mark all listed episodes?')
          : ModuStrings.text(context, '标记章节状态？', 'Mark this episode?'),
      Text(episodeId == null
          ? ModuStrings.text(context, '将把本页的 ${ids.length} 个章节全部标记为「$label」。',
              'All ${ids.length} episodes on this page will be marked as "$label".')
          : ModuStrings.text(context, '将把该章节标记为「$label」。',
              'This episode will be marked as "$label".')),
    );
    if (!confirmed ||
        !mounted ||
        !widget.enabled ||
        before != _epoch ||
        Prefs().bangumiWriteToken != account) {
      return;
    }
    final epoch = ++_epoch;
    setState(() {
      _busy = true;
      _error = null;
      _pending.addAll(ids);
    });
    BangumiApi? api;
    var saved = false;
    try {
      final token = await bangumiWriteToken();
      if (token.isEmpty) throw const BangumiException('notAuthenticated');
      api = widget.apiFactory?.call() ?? await createBangumiApi();
      if (!mounted ||
          epoch != _epoch ||
          !widget.enabled ||
          token != Prefs().bangumiWriteToken) {
        return;
      }
      if (episodeId == null) {
        await api.setEpisodeStates(widget.subjectId, token, ids, type);
      } else {
        await api.setEpisodeState(episodeId, token, type);
      }
      if (!mounted || epoch != _epoch) return;
      saved = true;
      final states = await api.myEpisodeStates(widget.subjectId, token,
          offset: _offset, limit: _pageSize);
      if (!mounted || epoch != _epoch) return;
      setState(() => _states = states);
    } on Exception catch (error) {
      if (!mounted || epoch != _epoch) return;
      setState(() {
        if (saved) {
          _states = {..._states, for (final id in ids) id: type};
          _error = ModuStrings.text(context, '章节状态已提交，刷新失败。请刷新确认，无需重复标记。',
              'Episode changes submitted. Refresh to verify instead of marking again.');
        } else {
          _error = error is BangumiException && error.code == 'unauthorized'
              ? bangumiPersonalError(context, error)
              : ModuStrings.text(context, '章节状态保存失败，请刷新确认后再试。',
                  'Saving the episode state failed. Refresh before retrying.');
        }
      });
    } finally {
      api?.close();
      if (mounted && epoch == _epoch) {
        setState(() {
          _busy = false;
          _pending.clear();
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
            child: Text(ModuStrings.text(context, '章节标记', 'Episode states'),
                style: theme.textTheme.titleMedium),
          ),
          TextButton.icon(
            key: const ValueKey('bangumi-episodes-toggle'),
            onPressed: _toggle,
            icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more,
                size: 18),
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
          if (_error != null && widget.enabled)
            TextButton(
              key: const ValueKey('bangumi-episodes-refresh'),
              onPressed: _busy ? null : () => _load(_offset),
              child:
                  Text(ModuStrings.text(context, '刷新章节状态', 'Refresh episodes')),
            ),
          if (!widget.enabled)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(ModuStrings.text(context, '请先把这个条目加入你的收藏，才能逐话标记。',
                  'Add this entry to your collection first to mark episodes.')),
            ),
          if (_loaded && _episodes.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(ModuStrings.text(context, '这个条目没有可标记的章节。',
                  'This entry has no episodes to mark.')),
            ),
          if (_loaded &&
              (_episodes.isNotEmpty || _nextOffset != null || _offset > 0))
            Row(children: [
              IconButton(
                key: const ValueKey('bangumi-episodes-prev'),
                tooltip: ModuStrings.text(context, '上一页', 'Previous page'),
                onPressed: _busy || _previousOffsets.isEmpty
                    ? null
                    : () => _load(_previousOffsets.last),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                  child: Text(
                      ModuStrings.text(
                          context,
                          '第 ${_previousOffsets.length + 1} 页 · 本页 ${_episodes.length} 话，共 $_total 话',
                          'Page ${_previousOffsets.length + 1} · ${_episodes.length} of $_total episodes'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall)),
              IconButton(
                key: const ValueKey('bangumi-episodes-next'),
                tooltip: ModuStrings.text(context, '下一页', 'Next page'),
                onPressed: _busy || _nextOffset == null
                    ? null
                    : () => _load(_nextOffset!),
                icon: const Icon(Icons.chevron_right),
              ),
            ]),
          if (_episodes.isNotEmpty && widget.enabled) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('bangumi-episodes-all-done'),
                onPressed: _busy ? null : () => _mark(bangumiEpisodeTypeDone),
                icon: const Icon(Icons.done_all, size: 18),
                label: Text(ModuStrings.text(
                    context, '本页全部标记为看过', 'Mark this page as done')),
              ),
            ),
            for (final item in _episodes)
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
                          key: ValueKey('bangumi-episode-${item['id']}-$type'),
                          label: bangumiEpisodeStateLabel(context, type),
                          selected: states[item['id']] == type,
                          busy: _pending.contains(item['id']),
                          onPressed: _busy
                              ? null
                              : () => _mark(type, episodeId: item['id'] as int),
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
                color:
                    selected ? theme.colorScheme.primary : theme.dividerColor),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            busy ? ModuStrings.text(context, '…', '…') : label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: selected ? theme.colorScheme.primary : null,
            ),
          ),
        ),
      ),
    );
  }
}
