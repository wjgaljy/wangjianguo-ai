// 王建国·专属小屋 (王建国AI v9): a cozy self-drawn room homepage.
// Character + furniture are tappable with real state changes; the top bar
// shows the real points balance / sign-in from the 王建国 server.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'account_login_page.dart';

const _base = 'https://wangjianguo.go.altare.global';

const _lines = [
  '欢迎回家，今天想聊点什么？',
  '积分够用吗？签到每天送10分哦。',
  '点台灯可以开关灯，点窗户换昼夜。',
  '邀请好友，双方都有积分拿。',
  '小店买卡密，1元=10积分。',
  '书架上的书都是我攒的编程笔记。',
  '沙发很软，坐下歇会儿吧。',
];

class CottagePage extends StatefulWidget {
  const CottagePage({super.key});

  @override
  State<CottagePage> createState() => _CottagePageState();
}

class _CottagePageState extends State<CottagePage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  bool _night = false;
  bool _lampOn = true;
  bool _sitting = false;
  bool _plantWatered = false;
  String _speech = _lines.first;
  int _lineIdx = 0;
  String? _token;
  int? _balance;
  bool _signedToday = false;
  String _inviteCode = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
        vsync: this, duration: const Duration(seconds: 4))
      ..repeat();
    _load();
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _post(String path,
      {String? bearer}) async {
    final resp = await http
        .post(Uri.parse('$_base$path'),
            headers: {
              'Content-Type': 'application/json',
              if (bearer != null) 'Authorization': 'Bearer $bearer',
            },
            body: '{}')
        .timeout(const Duration(seconds: 20));
    final d = jsonDecode(utf8.decode(resp.bodyBytes));
    return d is Map<String, dynamic> ? d : <String, dynamic>{};
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('wjg_ai_token');
    if (!mounted) return;
    setState(() => _token = token);
    if (token == null || token.isEmpty) return;
    try {
      final d = await _post('/ai/account', bearer: token);
      if (!mounted || d['ok'] != true) return;
      setState(() {
        _balance = (d['balance'] as num?)?.toInt();
        _signedToday = d['signedToday'] == true;
        _inviteCode = '${d['inviteCode'] ?? ''}';
      });
    } catch (_) {}
  }

  Future<void> _signin() async {
    final token = _token;
    if (token == null || _busy) return;
    setState(() => _busy = true);
    try {
      final d = await _post('/ai/signin', bearer: token);
      if (!mounted) return;
      setState(() {
        _speech = d['ok'] == true
            ? '${d['message'] ?? '签到成功，+10积分'}'
            : '${d['error'] ?? '签到没成功'}';
        if (d['balance'] != null) {
          _balance = (d['balance'] as num).toInt();
        }
        _signedToday = true;
      });
    } catch (_) {
      if (mounted) setState(() => _speech = '连不上服务器，检查网络再试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _say(String s) => setState(() => _speech = s);

  @override
  Widget build(BuildContext context) {
    final loggedIn = _token != null && _token!.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('王建国·专属小屋')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                const Icon(Icons.stars, color: Colors.amber),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    loggedIn
                        ? '积分余额：${_balance ?? '…'} 分（1元=10积分）'
                        : '还没登录，登录送10积分',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
                if (!loggedIn)
                  FilledButton(
                    onPressed: () async {
                      await Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => const AccountLoginPage()));
                      _load();
                    },
                    child: const Text('去登录'),
                  )
                else
                  FilledButton(
                    onPressed:
                        (_signedToday || _busy) ? null : _signin,
                    child: Text(_signedToday ? '今日已签到' : '签到+10'),
                  ),
              ],
            ),
          ),
          Expanded(
            child: AnimatedBuilder(
              animation: _anim,
              builder: (context, _) => LayoutBuilder(
                builder: (context, c) {
                  final w = c.maxWidth;
                  final h = c.maxHeight;
                  final t = _anim.value * math.pi * 2;
                  final bob = math.sin(t) * 4;
                  final walkX = _sitting ? 0.0 : math.sin(t / 2) * w * 0.06;
                  return Stack(
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _RoomPainter(
                              night: _night,
                              lampOn: _lampOn,
                              plantWatered: _plantWatered),
                        ),
                      ),
                      // 窗户：昼夜
                      Positioned(
                        left: w * 0.06,
                        top: h * 0.06,
                        width: w * 0.34,
                        height: h * 0.34,
                        child: GestureDetector(
                          onTap: () {
                            setState(() => _night = !_night);
                            _say(_night ? '夜深了，星星出来了。' : '天亮啦，新的一天。');
                          },
                        ),
                      ),
                      // 书架
                      Positioned(
                        right: w * 0.05,
                        top: h * 0.08,
                        width: w * 0.24,
                        height: h * 0.42,
                        child: GestureDetector(
                          onTap: () => _say('书架上是编程笔记，想学逆向去设置里找。'),
                        ),
                      ),
                      // 台灯
                      Positioned(
                        right: w * 0.32,
                        top: h * 0.34,
                        width: w * 0.14,
                        height: h * 0.22,
                        child: GestureDetector(
                          onTap: () {
                            setState(() => _lampOn = !_lampOn);
                            _say(_lampOn ? '灯开了，亮堂堂。' : '灯关了，省点电。');
                          },
                        ),
                      ),
                      // 绿植
                      Positioned(
                        left: w * 0.05,
                        bottom: h * 0.10,
                        width: w * 0.16,
                        height: h * 0.24,
                        child: GestureDetector(
                          onTap: () {
                            setState(() => _plantWatered = !_plantWatered);
                            _say(_plantWatered ? '浇过水了，叶子更绿了。' : '有点渴了，点我浇水。');
                          },
                        ),
                      ),
                      // 沙发
                      Positioned(
                        left: w * 0.30,
                        bottom: h * 0.08,
                        width: w * 0.42,
                        height: h * 0.20,
                        child: GestureDetector(
                          onTap: () {
                            setState(() => _sitting = !_sitting);
                            _say(_sitting ? '坐下歇会儿，慢慢聊。' : '站起来活动活动。');
                          },
                        ),
                      ),
                      // 角色
                      Positioned(
                        left: w * 0.44 + walkX,
                        bottom: h * (_sitting ? 0.16 : 0.10) + bob,
                        width: w * 0.16,
                        height: h * 0.26,
                        child: GestureDetector(
                          onTap: () {
                            _lineIdx = (_lineIdx + 1) % _lines.length;
                            _say(_lines[_lineIdx]);
                          },
                          child: CustomPaint(
                            painter: _CharacterPainter(
                                blink: math.sin(t * 2) > 0.92,
                                sitting: _sitting),
                          ),
                        ),
                      ),
                      // 对话气泡
                      Positioned(
                        left: w * 0.30,
                        right: w * 0.18,
                        top: h * 0.02,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(_speech,
                              style: const TextStyle(
                                  fontSize: 14, color: Colors.black87)),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.shopping_cart),
                    label: const Text('小店买积分'),
                    onPressed: () => launchUrl(
                        Uri.parse('$_base/shop'),
                        mode: LaunchMode.externalApplication),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.group_add),
                    label: const Text('邀请好友'),
                    onPressed: () async {
                      if (_inviteCode.isEmpty) {
                        _say('先登录，邀请码在账号页里。');
                        return;
                      }
                      await Clipboard.setData(ClipboardData(
                          text:
                              '王建国AI邀请你：https://t.me/wjgai_bot?start=inv_$_inviteCode 注册送10积分'));
                      _say('邀请链接已复制，发给朋友吧。');
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RoomPainter extends CustomPainter {
  _RoomPainter(
      {required this.night,
      required this.lampOn,
      required this.plantWatered});
  final bool night;
  final bool lampOn;
  final bool plantWatered;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final wall = Paint()
      ..color = night ? const Color(0xFF2B3350) : const Color(0xFFF3E5D3);
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h * 0.72), wall);
    // 地板透视
    final floor = Paint()
      ..color = night ? const Color(0xFF5A4232) : const Color(0xFFB98A5E);
    final floorPath = Path()
      ..moveTo(0, h)
      ..lineTo(w * 0.08, h * 0.72)
      ..lineTo(w * 0.92, h * 0.72)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(floorPath, floor);
    final plank = Paint()
      ..color = Colors.black.withValues(alpha: 0.12)
      ..strokeWidth = 2;
    for (var i = 1; i < 5; i++) {
      final y = h * (0.72 + i * 0.056);
      canvas.drawLine(Offset(w * 0.08 - i * w * 0.016, y),
          Offset(w * 0.92 + i * w * 0.016, y), plank);
    }
    // 地毯
    canvas.drawOval(
        Rect.fromCenter(
            center: Offset(w * 0.52, h * 0.90),
            width: w * 0.62,
            height: h * 0.13),
        Paint()
          ..color = night ? const Color(0xFF7A4A56) : const Color(0xFFD98E8E));
    // 窗户
    final win = Rect.fromLTWH(w * 0.06, h * 0.06, w * 0.34, h * 0.34);
    canvas.drawRRect(RRect.fromRectAndRadius(win, const Radius.circular(10)),
        Paint()..color = night ? const Color(0xFF16213E) : const Color(0xFFBFE3F2));
    if (night) {
      final star = Paint()..color = Colors.white;
      for (final p in const [
        Offset(0.12, 0.12),
        Offset(0.24, 0.20),
        Offset(0.32, 0.10),
        Offset(0.18, 0.30),
      ]) {
        canvas.drawCircle(Offset(w * p.dx, h * p.dy), 2.2, star);
      }
      canvas.drawCircle(Offset(w * 0.33, h * 0.14), w * 0.035,
          Paint()..color = const Color(0xFFF5E9B8));
    } else {
      canvas.drawCircle(Offset(w * 0.32, h * 0.14), w * 0.045,
          Paint()..color = const Color(0xFFFFD54F));
      canvas.drawOval(
          Rect.fromCenter(
              center: Offset(w * 0.16, h * 0.16),
              width: w * 0.16,
              height: h * 0.05),
          Paint()..color = Colors.white.withValues(alpha: 0.9));
    }
    final frame = Paint()
      ..color = const Color(0xFF8D6E63)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6;
    canvas.drawRRect(
        RRect.fromRectAndRadius(win, const Radius.circular(10)), frame);
    canvas.drawLine(Offset(win.center.dx, win.top),
        Offset(win.center.dx, win.bottom), frame);
    // 王字挂画
    final pic = Rect.fromLTWH(w * 0.46, h * 0.08, w * 0.16, h * 0.20);
    canvas.drawRRect(RRect.fromRectAndRadius(pic, const Radius.circular(6)),
        Paint()..color = const Color(0xFF0A0A0A));
    final tp = TextPainter(
      text: const TextSpan(
          text: '王',
          style: TextStyle(
              color: Colors.white, fontSize: 44, fontWeight: FontWeight.bold)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas,
        Offset(pic.center.dx - tp.width / 2, pic.center.dy - tp.height / 2));
    canvas.drawCircle(Offset(pic.right - 10, pic.bottom - 10), 5,
        Paint()..color = const Color(0xFF00E676));
    // 书架
    final shelf = Rect.fromLTWH(w * 0.71, h * 0.08, w * 0.24, h * 0.42);
    canvas.drawRect(shelf, Paint()..color = const Color(0xFF8D6E63));
    const bookColors = [
      Color(0xFFE57373),
      Color(0xFF64B5F6),
      Color(0xFF81C784),
      Color(0xFFFFD54F),
      Color(0xFFBA68C8),
    ];
    for (var row = 0; row < 3; row++) {
      final y = shelf.top + row * shelf.height / 3;
      for (var i = 0; i < 5; i++) {
        canvas.drawRect(
            Rect.fromLTWH(shelf.left + 8 + i * (shelf.width - 16) / 5,
                y + 8, (shelf.width - 16) / 5 - 4, shelf.height / 3 - 16),
            Paint()..color = bookColors[(i + row) % bookColors.length]);
      }
    }
    // 桌子+台灯
    canvas.drawRect(Rect.fromLTWH(w * 0.60, h * 0.56, w * 0.20, h * 0.03),
        Paint()..color = const Color(0xFF795548));
    canvas.drawRect(Rect.fromLTWH(w * 0.615, h * 0.59, w * 0.02, h * 0.13),
        Paint()..color = const Color(0xFF5D4037));
    canvas.drawRect(Rect.fromLTWH(w * 0.765, h * 0.59, w * 0.02, h * 0.13),
        Paint()..color = const Color(0xFF5D4037));
    if (lampOn) {
      canvas.drawCircle(Offset(w * 0.39 + w * 0.30, h * 0.42), w * 0.16,
          Paint()..color = const Color(0xFFFFECB3).withValues(alpha: 0.45));
    }
    final shade = Path()
      ..moveTo(w * 0.665, h * 0.36)
      ..lineTo(w * 0.715, h * 0.36)
      ..lineTo(w * 0.735, h * 0.46)
      ..lineTo(w * 0.645, h * 0.46)
      ..close();
    canvas.drawPath(
        shade,
        Paint()
          ..color =
              lampOn ? const Color(0xFFFFCA28) : const Color(0xFF9E9E9E));
    canvas.drawRect(Rect.fromLTWH(w * 0.685, h * 0.46, w * 0.01, h * 0.10),
        Paint()..color = const Color(0xFF424242));
    // 沙发
    final sofa = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.30, h * 0.68, w * 0.42, h * 0.20),
        const Radius.circular(18));
    canvas.drawRRect(
        sofa,
        Paint()
          ..color =
              night ? const Color(0xFF4E6E8E) : const Color(0xFF7FB3D5));
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.30, h * 0.68, w * 0.42, h * 0.09),
            const Radius.circular(18)),
        Paint()
          ..color =
              night ? const Color(0xFF3D5A75) : const Color(0xFF5B93B8));
    // 绿植
    canvas.drawRect(Rect.fromLTWH(w * 0.09, h * 0.80, w * 0.08, h * 0.10),
        Paint()..color = const Color(0xFFB5651D));
    final leaf = Paint()
      ..color =
          plantWatered ? const Color(0xFF2E7D32) : const Color(0xFF8FA98F);
    for (final a in [-0.6, -0.25, 0.0, 0.25, 0.6]) {
      canvas.drawOval(
          Rect.fromCenter(
              center: Offset(w * 0.13 + math.sin(a) * w * 0.05,
                  h * 0.74 - math.cos(a) * h * 0.04),
              width: w * 0.045,
              height: h * 0.11),
          leaf);
    }
    if (night && !lampOn) {
      canvas.drawRect(Rect.fromLTWH(0, 0, w, h),
          Paint()..color = Colors.black.withValues(alpha: 0.25));
    }
  }

  @override
  bool shouldRepaint(_RoomPainter old) =>
      old.night != night ||
      old.lampOn != lampOn ||
      old.plantWatered != plantWatered;
}

