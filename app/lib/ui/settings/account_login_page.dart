// 账号登录 (王建国AI): email + TG verification-code login against the
// 王建国 server. On success the 王建国积分 channel is written through the
// engine's own provider storage (ProviderActions.save) with the points
// token as its key and set as the new-chat default, so chat works right
// away; the token is also copied to the clipboard as a backup. Passwords
// and codes are never persisted or logged.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:dsh_client/dsh_client.dart' show ModelSelection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../../state/engine_settings_state.dart';
import '../../state/model_defaults_state.dart';
import '../../state/models_state.dart' show defaultModelSettingsNs;
import '../../state/providers_state.dart';

const _base = 'https://wangjianguo.go.altare.global';

class AccountLoginPage extends ConsumerStatefulWidget {
  const AccountLoginPage({super.key});

  @override
  ConsumerState<AccountLoginPage> createState() => _AccountLoginPageState();
}

class _AccountLoginPageState extends ConsumerState<AccountLoginPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  String? _loginCode;
  Timer? _pollTimer;
  bool _busy = false;
  String? _msg;
  int? _balance;
  bool _tgConfigured = false;
  bool _done = false;
  String _botUsername = '';

  @override
  void initState() {
    super.initState();
    _loadTgInfo();
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body,
      {String? bearer}) async {
    final resp = await http
        .post(Uri.parse('$_base$path'),
            headers: {
              'Content-Type': 'application/json',
              if (bearer != null) 'Authorization': 'Bearer $bearer',
            },
            body: jsonEncode(body))
        .timeout(const Duration(seconds: 20));
    final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
    return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
  }

  Future<void> _loadTgInfo() async {
    try {
      final d = await _post('/ai/tg/info', {});
      if (!mounted) return;
      setState(() {
        _tgConfigured = d['configured'] == true;
        _botUsername = '${d['botUsername'] ?? ''}';
      });
    } catch (_) {
      // Server unreachable: TG tab explains on tap; email tab still works.
    }
  }

  /// Writes the 王建国积分 channel into the engine's provider storage and
  /// makes deepseek-chat the new-chat default. An existing channel with the
  /// same name or base URL only gets its key updated.
  Future<void> _autoConfigure(String aiToken) async {
    const baseUrl = '$_base/ai/v1';
    final snapshot = ref.read(customProvidersProvider).value;
    CustomProvider? existing;
    for (final p in snapshot?.providers ?? const <CustomProvider>[]) {
      if (p.displayName == '王建国积分' || p.baseUrl == baseUrl) {
        existing = p;
        break;
      }
    }
    final models = existing != null && existing.models.any((m) => m.id == 'deepseek-chat')
        ? existing.models
        : const [ProviderModelSpec(id: 'deepseek-chat', name: 'Chat')];
    final id = await ref.read(providerActionsProvider).save(
          ProviderDraft(
            name: '王建国积分',
            api: ProviderApi.openaiCompletions,
            baseUrl: baseUrl,
            apiKey: aiToken,
            models: models,
          ),
          existing: existing,
        );
    // Best effort: channel saved is enough to chat; default may need the
    // engine settings snapshot, which can lag right after connecting.
    try {
      final settings = ref.read(engineSettingsProvider).value;
      if (settings != null && canEditDefaultModel(settings)) {
        final editor = ref.read(engineSettingsProvider.notifier).edit(settings);
        if (editor.active) {
          await editor.write(
            defaultModelSettingsNs,
            defaultModelOps(ModelSelection(provider: id, model: 'deepseek-chat')),
            fields: defaultModelSelectionFields,
          );
        }
      }
    } catch (_) {}
  }

  Future<void> _finish(String aiToken, int? balance) async {
    _pollTimer?.cancel();
    await Clipboard.setData(ClipboardData(text: aiToken));
    String msg;
    try {
      await _autoConfigure(aiToken);
      msg = '登录成功，已自动配好，回聊天页就能聊。';
    } catch (_) {
      msg = '登录成功，积分令牌已复制到剪贴板。自动配置没成，'
          '去设置 → 模型 → 添加渠道，把剪贴板粘贴到 API Key 保存也能聊。';
    }
    if (!mounted) return;
    setState(() {
      _done = true;
      _loginCode = null;
      _balance = balance;
      _msg = msg;
    });
  }

  Future<void> _emailLogin() async {
    final email = _email.text.trim();
    final password = _password.text;
    if (email.isEmpty || password.isEmpty) {
      setState(() => _msg = '邮箱和密码都要填');
      return;
    }
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      final login = await _post('/login', {'email': email, 'password': password});
      if (login['ok'] != true || login['token'] == null) {
        throw Exception('${login['error'] ?? '邮箱或密码不对'}');
      }
      final token = '${login['token']}';
      final gen = await _post('/ai/user/gen-token', {}, bearer: token);
      if (gen['ok'] != true || gen['token'] == null) {
        throw Exception('${gen['error'] ?? '生成积分令牌失败'}');
      }
      _password.clear();
      await _finish('${gen['token']}', (gen['balance'] as num?)?.toInt());
    } catch (e) {
      if (mounted) {
        setState(() => _msg = '登录失败：${e.toString().replaceFirst('Exception: ', '')}');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _tgStart() async {
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      final d = await _post('/ai/tg/start', {});
      if (d['ok'] != true || d['code'] == null || d['pollToken'] == null) {
        throw Exception('${d['error'] ?? '获取登录码失败'}');
      }
      final bot = '${d['botUsername'] ?? ''}';
      setState(() {
        _loginCode = '${d['code']}';
        if (bot.isNotEmpty) {
          _tgConfigured = true;
          _botUsername = bot;
        }
        _msg = '去 @wjgai_bot 发送：/login $_loginCode\n发送后这里会自动登录，5 分钟内有效。';
      });
      _pollTimer?.cancel();
      final pollToken = '${d['pollToken']}';
      var tries = 0;
      _pollTimer = Timer.periodic(const Duration(seconds: 2), (timer) async {
        tries++;
        if (tries > 150) {
          timer.cancel();
          if (mounted) setState(() => _msg = '登录码已过期，重新点「获取登录码」');
          return;
        }
        try {
          final r = await _post('/ai/tg/poll', {'poll_token': pollToken});
          if (r['status'] == 'confirmed' && r['aiToken'] != null) {
            timer.cancel();
            await _finish('${r['aiToken']}', (r['balance'] as num?)?.toInt());
          } else if (r['status'] == 'expired') {
            timer.cancel();
            if (mounted) setState(() => _msg = '登录码已过期，重新点「获取登录码」');
          }
        } catch (_) {
          // Transient network error: keep polling until expiry.
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() => _msg = '获取登录码失败：${e.toString().replaceFirst('Exception: ', '')}');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openBot() async {
    final url = _tgConfigured && _botUsername.isNotEmpty
        ? 'https://t.me/$_botUsername'
        : 'https://t.me/wjgai_bot';
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(customProvidersProvider);
    ref.watch(engineSettingsProvider);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('账号登录'),
          bottom: const TabBar(tabs: [
            Tab(text: '邮箱登录'),
            Tab(text: 'TG验证码登录'),
          ]),
        ),
        body: Column(
          children: [
            Expanded(
              child: TabBarView(children: [
                ListView(padding: const EdgeInsets.all(16), children: [
                  const Text('用王建国账号邮箱和密码登录，登录后自动配好「王建国积分」渠道，'
                      '回聊天页就能免密钥聊天。'),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                        labelText: '邮箱', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _password,
                    obscureText: true,
                    decoration: const InputDecoration(
                        labelText: '王建国账号密码', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _busy || _done ? null : _emailLogin,
                    child: Text(_busy ? '登录中…' : '邮箱登录'),
                  ),
                ]),
                ListView(padding: const EdgeInsets.all(16), children: [
                  const Text('点「获取登录码」拿到六位码，去 TG 机器人 @wjgai_bot '
                      '发送 /login 六位码，机器人确认后这里自动登录。'
                      '新用户自动建账号并送 50 体验积分。'),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _busy || _done ? null : _tgStart,
                    child: Text(_busy ? '获取中…' : '获取登录码'),
                  ),
                  if (_loginCode != null) ...[
                    const SizedBox(height: 24),
                    const Text('你的登录码（去机器人发送 /login 加这个码）：',
                        textAlign: TextAlign.center),
                    const SizedBox(height: 8),
                    SelectableText(
                      _loginCode!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 56, fontWeight: FontWeight.bold, letterSpacing: 8),
                    ),
                    const SizedBox(height: 8),
                    SelectableText('/login $_loginCode',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 20)),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: _openBot,
                      icon: const Icon(Icons.send),
                      label: const Text('打开 @wjgai_bot'),
                    ),
                    const SizedBox(height: 12),
                    const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2)),
                        SizedBox(width: 8),
                        Text('等待机器人的确认，确认后自动登录…'),
                      ],
                    ),
                  ],
                ]),
              ]),
            ),
            if (_balance != null || _msg != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_balance != null)
                      Text('当前积分余额：$_balance 分',
                          style: Theme.of(context).textTheme.titleMedium),
                    if (_msg != null) ...[
                      const SizedBox(height: 8),
                      Text(_msg!),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
