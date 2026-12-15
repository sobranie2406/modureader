import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/bangumi/bangumi_api.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_common.dart';
import 'package:modu_reader/widgets/settings/setting_help_title.dart';
import 'package:modu_reader/widgets/settings/settings_section.dart';
import 'package:flutter/material.dart';

/// Device-local switch for public Bangumi book information plus an optional
/// personal access token for reading the user's own collection state.
class BangumiSettingsPage extends StatefulWidget {
  const BangumiSettingsPage({super.key});
  @override
  State<BangumiSettingsPage> createState() => _BangumiSettingsPageState();
}

class _BangumiSettingsPageState extends State<BangumiSettingsPage> {
  bool _saving = false;
  final _token = TextEditingController();
  final _apiBase = TextEditingController();
  final _nextBase = TextEditingController();
  final _coverBase = TextEditingController();
  String? _message;
  String? _tokenMessage;
  String? _endpointMessage;

  @override
  void initState() {
    super.initState();
    _apiBase.text = Prefs().bangumiApiBase;
    _nextBase.text = Prefs().bangumiNextBase;
    _coverBase.text = Prefs().bangumiCoverBase;
  }

  @override
  void dispose() {
    _token.dispose();
    _apiBase.dispose();
    _nextBase.dispose();
    _coverBase.dispose();
    super.dispose();
  }