class _CharacterPainter extends CustomPainter {
  _CharacterPainter({required this.blink, required this.sitting});
  final bool blink;
  final bool sitting;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    // 身体
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.22, h * 0.42, w * 0.56, h * (sitting ? 0.34 : 0.44)),
            const Radius.circular(16)),
        Paint()..color = const Color(0xFF00BFA5));
    // 头（黑底白王风格）
    canvas.drawCircle(Offset(w * 0.5, h * 0.26), w * 0.34,
        Paint()..color = const Color(0xFF0A0A0A));
    final tp = TextPainter(
      text: const TextSpan(
          text: '王',
          style: TextStyle(
              color: Colors.white, fontSize: 30, fontWeight: FontWeight.bold)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(w * 0.5 - tp.width / 2, h * 0.10));
    // 眼睛/腮红
    final eye = Paint()..color = Colors.white;
    if (blink) {
      canvas.drawRect(
          Rect.fromLTWH(w * 0.34, h * 0.36, w * 0.10, 2), eye);
      canvas.drawRect(
          Rect.fromLTWH(w * 0.56, h * 0.36, w * 0.10, 2), eye);
    } else {
      canvas.drawCircle(Offset(w * 0.39, h * 0.37), 3, eye);
      canvas.drawCircle(Offset(w * 0.61, h * 0.37), 3, eye);
    }
    canvas.drawCircle(Offset(w * 0.5 + w * 0.26, h * 0.42), 4,
        Paint()..color = const Color(0xFF00E676));
    // 脚
    if (!sitting) {
      canvas.drawOval(
          Rect.fromCenter(
              center: Offset(w * 0.36, h * 0.94),
              width: w * 0.24,
              height: h * 0.07),
          Paint()..color = const Color(0xFF37474F));
      canvas.drawOval(
          Rect.fromCenter(
              center: Offset(w * 0.64, h * 0.94),
              width: w * 0.24,
              height: h * 0.07),
          Paint()..color = const Color(0xFF37474F));
    }
  }

  @override
  bool shouldRepaint(_CharacterPainter old) =>
      old.blink != blink || old.sitting != sitting;
}
