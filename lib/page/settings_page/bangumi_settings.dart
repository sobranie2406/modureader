import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/bangumi/bangumi_api.dart';
import 'package:modu_reader/service/bangumi/bangumi_oauth.dart';
import 'package:modu_reader/service/bangumi/bangumi_oauth_builtin.dart';
import 'package:modu_reader/service/bangumi/bangumi_oauth_inbox.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_collections_page.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_common.dart';
import 'package:modu_reader/widgets/settings/setting_help_title.dart';
import 'package:modu_reader/widgets/settings/settings_section.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Device-local switch for public Bangumi book information plus an optional
/// personal access token for reading the user's own collection state.
class BangumiSettingsPage extends StatefulWidget {
  const BangumiSettingsPage({super.key, this.apiFactory});
  final BangumiApi Function()? apiFactory;
  @override
  State<BangumiSettingsPage> createState() => _BangumiSettingsPageState();
}

class _BangumiSettingsPageState extends State<BangumiSettingsPage> {
  bool _saving = false;
  bool _advanced = false;
  final _token = TextEditingController();
  final _apiBase = TextEditingController();
  final _nextBase = TextEditingController();
  final _coverBase = TextEditingController();
  final _oauthManual = TextEditingController();
  String? _message;
  String? _tokenMessage;
  String? _tokenCheckMessage;
  String? _endpointMessage;
  String? _oauthMessage;
  bool _oauthBusy = false;
  String? _pendingOAuthState;

  @override
  void initState() {
    super.initState();
    _apiBase.text = Prefs().bangumiApiBase;
    _nextBase.text = Prefs().bangumiNextBase;
    _coverBase.text = Prefs().bangumiCoverBase;
    _pendingOAuthState = Prefs().bangumiOAuthPendingState;
    // A deep-link callback can finish the sign-in while this page is open.
    bangumiOAuthInbox.attach(_onDeepLinkCallback);
  }

  Future<void> _onDeepLinkCallback(String message) async {
    if (!mounted) return;
    setState(() {
      _oauthMessage = message;
      _pendingOAuthState = Prefs().bangumiOAuthPendingState;
    });
  }

