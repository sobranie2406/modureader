import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/bangumi/bangumi_api.dart';

/// Current locally configured endpoints. Invalid stored values fall back to the
/// official hosts, never to a third-party mirror.
BangumiEndpoints currentBangumiEndpoints() => BangumiEndpoints.fromStored(
      apiBase: Prefs().bangumiApiBase,
      nextBase: Prefs().bangumiNextBase,
      coverBase: Prefs().bangumiCoverBase,
    );

Future<BangumiApi> createBangumiApi() async => BangumiApi(
      userAgent: await currentBangumiUserAgent(),
      endpoints: currentBangumiEndpoints(),
    );

String bangumiError(BuildContext context, Object error) {
  final code = error is BangumiException ? error.code : '';
  return switch (code) {
    'disabled' => ModuStrings.text(context, '未启用 Bangumi 资料，请先在设置中开启。',
        'Bangumi information is disabled. Enable it in settings first.'),
    'invalidQuery' => ModuStrings.text(context, '请输入书名或作者（不超过 200 字）。',
        'Enter a title or author (up to 200 characters).'),
    'notFound' => ModuStrings.text(context, 'Bangumi 上找不到这个条目，可重新关联。',
        'This entry was not found on Bangumi. Try linking again.'),
    'rateLimited' => ModuStrings.text(context, 'Bangumi 请求过于频繁，请稍后再试。',
        'Bangumi is receiving too many requests. Try again later.'),
    'tooLarge' => ModuStrings.text(context, 'Bangumi 返回的内容过大，已停止加载。',
        'The Bangumi response is too large and was not loaded.'),
    'unauthorized' => ModuStrings.text(context, 'Bangumi 接口拒绝了这次请求，请稍后重试。',
        'Bangumi refused this request. Try again later.'),
    'notAuthenticated' => ModuStrings.text(
        context,
        '请在设置 → 外观 → 关联 Bangumi 中填写个人访问令牌。',
        'Enter your personal access token in Settings → Appearance → Bangumi connection.'),
    'invalidToken' => ModuStrings.text(context, '个人访问令牌格式不正确，请重新填写。',
        'The personal access token format is invalid. Enter it again.'),
    'invalidRequest' => ModuStrings.text(context, 'Bangumi 拒绝了这次输入，请检查内容后重试。',
        'Bangumi rejected this input. Check it and retry.'),
    'oauthRejected' => ModuStrings.text(context,
        'Bangumi 拒绝了 OAuth 授权，请检查 OAuth 应用 ID 和密钥后重试。',
        'Bangumi rejected the OAuth authorization. Check the OAuth client id and secret and retry.'),
    'oauthDenied' => ModuStrings.text(context, 'Bangumi 授权被取消或校验失败，请重试。',
        'The Bangumi authorization was cancelled or failed verification. Try again.'),
    'oauthFailed' => ModuStrings.text(context, '未能完成 Bangumi OAuth 授权，请重试。',
        'Could not complete the Bangumi OAuth authorization. Try again.'),
    'oauthTimeout' => ModuStrings.text(context, '等待 Bangumi 授权超时，请重试。',
        'Timed out waiting for the Bangumi authorization. Try again.'),
    _ => ModuStrings.text(context, 'Bangumi 资料暂不可用，请检查网络或应用 HTTP 代理后重试。',
        'Bangumi information is unavailable. Check your network or app HTTP proxy and retry.'),
  };
}

String bangumiPersonalError(BuildContext context, Object error) {
  if (error is BangumiException && error.code == 'unauthorized') {
    return ModuStrings.text(context, '个人访问令牌无效或已过期，请在设置 → 外观 → 关联 Bangumi 中更新。',
        'The personal access token is invalid or expired. Update it in Settings → Appearance → Bangumi connection.');
  }
  return bangumiError(context, error);
}

/// Bangumi collection types: 1 wish, 2 done, 3 doing, 4 on hold, 5 dropped.
String bangumiStatusLabel(BuildContext context, int type) => switch (type) {
      1 => ModuStrings.text(context, '想看', 'Wish to read'),
      2 => ModuStrings.text(context, '看过', 'Read'),
      3 => ModuStrings.text(context, '在看', 'Reading'),
      4 => ModuStrings.text(context, '搁置', 'On hold'),
      5 => ModuStrings.text(context, '抛弃', 'Dropped'),
      _ => ModuStrings.text(context, '未知', 'Unknown'),
    };

/// Ordered publication labels with lookup fallbacks seen in Bangumi infoboxes.
List<Map<String, String>> bangumiPublicationEntries(Map<String, dynamic> info) {
  String first(List<String> keys) {
    for (final key in keys) {
      final value = bangumiInfoboxValue(info, key).trim();
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  final published = bangumiText(info['date']).isNotEmpty
      ? bangumiText(info['date'])
      : first(['发售日', '出版日', '出版时间', '连载开始']);
  return [
    {
      'cn': '作者',
      'en': 'Author',
      'value': first(['作者'])
    },
    {
      'cn': '出版社',
      'en': 'Publisher',
      'value': first(['出版社', '出版商'])
    },
    {
      'cn': '译者',
      'en': 'Translator',
      'value': first(['译者', '翻译', '譯者'])
    },
    {
      'cn': 'ISBN',
      'en': 'ISBN',
      'value': first(['ISBN'])
    },
    {'cn': '出版时间', 'en': 'Published', 'value': published},
    {
      'cn': '页数',
      'en': 'Pages',
      'value': first(['页数', '頁數'])
    },
    {
      'cn': '定价',
      'en': 'Price',
      'value': first(['价格', '定价', '售价'])
    },
  ];
}

Widget bangumiPublication(BuildContext context, Map<String, dynamic> info,
    {bool includeIdentity = true}) {
  final missing =
      ModuStrings.text(context, '未提供，请自行核对', 'Not provided; verify manually');
  String value(String key) =>
      bangumiText(info[key]).isEmpty ? missing : bangumiText(info[key]);
  final fields = <String, String>{
    if (includeIdentity) ...{
      ModuStrings.text(context, '书名', 'Title'): bangumiTitle(info),
      ModuStrings.text(context, '原名', 'Original title'): value('name'),
    },
    for (final entry in bangumiPublicationEntries(info))
      ModuStrings.text(context, entry['cn']!, entry['en']!):
          (entry['value'] ?? '').isEmpty ? missing : entry['value']!,
  };
  final theme = Theme.of(context);
  return LayoutBuilder(builder: (context, constraints) {
    final stacked = constraints.maxWidth < 300 ||
        MediaQuery.textScalerOf(context).scale(14) > 21;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final field in fields.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(field.key, style: theme.textTheme.bodySmall),
                      SelectableText(field.value,
                          style: theme.textTheme.bodyMedium),
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 90,
                        child: Text(field.key,
                            style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: SelectableText(field.value,
                            style: theme.textTheme.bodyMedium),
                      ),
                    ],
                  ),
          ),
      ],
    );
  });
}

Future<bool> confirmBangumi(
        BuildContext context, String title, Widget content) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content:
            SizedBox(width: 480, child: SingleChildScrollView(child: content)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(ModuStrings.text(context, '取消', 'Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(ModuStrings.text(context, '确认', 'Confirm'))),
        ],
      ),
    ) ??
    false;

typedef BangumiCoverLoader = Future<Uint8List> Function(String url);
