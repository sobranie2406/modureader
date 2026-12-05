import 'package:modu_reader/widgets/settings/setting_help_title.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/custom_css_profile.dart';
import 'package:modu_reader/page/reading_page.dart';
import 'package:flutter/material.dart';

/// Reader UI only changes application/selection, never edits shared templates.
class CssProfileApplication extends StatefulWidget {
  const CssProfileApplication({super.key, this.bookKey, this.onApply});
  final String? bookKey;
  final VoidCallback? onApply;
  @override
  State<CssProfileApplication> createState() => _CssProfileApplicationState();
}

class _CssProfileApplicationState extends State<CssProfileApplication> {
  bool _busy = false;
  String? _error;
  Future<void> save(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) {
        if (widget.onApply != null) {
          widget.onApply!();
        } else {
          epubPlayerKey.currentState?.changeStyle(null);
        }
      }
    } catch (_) {
      if (mounted) _error = '保存失败 / Could not save';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: Prefs(),
      builder: (context, _) {
        final prefs = Prefs();
        final profiles = prefs.customCssProfiles;
        final bookKey = prefs.customCssScope(widget.bookKey);
        final selection = prefs.customCssSelection(bookKey);
        final independent = Prefs.forReading(bookKey).usesBookReadingStyle;
        Future<void> change(bool enabled, List<int> indices, int index) =>
            save(() => prefs.saveCustomCssSelection(
                CustomCssSelection(
                    index: index, enabled: enabled, indices: indices),
                bookKey: bookKey));
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text(ModuStrings.text(
                    context,
                    bookKey == null && widget.bookKey != null
                        ? '应用全局 CSS 模板'
                        : '应用 CSS 模板',
                    bookKey == null && widget.bookKey != null
                        ? 'Apply global CSS templates'
                        : 'Apply CSS templates'))),
            Switch(
                key: const ValueKey('custom-css-enabled'),
                value: selection.enabled,
                onChanged: _busy
                    ? null
                    : (v) =>
                        change(v, selection.activeIndices, selection.index))
          ]),
          SettingHelp(
              title: Text(ModuStrings.text(context, "使用方案", "Apply profiles")),
              description: Text(ModuStrings.text(
                  context,
                  "选择即可应用。到“设置 → 阅读 → CSS 设置”编辑方案。",
                  "Select a profile to apply it. Edit profiles in Settings → Reading → CSS."))),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (var i = 0; i < profiles.length; i++)
              if (!profiles[i].isEmpty)
                FilterChip(
                    key: ValueKey('apply-css-$i'),
                    label: Text(profiles[i].name.isEmpty
                        ? (ModuStrings.text(context, '自定义 CSS', 'Custom CSS'))
                        : profiles[i]
                            .localizedName(Localizations.localeOf(context))),
                    selected: selection.activeIndices.contains(i),
                    onSelected: _busy
                        ? null
                        : (v) {
                            final next = selection.activeIndices.toSet();
                            v ? next.add(i) : next.remove(i);
                            change(
                                v ? true : selection.enabled, next.toList(), i);
                          }),
          ]),
          if (bookKey != null)
            TextButton(
                onPressed: _busy
                    ? null
                    : () => save(() => independent
                        ? prefs.saveCustomCssSelection(prefs.customCssSelection(),
                            bookKey: bookKey)
                        : prefs.clearBookCustomCssSelection(bookKey)),
                child: Text(ModuStrings.text(
                    context,
                    independent ? '恢复为默认模板' : '跟随默认模板',
                    independent
                        ? 'Use default templates for this book'
                        : 'Follow default templates'))),
          if (_error != null)
            Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ]);
      });
}
