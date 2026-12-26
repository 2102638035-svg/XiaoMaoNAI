import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'store.dart';
import 'utils/nuclear_strip.dart';

class SaveResult {
  final bool ok;
  final String message;
  final String? savedPath;
  const SaveResult(this.ok, this.message, {this.savedPath});
}

/// 导出与保存来源分类：桌面端按「分类/YYYY-MM-DD/(可选批次子目录)」建文件夹，手机端按独立相册归档
enum SaveCategory {
  gen('出图保存', 'XiaoMaoNAI-出图'),
  gallery('图库下载', 'XiaoMaoNAI-图库'),
  toolbox('图片处理', 'XiaoMaoNAI-图片处理'),
  batch('批量处理', 'XiaoMaoNAI-批量处理'),
  batchZip('批量导出ZIP', 'XiaoMaoNAI-批量处理'),
  prompts('提示词导出', 'XiaoMaoNAI-批量处理');

  final String folderName;
  final String albumName;
  const SaveCategory(this.folderName, this.albumName);
}

String _todayDateStr([DateTime? dt]) {
  final now = dt ?? DateTime.now();
  String p2(int n) => n.toString().padLeft(2, '0');
  return '${now.year}-${p2(now.month)}-${p2(now.day)}';
}

/// 生成批次子文件夹名，例如「批次_233510_12张」
String makeBatchFolderName(int count, {String label = '批次'}) {
  final now = DateTime.now();
  String p2(int n) => n.toString().padLeft(2, '0');
  final hms = '${p2(now.hour)}${p2(now.minute)}${p2(now.second)}';
  return '${label}_${hms}_$count张';
}

