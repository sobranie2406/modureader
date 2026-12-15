import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/bangumi/bangumi_api.dart';
import 'package:modu_reader/widgets/book_detail_typography.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_common.dart';

/// Native external-information panel modelled on the WeRead card: restrained
/// typography, responsive two-column/stacked layout and plain text only.
class BangumiInfoPanel extends StatelessWidget {
  const BangumiInfoPanel({
    super.key,
    required this.info,
    this.coverAction,
    this.descriptionAction,
    this.apiFactory,
  });

  final Map<String, dynamic> info;
  final Widget? coverAction, descriptionAction;
  final BangumiApi Function()? apiFactory;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cover = bangumiImageUri(info['cover'])?.toString();
    final author = bangumiInfoboxValue(info, '作者');
    final originalName = bangumiText(info['name']);
    final title = bangumiTitle(info);
    final identity = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (cover != null) ...[
          Center(
            child: _BangumiCover(
              key: ValueKey(cover),
              url: cover,
              apiFactory: apiFactory,
            ),
          ),
          const SizedBox(height: 16),
        ],
        Text(title,
            textAlign: TextAlign.center,
            style: BookDetailTypography.title(context)),
        if (originalName.isNotEmpty && originalName != title) ...[
          const SizedBox(height: 4),
          Text(originalName,
              textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
        ],
        if (author.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(author,
              textAlign: TextAlign.center,
              style: BookDetailTypography.author(context)),
        ],
        if (bangumiText(info['platform']).isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(bangumiText(info['platform']),
              textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
        ],
        if (coverAction != null)
          Align(alignment: Alignment.center, child: coverAction!),
        const SizedBox(height: 24),
        _rating(context),
        _tags(context),
      ],
    );
    final description = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(ModuStrings.text(context, '简介', 'Description'),
            style: theme.textTheme.titleMedium),
        const SizedBox(height: 12),
        SelectableText(
          bangumiText(info['summary']).isEmpty
              ? ModuStrings.text(context, '接口未提供简介', 'No description provided')
              : bangumiText(info['summary']),
          style: theme.textTheme.bodyMedium,
        ),
        if (descriptionAction != null)
          Align(alignment: Alignment.centerLeft, child: descriptionAction!),
        const Divider(height: 32),
        Text(ModuStrings.text(context, '出版信息', 'Publication details'),
            style: theme.textTheme.titleMedium),
        const SizedBox(height: 12),
        bangumiPublication(context, info, includeIdentity: false),
      ],
    );
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth >= 760 &&
          MediaQuery.textScalerOf(context).scale(16) <= 24) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: identity),
            const SizedBox(width: 32),
            Expanded(child: description),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [identity, const Divider(height: 32), description],
      );
    });
  }

  Widget _tags(BuildContext context) {
    final tags =
        (info['tags'] as List? ?? const []).whereType<Map>().take(12).toList();
    if (tags.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 32),
        Text(ModuStrings.text(context, '标签', 'Tags'),
            style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final raw in tags)
            DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text('${raw['name']} · ${raw['count']}',
                    style: theme.textTheme.bodySmall),
              ),
            ),
        ]),
      ],
    );
  }

  Widget _rating(BuildContext context) {
    final theme = Theme.of(context);
    final rating = bangumiMap(info['rating']);
    final raw = rating['count'];
    final counts = <int, int>{};
    if (raw is Map) {
      for (var score = 1; score <= 10; score++) {
        final value = raw['$score'];
        if (value is int && value > 0) counts[score] = value;
      }
    }
    final total = counts.values.fold<int>(0, (sum, value) => sum + value);
    final score = rating['score'];
    final rank = rating['rank'];
    final ratingsTotal = rating['total'];
    final scoreBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (score is num)
          Text(score.toStringAsFixed(1),
              style: theme.textTheme.headlineMedium?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.bold))
        else
          Text(ModuStrings.text(context, '接口未提供评分', 'Rating not provided'),
              style: theme.textTheme.bodyMedium),
        const SizedBox(height: 4),
        if (score is num)
          Text(
              ModuStrings.text(context, '${ratingsTotal ?? 0} 人评分',
                  '${ratingsTotal ?? 0} ratings'),
              style: theme.textTheme.bodySmall),
        if (rank is int && rank > 0)
          Text(
              ModuStrings.text(
                  context, 'Bangumi 排名 #$rank', 'Bangumi rank #$rank'),
              style: theme.textTheme.bodySmall),
      ],
    );
    final bars = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var value = 10; value >= 1; value--)
          if (counts.containsKey(value))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                SizedBox(
                  width: 30,
                  child: Text('$value', style: theme.textTheme.bodySmall),
                ),
                Expanded(
                  child: LinearProgressIndicator(
                    value: total == 0 ? 0 : counts[value]! / total,
                    minHeight: 4,
                    borderRadius: BorderRadius.circular(3),
                    semanticsLabel:
                        ModuStrings.text(context, '$value 分', '$value points'),
                  ),
                ),
                SizedBox(
                  width: 46,
                  child: Text('${counts[value]}',
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodySmall),
                ),
              ]),
            ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(ModuStrings.text(context, 'Bangumi 评分', 'Bangumi rating'),
            style: theme.textTheme.titleMedium),
        const SizedBox(height: 12),
        LayoutBuilder(builder: (context, constraints) {
          if (counts.isEmpty) return scoreBlock;
          if (constraints.maxWidth < 340 ||
              MediaQuery.textScalerOf(context).scale(16) > 24) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [scoreBlock, const SizedBox(height: 12), bars],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Flexible(child: scoreBlock),
              const SizedBox(width: 24),
              Expanded(flex: 2, child: bars),
            ],
          );
        }),
      ],
    );
  }
}

class _BangumiCover extends StatefulWidget {
  const _BangumiCover({super.key, required this.url, this.apiFactory});
  final String url;
  final BangumiApi Function()? apiFactory;

  @override
  State<_BangumiCover> createState() => _BangumiCoverState();
}

class _BangumiCoverState extends State<_BangumiCover> {
  late final Future<Uint8List> _bytes = _load();

  Future<Uint8List> _load() async {
    final api = widget.apiFactory?.call() ?? await createBangumiApi();
    try {
      return await api.cover(widget.url);
    } finally {
      api.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget placeholder() => Center(
          child: Icon(Icons.menu_book_outlined,
              size: 64,
              semanticLabel: ModuStrings.text(
                  context, 'Bangumi 封面暂不可用', 'Bangumi cover unavailable')),
        );
    return SizedBox(
      width: 160,
      height: 224,
      child: FutureBuilder<Uint8List>(
        future: _bytes,
        builder: (context, snapshot) => snapshot.hasData
            ? Image.memory(
                snapshot.data!,
                fit: BoxFit.contain,
                cacheWidth: 480,
                semanticLabel:
                    ModuStrings.text(context, 'Bangumi 封面', 'Bangumi cover'),
                errorBuilder: (_, __, ___) => placeholder(),
              )
            : placeholder(),
      ),
    );
  }
}
