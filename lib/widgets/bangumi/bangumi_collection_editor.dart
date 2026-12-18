import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_common.dart';

/// Result of the edit dialog: the partial payload to send to Bangumi and
/// whether the subject still has to be added to the collection first.
class BangumiCollectionDraft {
  const BangumiCollectionDraft({required this.payload, required this.create});
  final Map<String, dynamic> payload;
  final bool create;
}

/// Opens the native editor for the signed-in user's Bangumi collection state.
/// Returns null on cancel; otherwise the draft has already been confirmed by
/// the user. The caller performs the write and reloads the collection.
Future<BangumiCollectionDraft?> showBangumiCollectionEditor(
    BuildContext context, {
  required Map<String, dynamic> info,
  Map<String, dynamic>? mine,
  double? readingPercentage,
}) =>
    showDialog<BangumiCollectionDraft>(
      context: context,
      builder: (context) => BangumiCollectionEditor(
        info: info,
        mine: mine,
        readingPercentage: readingPercentage,
      ),
    );

class BangumiCollectionEditor extends StatefulWidget {
  const BangumiCollectionEditor({
    super.key,
    required this.info,
    this.mine,
    this.readingPercentage,
  });

  final Map<String, dynamic> info;
  final Map<String, dynamic>? mine;
  final double? readingPercentage;

  @override
  State<BangumiCollectionEditor> createState() =>
      _BangumiCollectionEditorState();
}

class _BangumiCollectionEditorState extends State<BangumiCollectionEditor> {
  late int _type;
  late int _rate;
  late bool _private;
  late final TextEditingController _comment;
  late final TextEditingController _ep;
  late final TextEditingController _vol;
  String? _error;

  bool get _create => widget.mine == null;
  int get _eps => (widget.info['eps'] as int?) ?? 0;
  int get _volumes => (widget.info['volumes'] as int?) ?? 0;
  int get _oldEp => (widget.mine?['ep_status'] as int?) ?? 0;
  int get _oldVol => (widget.mine?['vol_status'] as int?) ?? 0;

  @override
  void initState() {
    super.initState();
    _type = (widget.mine?['type'] as int?) ?? 3;
    _rate = (widget.mine?['rate'] as int?) ?? 0;
    _private = widget.mine?['private'] == true;
    _comment = TextEditingController(
        text: (widget.mine?['comment'] as String?) ?? '');
    _ep = TextEditingController(text: _oldEp > 0 ? '$_oldEp' : '');
    _vol = TextEditingController(text: _oldVol > 0 ? '$_oldVol' : '');
  }

  @override
  void dispose() {
    _comment.dispose();
    _ep.dispose();
    _vol.dispose();
    super.dispose();
  }

  int? _parseProgress(TextEditingController controller, int max) {
    final text = controller.text.trim();
    if (text.isEmpty) return 0;
    final value = int.tryParse(text);
    if (value == null || value < 0 || (max > 0 && value > max)) return null;
    return value;
  }

  void _fillFromLocalProgress() {
    final pct = (widget.readingPercentage ?? 0).clamp(0.0, 1.0);
    setState(() {
      if (_eps > 0) {
        _ep.text = '${(pct * _eps).round().clamp(1, _eps)}';
      }
      if (_volumes > 0) {
        _vol.text = '${(pct * _volumes).round().clamp(1, _volumes)}';
      }
    });
  }

  Map<String, dynamic>? _payload() {
    final comment = _comment.text.trim();
    final ep = _eps > 0 || _oldEp > 0 ? _parseProgress(_ep, _eps) : _oldEp;
    final vol =
        _volumes > 0 || _oldVol > 0 ? _parseProgress(_vol, _volumes) : _oldVol;
    if (ep == null || vol == null) {
      setState(() => _error = ModuStrings.text(context,
          '进度必须是不大于总话数或总册数的非负整数。',
          'Progress must be a whole number between 0 and the total.'));
      return null;
    }
    final payload = <String, dynamic>{};
    if (_create || _type != widget.mine!['type']) payload['type'] = _type;
    final oldRate = (widget.mine?['rate'] as int?) ?? 0;
    if (_create ? _rate > 0 : _rate != oldRate) payload['rate'] = _rate;
    if (_create ? comment.isNotEmpty : comment != (widget.mine?['comment'] ?? '')) {
      payload['comment'] = comment;
    }
    if (_create ? _private : _private != (widget.mine?['private'] == true)) {
      payload['private'] = _private;
    }
    if (_create ? ep > 0 : ep != _oldEp) payload['ep_status'] = ep;
    if (_create ? vol > 0 : vol != _oldVol) payload['vol_status'] = vol;
    if (payload.isEmpty) {
      setState(() => _error = ModuStrings.text(
          context, '没有需要保存的改动。', 'Nothing changed.'));
      return null;
    }
    return payload;
  }