/// 获取按「来源分类 / YYYY-MM-DD / (可选子目录)」建好的导出目录
Future<Directory> desktopCategoryDayDir(
  SaveCategory category, {
  String? subFolder,
}) async {
  final root = _isDesktop
      ? await desktopSaveDir()
      : Directory(
          '${(await getApplicationDocumentsDirectory()).path}${Platform.pathSeparator}XiaoMaoNAI',
        );
  final sep = Platform.pathSeparator;
  final dateStr = _todayDateStr();
  final parts = <String>[root.path, category.folderName, dateStr];
  final sf = (subFolder ?? '').trim();
  if (sf.isNotEmpty) {
    parts.add(sf.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_'));
  }
  final dir = Directory(parts.join(sep));
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  return dir;
}

bool get _isDesktop =>
    !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

Future<Directory> desktopSaveDir() async {
  final custom = Store.saveDir.trim();
  if (custom.isNotEmpty) {
    final d = Directory(custom);
    try {
      if (!await d.exists()) await d.create(recursive: true);
      return d;
    } catch (_) {}
  }
  if (Platform.isWindows) {
    final profile = Platform.environment['USERPROFILE'];
    if (profile != null && profile.isNotEmpty) {
      final pic = Directory('$profile\\Pictures\\XiaoMaoNAI');
      if (!await pic.exists()) await pic.create(recursive: true);
      return pic;
    }
  }
  final docs = await getApplicationDocumentsDirectory();
  final dir = Directory('${docs.path}${Platform.pathSeparator}XiaoMaoNAI');
  if (!await dir.exists()) await dir.create(recursive: true);
  return dir;
}

/// 获取当前桌面端保存目录展示路径（不强制创建）
Future<String> currentDesktopSavePath() async {
  final custom = Store.saveDir.trim();
  if (custom.isNotEmpty) return custom;
  final d = await desktopSaveDir();
  return d.path;
}

Future<Uint8List?> _readFileBytes(String? filePath) async {
  if (filePath == null || filePath.isEmpty) return null;
  try {
    final f = File(filePath);
    if (await f.exists()) {
      final b = await f.readAsBytes();
      if (b.isNotEmpty) return b;
    }
  } catch (_) {}
  return null;
}

Future<void> _desktopSeqChain = Future<void>.value();
final Map<String, int> _desktopDirMaxSeq = <String, int>{};

/// 生成按来源分类与日期归档的脱敏文件名与续序号（进程内串行锁防并发重名覆盖）
/// 桌面端结构：`<保存根目录>/<来源分类>/<YYYY-MM-DD>/[<批次子目录>/]YYYY-MM-DD_001.<ext>`
Future<File> _nextCategorizedDesktopFile(
  SaveCategory category,
  String ext, {
  String? subFolder,
}) {
  final comp = Completer<File>();
  _desktopSeqChain = _desktopSeqChain.then((_) async {
    try {
      final dateStr = _todayDateStr();
      final targetDir =
          await desktopCategoryDayDir(category, subFolder: subFolder);
      final key = '${targetDir.path}|$dateStr';
      int maxSeq = _desktopDirMaxSeq[key] ?? 0;
      final re = RegExp('^${RegExp.escape(dateStr)}_(\\d+)\\.');
      try {
        await for (final ent in targetDir.list()) {
          if (ent is File) {
            final bn = ent.path.split(Platform.pathSeparator).last;
            final m = re.firstMatch(bn);
            if (m != null) {
              final v = int.tryParse(m.group(1) ?? '') ?? 0;
              if (v > maxSeq) maxSeq = v;
            }
          }
        }
      } catch (_) {}
      final nextSeq = maxSeq + 1;
      _desktopDirMaxSeq[key] = nextSeq;
      final seq = nextSeq.toString().padLeft(3, '0');
      comp.complete(
        File('${targetDir.path}${Platform.pathSeparator}${dateStr}_$seq.$ext'),
      );
    } catch (e, st) {
      comp.completeError(e, st);
    }
  });
  return comp.future;
}

/// 跨平台保存图片字节：
/// - 默认强制走六重核弹去数据（Fail-Closed：验尸不通过直接拦截，绝不回退写原图）
/// - 桌面端按「来源分类/YYYY-MM-DD/(批次子目录)/YYYY-MM-DD_001.ext」整齐归档
/// - 移动端按来源分相册（「XiaoMaoNAI-出图 / 图库 / 图片处理 / 批量处理」）
Future<SaveResult> saveBytesToGallery(
  Uint8List bytes, {
  String prefix = 'xiaomao',
  StripFormat format = StripFormat.jpg,
  bool nuclearClean = true,
  SaveCategory category = SaveCategory.gen,
  String? subFolder,
}) async {
  try {
    if (bytes.isEmpty) {
      return const SaveResult(false, '图片数据为空');
    }
    Uint8List finalBytes = bytes;
    String ext = format == StripFormat.jpg ? 'jpg' : 'png';
    if (nuclearClean) {
      try {
        finalBytes = await NuclearStrip.clean(bytes, format: format);
      } catch (e) {
        // Fail-Closed：清洗或验尸不通过绝对禁止回退保存原图
        return SaveResult(false, '安全去数据校验未通过，已拦截保存：$e');
      }
    } else {
      final isPng = bytes.length >= 4 &&
          bytes[0] == 0x89 &&
          bytes[1] == 0x50 &&
          bytes[2] == 0x4E &&
          bytes[3] == 0x47;
      ext = isPng ? 'png' : (format == StripFormat.jpg ? 'jpg' : 'png');
    }

    if (_isDesktop) {
      final f = await _nextCategorizedDesktopFile(
        category,
        ext,
        subFolder: subFolder,
      );
      await f.writeAsBytes(finalBytes, flush: true);
      return SaveResult(
        true,
        nuclearClean ? '已安全去数据并保存到：${f.path}' : '已保存到：${f.path}',
        savedPath: f.path,
      );
    }
    var granted = await Gal.hasPermission();
    if (!granted) {
      granted = await Gal.requestPermission();
    }
    if (!granted) {
      return const SaveResult(false, '没有相册权限，去系统设置里给一下');
    }
    final name = nuclearClean
        ? NuclearStrip.randomFileStem(prefix: 'pixiv')
        : '${prefix}_${DateTime.now().millisecondsSinceEpoch}';
    final album = category.albumName;
    await Gal.putImageBytes(
      finalBytes,
      album: album,
      name: name,
    );
    return SaveResult(
      true,
      nuclearClean ? '已六重去数据并存进相册「$album」' : '已存进相册「$album」',
    );
  } catch (e) {
    return SaveResult(false, '保存失败：$e');
  }
}

/// 把图库/出图里的图片存进系统相册（桌面端按来源与日期自动建文件夹）
///
/// 优先直接读本地缓存，本地没有再去服务器取（顺手缓存）；
/// 若服务器已超 3 天清理，仍可降级用本地缓存的缩略图保存。
Future<SaveResult> saveToGallery(
  String path, {
  String preset = '',
  String? fallbackPath,
  String? localFile,
  String? fallbackLocalFile,
  SaveCategory category = SaveCategory.gallery,
  String? subFolder,
}) async {
  try {
    Uint8List? bytes = await _readFileBytes(localFile);
    if (bytes == null && path.isNotEmpty) {
      bytes = await _readFileBytes(path);
    }
    bytes ??= await _readFileBytes(fallbackLocalFile);
    if (bytes == null && fallbackPath != null && fallbackPath.isNotEmpty) {
      bytes = await _readFileBytes(fallbackPath);
    }
    if (bytes == null || bytes.isEmpty) {
      return const SaveResult(false, '未能读取本地图片文件');
    }
    return await saveBytesToGallery(
      bytes,
      prefix: 'xiaomaonai',
      category: category,
      subFolder: subFolder,
    );
  } catch (e) {
    return SaveResult(false, '保存失败：$e');
  }
}

/// 把本机图片文件存进系统相册 / 桌面图片文件夹
Future<SaveResult> saveLocalFileToGallery(
  String filePath, {
  SaveCategory category = SaveCategory.gallery,
  String? subFolder,
}) async {
  try {
    final bytes = await File(filePath).readAsBytes();
    return await saveBytesToGallery(
      bytes,
      prefix: 'xiaomao_own',
      category: category,
      subFolder: subFolder,
    );
  } catch (e) {
    return SaveResult(false, '保存失败：$e');
  }
}
