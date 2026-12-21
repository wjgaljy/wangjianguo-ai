// 智能全网搜索 (王建国AI): queries the 王建国 server search endpoint and
// lists real web results with their sources; "带结果问AI" copies the
// results as a ready-to-paste prompt. Server contract:
// GET /ai/search?q=<关键词> ->
// {ok, results: [{title, snippet|summary, url, source?}]} or {ok:false,error}
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

const _base = 'https://wangjianguo.go.altare.global';

class _Result {
  const _Result({
    required this.title,
    required this.snippet,
    required this.url,
    required this.source,
  });
  final String title;
  final String snippet;
  final String url;
  final String source;
}

class SmartSearchPage extends StatefulWidget {
  const SmartSearchPage({super.key});

  @override
  State<SmartSearchPage> createState() => _SmartSearchPageState();
}

class _SmartSearchPageState extends State<SmartSearchPage> {
  final _input = TextEditingController();
  bool _busy = false;
  bool _searched = false;
  String? _error;
  String _query = '';
  List<_Result> _results = const [];

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  static String _pick(Map<String, dynamic> d, List<String> keys) {
    for (final k in keys) {
      final v = d[k];
      if (v is String && v.trim().isNotEmpty) return v.trim();
    }
    return '';
  }

  Future<void> _search() async {
    final q = _input.text.trim();
    if (q.isEmpty || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _searched = true;
      _error = null;
      _query = q;
      _results = const [];
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('wjg_ai_token');
      final uri = Uri.parse('$_base/ai/search')
          .replace(queryParameters: {'q': q});
      final resp = await http.get(uri, headers: {
        if (token != null && token.isNotEmpty)
          'Authorization': 'Bearer $token',
      }).timeout(const Duration(seconds: 30));
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      if (resp.statusCode != 200) {
        final msg = decoded is Map<String, dynamic>
            ? _pick(decoded, ['error', 'message'])
            : '';
        throw Exception(
            msg.isNotEmpty ? msg : '服务器返回 ${resp.statusCode}');
      }
      final List<dynamic> raw;
      if (decoded is List) {
        raw = decoded;
      } else if (decoded is Map<String, dynamic>) {
        if (decoded['ok'] == false) {
          throw Exception(
              _pick(decoded, ['error', 'message']).ifEmpty('搜索没成功'));
        }
        final list = decoded['results'] ?? decoded['data'] ?? decoded['items'];
        raw = list is List ? list : const [];
      } else {
        raw = const [];
      }
      final results = <_Result>[];
      for (final e in raw) {
        if (e is! Map<String, dynamic>) continue;
        final url = _pick(e, ['url', 'link', 'href']);
        final title = _pick(e, ['title', 'name']);
        if (url.isEmpty && title.isEmpty) continue;
        var source = _pick(e, ['source', 'site', 'domain', 'from']);
        if (source.isEmpty) source = Uri.tryParse(url)?.host ?? '';
        results.add(_Result(
          title: title.ifEmpty(url),
          snippet: _pick(e, ['snippet', 'summary', 'description', 'desc']),
          url: url,
          source: source,
        ));
      }
      if (!mounted) return;
      setState(() {
        _results = results;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '搜索失败：${e.toString().replaceFirst('Exception: ', '')}\n检查网络后再试一次。';
      });
    }
  }

  Future<void> _askAi() async {
    if (_results.isEmpty) return;
    final buf = StringBuffer()
      ..writeln('请根据下面这些全网搜索结果回答我的问题，回答时标注来源链接，'
          '结果里没有的不要编。')
      ..writeln()
      ..writeln('我的问题：$_query')
      ..writeln()
      ..writeln('搜索结果：');
    for (var i = 0; i < _results.length; i++) {
      final r = _results[i];
      buf
        ..writeln('${i + 1}. ${r.title}')
        ..writeln('   摘要：${r.snippet}')
        ..writeln('   来源：${r.source} ${r.url}');
    }
    await Clipboard.setData(ClipboardData(text: buf.toString()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已复制，回聊天粘贴发送就能让AI带来源回答')),
    );
  }

  Future<void> _open(_Result r) async {
    final uri = Uri.tryParse(r.url);
    final ok = uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('这个链接打不开')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('智能全网搜索')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _search(),
                    decoration: InputDecoration(
                      hintText: '输入想查的关键词',
                      prefixIcon: const Icon(Icons.search),
                      border: const OutlineInputBorder(),
                      suffixIcon: _input.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () =>
                                  setState(() => _input.clear()),
                            ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  onPressed: _busy ? null : _search,
                  child: const Text('搜索'),
                ),
              ],
            ),
          ),
          if (_results.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  icon: const Icon(Icons.smart_toy),
                  label: const Text('带结果问AI（复制提示词）'),
                  onPressed: _askAi,
                ),
              ),
            ),
          Expanded(child: _body(context)),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Text(
              '结果来自全网搜索，每条都标注了来源网站，点开可看原文；'
              '内容对不对以原文为准。',
              style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (_busy) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('正在全网搜索…'),
          ],
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 40),
              const SizedBox(height: 8),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton.icon(
                icon: const Icon(Icons.refresh),
                label: const Text('重试'),
                onPressed: _search,
              ),
            ],
          ),
        ),
      );
    }
    if (!_searched) {
      return const Center(child: Text('输入关键词，点搜索查全网'));
    }
    if (_results.isEmpty) {
      return Center(child: Text('没搜到「$_query」的结果，换个关键词试试'));
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      itemCount: _results.length,
      itemBuilder: (context, i) {
        final r = _results[i];
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            title: Text(r.title,
                style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (r.snippet.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(r.snippet),
                ],
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(Icons.link, size: 14),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        r.source.isEmpty ? r.url : '来源：${r.source}',
                        style: TextStyle(
                            fontSize: 12,
                            color:
                                Theme.of(context).colorScheme.primary),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => _open(r),
          ),
        );
      },
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
