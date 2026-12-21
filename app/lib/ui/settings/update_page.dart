// 云更新 (王建国AI v10): checks the 王建国 server for a newer build and
// offers 本站直达 / 夸克网盘 download buttons. Server contract:
// GET /ai/app-version.json ->
// {latestVersion, latestBuild?, notes|changelog, downloadUrl, quarkUrl}
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

const _base = 'https://wangjianguo.go.altare.global';

/// Current build shipped in this APK; bump together with pubspec version.
const wjgCurrentVersion = '3.0.0';
const wjgCurrentBuild = 10;

class UpdatePage extends StatefulWidget {
  const UpdatePage({super.key});

  @override
  State<UpdatePage> createState() => _UpdatePageState();
}

class _UpdatePageState extends State<UpdatePage> {
  bool _loading = true;
  String? _error;
  String _latestVersion = '';
  int? _latestBuild;
  String _notes = '';
  String _downloadUrl = '';
  String _quarkUrl = '';
  String? _lastChecked;

  @override
  void initState() {
    super.initState();
    _check();
  }

  bool get _hasUpdate {
    if (_latestVersion.isEmpty) return false;
    final cmp = _compareVersion(_latestVersion, wjgCurrentVersion);
    if (cmp != 0) return cmp > 0;
    return (_latestBuild ?? wjgCurrentBuild) > wjgCurrentBuild;
  }

  static int _compareVersion(String a, String b) {
    List<int> parts(String v) => v
        .trim()
        .replaceFirst(RegExp(r'^[vV]'), '')
        .split('+')
        .first
        .split('.')
        .map((s) => int.tryParse(s.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
    final pa = parts(a);
    final pb = parts(b);
    for (var i = 0; i < pa.length || i < pb.length; i++) {
      final x = i < pa.length ? pa[i] : 0;
      final y = i < pb.length ? pb[i] : 0;
      if (x != y) return x.compareTo(y);
    }
    return 0;
  }

  static String _str(Map<String, dynamic> d, List<String> keys) {
    for (final k in keys) {
      final v = d[k];
      if (v is String && v.trim().isNotEmpty) return v.trim();
      if (v is List && v.isNotEmpty) {
        return v.map((e) => '· $e').join('\n');
      }
    }
    return '';
  }

  Future<void> _check() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      _lastChecked = prefs.getString('wjg_update_last_checked');
      final resp = await http
          .get(Uri.parse('$_base/ai/app-version.json'))
          .timeout(const Duration(seconds: 20));
      if (resp.statusCode != 200) {
        throw Exception('服务器返回 ${resp.statusCode}');
      }
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      if (decoded is! Map<String, dynamic>) {
        throw Exception('服务器返回的数据看不懂');
      }
      final now = DateTime.now();
      final stamp =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} '
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
      await prefs.setString('wjg_update_last_checked', stamp);
      if (!mounted) return;
      setState(() {
        _latestVersion =
            _str(decoded, ['latestVersion', 'version', 'latest']);
        _latestBuild = (decoded['latestBuild'] as num?)?.toInt() ??
            (decoded['versionCode'] as num?)?.toInt();
        _notes = _str(
            decoded, ['notes', 'changelog', 'updateNotes', 'releaseNotes']);
        _downloadUrl =
            _str(decoded, ['downloadUrl', 'apkUrl', 'url', 'download']);
        _quarkUrl =
            _str(decoded, ['quarkUrl', 'quark', 'quarkDownloadUrl']);
        _lastChecked = stamp;
        _loading = false;
        if (_latestVersion.isEmpty) {
          _error = '服务器还没发布版本信息，稍后再试。';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '检查更新失败：连不上服务器或数据异常。\n${e.toString().replaceFirst('Exception: ', '')}';
      });
    }
  }

  Future<void> _open(String url, String label) async {
    if (url.isEmpty) {
      _toast('服务器还没提供$label链接');
      return;
    }
    final uri = Uri.tryParse(url.startsWith('http') ? url : '$_base$url');
    final ok = uri != null &&
        await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) _toast('$label打不开，换个下载方式试试');
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('云更新'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '重新检查',
            onPressed: _loading ? null : _check,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Icon(Icons.system_update, size: 56),
          const SizedBox(height: 12),
          const Center(
            child: Text(
              '王建国AI',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 4),
          const Center(
            child: Text('当前版本 $wjgCurrentVersion (v$wjgCurrentBuild)'),
          ),
          if (_lastChecked != null) ...[
            const SizedBox(height: 4),
            Center(
              child: Text(
                '上次检查：$_lastChecked',
                style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
          ],
          const SizedBox(height: 24),
          if (_loading)
            const Column(
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 12),
                Text('正在检查新版本…'),
              ],
            )
          else if (_error != null)
            Column(
              children: [
                const Icon(Icons.cloud_off, size: 40),
                const SizedBox(height: 8),
                Text(_error!, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton.icon(
                  icon: const Icon(Icons.refresh),
                  label: const Text('重试'),
                  onPressed: _check,
                ),
              ],
            )
          else if (!_hasUpdate)
            const Column(
              children: [
                Icon(Icons.check_circle, size: 40, color: Colors.green),
                SizedBox(height: 8),
                Text('已是最新版本', style: TextStyle(fontSize: 16)),
              ],
            )
          else ...[
            Text(
              '发现新版本 $_latestVersion'
              '${_latestBuild != null ? ' (v$_latestBuild)' : ''}',
              style:
                  const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            if (_notes.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('更新说明',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(_notes),
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              icon: const Icon(Icons.download),
              label: const Text('本站下载（直达）'),
              onPressed: () => _open(_downloadUrl, '本站下载'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.cloud_download),
              label: const Text('夸克网盘下载（大陆免VPN）'),
              onPressed: () => _open(_quarkUrl, '夸克下载'),
            ),
            const SizedBox(height: 12),
            Text(
              '下载后点开安装包，按系统提示覆盖安装即可，账号和积分不会丢。',
              style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}