  Future<void> _toggle(bool value) async {
    setState(() => _saving = true);
    try {
      await Prefs().saveBangumiEnabled(value);
      if (mounted) {
        setState(() => _message = ModuStrings.text(context, '已保存', 'Saved'));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _message = ModuStrings.text(
            context, '保存失败，请重试', 'Could not save. Please retry.'));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveToken() async {
    final value = _token.text.trim();
    final valid = value.length >= 8 &&
        value.length <= 256 &&
        RegExp(r'^[\x21-\x7E]+$').hasMatch(value);
    if (!valid) {
      setState(() => _tokenMessage = ModuStrings.text(
          context,
          '令牌格式不正确，请检查后重试。',
          'The token format is invalid. Check it and retry.'));
      return;
    }
    final endpoints = currentBangumiEndpoints();
    if (endpoints.customApi) {
      final confirmed = await confirmBangumi(
        context,
        ModuStrings.text(
            context, '确认将令牌发送到自定义地址？', 'Send the token to a custom address?'),
        Text(ModuStrings.text(
            context,
            '个人访问令牌将发送到 ${endpoints.apiHost}。请确认这是你自己控制并信任的地址；公开短评请求不携带令牌。',
            'Your personal access token will be sent to ${endpoints.apiHost}. Make sure this is your own trusted address; public review requests never carry the token.')),
      );
      if (!confirmed || !mounted) return;
    }
    setState(() {
      _saving = true;
      _tokenMessage = null;
    });
    try {
      await Prefs().saveBangumiAccessToken(value);
      if (mounted) {
        _token.clear();
        setState(() =>
            _tokenMessage = ModuStrings.text(context, '令牌已保存', 'Token saved'));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _tokenMessage = ModuStrings.text(
            context, '保存失败，请重试', 'Could not save. Please retry.'));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _clearToken() async {
    setState(() {
      _saving = true;
      _tokenMessage = null;
    });
    try {
      await Prefs().saveBangumiAccessToken(null);
      if (mounted) {
        _token.clear();
        setState(() => _tokenMessage =
            ModuStrings.text(context, '令牌已清除', 'Token cleared'));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _tokenMessage = ModuStrings.text(
            context, '保存失败，请重试', 'Could not save. Please retry.'));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveEndpoints() async {
    String? api, next, cover;
    try {
      api = normalizeBangumiBase(_apiBase.text);
      next = normalizeBangumiBase(_nextBase.text);
      cover = normalizeBangumiBase(_coverBase.text);
    } on FormatException {
      setState(() => _endpointMessage = ModuStrings.text(
          context,
          '地址格式不正确：仅支持 https://主机[:端口][/路径]，不能带用户名密码、查询参数或片段。',
          'Invalid address. Use https://host[:port][/path] only, without credentials, query or fragment.'));
      return;
    }
    final endpoints = BangumiEndpoints(
      apiBase: api ?? BangumiEndpoints.officialApiBase,
      nextBase: next ?? BangumiEndpoints.officialNextBase,
      coverBase: cover ?? BangumiEndpoints.officialCoverBase,
    );
    if (endpoints.customApi) {
      final confirmed = await confirmBangumi(
        context,
        ModuStrings.text(context, '确认使用自定义 Bangumi API 地址？',
            'Use a custom Bangumi API address?'),
        Text(ModuStrings.text(
            context,
            'API 请求（包括「我的收藏」的个人访问令牌，如果已设置）将发送到 ${endpoints.apiHost}。请只使用你信任并由你控制的自托管地址。',
            'API requests, including your personal access token if set, will be sent to ${endpoints.apiHost}. Only use a self-hosted address you trust and control.')),
      );
      if (!confirmed || !mounted) return;
    }
    setState(() {
      _saving = true;
      _endpointMessage = null;
    });
    try {
      await Prefs()
          .saveBangumiEndpoints(apiBase: api, nextBase: next, coverBase: cover);
      if (mounted) {
        setState(() {
          _apiBase.text = api ?? '';
          _nextBase.text = next ?? '';
          _coverBase.text = cover ?? '';
          _endpointMessage =
              ModuStrings.text(context, '自定义地址已保存', 'Custom endpoints saved');
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _endpointMessage = ModuStrings.text(
            context, '保存失败，请重试', 'Could not save. Please retry.'));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _resetEndpoints() async {
    setState(() {
      _saving = true;
      _endpointMessage = null;
    });
    try {
      await Prefs()
          .saveBangumiEndpoints(apiBase: null, nextBase: null, coverBase: null);
      if (mounted) {
        setState(() {
          _apiBase.clear();
          _nextBase.clear();
          _coverBase.clear();
          _endpointMessage = ModuStrings.text(
              context, '已恢复官方地址', 'Official addresses restored');
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _endpointMessage = ModuStrings.text(
            context, '保存失败，请重试', 'Could not save. Please retry.'));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
            title: Text(
                ModuStrings.text(context, '关联 Bangumi', 'Bangumi connection'))),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child:
                ListView(padding: const EdgeInsets.only(bottom: 20), children: [
              SettingsSection.content(
                title: Text(ModuStrings.text(
                    context, '书籍资料来源', 'Book information source')),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SwitchListTile(
                        key: const ValueKey('bangumi-enable'),
                        contentPadding: EdgeInsets.zero,
                        title: SettingHelp(
                          title: Text(ModuStrings.text(context, '启用 Bangumi 资料',
                              'Enable Bangumi information')),
                          description: Text(ModuStrings.text(
                              context,
                              '开启后，可在书籍详情中按书名和作者搜索 Bangumi 条目，核对版本后关联，查看公开评分、标签、简介、出版信息与公开短评。只读取公开资料，不需要账号或 API Key。',
                              'Search Bangumi by title and author in book details, confirm the edition before linking, and view public ratings, tags, description, publication details and public reviews. Read-only public data; no account or API key is needed.')),
                        ),
                        value: Prefs().bangumiEnabled,
                        onChanged: _saving ? null : _toggle,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        ModuStrings.text(
                            context,
                            '资料来自 Bangumi 官方 API (api.bgm.tv)，公开短评来自 next.bgm.tv，仅用于个人查阅。图片来自 bgm.tv 的封面服务。若无法连接，请检查网络；应用内的「设置 → 高级 → 网络 → HTTP 代理」会用于 Bangumi 请求。',
                            'Information comes from the official Bangumi API (api.bgm.tv) and public short reviews from next.bgm.tv, for personal reference. Covers are served by bgm.tv hosts. If it cannot connect, check your network; the in-app HTTP proxy under Settings → Advanced → Network applies to Bangumi requests.'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        ModuStrings.text(
                            context,
                            '关联、公开资料与公开短评仅保存在本机；已下载的原书同步时，公开资料与公开短评会按原书校验和随书同步，私密书不同步。此开关仅本机生效。',
                            'The association, public details and public reviews stay on this device; when a downloaded original book is synced, public details and reviews travel with its checksum. Private books are excluded. This switch is device-local.'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (_message != null)
                        Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: Text(_message!)),
                    ]),
              ),
              const SizedBox(height: 16),
              SettingsSection.content(
                title: Text(ModuStrings.text(
                    context, '个人收藏（可选）', 'Personal collection (optional)')),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SettingHelp(
                        title: Text(ModuStrings.text(context, 'Bangumi 个人访问令牌',
                            'Bangumi personal access token')),
                        description: Text(ModuStrings.text(
                            context,
                            '填写后可读取你在 Bangumi 的收藏状态、评分与短评，并显示在书籍详情卡片中。只读，不会修改你的收藏。令牌仅保存在本机，不随设置备份或书籍同步；默认只发送给 api.bgm.tv，若设置了自定义 API 地址则会发送到你配置的服务器。可在 next.bgm.tv/demo/access-token 生成。',
                            'When set, your Bangumi collection status, rating and review are shown in the book details card. Read-only; your collection is never modified. The token stays on this device and is excluded from settings backups and book sync. It is only sent to api.bgm.tv by default, or to your configured API address if you set one. Create one at next.bgm.tv/demo/access-token.')),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('bangumi-token'),
                        controller: _token,
                        enabled: !_saving,
                        obscureText: true,
                        autocorrect: false,
                        enableSuggestions: false,
                        maxLength: 256,
                        decoration: InputDecoration(
                          labelText: ModuStrings.text(
                              context, '个人访问令牌', 'Personal access token'),
                          hintText: 'Personal Access Token',
                          counterText: '',
                        ),
                        onSubmitted: (_) => _saving ? null : _saveToken(),
                      ),
                      const SizedBox(height: 8),
                      Wrap(spacing: 8, children: [
                        FilledButton(
                          key: const ValueKey('bangumi-token-save'),
                          onPressed: _saving ? null : _saveToken,
                          child: Text(
                              ModuStrings.text(context, '保存令牌', 'Save token')),
                        ),
                        if (Prefs().bangumiAccessToken.isNotEmpty)
                          TextButton(
                            key: const ValueKey('bangumi-token-clear'),
                            onPressed: _saving ? null : _clearToken,
                            child: Text(ModuStrings.text(
                                context, '清除令牌', 'Clear token')),
                          ),
                      ]),
                      if (_tokenMessage != null)
                        Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(_tokenMessage!)),
                      const SizedBox(height: 8),
                      Text(
                        ModuStrings.text(
                            context,
                            '令牌以本机应用偏好保存（不进入公开短评缓存或同步快照），建议在公用设备上用完即清除。',
                            'The token is stored in local app preferences (never in the public review cache or sync snapshots). Clear it after use on shared devices.'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ]),
              ),
              const SizedBox(height: 16),
              SettingsSection.content(
                title: Text(ModuStrings.text(context, '自定义反向代理（高级，可选）',
                    'Custom reverse proxy (advanced, optional)')),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SettingHelp(
                        title: Text(ModuStrings.text(context, '自建 Bangumi 代理地址',
                            'Self-hosted Bangumi relay')),
                        description: Text(ModuStrings.text(
                            context,
                            '如果你在自己可控的服务器上部署了反向代理，可分别填写 API、短评、封面基础地址；留空即使用官方地址。软件不内置任何镜像或公共代理，不自动测速或切换。地址必须是 HTTPS，不能带用户名密码、查询参数或片段。',
                            'If you run a reverse proxy on a server you control, enter the API, reviews and cover base addresses; leave a field empty to use the official host. No mirrors or public proxies are bundled, and there is no automatic probing or switching. Addresses must be HTTPS without credentials, query or fragment.')),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('bangumi-api-base'),
                        controller: _apiBase,
                        enabled: !_saving,
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        decoration: InputDecoration(
                          labelText: ModuStrings.text(
                              context, 'API 基础地址', 'API base address'),
                          hintText: BangumiEndpoints.officialApiBase,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        key: const ValueKey('bangumi-next-base'),
                        controller: _nextBase,
                        enabled: !_saving,
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        decoration: InputDecoration(
                          labelText: ModuStrings.text(
                              context, '短评基础地址', 'Reviews base address'),
                          hintText: BangumiEndpoints.officialNextBase,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        key: const ValueKey('bangumi-cover-base'),
                        controller: _coverBase,
                        enabled: !_saving,
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        decoration: InputDecoration(
                          labelText: ModuStrings.text(
                              context, '封面基础地址', 'Cover base address'),
                          hintText: BangumiEndpoints.officialCoverBase,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (currentBangumiEndpoints().hasCustom)
                        Text(
                          ModuStrings.text(
                              context,
                              '当前使用自定义地址 · API：${currentBangumiEndpoints().apiHost} · 短评：${currentBangumiEndpoints().nextHost} · 封面：${currentBangumiEndpoints().coverHost}',
                              'Custom endpoints in use · API: ${currentBangumiEndpoints().apiHost} · Reviews: ${currentBangumiEndpoints().nextHost} · Covers: ${currentBangumiEndpoints().coverHost}'),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      const SizedBox(height: 8),
                      Wrap(spacing: 8, children: [
                        FilledButton(
                          key: const ValueKey('bangumi-endpoints-save'),
                          onPressed: _saving ? null : _saveEndpoints,
                          child: Text(ModuStrings.text(
                              context, '保存自定义地址', 'Save custom endpoints')),
                        ),
                        if (currentBangumiEndpoints().hasCustom)
                          TextButton(
                            key: const ValueKey('bangumi-endpoints-reset'),
                            onPressed: _saving ? null : _resetEndpoints,
                            child: Text(ModuStrings.text(context, '恢复官方地址',
                                'Restore official addresses')),
                          ),
                      ]),
                      if (_endpointMessage != null)
                        Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(_endpointMessage!)),
                      const SizedBox(height: 8),
                      Text(
                        ModuStrings.text(
                            context,
                            '指向自定义 API 地址或保存令牌时会再次确认：个人访问令牌会经过你自己的代理，公开短评请求不带凭据。自定义地址仅保存在本机，不随设置备份或书籍同步；书籍卡片会显示当前使用的自定义主机。',
                            'Saving a custom API address or the token asks for confirmation again: your personal access token passes through your own relay, while public review requests carry no credentials. Custom addresses stay on this device, are excluded from settings backups and book sync, and the book card shows the custom hosts in use.'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ]),
              ),
            ]),
          ),
        ),
      );
}
