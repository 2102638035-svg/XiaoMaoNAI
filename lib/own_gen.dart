import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';

import 'bus.dart';
import 'own_api.dart';
import 'store.dart';
import 'theme.dart';

/// 自带接口出图的完整流程（含进度窗和结果窗）
///
/// 单独放在这里，出图页只调一次，不改动原有出图逻辑。
Future<void> ownApiGenerate({
  required BuildContext context,
  required String prompt,
  required String negative,
  required int width,
  required int height,
  required int steps,
  required double scale,
  required String sampler,
  required String seed,
}) async {
  if (Store.ownApiUrl.trim().isEmpty) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('还没设置接口', style: TextStyle(fontSize: 16)),
        content: const Text('先去「自带接口出图」里填地址和 Key。',
            style: TextStyle(fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
    return;
  }

  // ---- 进度窗 ----
  final status = ValueNotifier<String>('正在连接你的接口…');
  final done = ValueNotifier<bool>(false);
  final errText = ValueNotifier<String?>(null);

  if (context.mounted) {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('用自己的接口出图', style: TextStyle(fontSize: 16)),
        content: ValueListenableBuilder<String>(
          valueListenable: status,
          builder: (_, s, __) => Row(
            children: [
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2, color: Cat.roseDeep),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(s, style: TextStyle(fontSize: 13, color: Cat.ink)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? path;
  String? err;
  try {
    path = await OwnApi.generateAndSave(
      baseUrl: Store.ownApiUrl,
      key: Store.ownApiKey,
      model: Store.ownApiModel,
      prompt: prompt,
      negative: negative,
      width: width,
      height: height,
      passthrough: Store.ownApiPass,
      steps: steps,
      scale: scale,
      sampler: sampler,
      seed: seed,
    );
  } catch (e) {
    err = e.toString().replaceFirst('Exception: ', '');
  }
  done.value = true;
  errText.value = err;

  // 关进度窗
  if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
  status.dispose();

  if (err != null) {
    if (context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('出图失败', style: TextStyle(fontSize: 16)),
          content: Text(err!, style: TextStyle(fontSize: 13, color: Cat.ink)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
    }
    return;
  }

  // ---- 结果窗 ----
  localGalleryRev.value = localGalleryRev.value + 1;
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('出图完成', style: TextStyle(fontSize: 16)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.file(
                File(path!),
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text('图片预览失败',
                      style: TextStyle(fontSize: 12, color: Cat.muted)),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text('已存到手机',
                style: TextStyle(fontSize: 12, color: Cat.ink)),
            const SizedBox(height: 4),
            Text(path,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 10, color: Cat.muted)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            try {
              await OpenFilex.open(path!);
            } catch (_) {}
          },
          child: const Text('打开'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('知道了'),
        ),
      ],
    ),
  );
}
