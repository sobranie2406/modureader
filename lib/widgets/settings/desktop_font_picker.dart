import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/models/font_model.dart';

class DesktopFontButton extends StatelessWidget {
  const DesktopFontButton({super.key, required this.onSelected});
  final ValueChanged<FontModel>? onSelected;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: ModuStrings.text(context, '选择电脑字体', 'Choose installed font'),
        icon: const Icon(Icons.computer),
        onPressed: onSelected == null
            ? null
            : () async {
                final family = await showDialog<String>(
                    context: context,
                    builder: (_) => const _DesktopFontPicker());
                if (context.mounted && family != null) {
                  onSelected!(FontModel.device(family));
                }
              },
      );
}

class _DesktopFontPicker extends StatefulWidget {
  const _DesktopFontPicker();
  @override
  State<_DesktopFontPicker> createState() => _DesktopFontPickerState();
}

class _DesktopFontPickerState extends State<_DesktopFontPicker> {
  static const _channel = MethodChannel('com.modu.reader/desktop_fonts');
  late final _families = _listFamilies();
  String _query = '';

  Future<List<String>> _listFamilies() async {
    final names = await _channel.invokeListMethod<String>('listFamilies');
    return (names ?? const <String>[])
        .where((name) => FontModel.deviceFamily('device:$name') != null)
        .toSet()
        .toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  @override
  Widget build(BuildContext context) {
    String t(String zh, String en) => ModuStrings.text(context, zh, en);
    return AlertDialog(
      title: Text(t('选择电脑字体', 'Choose installed font')),
      content: SizedBox(
          width: 400,
          height: 360,
          child: Column(children: [
            TextField(
              autofocus: true,
              decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  labelText: t('搜索字体', 'Search fonts')),
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
            Expanded(
                child: FutureBuilder<List<String>>(
              future: _families,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                      child: Text(
                          t('无法读取电脑字体', 'Could not list installed fonts')));
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final matches = snapshot.data!
                    .where((name) => name.toLowerCase().contains(_query))
                    .toList();
                if (matches.isEmpty) {
                  return Center(child: Text(t('没有找到字体', 'No matching fonts')));
                }
                return ListView.builder(
                  itemCount: matches.length,
                  itemBuilder: (context, i) => ListTile(
                    title: Text(matches[i],
                        style: TextStyle(fontFamily: matches[i])),
                    onTap: () => Navigator.pop(context, matches[i]),
                  ),
                );
              },
            )),
          ])),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel))
      ],
    );
  }
}
