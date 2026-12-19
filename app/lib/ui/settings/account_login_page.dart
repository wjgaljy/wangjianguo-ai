// 账号登录 (王建国AI): email + TG verification-code login against the
// 王建国 server. On success the points token is copied to the clipboard so
// the user can paste it into the prefilled 王建国积分 channel. Passwords
// and codes are never persisted or logged.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

const _base = 'https://wangjianguo.go.altare.global';

class AccountLoginPage extends StatefulWidget {
  const AccountLoginPage({super.key});

  @override
  State<AccountLoginPage> createState() => _AccountLoginPageState();
}

class _AccountLoginPageState extends State<AccountLoginPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _tgId = TextEditingController();
  final _tgCode = TextEditingController();
  bool _busy = false;
  String? _msg;
  int? _balance;
  bool _tgConfigured = false;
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
    _tgId.dispose();
    _tgCode.dispose();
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

  Future<void> _finish(String aiToken, int? balance) async {
    await Clipboard.setData(ClipboardData(text: aiToken));
    if (!mounted) return;
    setState(() {
      _balance = balance;
      _msg = '登录成功，积分令牌已复制到剪贴板。\n'
          '下一步：设置 → 模型 → 添加渠道（名称/Base URL/模型已预填王建国积分），'
          '把剪贴板粘贴到 API Key，保存后回聊天页选 deepseek-chat 就能聊。';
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

  Future<void> _tgLogin() async {
    final tgId = _tgId.text.trim();
    final code = _tgCode.text.trim();
    if (tgId.isEmpty || code.isEmpty) {
      setState(() => _msg = 'TG 数字 ID 和 6 位验证码都要填');
      return;
    }
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      final d = await _post('/ai/tg/login', {'tg_id': tgId, 'code': code});
      if (d['ok'] != true || d['aiToken'] == null) {
        throw Exception('${d['error'] ?? 'TG 登录失败'}');
      }
      _tgCode.clear();
      await _finish('${d['aiToken']}', (d['balance'] as num?)?.toInt());
    } catch (e) {
      if (mounted) {
        setState(() => _msg = '登录失败：${e.toString().replaceFirst('Exception: ', '')}');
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
                  const Text('用王建国账号邮箱和密码登录，登录后自动生成积分令牌并复制，'
                      '粘贴到「王建国积分」渠道的 API Key 就能免密钥聊天。'),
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
                    onPressed: _busy ? null : _emailLogin,
                    child: Text(_busy ? '登录中…' : '邮箱登录'),
                  ),
                ]),
                ListView(padding: const EdgeInsets.all(16), children: [
                  Text(_tgConfigured
                      ? '先打开 TG 机器人 @$_botUsername，私聊发 /code，机器人会回你 6 位验证码和你的 TG 数字 ID，填到下面登录。新用户自动建账号并送 50 体验积分。'
                      : '机器人 @wjgai_bot 已建好。管理员在积分页填好机器人 token 开通后，私聊它发 /code 拿验证码填下面登录；没开通前先用邮箱登录。'),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: _openBot,
                    icon: const Icon(Icons.send),
                    label: Text(_tgConfigured && _botUsername.isNotEmpty
                        ? '打开机器人 @$_botUsername 发 /code'
                        : '打开机器人 @wjgai_bot 发 /code'),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _tgId,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'TG 数字 ID', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _tgCode,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    decoration: const InputDecoration(
                        labelText: '6 位验证码', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: _busy ? null : _tgLogin,
                    child: Text(_busy ? '登录中…' : 'TG验证码登录'),
                  ),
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
