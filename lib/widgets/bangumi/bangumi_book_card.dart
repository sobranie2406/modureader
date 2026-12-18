import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/custom_css_profile.dart';
import 'package:modu_reader/page/settings_page/bangumi_settings.dart';
import 'package:modu_reader/service/bangumi/bangumi_api.dart';
import 'package:modu_reader/service/bangumi/bangumi_store.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_common.dart';
import 'package:modu_reader/service/bangumi/bangumi_oauth.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_collection_editor.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_comments_panel.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_info_panel.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_link_page.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_episodes_panel.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_related_panel.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_reviews_panel.dart';
import 'package:modu_reader/widgets/common/container/filled_container.dart';
import 'package:url_launcher/url_launcher.dart';

typedef AdoptBangumiMetadata = Future<void> Function(
    {String? description, Uint8List? cover});

/// Public Bangumi information shown natively in book details. Mirrors the
/// WeRead card: cached first, explicit link/refresh, private data untouched.
class BangumiBookCard extends StatefulWidget {
  const BangumiBookCard({
    super.key,
    required this.book,
    required this.onAdopt,
    this.store,
    this.apiFactory,
  });
  final Book book;
  final AdoptBangumiMetadata onAdopt;
  final BangumiStore? store;
  final BangumiApi Function()? apiFactory;

  @override
  State<BangumiBookCard> createState() => _BangumiBookCardState();
}

class _BangumiBookCardState extends State<BangumiBookCard> {
  late final _store =
      widget.store ?? BangumiStore(customCssBookKey(widget.book));
  Map<String, dynamic> _data = BangumiData.empty();
  bool _busy = false, _loaded = false;
  String? _error;
  BangumiApi? _api;
  int _epoch = 0;
  late bool _settingsIdentity;
  late String _settingsToken;
  late String _settingsSource;
  Map<String, dynamic>? _mine;
  bool _mineBusy = false, _mineLoaded = false;
  String? _mineError;
  BangumiApi? _mineApi;
  int _mineEpoch = 0;

  @override
  void initState() {
    super.initState();
    _settingsIdentity = Prefs().bangumiEnabled;
    _settingsToken = Prefs().bangumiWriteToken;
    _settingsSource = _endpointKey(currentBangumiEndpoints());
    Prefs().addListener(_settingsChanged);
    _read();
  }

  @override
  void dispose() {
    _epoch++;
    _mineEpoch++;
    _api?.close();
    _mineApi?.close();
    Prefs().removeListener(_settingsChanged);
    super.dispose();
  }

