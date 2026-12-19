// 本地逆向学习 (王建国AI): pick your own APK, analyze it on-device, and
// show a plain-Chinese report. Read-only: never modifies, re-signs, or
// bypasses anything in the picked package.
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ApkStudyPage extends StatefulWidget {
const ApkStudyPage({super.key});

@override
State<ApkStudyPage> createState() => _ApkStudyPageState();
}

class _ApkStudyPageState extends State<ApkStudyPage> {
String? _report;
bool _busy = false;

Future<void> _pick() async {
// file_picker 13+: no withData; read bytes via PlatformFile.readAsBytes().
final file = await FilePicker.pickFile(
type: FileType.custom,
allowedExtensions: ['apk'],
);
if (file == null) return;
setState(() {
_busy = true;
_report = null;
});
try {
final bytes = await file.readAsBytes();
final report = await Future(() => _analyze(file.name, bytes));
if (mounted) setState(() => _report = report);
} catch (e) {
if (mounted) setState(() => _report = '分析失败：$e\n确认选的是完整的 APK 文件再试。');
} finally {
if (mounted) setState(() => _busy = false);
}
}

@override
Widget build(BuildContext context) {
return Scaffold(
appBar: AppBar(title: const Text('逆向')),
body: ListView(
padding: const EdgeInsets.all(16),
children: [
const Text(
'本地逆向学习：选自己手机里的 APK，在本机解包分析包名线索、权限、结构、框架、联网地址和危险命令，'
'出中文报告。只读分析，不改包、不重签名、不破卡密。',
),
const SizedBox(height: 16),
FilledButton.icon(
onPressed: _busy? null: _pick,
icon: const Icon(Icons.folder_open),
label: Text(_busy? '分析中…': '选择 APK 开始逆向分析'),
),
if (_report!= null)...[
const SizedBox(height: 16),
SelectableText(_report!),
const SizedBox(height: 12),
OutlinedButton.icon(
onPressed: () async {
await Clipboard.setData(ClipboardData(text: _report!));
if (context.mounted) {
ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('报告已复制')));
}
},
icon: const Icon(Icons.copy),
label: const Text('复制报告'),
),
],
],
),
);
}
}

String _analyze(String name, Uint8List bytes) {
final zip = ZipDecoder().decodeBytes(bytes);
final names = [for (final f in zip.files) f.name];
final dex = names.where((n) => RegExp(r'^classes\d*\.dex$').hasMatch(n)).toList();
final libs = names.where((n) => n.startsWith('lib/') && n.endsWith('.so')).toList();
final abis = {for (final n in libs) n.split('/')[1]};
final framework = names.any((n) => n.contains('libflutter.so'))
? 'Flutter'
: names.any((n) => n.contains('libreactnative') || n.contains('index.android.bundle'))
? 'React Native'
: names.any((n) => n.contains('libunity.so'))
? 'Unity'
: '原生 Android（Kotlin/Java）';

// Permissions and URLs live as plain strings inside the binary manifest
// and dex; a byte scan in both UTF-8 and UTF-16LE finds them read-only.
final permissions = <String>{};
final urls = <String>{};
final danger = <String>{};
const dangerWords = [
'insmod',
'rm -rf',
'su -c',
'chmod 777',
'mount -o',
'dd if=',
'reboot',
'pm uninstall',
'settings put',
];
for (final f in zip.files) {
if (!f.isFile) continue;
if (!(f.name == 'AndroidManifest.xml' || dex.contains(f.name))) continue;
final data = f.content as List<int>;
for (final text in [_latin(data), _utf16(data)]) {
permissions.addAll(
RegExp(r'android\.permission\.[A-Z_]+').allMatches(text).map((m) => m.group(0)!),
);
urls.addAll(
RegExp(r'https?://[A-Za-z0-9._~:/?#\[\]@!$&()*+,;=%-]+')
.allMatches(text)
.map((m) => m.group(0)!)
.where((u) => u.length < 120),
);
for (final w in dangerWords) {
if (text.contains(w)) danger.add(w);
}
}
}
final sortedPerms = permissions.toList()..sort();
final sortedUrls = urls.toList()..sort();
String listOr(List<String> xs, String empty) =>
xs.isEmpty? empty: xs.map((x) => '· $x').join('\n');

return '''

文件：$name（${(bytes.length / 1024 / 1024).toStringAsFixed(1)} MB）
文件总数：${names.length} 个
框架：$framework
代码包 dex：${dex.length} 个（${dex.join('、')}）
原生库 so：${libs.length} 个，架构：${abis.isEmpty? '无': abis.join('、')}
资源文件：${names.where((n) => n.startsWith('res/')).length} 个，assets：${names.where((n) => n.startsWith('assets/')).length} 个
签名文件：${names.where((n) => n.startsWith('META-INF/')).take(5).join('、')}


${listOr(sortedPerms, '没扫到权限字符串')}


${listOr(sortedUrls.take(50).toList(), '没扫到联网地址')}


${danger.isEmpty? '没扫到 insmod、rm -rf 这类危险命令字符串': danger.map((d) => '· $d').join('\n')}

说明：这是本机只读扫描，权限和地址是从包内字符串扫的，可能有个别漏报；要看代码细节，把 APK 放进工作区让 AI 用 apk-local-study 技能深挖。''';
}

String _latin(List<int> data) => latin1.decode(data, allowInvalid: true);

String _utf16(List<int> data) {
final units = <int>[];
for (var i = 0; i + 1 < data.length; i += 2) {
final u = data[i] | (data[i + 1] << 8);
units.add(u == 0? 0x20: u);
}
return String.fromCharCodes(units);
}