  Future<void> _save() async {
    setState(() => _error = null);
    final payload = _payload();
    if (payload == null) return;
    final lines = <String>[];
    if (payload.containsKey('type')) {
      lines.add(ModuStrings.text(
          context,
          '收藏状态：${bangumiStatusLabel(context, payload['type'] as int)}',
          'Status: ${bangumiStatusLabel(context, payload['type'] as int)}'));
    }
    if (payload.containsKey('rate')) {
      final rate = payload['rate'] as int;
      lines.add(rate > 0
          ? ModuStrings.text(context, '评分：$rate / 10', 'Rating: $rate / 10')
          : ModuStrings.text(context, '评分：清除评分', 'Rating: clear rating'));
    }
    if (payload.containsKey('comment')) {
      final comment = payload['comment'] as String;
      lines.add(comment.isEmpty
          ? ModuStrings.text(context, '短评：清空', 'Review: cleared')
          : ModuStrings.text(context, '短评：$comment', 'Review: $comment'));
    }
    if (payload.containsKey('private')) {
      lines.add(payload['private'] == true
          ? ModuStrings.text(context, '仅自己可见：开', 'Private: on')
          : ModuStrings.text(context, '仅自己可见：关', 'Private: off'));
    }
    if (payload.containsKey('ep_status')) {
      lines.add(ModuStrings.text(context, '章节进度：${payload['ep_status']}',
          'Episode progress: ${payload['ep_status']}'));
    }
    if (payload.containsKey('vol_status')) {
      lines.add(ModuStrings.text(context, '册数进度：${payload['vol_status']}',
          'Volume progress: ${payload['vol_status']}'));
    }
    final confirmed = await confirmBangumi(
      context,
      ModuStrings.text(
          context, '确认写入 Bangumi 收藏？', 'Write to your Bangumi collection?'),
      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(ModuStrings.text(context,
            '以下改动会立即保存到你的 Bangumi 账号，可在 Bangumi 网页修改回来：',
            'These changes are saved to your Bangumi account right away and can be changed again on the Bangumi website:')),
        const SizedBox(height: 8),
        for (final line in lines)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text('• $line'),
          ),
      ]),
    );
    if (!confirmed || !mounted) return;
    Navigator.pop(context, BangumiCollectionDraft(payload: payload, create: _create));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canEstimate = (widget.readingPercentage ?? 0) > 0 &&
        (_eps > 0 || _volumes > 0);
    return AlertDialog(
      title: Text(ModuStrings.text(
          context,
          _create ? '加入我的 Bangumi 收藏' : '编辑我的 Bangumi 收藏',
          _create ? 'Add to my Bangumi collection' : 'Edit my Bangumi collection')),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(ModuStrings.text(context, '收藏状态', 'Status'),
                  style: theme.textTheme.bodySmall),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (var type = 1; type <= 5; type++)
                  ChoiceChip(
                    key: ValueKey('bangumi-edit-status-$type'),
                    label: Text(bangumiStatusLabel(context, type)),
                    selected: _type == type,
                    onSelected: (_) => setState(() => _type = type),
                  ),
              ]),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                key: const ValueKey('bangumi-edit-rate'),
                initialValue: _rate,
                decoration: InputDecoration(
                    labelText: ModuStrings.text(context, '我的评分', 'My rating')),
                items: [
                  DropdownMenuItem(
                      value: 0,
                      child: Text(ModuStrings.text(context, '未评分', 'Not rated'))),
                  for (var value = 1; value <= 10; value++)
                    DropdownMenuItem(value: value, child: Text('$value / 10')),
                ],
                onChanged: (value) => setState(() => _rate = value ?? 0),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('bangumi-edit-comment'),
                controller: _comment,
                maxLength: 2000,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: ModuStrings.text(context, '我的短评', 'My short review'),
                  alignLabelWithHint: true,
                ),
              ),
              SwitchListTile(
                key: const ValueKey('bangumi-edit-private'),
                contentPadding: EdgeInsets.zero,
                title: Text(ModuStrings.text(context, '仅自己可见', 'Only visible to me')),
                value: _private,
                onChanged: (value) => setState(() => _private = value),
              ),
              if (_eps > 0 || _volumes > 0) ...[
                const SizedBox(height: 4),
                Text(ModuStrings.text(context, '阅读进度', 'Reading progress'),
                    style: theme.textTheme.bodySmall),
                const SizedBox(height: 6),
                Row(children: [
                  if (_eps > 0)
                    Expanded(
                      child: TextField(
                        key: const ValueKey('bangumi-edit-ep'),
                        controller: _ep,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        decoration: InputDecoration(
                          labelText: ModuStrings.text(
                              context, '已读章节', 'Chapters read'),
                          suffixText: '/ $_eps',
                        ),
                      ),
                    ),
                  if (_eps > 0 && _volumes > 0) const SizedBox(width: 12),
                  if (_volumes > 0)
                    Expanded(
                      child: TextField(
                        key: const ValueKey('bangumi-edit-vol'),
                        controller: _vol,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        decoration: InputDecoration(
                          labelText: ModuStrings.text(
                              context, '已读册数', 'Volumes read'),
                          suffixText: '/ $_volumes',
                        ),
                      ),
                    ),
                ]),
                if (canEstimate)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const ValueKey('bangumi-edit-fill-local'),
                      onPressed: _fillFromLocalProgress,
                      icon: const Icon(Icons.sync, size: 18),
                      label: Text(ModuStrings.text(
                          context,
                          '按本地阅读进度（${((widget.readingPercentage ?? 0) * 100).round()}%）填入',
                          'Fill from local progress (${((widget.readingPercentage ?? 0) * 100).round()}%)')),
                    ),
                  ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(ModuStrings.text(context, '取消', 'Cancel')),
        ),
        FilledButton(
          key: const ValueKey('bangumi-edit-save'),
          onPressed: _save,
          child: Text(ModuStrings.text(context, '保存到 Bangumi', 'Save to Bangumi')),
        ),
      ],
    );
  }
}
