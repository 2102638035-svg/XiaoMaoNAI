import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'bus.dart';
import 'desktop_utils.dart';
import 'save.dart';
import 'store.dart';

/// 统一的纯本地图库目录与出图落盘管理（Android + Windows 跨平台兼容）
class LocalGalleryIO {
  static Future<Directory> galleryDir() async {
    Directory base;
    if (!kIsWeb && Platform.isAndroid) {
      base = (await getExternalStorageDirectory()) ??
          await getApplicationDocumentsDirectory();
    } else {
      base = await getApplicationDocumentsDirectory();
    }
    final out = Directory('${base.path}${Platform.pathSeparator}own_api');
    if (!await out.exists()) {
      await out.create(recursive: true);
    }
    return out;
  }

  /// 将新生成的 PNG 字节保存到本地图库，同时写入元数据 JSON 和本地历史记录
  static Future<File> saveGenerated({
    required Uint8List bytes,
    required String prompt,
    required String negative,
    required String model,
    required int width,
    required int height,
    required int steps,
    required double scale,
    required int seed,
    required String sampler,
    required String noise,
  }) async {
    final dir = await galleryDir();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final file = File('${dir.path}${Platform.pathSeparator}$ts.png');
    await file.writeAsBytes(bytes, flush: true);

    final meta = <String, dynamic>{
      'prompt': prompt,
      'negative': negative,
      'model': model,
      'width': width,
      'height': height,
      'steps': steps,
      'scale': scale,
      'seed': seed,
      'sampler': sampler,
      'noise': noise,
      'time': ts,
      'path': file.path,
    };

    try {
      await File('${file.path}.json')
          .writeAsString(jsonEncode(meta), flush: true);
    } catch (_) {}

    await Store.addLocalHistory(meta);
    localGalleryRev.value++;
    localHistoryRev.value++;

    // 桌面端开启「出图自动保存到本地目录」时顺手导出到用户指定目录
    if (DesktopUtils.isDesktop && Store.autoSaveDesktop) {
      try {
        await saveBytesToGallery(
          bytes,
          prefix: 'xiaomaonai',
          nuclearClean: false,
          category: SaveCategory.gen,
        );
      } catch (_) {}
    }

    return file;
  }

  /// 扫描本地图库中的所有图片文件（按修改时间倒序）
  static Future<List<File>> listLocalImages() async {
    final dir = await galleryDir();
    final files = <File>[];
    if (!await dir.exists()) return files;
    await for (final e in dir.list()) {
      if (e is! File) continue;
      final lower = e.path.toLowerCase();
      if (lower.endsWith('.png') ||
          lower.endsWith('.jpg') ||
          lower.endsWith('.jpeg') ||
          lower.endsWith('.webp')) {
        files.add(e);
      }
    }
    files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    return files;
  }
}
