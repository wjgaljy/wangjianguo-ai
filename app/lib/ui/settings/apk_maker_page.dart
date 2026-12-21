// 制作APK (王建国AI): template-based APK maker. The server repackages a
// template with the given app name / package / URL; this is NOT a full
// Android Studio and cannot compile custom native code. Server contract:
// GET /ai/make-apk?name=&pkg=&url=&template=webview|blank ->
// {ok:true, downloadUrl} or {ok:false, error}
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

const _base = 'https://wangjianguo.go.altare.global';

class ApkMakerPage extends StatefulWidget {
  const ApkMakerPage({super.key});

  @override
  State<ApkMakerPage> createState() => _ApkMakerPageState();
}

class _ApkMakerPageState extends State<ApkMakerPage> {
  final _name = TextEditingController();
  final _pkg = TextEditingController();
  final _url = TextEditingController();
  String _template = 'webview'; // webview | blank
  bool _busy = false;
  String? _error;
  String _downloadUrl = '';

  @override
  void dispose() {
    _name.dispose();
    _pkg.dispose();
    _url.dispose();
    super.dispose();
  }

  static final _pkgRe =
      RegExp(r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$');

  String? _validate() {
    if (_name.text.trim().isEmpty) return '先填应用名';
    if (!_pkgRe.hasMatch(_pkg.text.trim())) {
      return '包名格式不对，要像 com.example.myapp 这样：'
          '小写字母开头、至少一段点号';
    }
    if (_template == 'webview') {
      final raw = _url.text.trim();
      if (raw.isEmpty) return '网址打包模板要填网址';
      final uri = Uri.tryParse(
          raw.startsWith('http') ? raw : 'https://$raw');
      if (uri == null || !uri.host.contains('.')) {
        return '网址格式不对，要像 https://example.com 这样';
      }
    }
    return null;
  }

  String get _normalizedUrl {
    final raw = _url.text.trim();
    if (raw.isEmpty) return '';
    return raw.startsWith('http') ? raw : 'https://$raw';
  }

  Future<void> _make() async {
    if (_busy) return;
    final problem = _validate();
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _downloadUrl = '';
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('wjg_ai_token');
      final uri = Uri.parse('$_base/ai/make-apk').replace(queryParameters: {
        'name': _name.text.trim(),
        'pkg': _pkg.text.trim(),
        'url': _template == 'webview' ? _normalizedUrl : '',
        'template': _template,
      });
      // Server returns the signed APK binary directly (or JSON error).
      final resp = await http.get(uri, headers: {
        if (token != null && token.isNotEmpty)
          'Authorization': 'Bearer $token',
      }).timeout(const Duration(seconds: 90));
      final isApk = resp.bodyBytes.length > 4 &&
          resp.bodyBytes[0] == 0x50 && resp.bodyBytes[1] == 0x4B;
      if (resp.statusCode != 200 || !isApk) {
        var msg = '';
        try {
          final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
          if (decoded is Map) msg = '${decoded['error'] ?? ''}'.trim();
        } catch (_) {}
        throw Exception(msg.isNotEmpty ? msg : '生成失败，服务器返回 ${resp.statusCode}');
      }
      if (!mounted) return;
      setState(() {
        _downloadUrl = uri.toString();
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '生成失败：${e.toString().replaceFirst('Exception: ', '')}';
      });
    }
  }

  Future<void> _install() async {
    final uri = Uri.tryParse(_downloadUrl);
    final ok = uri != null &&
        await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) _toast('下载链接打不开，复制链接到浏览器试试');
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _silentInstallHelp() async {
    final fileName = _downloadUrl.split('/').last.split('?').first;
    final cmd =
        'su -c "pm install -r /sdcard/Download/${fileName.isEmpty ? 'app.apk' : fileName}"';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('静默安装（需要root）'),
        content: Text(
          '本App没法直接替你执行 su 命令。手机有root的话：\n\n'
          '1. 先点「下载/安装」把安装包下到 Download 文件夹\n'
          '2. 用终端（或MT管理器终端）执行下面这条命令，'
          'root授权弹窗点允许，就能静默装好，不用点系统安装器\n\n'
          '$cmd\n\n'
          '没root就走系统安装器：点「下载/安装」，'
          '按提示允许安装未知应用即可。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('知道了'),
          ),
          FilledButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: cmd));
              if (dialogContext.mounted) {
                Navigator.of(dialogContext).pop();
              }
              if (mounted) _toast('命令已复制');
            },
            child: const Text('复制命令'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hintStyle = TextStyle(
        fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(title: const Text('制作APK')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                '先说清能力边界：这是模板改包版，不是完整的 Android Studio。'
                '只能把现成模板换上你的应用名、包名和网址，'
                '不能写原生代码、不能加自定义功能和权限，'
                '功能以模板为准。生成在服务器上完成，需要联网。',
                style: hintStyle,
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            decoration: const InputDecoration(
              labelText: '应用名',
              hintText: '比如：我的小站',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _pkg,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: '包名',
              hintText: '比如：com.example.myapp',
              helperText: '小写字母开头，至少一段点号；和已装应用重名会覆盖它',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          const Text('选择模板',
              style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                value: 'webview',
                icon: Icon(Icons.language),
                label: Text('网址打包'),
              ),
              ButtonSegment(
                value: 'blank',
                icon: Icon(Icons.crop_square),
                label: Text('空白页'),
              ),
            ],
            selected: {_template},
            onSelectionChanged: _busy
                ? null
                : (s) => setState(() => _template = s.first),
          ),
          const SizedBox(height: 6),
          Text(
            _template == 'webview'
                ? '打开App就全屏显示你填的网址（WebView）。'
                : '打开App是一个空白页，只占个图标和包名。',
            style: hintStyle,
          ),
          if (_template == 'webview') ...[
            const SizedBox(height: 12),
            TextField(
              controller: _url,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: '网址',
                hintText: '比如：https://example.com',
                border: OutlineInputBorder(),
              ),
            ),
          ],
          const SizedBox(height: 20),
          FilledButton.icon(
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.build),
            label: Text(_busy ? '服务器生成中，稍等…' : '生成APK'),
            onPressed: _busy ? null : _make,
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.error_outline, color: Colors.red, size: 20),
                const SizedBox(width: 6),
                Expanded(
                    child: Text(_error!,
                        style: const TextStyle(color: Colors.red))),
              ],
            ),
          ],
          if (_downloadUrl.isNotEmpty) ...[
            const SizedBox(height: 20),
            const Row(
              children: [
                Icon(Icons.check_circle, color: Colors.green),
                SizedBox(width: 6),
                Text('生成成功',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 6),
            SelectableText(_downloadUrl, style: hintStyle),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.install_mobile),
              label: const Text('下载/安装（系统安装器）'),
              onPressed: _install,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.copy),
                    label: const Text('复制下载链接'),
                    onPressed: () async {
                      await Clipboard.setData(
                          ClipboardData(text: _downloadUrl));
                      if (mounted) _toast('下载链接已复制');
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.terminal),
                    label: const Text('静默安装说明'),
                    onPressed: _silentInstallHelp,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              '有root可用 su pm install 静默安装（点上面按钮看命令）；'
              '没root走系统安装器，按提示允许安装未知应用。',
              style: hintStyle,
            ),
          ],
        ],
      ),
    );
  }
}
