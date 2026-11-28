import 'package:flutter/material.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/kosync/kosync_service.dart';

/// KOReader 进度同步（kosync）设置。
///
/// 默读自己的 WebDAV 同步保持不变，这里额外接入 KOReader 的同步协议，
/// 让 Kindle / Kobo 上的 KOReader 与默读共用同一个阅读进度。
class KosyncSettingPage extends StatefulWidget {
  const KosyncSettingPage({super.key});

  @override
  State<KosyncSettingPage> createState() => _KosyncSettingPageState();
}

class _KosyncSettingPageState extends State<KosyncSettingPage> {
  late final TextEditingController _server;
  late final TextEditingController _username;
  late final TextEditingController _password;
  late final TextEditingController _device;
  bool _enabled = false;
  bool _matchByName = false;
  bool _busy = false;
  String _status = '';

  @override
  void initState() {
    super.initState();
    final settings = KosyncService.instance.settings;
    _server = TextEditingController(
        text: settings.server.isEmpty ? 'https://sync.koreader.rocks' : settings.server);
    _username = TextEditingController(text: settings.username);
    _password = TextEditingController();
    _device = TextEditingController(text: settings.deviceName);
    _enabled = settings.enabled;
    _matchByName = settings.matchByName;
  }

  @override
  void dispose() {
    _server.dispose();
    _username.dispose();
    _password.dispose();
    _device.dispose();
    super.dispose();
  }

  void _toast(String message) {
    if (!mounted) return;
    setState(() => _status = message);
  }

  Future<void> _save() async {
    final savedText = ModuStrings.text(context, '已保存', 'Saved');
    setState(() => _busy = true);
    try {
      await KosyncService.instance.saveSettings(
        server: _server.text,
        username: _username.text,
        deviceName: _device.text,
        enabled: _enabled,
        matchByName: _matchByName,
      );
      _toast(savedText);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _auth({required bool register}) async {
    final server = _server.text.trim();
    final username = _username.text.trim();
    final password = _password.text;
    final missingText = ModuStrings.text(
        context, '请先填写服务器、用户名和密码', 'Fill in server, username and password');
    final registeredText =
        ModuStrings.text(context, '注册成功，已启用', 'Registered and enabled');
    final signedInText =
        ModuStrings.text(context, '登录成功，已启用', 'Signed in and enabled');
    if (server.isEmpty || username.isEmpty || password.isEmpty) {
      _toast(missingText);
      return;
    }
    setState(() => _busy = true);
    try {
      final error = register
          ? await KosyncService.instance.register(server, username, password)
          : await KosyncService.instance.login(server, username, password);
      if (error == null) {
        setState(() {
          _enabled = true;
          _password.clear();
        });
        _toast(register ? registeredText : signedInText);
      } else {
        _toast(error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(ModuStrings.text(
            context, 'KOReader 进度同步', 'KOReader progress sync')),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          SwitchListTile(
            value: _enabled,
            onChanged: (value) {
              setState(() => _enabled = value);
              KosyncService.instance.saveSettings(enabled: value);
            },
            title: Text(ModuStrings.text(
                context, '启用 KOReader 同步', 'Enable KOReader sync')),
            subtitle: Text(ModuStrings.text(
                context,
                '打开书时自动接续其他设备的位置，阅读时上报当前位置',
                'Resume from other devices on open and push progress while reading')),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _server,
                  decoration: InputDecoration(
                    labelText: ModuStrings.text(
                        context, '同步服务器地址', 'Sync server'),
                    hintText: 'https://sync.koreader.rocks',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _username,
                  decoration: InputDecoration(
                    labelText: ModuStrings.text(context, '用户名', 'Username'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _password,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: ModuStrings.text(context, '密码', 'Password'),
                    helperText: ModuStrings.text(context,
                        '仅用于注册/登录，本机只保存校验值', 'Only used to register / sign in'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _device,
                  decoration: InputDecoration(
                    labelText:
                        ModuStrings.text(context, '设备名称', 'Device name'),
                    helperText: ModuStrings.text(context,
                        '在 Kindle 上会显示为这个名称', 'Shown on other devices'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _matchByName,
                  onChanged: (value) => setState(() => _matchByName = value),
                  title: Text(ModuStrings.text(
                      context, '按文件名匹配书籍', 'Match books by filename')),
                  subtitle: Text(ModuStrings.text(
                      context,
                      '与 KOReader 的「文档匹配方式」保持一致；默认按文件内容指纹匹配（更准确）',
                      'Keep the same mode as KOReader. Content fingerprint is more accurate')),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    FilledButton(
                      onPressed: _busy ? null : () => _auth(register: true),
                      child: Text(ModuStrings.text(context, '注册', 'Register')),
                    ),
                    const SizedBox(width: 12),
                    FilledButton.tonal(
                      onPressed: _busy ? null : () => _auth(register: false),
                      child: Text(ModuStrings.text(context, '登录', 'Sign in')),
                    ),
                    const SizedBox(width: 12),
                    TextButton(
                      onPressed: _busy ? null : _save,
                      child: Text(ModuStrings.text(context, '保存', 'Save')),
                    ),
                  ],
                ),
                if (_status.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(_status, style: TextStyle(color: theme.colorScheme.primary)),
                ],
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            child: Text(
              ModuStrings.text(
                context,
                '说明：\n'
                '1. 这里连接的是 KOReader 的 kosync 服务，可以用官方服务器，也可以自建；\n'
                '2. Kindle 的 KOReader 里填入同一个服务器地址和账号即可；\n'
                '3. 两端必须是同一份书籍文件；\n'
                '4. EPUB 按「章节 + 段落」对齐，PDF 只同步百分比。',
                'Notes:\n'
                '1. This connects to a KOReader kosync server (official or self-hosted).\n'
                '2. Use the same server and account in KOReader on your Kindle.\n'
                '3. Both devices must hold the same book file.\n'
                '4. EPUB aligns by chapter and paragraph; PDF syncs percentage only.',
              ),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}
