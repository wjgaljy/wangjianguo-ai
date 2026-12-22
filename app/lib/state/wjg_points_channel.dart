// 王建国积分渠道自修复：已登录积分账号时，保证「王建国积分」渠道存在、
// 密钥是当前积分令牌、且新对话默认模型指向它。登录瞬间引擎设置可能还没
// 加载完，默认模型写入会被跳过，旧会话/旧默认就会停在 deepseek-official
// 报 MISSING_CREDENTIAL；启动时在这里兜底修一次，不用用户手动填密钥。
import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:dsh_client/dsh_client.dart' show ModelSelection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'engine_settings_state.dart';
import 'model_defaults_state.dart';
import 'models_state.dart' show defaultModelSettingsNs;
import 'providers_state.dart';

const wjgPointsBaseUrl = 'https://wangjianguoai.cn/ai/v1';
const wjgPointsChannelName = '王建国积分';
const wjgPointsDefaultModel = 'deepseek-chat';

bool _repairing = false;

/// 已登录但默认模型不是积分渠道时自动修复。返回 true 表示已修好或本来就对，
/// false 表示未登录/引擎未就绪（下次快照变化再试）。
Future<bool> ensureWjgPointsChannel(Ref ref) async {
  if (_repairing) return false;
  final prefs = await SharedPreferences.getInstance();
  final token = prefs.getString('wjg_ai_token');
  if (token == null || token.isEmpty) return false;
  final snapshot = ref.read(customProvidersProvider).value;
  final settings = ref.read(engineSettingsProvider).value;
  if (snapshot == null || !snapshot.supported || settings == null) return false;

  CustomProvider? existing;
  for (final p in snapshot.providers) {
    if (p.displayName == wjgPointsChannelName ||
        p.baseUrl == wjgPointsBaseUrl ||
        p.baseUrl.contains('altare.global') ||
        p.baseUrl.contains('wangjianguoai.cn')) {
      existing = p;
      break;
    }
  }
  final selection = defaultModelSelection(settings);
  // 渠道密钥在引擎里只存引用读不回来，用本地记录的令牌指纹核对：
  // 指纹缺失/不一致说明渠道里可能是旧令牌，必须重写。
  final tokenHash = sha256.convert(utf8.encode(token)).toString();
  final channelOk = existing != null &&
      existing.baseUrl == wjgPointsBaseUrl &&
      existing.models.any((m) => m.id == wjgPointsDefaultModel) &&
      (existing.apiKeyEnv?.isNotEmpty ?? false) &&
      prefs.getString('wjg_channel_token_hash') == tokenHash;
  final defaultOk = existing != null &&
      selection?.provider == existing.id &&
      selection?.model == wjgPointsDefaultModel;
  if (channelOk && defaultOk) return true;
  if (!canEditDefaultModel(settings)) return false;

  _repairing = true;
  try {
    final models = existing != null && existing.models.any((m) => m.id == wjgPointsDefaultModel)
        ? existing.models
        : const [ProviderModelSpec(id: wjgPointsDefaultModel, name: 'Chat')];
    final id = await ref.read(providerActionsProvider).save(
          ProviderDraft(
            name: wjgPointsChannelName,
            api: ProviderApi.openaiCompletions,
            baseUrl: wjgPointsBaseUrl,
            apiKey: token,
            models: models,
          ),
          existing: existing,
        );
    await prefs.setString('wjg_channel_token_hash', tokenHash);
    // 写默认模型时顺手关掉「记住上次选择」，免得旧的 deepseek-official
    // 选择继续覆盖新对话。设置快照可能已过期，重新读一份再写。
    final fresh = ref.read(engineSettingsProvider).value ?? settings;
    if (!canEditDefaultModel(fresh)) return false;
    final editor = ref.read(engineSettingsProvider.notifier).edit(fresh);
    if (!editor.active) return false;
    await editor.write(
      defaultModelSettingsNs,
      defaultModelOps(
        ModelSelection(provider: id, model: wjgPointsDefaultModel),
        rememberLastSelection: canEditDefaultModelMode(fresh) ? false : null,
      ),
      fields: defaultModelSelectionFields,
    );
    return true;
  } catch (_) {
    return false;
  } finally {
    _repairing = false;
  }
}

/// 启动自修复：引擎渠道/设置快照一就绪就检查一次；修复写入会触发快照
/// 变化再跑一遍，届时已对齐直接返回，不会循环写。
final wjgChannelRepairProvider = FutureProvider<bool>((ref) async {
  ref.watch(customProvidersProvider);
  ref.watch(engineSettingsProvider);
  return ensureWjgPointsChannel(ref);
});
