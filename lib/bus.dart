import 'package:flutter/foundation.dart';

/// 跨页面的状态事件总线

/// 历史页点一条 → 出图页收到 → 自动回填 + 切到出图页
final ValueNotifier<String> pendingPrompt = ValueNotifier<String>('');

/// 预设点「应用」→ 出图页选上对应预设
final ValueNotifier<String> pendingPreset = ValueNotifier<String>('');

/// 出图页需要被切到前台（由 Shell 监听）
final ValueNotifier<int> shellTab = ValueNotifier<int>(0);

/// 从图片元数据「套用到出图参数」
/// 键名对应出图页的字段：prompt / negative / steps / scale / seed / width / height / sampler / model
final ValueNotifier<Map<String, dynamic>> pendingParams =
    ValueNotifier<Map<String, dynamic>>(const {});

/// 组合库/法典点「追加正面词」时把文字追到正面提示词后面（不覆盖已有内容）
final ValueNotifier<String> appendToPrompt = ValueNotifier<String>('');

/// 法典点「追加负面词」时把文字追到负面提示词后面（不覆盖已有内容）
final ValueNotifier<String> appendToNegative = ValueNotifier<String>('');

/// 是否处于「通用 OpenAI 兼容接口」备用模式
final ValueNotifier<bool> ownApiMode = ValueNotifier<bool>(false);

/// 用户预设增删改后 +1，出图页监听到就重新拉列表
final ValueNotifier<int> userPresetRev = ValueNotifier<int>(0);

/// 出图保存到本机后 +1，本地图库监听到就刷新
final ValueNotifier<int> localGalleryRev = ValueNotifier<int>(0);

/// 本地历史记录更新后 +1，历史页监听到就刷新
final ValueNotifier<int> localHistoryRev = ValueNotifier<int>(0);

/// 历史页点「在图库定位」→ 图库页自动打开对应路径的图片
final ValueNotifier<String> focusGalleryUrl = ValueNotifier<String>('');

/// 图库页点「对应历史」→ 历史页自动筛选/高亮对应提示词
final ValueNotifier<String> focusHistoryPrompt = ValueNotifier<String>('');

/// 图库/结果页点「发往图生图」→ 出图页自动载入为底图并切到出图页
final ValueNotifier<Uint8List?> pendingInitImage =
    ValueNotifier<Uint8List?>(null);

/// 图库/结果页点「发往工具箱」→ 工具箱自动载入该图片
final ValueNotifier<Uint8List?> pendingToolboxImage =
    ValueNotifier<Uint8List?>(null);

/// 设置页切换「显示词包入口」开关时实时通知出图页刷新
final ValueNotifier<bool> showSnippetsNotifier = ValueNotifier<bool>(false);

/// 设置页点击「新手引导回顾」时 +1，出图页收到后自动重播聚光灯引导
final ValueNotifier<int> replayTourRev = ValueNotifier<int>(0);