  void _settingsChanged() {
    final enabled = Prefs().bangumiEnabled;
    final token = Prefs().bangumiWriteToken;
    final source = _endpointKey(currentBangumiEndpoints());
    if (_settingsIdentity == enabled &&
        _settingsToken == token &&
        _settingsSource == source) {
      return;
    }
    _settingsIdentity = enabled;
    _settingsToken = token;
    _settingsSource = source;
    _epoch++;
    _api?.close();
    _api = null;
    _mineEpoch++;
    _mineApi?.close();
    _mineApi = null;
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = null;
      _mine = null;
      _mineBusy = false;
      _mineLoaded = false;
      _mineError = null;
    });
    if (!enabled || !_loaded) {
      unawaited(_read());
    } else {
      unawaited(_loadMine());
    }
  }

  String _endpointKey(BangumiEndpoints endpoints) =>
      '${endpoints.apiBase}|${endpoints.nextBase}|${endpoints.coverBase}';

  Future<void> _read() async {
    final epoch = _epoch;
    try {
      final data = await _store.read();
      if (mounted && epoch == _epoch) {
        setState(() {
          _data = data;
          _loaded = true;
        });
        unawaited(_loadMine());
      }
    } catch (_) {
      if (mounted && epoch == _epoch) {
        setState(() {
          _loaded = true;
          _error = ModuStrings.text(context, '本机 Bangumi 缓存不可读，请刷新。',
              'The local Bangumi cache could not be read. Refresh to retry.');
        });
      }
    }
  }

  Future<void> _run(Future<void> Function(bool Function() valid) action) async {
    if (_busy) return;
    final epoch = ++_epoch;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Preference changes invalidate the epoch. Local unlink also works offline.
      await action(() => mounted && epoch == _epoch);
    } on BangumiException catch (e) {
      if (mounted && epoch == _epoch) {
        setState(() => _error = bangumiError(context, e));
      }
    } on Exception {
      if (mounted && epoch == _epoch) {
        setState(() => _error = ModuStrings.text(
            context,
            'Bangumi 资料暂不可用，请稍后重试。',
            'Bangumi information is unavailable. Try again later.'));
      }
    } finally {
      if (mounted && epoch == _epoch) setState(() => _busy = false);
    }
  }

  Future<void> _network(
          Future<void> Function(BangumiApi api, bool Function() valid)
              action) =>
      _run((valid) async {
        final api = widget.apiFactory?.call() ?? await createBangumiApi();
        try {
          if (!valid() || !Prefs().bangumiEnabled) return;
          _api = api;
          await action(api, () => valid() && Prefs().bangumiEnabled);
        } finally {
          api.close();
          if (identical(_api, api)) _api = null;
        }
      });

  Future<void> _link() => _run((valid) async {
        if (!Prefs().bangumiEnabled) {
          if (!mounted) return;
          await Navigator.push(context,
              MaterialPageRoute(builder: (_) => const BangumiSettingsPage()));
          return;
        }
        final info = await Navigator.push<Map<String, dynamic>>(
            context,
            MaterialPageRoute(
                builder: (_) => BangumiLinkPage(
                    title: widget.book.title,
                    author: widget.book.author,
                    apiFactory: widget.apiFactory)));
        if (info == null || !valid() || !Prefs().bangumiEnabled) return;
        final data = await _store.bind(info);
        if (valid()) {
          setState(() => _data = data);
          unawaited(_loadMine());
        }
      });

  Future<void> _unlink() => _run((valid) async {
        final confirmed = await confirmBangumi(
            context,
            ModuStrings.text(context, '解除 Bangumi 关联？', 'Unlink Bangumi?'),
            Text(ModuStrings.text(context, '解除书籍关联？此操作会同步到其他设备；已关联的公开资料缓存也会清除。',
                'Unlink this book? The change syncs to other devices and the cached public details are removed.')));
        if (!confirmed || !valid()) return;
        final data = await _store.bind(null);
        if (valid()) {
          setState(() => _data = data);
          unawaited(_loadMine());
        }
      });

  /// Reads the user's own collection state with the locally stored PAT. This
  /// state is never cached to disk or included in the synced sidecar.
  Future<void> _loadMine() async {
    final token = await bangumiWriteToken();
    final subjectId = BangumiData.bookId(_data);
    final epoch = ++_mineEpoch;
    _mineApi?.close();
    _mineApi = null;
    if (!mounted) return;
    if (!Prefs().bangumiEnabled || token.isEmpty || subjectId == null) {
      setState(() {
        _mine = null;
        _mineError = null;
        _mineBusy = false;
        _mineLoaded = token.isEmpty && subjectId != null;
      });
      return;
    }
    setState(() {
      _mine = null;
      _mineError = null;
      _mineBusy = true;
      _mineLoaded = false;
    });
    BangumiApi? api;
    try {
      bool current() =>
          mounted &&
          epoch == _mineEpoch &&
          Prefs().bangumiEnabled &&
          Prefs().bangumiWriteToken == token &&
          BangumiData.bookId(_data) == subjectId;
      api = widget.apiFactory?.call() ?? await createBangumiApi();
      if (!current()) return;
      _mineApi = api;
      final result = await api.myCollection(subjectId, token);
      if (current()) {
        setState(() {
          _mine = result;
          _mineLoaded = true;
        });
      }
    } on BangumiException catch (e) {
      if (mounted && epoch == _mineEpoch) {
        setState(() {
          _mineError = bangumiPersonalError(context, e);
          _mineLoaded = true;
        });
      }
    } on Exception {
      if (mounted && epoch == _mineEpoch) {
        setState(() {
          _mineError = ModuStrings.text(context, '个人收藏状态暂不可用，请稍后重试。',
              'Your collection status is unavailable. Try again later.');
          _mineLoaded = true;
        });
      }
    } finally {
      api?.close();
      if (identical(_mineApi, api)) _mineApi = null;
      if (mounted && epoch == _mineEpoch) {
        setState(() => _mineBusy = false);
      }
    }
  }

  /// Runs a personal write with its own busy/error state, separate from the
  /// public-info actions so a failed write never clears the cached details.
  Future<void> _mineWrite(
      Future<void> Function(BangumiApi api, String token, bool Function() valid)
          action) async {
    final id = BangumiData.bookId(_data);
    final token = await bangumiWriteToken();
    if (id == null || token.isEmpty || _mineBusy) return;
    final epoch = ++_mineEpoch;
    setState(() {
      _mineBusy = true;
      _mineError = null;
    });
    BangumiApi? api;
    try {
      bool current() =>
          mounted &&
          epoch == _mineEpoch &&
          Prefs().bangumiEnabled &&
          Prefs().bangumiWriteToken == token &&
          BangumiData.bookId(_data) == id;
      api = widget.apiFactory?.call() ?? await createBangumiApi();
      if (!current()) return;
      _mineApi = api;
      await action(api, token, current);
    } on BangumiException catch (e) {
      if (mounted && epoch == _mineEpoch) {
        setState(() => _mineError = bangumiPersonalError(context, e));
      }
    } on Exception {
      if (mounted && epoch == _mineEpoch) {
        setState(() => _mineError = ModuStrings.text(context,
            '保存到 Bangumi 失败，原有内容未改变，请稍后重试。',
            'Saving to Bangumi failed; nothing was changed. Try again later.'));
      }
    } finally {
      api?.close();
      if (identical(_mineApi, api)) _mineApi = null;
      if (mounted && epoch == _mineEpoch) setState(() => _mineBusy = false);
    }
  }

  /// Opens the native editor and, after the user confirmed the summary inside
  /// it, writes the draft to Bangumi and reloads the collection so the card
  /// always reflects the server state (a failed request leaves it unchanged).
  Future<void> _editMine() async {
    final token = await bangumiWriteToken();
    if (token.isEmpty || !mounted) return;
    final info = BangumiData.content(_data, 'info');
    final draft = await showBangumiCollectionEditor(
      context,
      info: info,
      mine: _mine,
      readingPercentage: widget.book.readingPercentage,
    );
    if (draft == null || !mounted) return;
    await _mineWrite((api, token, valid) async {
      final id = BangumiData.bookId(_data);
      if (id == null) return;
      await api.saveCollection(id, token, draft.payload,
          create: draft.create);
      final fresh = await api.myCollection(id, token);
      if (valid()) {
        setState(() {
          _mine = fresh;
          _mineLoaded = true;
          _mineError = null;
        });
      }
    });
  }

  /// Maps the local reading percentage onto Bangumi's chapter/volume progress.
  Future<void> _syncProgress() async {
    final mine = _mine;
    if (mine == null) return;
    final info = BangumiData.content(_data, 'info');
    final eps = (info['eps'] as int?) ?? 0;
    final volumes = (info['volumes'] as int?) ?? 0;
    final pct = widget.book.readingPercentage.clamp(0.0, 1.0);
    final ep = eps > 0 ? (pct * eps).round().clamp(1, eps).toInt() : null;
    final vol =
        volumes > 0 ? (pct * volumes).round().clamp(1, volumes).toInt() : null;
    final payload = <String, dynamic>{};
    if (ep != null && ep != ((mine['ep_status'] as int?) ?? 0)) {
      payload['ep_status'] = ep;
    }
    if (vol != null && vol != ((mine['vol_status'] as int?) ?? 0)) {
      payload['vol_status'] = vol;
    }
    if (payload.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
            content: Text(ModuStrings.text(context, 'Bangumi 进度已与本地一致。',
                'Bangumi progress already matches your local progress.'))));
      }
      return;
    }
    final parts = <String>[
      if (payload['ep_status'] != null)
        ModuStrings.text(context, '第 ${payload['ep_status']} 话',
            'chapter ${payload['ep_status']}'),
      if (payload['vol_status'] != null)
        ModuStrings.text(context, '第 ${payload['vol_status']} 册',
            'volume ${payload['vol_status']}'),
    ];
    final confirmed = await confirmBangumi(
      context,
      ModuStrings.text(context, '同步本地阅读进度到 Bangumi？',
          'Sync local reading progress to Bangumi?'),
      Text(ModuStrings.text(
          context,
          '本地阅读进度 ${(pct * 100).round()}%，将写入 Bangumi：${parts.join('、')}。这是按百分比与总话数/册数换算的估算值，会立即保存到你的 Bangumi 账号。',
          'Local progress ${(pct * 100).round()}% will be written to Bangumi as ${parts.join(', ')}. This is an estimate from the percentage and totals and is saved to your Bangumi account right away.')),
    );
    if (!confirmed || !mounted) return;
    await _mineWrite((api, token, valid) async {
      final id = BangumiData.bookId(_data);
      if (id == null) return;
      await api.saveCollection(id, token, payload, create: false);
      final fresh = await api.myCollection(id, token);
      if (valid()) {
        setState(() {
          _mine = fresh;
          _mineLoaded = true;
          _mineError = null;
        });
      }
    });
  }

  Future<void> _refresh() => _network((api, valid) async {
        final fresh = await _store.read();
        final id = BangumiData.bookId(fresh),
            revision = BangumiData.revision(fresh);
        if (!valid() || id == null || revision == null) return;
        final content = await api.info(id);
        if (!valid()) return;
        final saved = await _store.saveInfo(revision, content);
        if (valid()) setState(() => _data = saved);
      });

  Future<void> _adoptIntro(Map<String, dynamic> info) => _run((valid) async {
        final summary = bangumiText(info['summary']);
        if (summary.isEmpty) return;
        final confirmed = await confirmBangumi(
            context,
            ModuStrings.text(context, '替换本地简介？', 'Replace local description?'),
            SelectableText(summary));
        if (confirmed && valid()) await widget.onAdopt(description: summary);
      });

  Future<void> _adoptCover(Map<String, dynamic> info) =>
      _network((api, valid) async {
        final bytes = await api.cover(bangumiText(info['cover']));
        final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
        ui.ImageDescriptor? descriptor;
        try {
          descriptor = await ui.ImageDescriptor.encoded(buffer);
          if (descriptor.width > 8192 ||
              descriptor.height > 8192 ||
              descriptor.width * descriptor.height > 16000000) {
            throw const BangumiException('tooLarge');
          }
        } finally {
          descriptor?.dispose();
          buffer.dispose();
        }
        if (!mounted || !valid()) return;
        final confirmed = await confirmBangumi(
            context,
            ModuStrings.text(context, '替换本地封面？', 'Replace local cover?'),
            Column(mainAxisSize: MainAxisSize.min, children: [
              Image.memory(bytes, height: 240, fit: BoxFit.contain),
              const SizedBox(height: 12),
              Text(ModuStrings.text(context, '确认后使用此封面，并沿用原有书籍同步。',
                  'Use this cover after confirmation; normal book sync applies.')),
            ]));
        if (confirmed && valid()) await widget.onAdopt(cover: bytes);
      });

  Widget _time() {
    final section = BangumiData.section(_data, 'info');
    if (section.isEmpty) return const SizedBox.shrink();
    final time =
        BangumiData.updated(section).toLocal().toString().split('.').first;
    return Text(
        ModuStrings.text(context, '来源：Bangumi · 更新：$time',
            'Source: Bangumi · Updated: $time'),
        style: Theme.of(context).textTheme.bodySmall);
  }

  Widget _button(String cn, String en, VoidCallback action, {IconData? icon}) =>
      TextButton.icon(
          onPressed: _busy || !_loaded ? null : action,
          icon: Icon(icon ?? Icons.refresh, size: 18),
          label: Text(ModuStrings.text(context, cn, en)));

  Uri? _bangumiLink(int id) => Uri.https('bgm.tv', '/subject/$id');

  Widget _mineSection(BuildContext context) {
    final theme = Theme.of(context);
    final mine = _mine;
    final info = BangumiData.content(_data, 'info');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
            ModuStrings.text(context, '我的 Bangumi 收藏', 'My Bangumi collection'),
            style: theme.textTheme.titleMedium),
        const SizedBox(height: 6),
        if (_mineBusy)
          Text(ModuStrings.text(context, '读取中…', 'Loading…'),
              style: theme.textTheme.bodySmall),
        if (_mineError != null)
          Text(_mineError!, style: theme.textTheme.bodySmall),
        if (!_mineBusy && _mineError == null && _mineLoaded && mine == null)
          Text(ModuStrings.text(context, '尚未收藏此条目。', 'Not in your collection.'),
              style: theme.textTheme.bodyMedium),
        if (mine != null) ...[
          Text(
            ModuStrings.text(
              context,
              '我的状态：${bangumiStatusLabel(context, mine['type'] as int)}',
              'My status: ${bangumiStatusLabel(context, mine['type'] as int)}',
            ),
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 4),
          Text(
            (mine['rate'] as int? ?? 0) > 0
                ? ModuStrings.text(context, '我的评分：${mine['rate']} / 10',
                    'My rating: ${mine['rate']} / 10')
                : ModuStrings.text(context, '我的评分：未评分', 'My rating: Not rated'),
            style: theme.textTheme.bodyMedium,
          ),
          if (bangumiText(mine['comment']).isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(ModuStrings.text(context, '我的短评', 'My review'),
                style: theme.textTheme.bodySmall),
            const SizedBox(height: 2),
            SelectableText(bangumiText(mine['comment']),
                style: theme.textTheme.bodyMedium),
          ],
          if ((mine['ep_status'] as int? ?? 0) > 0 ||
              (mine['vol_status'] as int? ?? 0) > 0) ...[
            const SizedBox(height: 4),
            Text(
              [
                if ((mine['ep_status'] as int? ?? 0) > 0)
                  ModuStrings.text(context, '章节进度：第 ${mine['ep_status']} 话',
                      'Chapter progress: ${mine['ep_status']}'),
                if ((mine['vol_status'] as int? ?? 0) > 0)
                  ModuStrings.text(context, '册数进度：第 ${mine['vol_status']} 册',
                      'Volume progress: ${mine['vol_status']}'),
              ].join(' · '),
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ],
        if (!_mineBusy && _loaded) ...[
          const SizedBox(height: 4),
          Wrap(spacing: 8, children: [
            TextButton.icon(
              key: const ValueKey('bangumi-mine-edit'),
              onPressed: _editMine,
              icon: Icon(
                  mine == null ? Icons.bookmark_add_outlined : Icons.edit_outlined,
                  size: 18),
              label: Text(mine == null
                  ? ModuStrings.text(context, '加入我的收藏', 'Add to my collection')
                  : ModuStrings.text(context, '编辑我的收藏', 'Edit my collection')),
            ),
            if (mine != null &&
                (info['eps'] is int || info['volumes'] is int) &&
                widget.book.readingPercentage > 0)
              TextButton.icon(
                key: const ValueKey('bangumi-mine-sync-progress'),
                onPressed: _syncProgress,
                icon: const Icon(Icons.sync, size: 18),
                label: Text(ModuStrings.text(
                    context, '同步阅读进度', 'Sync reading progress')),
              ),
            TextButton.icon(
              key: const ValueKey('bangumi-mine-refresh'),
              onPressed: _loadMine,
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(ModuStrings.text(context, '刷新收藏状态', 'Refresh status')),
            ),
          ]),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final id = BangumiData.bookId(_data);
    final info = BangumiData.content(_data, 'info');
    final enabled = Prefs().bangumiEnabled;
    final link = id == null ? null : _bangumiLink(id);
    return FilledContainer(
      key: const ValueKey('bangumi-book-card'),
      margin: const EdgeInsets.symmetric(vertical: 10),
      padding: const EdgeInsets.all(12),
      child: Material(
        type: MaterialType.transparency,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
              ModuStrings.text(
                  context, 'Bangumi · 外部资料', 'Bangumi · External information'),
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
              ModuStrings.text(context, '与本地评分、书评和阅读进度分开保存',
                  'Stored separately from your local rating, review and reading progress'),
              style: Theme.of(context).textTheme.bodySmall),
          if (!_loaded) const LinearProgressIndicator(),
          if (_busy) Text(ModuStrings.text(context, '处理中…', 'Working…')),
          if (_error != null) Text(_error!),
          const SizedBox(height: 4),
          if (!enabled)
            Text(ModuStrings.text(context, '未启用，可在设置 → 外观 → 关联 Bangumi 中开启。',
                'Disabled. Enable in Settings → Appearance → Bangumi connection.')),
          Wrap(spacing: 8, children: [
            _button(id == null ? '关联 Bangumi' : '更换关联',
                id == null ? 'Link Bangumi' : 'Change link', _link,
                icon: Icons.link),
            if (id != null)
              _button('解除关联', 'Unlink', _unlink, icon: Icons.link_off),
            if (enabled && id != null)
              _button('刷新书籍资料', 'Refresh book information', _refresh),
          ]),
          if (id != null) ...[
            if (enabled) ...[
              _time(),
              if (currentBangumiEndpoints().hasCustom) ...[
                const SizedBox(height: 4),
                Text(
                  ModuStrings.text(
                    context,
                    '当前使用自定义地址 · API：${currentBangumiEndpoints().apiHost} · 短评：${currentBangumiEndpoints().nextHost} · 封面：${currentBangumiEndpoints().coverHost}',
                    'Custom endpoints in use · API: ${currentBangumiEndpoints().apiHost} · Reviews: ${currentBangumiEndpoints().nextHost} · Covers: ${currentBangumiEndpoints().coverHost}',
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              if (Prefs().bangumiWriteToken.isNotEmpty) ...[
                const Divider(height: 32),
                _mineSection(context),
                const Divider(height: 32),
                BangumiEpisodesPanel(
                  key:
                      ValueKey('bangumi-episodes-${BangumiData.revision(_data)}'),
                  subjectId: id,
                  apiFactory: widget.apiFactory,
                  enabled: _mine != null,
                ),
              ],
              const Divider(height: 32),
              if (info.isNotEmpty) ...[
                BangumiInfoPanel(
                  info: info,
                  apiFactory: widget.apiFactory,
                  coverAction: bangumiImageUri(info['cover']) == null
                      ? null
                      : _button('预览并替换本地封面', 'Preview and replace cover',
                          () => _adoptCover(info),
                          icon: Icons.image_outlined),
                  descriptionAction: bangumiText(info['summary']).isEmpty
                      ? null
                      : _button('采用此简介', 'Use this description',
                          () => _adoptIntro(info),
                          icon: Icons.edit_note),
                ),
              ],
              const Divider(height: 32),
              BangumiCommentsPanel(
                key:
                    ValueKey('bangumi-comments-${BangumiData.revision(_data)}'),
                data: _data,
                store: _store,
                apiFactory: widget.apiFactory,
                onChanged: (saved) {
                  if (mounted) setState(() => _data = saved);
                },
              ),
              const Divider(height: 32),
              BangumiReviewsPanel(
                key: ValueKey('bangumi-reviews-${BangumiData.revision(_data)}'),
                subjectId: id,
                apiFactory: widget.apiFactory,
              ),
              const Divider(height: 32),
              BangumiRelatedPanel(
                key: ValueKey('bangumi-related-${BangumiData.revision(_data)}'),
                subjectId: id,
                apiFactory: widget.apiFactory,
              ),
            ],
            const SizedBox(height: 16),
            OutlinedButton.icon(
              icon: const Icon(Icons.open_in_new),
              label: Text(ModuStrings.text(
                  context, '在 Bangumi 查看条目', 'Open on Bangumi')),
              onPressed: link == null
                  ? null
                  : () => launchUrl(link, mode: LaunchMode.externalApplication),
            ),
          ],
        ]),
      ),
    );
  }
}
