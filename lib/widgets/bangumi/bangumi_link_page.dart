import 'package:flutter/material.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/bangumi/bangumi_api.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_common.dart';

/// Searches Bangumi books by title/author and returns the candidate the user
/// explicitly confirmed after checking its identifiers and publication data.
class BangumiLinkPage extends StatefulWidget {
  const BangumiLinkPage({
    super.key,
    required this.title,
    required this.author,
    this.apiFactory,
  });
  final String title, author;
  final BangumiApi Function()? apiFactory;

  @override
  State<BangumiLinkPage> createState() => _BangumiLinkPageState();
}

class _BangumiLinkPageState extends State<BangumiLinkPage> {
  late final _query = TextEditingController(
      text: [widget.title.trim(), widget.author.trim()]
          .where((part) => part.isNotEmpty)
          .join(' '));
  final _results = <Map<String, dynamic>>[];
  BangumiApi? _api;
  bool _busy = false, _searched = false, _more = false;
  int _offset = 0;
  String? _error;

  @override
  void dispose() {
    _api?.close();
    _query.dispose();
    super.dispose();
  }

  Future<void> _request(
      Future<void> Function(BangumiApi api, bool Function() valid)
          action) async {
    if (_busy) return;
    BangumiApi? api;
    bool valid() => mounted;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      api = widget.apiFactory?.call() ?? await createBangumiApi();
      if (!mounted) return;
      _api = api;
      await action(api, valid);
    } on Exception catch (error) {
      if (mounted) setState(() => _error = bangumiError(context, error));
    } finally {
      api?.close();
      if (identical(_api, api)) _api = null;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _search({bool more = false}) => _request((api, valid) async {
        final page = await api.searchBooks(_query.text,
            offset: more ? _offset : 0, limit: 10);
        if (!valid()) return;
        setState(() {
          if (!more) _results.clear();
          final ids = _results.map((row) => row['id']).toSet();
          _results.addAll(page.books.where((row) => ids.add(row['id'])));
          _offset = page.nextOffset;
          _more = page.hasMore;
          _searched = true;
        });
      });

  Future<void> _choose(Map<String, dynamic> candidate) =>
      _request((api, valid) async {
        final info = await api.info(candidate['id'] as int);
        if (!mounted || !valid()) return;
        final confirmed = await confirmBangumi(
            context,
            ModuStrings.text(context, '确认书籍版本并关联', 'Confirm edition and link'),
            Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(ModuStrings.text(
                      context,
                      '本地书籍：${widget.title}\n作者：${widget.author}',
                      'Local book: ${widget.title}\nAuthor: ${widget.author}')),
                  const Divider(),
                  bangumiPublication(context, info),
                  const SizedBox(height: 12),
                  Text(ModuStrings.text(
                      context,
                      '请核对书名、作者、ISBN 和出版社后确认关联。未提供的信息不会自动推断。',
                      'Check the title, author, ISBN and publisher before linking. Missing details are not inferred.')),
                ]));
        if (mounted && confirmed && valid()) Navigator.pop(context, info);
      });

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
            title: Text(ModuStrings.text(
                context, '关联 Bangumi 条目', 'Link Bangumi entry'))),
        body: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(padding: const EdgeInsets.all(20), children: [
                TextField(
                  controller: _query,
                  enabled: !_busy,
                  maxLength: BangumiApi.maxKeywordLength,
                  decoration: InputDecoration(
                    labelText:
                        ModuStrings.text(context, '书名与作者', 'Title and author'),
                    helperText: ModuStrings.text(context, '可修改为原名或其他译名再搜索。',
                        'Try the original title or another translation.'),
                  ),
                  onChanged: (_) => setState(() => _more = false),
                  onSubmitted: (_) => _busy ? null : _search(),
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _search(),
                  icon: const Icon(Icons.search),
                  label: Text(ModuStrings.text(
                      context, '搜索 Bangumi 书籍', 'Search Bangumi books')),
                ),
                if (_busy) Text(ModuStrings.text(context, '查询中…', 'Loading…')),
                if (_error != null)
                  Padding(
                      padding: const EdgeInsets.all(12), child: Text(_error!)),
                if (_searched && _results.isEmpty)
                  Text(ModuStrings.text(context, '未找到书籍条目，可修改书名、改用原名或只保留书名。',
                      'No book entries. Try another title, the original title, or just the book name.')),
                if (_searched && _results.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      ModuStrings.text(
                          context,
                          '仅显示书籍类条目（已排除动画、角色等）。已加载 ${_results.length} 条候选。',
                          'Books only (animation and characters excluded). ${_results.length} candidates loaded.'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                for (final info in _results) _candidate(context, info),
                if (_more)
                  TextButton(
                    onPressed: _busy ? null : () => _search(more: true),
                    child: Text(ModuStrings.text(context, '加载更多', 'Load more')),
                  ),
              ]),
            )),
      );

  Widget _candidate(BuildContext context, Map<String, dynamic> info) {
    final rating = bangumiMap(info['rating']);
    final score = rating['score'];
    final meta = <String>[
      if (bangumiText(info['name']) != bangumiTitle(info))
        bangumiText(info['name']),
      bangumiInfoboxValue(info, '作者'),
      if (bangumiText(info['date']).isNotEmpty) bangumiText(info['date']),
      if (score is num) '★ $score',
    ].where((part) => part.isNotEmpty).join(' · ');
    return ListTile(
      key: ValueKey('bangumi-candidate-${info['id']}'),
      contentPadding: EdgeInsets.zero,
      title: Text(bangumiTitle(info)),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (meta.isNotEmpty) Text(meta),
        if (bangumiText(info['platform']).isNotEmpty)
          Text(ModuStrings.text(
              context, '类型：${info['platform']}', 'Type: ${info['platform']}')),
      ]),
      trailing: const Icon(Icons.chevron_right),
      onTap: _busy ? null : () => _choose(info),
    );
  }
}