  @override
  void dispose() {
    _token.dispose();
    _apiBase.dispose();
    _nextBase.dispose();
    _coverBase.dispose();
    _oauthManual.dispose();
    bangumiOAuthInbox.detach();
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
      // A personal token replaces an OAuth session so it actually takes effect.
      if (Prefs().bangumiOAuthAccessToken.isNotEmpty) {
        await Prefs().saveBangumiOAuthTokens(
            accessToken: '', refreshToken: '', expiresAt: 0, user: '');
      }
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

  Future<void> _checkToken() async {
    final token = await bangumiWriteToken();
    if (token.isEmpty) {
      setState(() => _tokenCheckMessage = ModuStrings.text(context,
          '没有可用的凭据，请先保存令牌或登录 Bangumi。',
          'No credential yet. Save a token or sign in first.'));
      return;
    }
    setState(() {
      _saving = true;
      _tokenCheckMessage = null;
    });
    BangumiApi? api;
    try {
      api = await createBangumiApi();
      final me = await api.me(token);
      if (mounted) {
        setState(() => _tokenCheckMessage = ModuStrings.text(
            context,
            '凭据有效：${me['nickname']} (@${me['username']})',
            'Credential valid: ${me['nickname']} (@${me['username']})'));
      }
    } on BangumiException catch (e) {
      if (mounted) {
        setState(() => _tokenCheckMessage = bangumiPersonalError(context, e));
      }
    } on Exception {
      if (mounted) {
        setState(() => _tokenCheckMessage = ModuStrings.text(
            context, '凭据检查失败，请稍后重试。', 'Could not check the credential. Try again later.'));
      }
    } finally {
      api?.close();
      if (mounted) setState(() => _saving = false);
    }
  }

  BangumiOAuthConfig _oauthConfig() =>
      BangumiOAuthBuiltin.resolved ?? const BangumiOAuthConfig();

  Future<void> _finishOAuth(BangumiOAuth oauth, BangumiOAuthConfig config,
      String code, String state) async {
    final tokens = await oauth.exchangeCode(config, code, state);
    BangumiApi? api;
    try {
      api = await createBangumiApi();
      final me = await api.me(tokens.accessToken);
      await Prefs().saveBangumiOAuthTokens(
        accessToken: tokens.accessToken,
        refreshToken: tokens.refreshToken,
        expiresAt: tokens.expiresIn > 0
            ? DateTime.now().millisecondsSinceEpoch +
                tokens.expiresIn * 1000 -
                60000
            : 0,
        user: '${me['nickname']} (@${me['username']})',
      );
      if (mounted) {
        setState(() {
          _oauthMessage = ModuStrings.text(
              context,
              '已登录 Bangumi：${me['nickname']} (@${me['username']})',
              'Signed in to Bangumi as ${me['nickname']} (@${me['username']})');
          _pendingOAuthState = null;
        });
        _oauthManual.clear();
      }
    } finally {
      api?.close();
    }
  }

  Future<void> _oauthLogin() async {
    if (_oauthBusy) return;
    final config = _oauthConfig();
    if (!config.configured) {
      setState(() => _oauthMessage = ModuStrings.text(context,
          '当前构建未配置 OAuth 应用。',
          'OAuth is not configured in this build.'));
      return;
    }
    setState(() {
      _oauthBusy = true;
      _oauthMessage = null;
    });
    BangumiOAuth? oauth;
    BangumiOAuthCallbackServer? server;
    try {
      oauth = BangumiOAuth(userAgent: await currentBangumiUserAgent());
      final state = bangumiOAuthState();
      _pendingOAuthState = state;
      // The state is persisted so a callback that arrives as a cold start
      // (custom scheme) can still be verified.
      await Prefs().saveBangumiOAuthPendingState(state);
      if (config.loopback) {
        server = BangumiOAuthCallbackServer(config.redirectUri);
        await server.start();
      }
      final opened = await launchUrl(bangumiAuthorizeUri(config, state),
          mode: LaunchMode.externalApplication);
      if (!opened) throw const BangumiException('oauthFailed');
      if (server == null) {
        if (mounted) {
          setState(() => _oauthMessage = ModuStrings.text(
              context,
              '请在浏览器中完成授权，然后把回调地址或授权码粘贴到下方并点“完成授权”。',
              'Finish in the browser, then paste the callback URL or code below and choose Complete authorization.'));
        }
        return;
      }
      final code = await server.waitForCode(state);
      await _finishOAuth(oauth, config, code, state);
      await Prefs().saveBangumiOAuthPendingState('');
    } on BangumiException catch (e) {
      await Prefs().saveBangumiOAuthPendingState('');
      if (mounted) setState(() => _oauthMessage = bangumiError(context, e));
    } on Exception {
      await Prefs().saveBangumiOAuthPendingState('');
      if (mounted) {
        setState(() => _oauthMessage = ModuStrings.text(context,
            'OAuth 登录失败，请稍后重试。', 'OAuth sign-in failed. Try again later.'));
      }
    } finally {
      await server?.close();
      oauth?.close();
      if (mounted) setState(() => _oauthBusy = false);
    }
  }

  Future<void> _completeOAuthManual() async {
    if (_oauthBusy) return;
    final raw = _oauthManual.text.trim();
    if (raw.isEmpty) {
      setState(() => _oauthMessage = ModuStrings.text(
          context, '请先粘贴回调地址或授权码。', 'Paste the callback URL or code first.'));
      return;
    }
    var code = raw;
    var state = _pendingOAuthState ?? Prefs().bangumiOAuthPendingState;
    if (raw.startsWith('http') || raw.contains('code=')) {
      final uri = Uri.tryParse(raw);
      if (uri != null) {
        code = uri.queryParameters['code'] ?? '';
        final parsedState = uri.queryParameters['state'];
        if (parsedState != null && parsedState.isNotEmpty) state = parsedState;
      }
    }
    if (code.isEmpty || code.length > 512 || RegExp(r'\s').hasMatch(code)) {
      setState(() => _oauthMessage = ModuStrings.text(
          context, '回调地址或授权码格式不正确。',
          'The callback URL or authorization code is invalid.'));
      return;
    }
    final config = _oauthConfig();
    if (!config.configured) {
      setState(() => _oauthMessage = ModuStrings.text(context,
          '当前构建未配置 OAuth 应用。',
          'OAuth is not configured in this build.'));
      return;
    }
    setState(() {
      _oauthBusy = true;
      _oauthMessage = null;
    });
    final oauth = BangumiOAuth(userAgent: await currentBangumiUserAgent());
    try {
      await _finishOAuth(oauth, config, code, state);
      await Prefs().saveBangumiOAuthPendingState('');
    } on BangumiException catch (e) {
      await Prefs().saveBangumiOAuthPendingState('');
      if (mounted) setState(() => _oauthMessage = bangumiError(context, e));
    } on Exception {
      await Prefs().saveBangumiOAuthPendingState('');
      if (mounted) {
        setState(() => _oauthMessage = ModuStrings.text(context,
            'OAuth 登录失败，请稍后重试。', 'OAuth sign-in failed. Try again later.'));
      }
    } finally {
      oauth.close();
      if (mounted) setState(() => _oauthBusy = false);
    }
  }

  Future<void> _oauthLogout() async {
    try {
      await Prefs().saveBangumiOAuthTokens(
          accessToken: '', refreshToken: '', expiresAt: 0, user: '');
      if (mounted) {
        setState(() {
          _oauthMessage = ModuStrings.text(
              context, '已退出 Bangumi 登录。', 'Signed out of Bangumi.');
          _pendingOAuthState = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _oauthMessage = ModuStrings.text(
            context, '保存失败，请重试', 'Could not save. Please retry.'));
      }
    }
  }

  Future<void> _showCollections() async {
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => BangumiCollectionsPage(
                apiFactory: widget.apiFactory)));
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
                              '在书籍详情中按书名和作者搜索 Bangumi，核对版本后关联，即可查看评分、简介与短评。无需登录。',
                              'Search Bangumi by title and author from book details, confirm the edition, then link it to see ratings, description and reviews. No account needed.')),
                        ),
                        value: Prefs().bangumiEnabled,
                        onChanged: _saving ? null : _toggle,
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
                            '填写后可查看并修改你的收藏状态、评分、短评与进度。令牌只保存在本机。',
                            'Shows and lets you edit your collection status, rating, review and progress. The token stays on this device.')),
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
                        TextButton.icon(
                          key: const ValueKey('bangumi-token-get'),
                          onPressed: () => launchUrl(
                              Uri.https('next.bgm.tv', '/demo/access-token'),
                              mode: LaunchMode.externalApplication),
                          icon: const Icon(Icons.open_in_new, size: 16),
                          label: Text(ModuStrings.text(
                              context, '前往获取', 'Get a token')),
                        ),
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
                        TextButton(
                          key: const ValueKey('bangumi-check-token'),
                          onPressed: _saving ? null : _checkToken,
                          child: Text(ModuStrings.text(
                              context, '检查凭据', 'Check credential')),
                        ),
                      ]),
                      if (_tokenMessage != null)
                        Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(_tokenMessage!)),
                      if (_tokenCheckMessage != null)
                        Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(_tokenCheckMessage!)),
                    ]),
              ),
              const SizedBox(height: 16),
              SettingsSection.content(
                title: Text(ModuStrings.text(context, '高级', 'Advanced')),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        key: const ValueKey('bangumi-advanced-toggle'),
                        onPressed: () => setState(() => _advanced = !_advanced),
                        icon: Icon(
                            _advanced ? Icons.expand_less : Icons.expand_more,
                            size: 18),
                        label: Text(_advanced
                            ? ModuStrings.text(context, '收起', 'Hide')
                            : ModuStrings.text(context, '自建 Bangumi 代理地址',
                                'Self-hosted Bangumi relay')),
                      ),
                    ),
                    if (_advanced) ...[
                      Text(
                        ModuStrings.text(
                            context,
                            '有自建反向代理时填写，留空使用官方地址；地址须为 HTTPS。',
                            'Fill in only if you run your own reverse proxy; leave empty to use the official hosts. HTTPS only.'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 8),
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
                    ],
                  ],
                ),
              ),

              if (BangumiOAuthBuiltin.configured) ...[
                const SizedBox(height: 16),
                SettingsSection.content(
                  title: Text(ModuStrings.text(
                      context, 'OAuth 登录（可选）', 'OAuth sign-in (optional)')),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SettingHelp(
                        title: Text(ModuStrings.text(context, '使用 Bangumi 账号授权',
                            'Authorize with your Bangumi account')),
                        description: Text(ModuStrings.text(
                            context,
                            '使用 Bangumi 账号登录；授权后会自动返回。',
                            'Sign in with your Bangumi account; you will return here after authorizing.')),
                      ),
                      const SizedBox(height: 8),
                      Wrap(spacing: 8, runSpacing: 4, children: [
                        FilledButton(
                          key: const ValueKey('bangumi-oauth-login'),
                          onPressed: _oauthBusy ? null : _oauthLogin,
                          child: Text(ModuStrings.text(
                              context, '使用 Bangumi 登录', 'Sign in with Bangumi')),
                        ),
                        if (Prefs().bangumiSignedIn)
                          TextButton(
                            key: const ValueKey('bangumi-oauth-logout'),
                            onPressed: _oauthBusy ? null : _oauthLogout,
                            child: Text(ModuStrings.text(
                                context, '退出 OAuth 登录', 'Sign out of OAuth')),
                          ),
                      ]),
                      if (Prefs().bangumiOAuthAccessToken.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(ModuStrings.text(
                              context,
                              '当前 OAuth 登录：${Prefs().bangumiOAuthUser.isEmpty ? '已登录' : Prefs().bangumiOAuthUser}',
                              'Signed in with OAuth: ${Prefs().bangumiOAuthUser.isEmpty ? 'yes' : Prefs().bangumiOAuthUser}')),
                        ),
                      const SizedBox(height: 8),
                      TextField(
                        key: const ValueKey('bangumi-oauth-manual'),
                        controller: _oauthManual,
                        enabled: !_oauthBusy,
                        autocorrect: false,
                        decoration: InputDecoration(
                          labelText: ModuStrings.text(context,
                              '手动粘贴回调地址或授权码', 'Paste callback URL or code'),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          key: const ValueKey('bangumi-oauth-complete'),
                          onPressed: _oauthBusy ? null : _completeOAuthManual,
                          child: Text(ModuStrings.text(
                              context, '完成授权', 'Complete authorization')),
                        ),
                      ),
                      if (_oauthMessage != null) Text(_oauthMessage!),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              SettingsSection.content(
                title: Text(ModuStrings.text(
                    context, '我的 Bangumi 收藏', 'My Bangumi collections')),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    key: const ValueKey('bangumi-open-collections'),
                    onPressed: _showCollections,
                    icon: const Icon(Icons.collections_bookmark_outlined, size: 18),
                    label: Text(ModuStrings.text(
                        context, '打开我的 Bangumi 收藏', 'Open my Bangumi collections')),
                  ),
                ),
              ),
            ]),
          ),
        ),
      );
}
