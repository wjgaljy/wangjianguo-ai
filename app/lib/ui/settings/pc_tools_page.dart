// PC 专属工具 (王建国AI): only shown on desktop (isDesktop), hidden on
// phones. Local file workbench, clipboard helper, screenshot-to-AI,
// embedded terminal. Tray + Ctrl+Shift+W global hotkey live in the
// Windows runner (windows/runner/flutter_window.cpp) and
// lib/desktop/window.dart; wide-screen layout in lib/desktop/ui/.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PcToolsPage extends StatefulWidget {
  const PcToolsPage({super.key});

  @override
  State<PcToolsPage> createState() => _PcToolsPageState();
}

class _PcToolsPageState extends State<PcToolsPage> {
  final _path = TextEditingController();
  final _prefix = TextEditingController();
  final _cmd = TextEditingController();
  List<FileSystemEntity> _entries = const [];
  final Set<String> _checked = {};
  String _clip = '';
  String _termOut = '';
  String _msg = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _path.text = Platform.environment['USERPROFILE'] ??
        Platform.environment['HOME'] ??
        Directory.current.path;
    _list();
  }

  @override
  void dispose() {
    _path.dispose();
    _prefix.dispose();
    _cmd.dispose();
    super.dispose();
  }

  void _say(String m) => setState(() => _msg = m);

  Future<void> _list() async {
    final dir = Directory(_path.text.trim());
    if (!await dir.exists()) {
      _say('文件夹不存在：${dir.path}');
      return;
    }
    try {
      final list = await dir.list().toList();
      list.sort((a, b) {
        final ad = a is Directory ? 0 : 1;
        final bd = b is Directory ? 0 : 1;
        if (ad != bd) return ad - bd;
        return a.path.toLowerCase().compareTo(b.path.toLowerCase());
      });
      setState(() {
        _entries = list;
        _checked.clear();
        _msg = '共 ${list.length} 项。勾选文件可批量重命名/压缩；把文件拖进聊天窗口可让AI分析。';
      });
    } catch (e) {
      _say('读取失败：$e');
    }
  }

  Future<void> _open(String p) async {
    try {
      if (Platform.isWindows) {
        await Process.start('explorer', [p]);
      } else if (Platform.isMacOS) {
        await Process.start('open', [p]);
      } else {
        await Process.start('xdg-open', [p]);
      }
    } catch (e) {
      _say('打开失败：$e');
    }
  }

  Future<void> _batchRename() async {
    final pre = _prefix.text.trim();
    if (pre.isEmpty || _checked.isEmpty) {
      _say('先勾选文件并填写新前缀');
      return;
    }
    var n = 0;
    for (final p in _checked.toList()..sort()) {
      final f = File(p);
      if (!await f.exists()) continue;
      final dir = f.parent.path;
      final name = p.split(Platform.pathSeparator).last;
      final dot = name.lastIndexOf('.');
      final ext = dot > 0 ? name.substring(dot) : '';
      n++;
      try {
        await f.rename('$dir${Platform.pathSeparator}$pre$n$ext');
      } catch (_) {}
    }
    _say('已批量重命名 $n 个文件');
    await _list();
  }

  Future<void> _zipChecked() async {
    if (_checked.isEmpty) {
      _say('先勾选要压缩的文件');
      return;
    }
    if (!Platform.isWindows) {
      _say('压缩目前只支持 Windows（PowerShell）');
      return;
    }
    setState(() => _busy = true);
    final out =
        '${_path.text.trim()}${Platform.pathSeparator}王建国打包-${DateTime.now().millisecondsSinceEpoch}.zip';
    final paths = _checked.map((p) => "'${p.replaceAll("'", "''")}'").join(',');
    final r = await Process.run('powershell', [
      '-NoProfile',
      '-Command',
      "Compress-Archive -Path $paths -DestinationPath '${out.replaceAll("'", "''")}' -Force",
    ]);
    setState(() => _busy = false);
    _say(r.exitCode == 0 ? '已压缩到：$out' : '压缩失败：${r.stderr}');
    await _list();
  }

  Future<void> _readClip() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    setState(() => _clip = d?.text ?? '');
    _say(_clip.isEmpty ? '剪贴板是空的' : '已读取剪贴板，可复制成提问发给AI');
  }

  Future<void> _screenshot() async {
    if (!Platform.isWindows) {
      _say('截图目前只支持 Windows');
      return;
    }
    final dir =
        '${Platform.environment['USERPROFILE'] ?? '.'}${Platform.pathSeparator}Pictures';
    final out =
        '$dir${Platform.pathSeparator}王建国截图-${DateTime.now().millisecondsSinceEpoch}.png';
    // Full-screen capture via .NET; region capture via the system snip UI.
    final script = '''
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
\$b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
\$bmp = New-Object System.Drawing.Bitmap \$b.Width, \$b.Height
\$g = [System.Drawing.Graphics]::FromImage(\$bmp)
\$g.CopyFromScreen(\$b.Location, [System.Drawing.Point]::Empty, \$b.Size)
\$bmp.Save('${out.replaceAll("'", "''")}')
''';
    setState(() => _busy = true);
    final r = await Process.run(
        'powershell', ['-NoProfile', '-Command', script]);
    setState(() => _busy = false);
    if (r.exitCode == 0) {
      await Clipboard.setData(ClipboardData(text: out));
      _say('全屏截图已保存：$out（路径已复制，把图片拖进聊天即可带图提问）');
    } else {
      _say('截图失败：${r.stderr}');
    }
  }

  Future<void> _snip() async {
    try {
      await Process.start('explorer', ['ms-screenclip:']);
      _say('已打开系统区域截图，截完图片在剪贴板里，粘贴进聊天即可');
    } catch (e) {
      _say('打开截图工具失败：$e');
    }
  }

  static const _danger = [
    'del ', 'erase', 'rmdir', 'rd ', 'format', 'shutdown', 'restart',
    'reg delete', 'diskpart', 'cipher /w', 'remove-item', 'rm -',
  ];

  Future<void> _runCmd() async {
    final cmd = _cmd.text.trim();
    if (cmd.isEmpty || _busy) return;
    final lower = cmd.toLowerCase();
    if (_danger.any(lower.contains)) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('危险命令确认'),
          content: Text('这条命令可能删除文件或关机：\n\n$cmd\n\n确定执行？'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('取消')),
            FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('确定执行')),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() {
      _busy = true;
      _termOut = '\$ $cmd\n执行中…';
    });
    try {
      final r = Platform.isWindows
          ? await Process.run('cmd', ['/c', cmd],
              stdoutEncoding: const SystemEncoding(),
              stderrEncoding: const SystemEncoding())
          : await Process.run('sh', ['-c', cmd]);
      setState(() => _termOut =
          '\$ $cmd\n${r.stdout}${r.stderr}\n[退出码 ${r.exitCode}]');
    } catch (e) {
      setState(() => _termOut = '\$ $cmd\n执行失败：$e');
    }
    setState(() => _busy = false);
  }

  Widget _section(String title, List<Widget> children) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    return Scaffold(
      appBar: AppBar(title: const Text('PC专属工具')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          const Text(
            '这些是电脑上才能用/好用的功能，手机版不显示。'
            '系统托盘：关窗口缩到托盘，托盘菜单可唤起/配对手机/检查更新。'
            '全局快捷键 Ctrl+Shift+W 随时唤起窗口。'
            '大屏布局：宽屏自动双栏（会话列表+聊天），拖文件进窗口可让AI分析。',
          ),
          const SizedBox(height: 8),
          Text('当前窗口宽度：${width.toStringAsFixed(0)}px'
              '${width >= 1100 ? '（大屏双栏布局）' : '（拉宽窗口进入大屏布局）'}'),
          if (_msg.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(_msg,
                  style: TextStyle(color: Theme.of(context).colorScheme.primary)),
            ),
          _section('本机文件工作台', [
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _path,
                  decoration: const InputDecoration(
                      labelText: '文件夹路径', border: OutlineInputBorder()),
                  onSubmitted: (_) => _list(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: _list, child: const Text('打开')),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _prefix,
                  decoration: const InputDecoration(
                      labelText: '批量重命名前缀', border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                  onPressed: _batchRename, child: const Text('批量重命名')),
              const SizedBox(width: 8),
              OutlinedButton(
                  onPressed: _busy ? null : _zipChecked,
                  child: const Text('压缩勾选')),
            ]),
            const Divider(),
            ..._entries.take(200).map((e) {
              final name = e.path.split(Platform.pathSeparator).last;
              final isDir = e is Directory;
              return ListTile(
                dense: true,
                leading: Icon(isDir ? Icons.folder : Icons.insert_drive_file),
                title: Text(name, overflow: TextOverflow.ellipsis),
                subtitle: Text(e.path, overflow: TextOverflow.ellipsis),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (!isDir)
                    Checkbox(
                      value: _checked.contains(e.path),
                      onChanged: (v) => setState(() =>
                          v == true ? _checked.add(e.path) : _checked.remove(e.path)),
                    ),
                  IconButton(
                    icon: const Icon(Icons.copy, size: 18),
                    tooltip: '复制路径',
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: e.path));
                      _say('路径已复制：${e.path}');
                    },
                  ),
                ]),
                onTap: () {
                  if (isDir) {
                    _path.text = e.path;
                    _list();
                  } else {
                    _open(e.path);
                  }
                },
              );
            }),
          ]),
          _section('剪贴板助手', [
            Wrap(spacing: 8, children: [
              FilledButton(
                  onPressed: _readClip, child: const Text('读取剪贴板')),
              OutlinedButton(
                onPressed: _clip.isEmpty
                    ? null
                    : () async {
                        await Clipboard.setData(
                            ClipboardData(text: '请处理下面这段内容：\n$_clip'));
                        _say('已复制成提问，粘贴到聊天框发给AI');
                      },
                child: const Text('复制成提问给AI'),
              ),
            ]),
            if (_clip.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SelectableText(
                    _clip.length > 500 ? '${_clip.substring(0, 500)}…' : _clip),
              ),
          ]),
          _section('截图问AI', [
            Wrap(spacing: 8, children: [
              FilledButton(
                  onPressed: _busy ? null : _screenshot,
                  child: const Text('截全屏保存')),
              OutlinedButton(
                  onPressed: _snip, child: const Text('区域截图')),
            ]),
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('全屏截图存到「图片」文件夹；区域截图用系统工具，截完粘贴进聊天带图提问。'),
            ),
          ]),
          _section('本机终端', [
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _cmd,
                  decoration: const InputDecoration(
                      labelText: '命令（在你自己电脑上执行）',
                      border: OutlineInputBorder()),
                  onSubmitted: (_) => _runCmd(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                  onPressed: _busy ? null : _runCmd, child: const Text('执行')),
            ]),
            if (_termOut.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(8),
                color: Colors.black87,
                width: double.infinity,
                child: SelectableText(_termOut,
                    style: const TextStyle(
                        color: Colors.greenAccent,
                        fontFamily: 'monospace',
                        fontSize: 12)),
              ),
          ]),
        ],
      ),
    );
  }
}
