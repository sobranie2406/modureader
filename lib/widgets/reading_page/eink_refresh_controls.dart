import 'package:modu_reader/widgets/settings/setting_help_title.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:flutter/material.dart';
import 'document_panel_widgets.dart';

/// Shared by text and original-page reading menus in E-Ink mode.
class EinkRefreshControls extends StatefulWidget {
  const EinkRefreshControls(
      {super.key, required this.supported, required this.refresh});
  final Future<bool> supported;
  final Future<bool> Function() refresh;

  @override
  State<EinkRefreshControls> createState() => _EinkRefreshControlsState();
}

class _EinkRefreshControlsState extends State<EinkRefreshControls> {
  bool? _supported;
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    widget.supported.then((value) {
      if (mounted) setState(() => _supported = value);
    }).catchError((Object _) {
      if (mounted) setState(() => _supported = false);
    });
  }

  void _error() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ModuStrings.text(context, '刷新操作失败，请重试',
            'Refresh operation failed. Please retry.'))));
  }

  Future<void> _setInterval(int pages) async {
    setState(() => _busy = true);
    try {
      await Prefs().setEInkRefreshPages(pages);
    } catch (_) {
      _error();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refresh() async {
    setState(() => _busy = true);
    try {
      if (!await widget.refresh()) _error();
    } catch (_) {
      _error();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _supported == true && !_busy;
    final pages = Prefs().eInkRefreshPages;
    return DocumentControlRow(
      label: ModuStrings.text(context, '刷新', 'Refresh'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        OutlinedButton.icon(
          onPressed: enabled ? _refresh : null,
          icon: const Icon(Icons.refresh),
          label: Text(ModuStrings.text(context, '立即刷新', 'Refresh now')),
        ),
        if (_supported == true) ...[
          SettingHelpTitle(
            title:
                ModuStrings.text(context, '每几页自动全刷', 'Full refresh interval'),
            description: ModuStrings.text(
                context,
                '文字按翻屏计数，扫描书按原页计数。连续翻页停止后刷新。',
                'Counts text screens or original document pages. Waits for rapid turns to stop.'),
          ),
          Wrap(spacing: 6, children: [
            for (final value in {0, 5, 10, 20, 30, pages})
              ChoiceChip(
                label: Text(value == 0
                    ? ModuStrings.text(context, '关闭', 'Off')
                    : '$value'),
                selected: pages == value,
                onSelected: enabled ? (_) => _setInterval(value) : null,
              ),
          ]),
        ] else
          Text(
              _supported == null
                  ? ModuStrings.text(context, '正在检测墨水屏刷新接口…',
                      'Checking E-Ink refresh support…')
                  : ModuStrings.text(context, '此设备未提供受支持的墨水屏刷新接口，请使用系统刷新功能',
                      'No supported E-Ink refresh interface. Use the system refresh control.'),
              style: Theme.of(context).textTheme.bodySmall),
      ]),
    );
  }
}
