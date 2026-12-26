import 'package:material_ui/material_ui.dart';

import 'tagdict.dart';

/// 兼容离线内置词库释放入口（纯离线零联网，不再弹窗提醒流量）
Future<String?> confirmAndDownloadTagDict(
  BuildContext context, {
  bool isResume = false,
  bool isUpdate = false,
}) async {
  await TagDictService.initAndCheck();
  return null;
}
