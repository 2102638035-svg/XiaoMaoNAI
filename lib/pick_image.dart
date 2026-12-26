import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'gallery_store.dart';
import 'local_gallery_io.dart';
import 'theme.dart';

/// 一张被选中的图：不管来自服务器/本地图库还是本机文件，统一成字节
typedef PickedImage = ({String name, Uint8List bytes, String? serverPath});

bool get _isDesktop =>
    !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

/// 统一单图选择入口
///
/// 所有"需要读图"的功能（打码、解析元数据、水印…）都走这里，
/// 让用户自己决定是从**我的图库（含本地缓存）**拿，还是从**本机文件/相册**拿。
Future<PickedImage?> pickImage(
  BuildContext context, {
  bool allowServer = true,
}) async {
  if (!context.mounted) return null;
  final src = await _askSource(context, allowServer: allowServer, isMulti: false);
  if (src == 'local') return _fromLocal();
  if (src == 'server' && context.mounted) {
    final list = await _fromGallery(context, multi: false);
    return list.isEmpty ? null : list.first;
  }
  return null;
}

/// 批量选择多张图片（Android 与 Windows 通用）
///
/// 传入 [context] 且 [allowServer] 为 true 时，支持选择「本地文件/相册」或「我的图库多选（含本地缓存）」
Future<List<PickedImage>> pickMultipleImages({
  BuildContext? context,
  bool allowServer = true,
}) async {
  if (context != null && context.mounted && allowServer) {
    final src = await _askSource(context, allowServer: true, isMulti: true);
    if (src == null) return const [];
    if (src == 'server') {
      if (!context.mounted) return const [];
      return _fromGallery(context, multi: true);
    }
  }
  return _fromLocalMulti();
}

Future<String?> _askSource(
  BuildContext context, {
  required bool allowServer,
  required bool isMulti,
}) {
  final localTitle = _isDesktop
      ? (isMulti ? '从电脑本地多选' : '从电脑本地选图')
      : (isMulti ? '从手机相册多选' : '从手机相册选');
  final localSub = _isDesktop
      ? (isMulti ? '支持一次多选电脑里的本地图片' : '读取本机图片，不上传')
      : (isMulti ? '一次多选本机照片，不上传' : '读取本机照片，不上传');
  final galleryTitle = isMulti ? '从我的图库多选' : '从我的图库选';
  final gallerySub = isMulti
      ? '支持按天筛选、全选当天，含超过 3 天的本地缓存图'
      : '已画好的图（含超过 3 天的本地缓存图）';

  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: Cat.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              isMulti ? '批量从哪儿选图' : '从哪儿拿图',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Cat.ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _isDesktop ? '支持本机文件与站内/本地缓存图库' : '手机上就有的图不用先传服务器',
              style: TextStyle(fontSize: 11.5, color: Cat.muted),
            ),
            const SizedBox(height: 16),
            _tile(
              ctx,
              _isDesktop
                  ? Icons.folder_open_rounded
                  : Icons.phone_android_rounded,
              localTitle,
              localSub,
              'local',
            ),
            if (allowServer) ...[
              const SizedBox(height: 10),
              _tile(
                ctx,
                Icons.photo_library_outlined,
                galleryTitle,
                gallerySub,
                'server',
              ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
}

Widget _tile(
    BuildContext ctx, IconData icon, String title, String sub, String value) {
  return Material(
    color: Cat.blushSoft.withValues(alpha: .5),
    borderRadius: BorderRadius.circular(14),
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => Navigator.of(ctx).pop(value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            Icon(icon, size: 20, color: Cat.roseDeep),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: Cat.ink)),
                  const SizedBox(height: 2),
                  Text(sub, style: TextStyle(fontSize: 11, color: Cat.muted)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 20, color: Cat.muted),
          ],
        ),
      ),
    ),
  );
}

Future<PickedImage?> _fromLocal() async {
  try {
    final x = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 4096,
      maxHeight: 4096,
    );
    if (x == null) return null;
    final bytes = await x.readAsBytes();
    return (
      name: x.name.isEmpty ? 'photo.png' : x.name,
      bytes: bytes,
      serverPath: null,
    );
  } catch (_) {
    return null;
  }
}

Future<List<PickedImage>> _fromLocalMulti() async {
  try {
    final files = await ImagePicker().pickMultiImage(
      maxWidth: 4096,
      maxHeight: 4096,
    );
    final out = <PickedImage>[];
    for (final x in files) {
      try {
        final bytes = await x.readAsBytes();
        if (bytes.isEmpty) continue;
        out.add((
          name: x.name.isEmpty ? 'photo.png' : x.name,
          bytes: bytes,
          serverPath: null,
        ));
      } catch (_) {
        // 单张损坏或读取异常时跳过，避免整批丢弃
      }
    }
    return out;
  } catch (_) {
    return const [];
  }
}

Future<Uint8List?> _readEntryBytes(GalleryEntry it) async {
  Future<Uint8List?> readLocal(String? p) async {
    if (p == null || p.isEmpty) return null;
    try {
      final f = File(p);
      if (await f.exists()) {
        final b = await f.readAsBytes();
        if (b.isNotEmpty) return b;
      }
    } catch (_) {}
    return null;
  }

  var bytes = await readLocal(it.displayFullLocal);
  if (bytes != null) return bytes;
  bytes = await readLocal(it.displayFallbackLocal);
  if (bytes != null) return bytes;
  return null;
}

/// 从本地图库单选或多选图片（纯本地离线）
Future<List<PickedImage>> _fromGallery(
  BuildContext context, {
  required bool multi,
}) async {
  final files = await LocalGalleryIO.listLocalImages();
  final entries = files.map((f) {
    final ts = f.lastModifiedSync().millisecondsSinceEpoch ~/ 1000;
    return GalleryEntry(
      id: f.path,
      url: f.path,
      thumb: f.path,
      localFullPath: f.path,
      localThumbPath: f.path,
      createdAt: ts,
      prompt: '',
      params: const {},
      fromServer: false,
    );
  }).toList();
  if (!context.mounted) return const [];
  if (entries.isEmpty) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: Text('本地图库里还没有图片'),
      ));
    return const [];
  }

  final sz = MediaQuery.sizeOf(context);
  final wide = sz.width >= 720;
  List<GalleryEntry>? chosen;
  if (wide) {
    final dlgW = math.min(860.0, sz.width * 0.90);
    final dlgH = math.min(680.0, sz.height * 0.84);
    chosen = await showDialog<List<GalleryEntry>>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Cat.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: SizedBox(
          width: dlgW,
          height: dlgH,
          child: _GalleryPickerSheet(entries: entries, multi: multi, wide: true),
        ),
      ),
    );
  } else {
    chosen = await showModalBottomSheet<List<GalleryEntry>>(
      context: context,
      backgroundColor: Cat.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SizedBox(
        height: MediaQuery.sizeOf(ctx).height * 0.82,
        child: SafeArea(
          top: false,
          child: _GalleryPickerSheet(entries: entries, multi: multi, wide: false),
        ),
      ),
    );
  }

  if (chosen == null || chosen.isEmpty) return const [];
  final out = <PickedImage>[];
  int failed = 0;
  for (final it in chosen) {
    final bytes = await _readEntryBytes(it);
    if (bytes == null || bytes.isEmpty) {
      failed++;
      continue;
    }
    final rawName = it.id.split('/').last.trim();
    out.add((
      name: rawName.isEmpty ? 'gallery_${it.createdAt}.png' : rawName,
      bytes: bytes,
      serverPath: it.displayFullUrl.isEmpty ? null : it.displayFullUrl,
    ));
  }
  if (failed > 0 && context.mounted) {
    final msg = out.isEmpty
        ? '所选图库图片读取失败（服务器可能已过期且本地无缓存）'
        : '有 $failed 张图库图片读取失败，已自动跳过';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }
  return out;
}

class _GalleryPickerSheet extends StatefulWidget {
  final List<GalleryEntry> entries;
  final bool multi;
  final bool wide;

  const _GalleryPickerSheet({
    required this.entries,
    required this.multi,
    required this.wide,
  });

  @override
  State<_GalleryPickerSheet> createState() => _GalleryPickerSheetState();
}

class _GalleryPickerSheetState extends State<_GalleryPickerSheet> {
  late final List<DayGroup<GalleryEntry>> _groups;
  String? _selectedDay;
  final List<String> _pickedOrder = <String>[];
  late final Map<String, GalleryEntry> _byId;

  @override
  void initState() {
    super.initState();
    _groups = GalleryStore.groupByDay<GalleryEntry>(
      widget.entries,
      (it) => it.createdDate,
    );
    _byId = {for (final e in widget.entries) e.id: e};
  }

  List<GalleryEntry> get _visibleItems {
    if (_selectedDay == null) return widget.entries;
    for (final g in _groups) {
      if (g.dayKey == _selectedDay) return g.items;
    }
    return widget.entries;
  }

  void _toggle(String id) {
    setState(() {
      if (_pickedOrder.contains(id)) {
        _pickedOrder.remove(id);
      } else {
        _pickedOrder.add(id);
      }
    });
  }

  void _toggleSelectVisible() {
    final vis = _visibleItems;
    final allIn = vis.isNotEmpty && vis.every((e) => _pickedOrder.contains(e.id));
    setState(() {
      if (allIn) {
        final ids = vis.map((e) => e.id).toSet();
        _pickedOrder.removeWhere(ids.contains);
      } else {
        for (final e in vis) {
          if (!_pickedOrder.contains(e.id)) _pickedOrder.add(e.id);
        }
      }
    });
  }

  void _confirm() {
    final res = _pickedOrder
        .map((id) => _byId[id])
        .whereType<GalleryEntry>()
        .toList();
    Navigator.of(context).pop(res);
  }

  @override
  Widget build(BuildContext context) {
    final vis = _visibleItems;
    final cols = widget.wide ? 5 : 3;
    final allVisPicked =
        vis.isNotEmpty && vis.every((e) => _pickedOrder.contains(e.id));

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.multi ? '从我的图库多选（${widget.entries.length} 张）' : '从我的图库选一张',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Cat.ink,
                  ),
                ),
              ),
              if (widget.multi) ...[
                TextButton(
                  onPressed: vis.isEmpty ? null : _toggleSelectVisible,
                  child: Text(
                    allVisPicked ? '取消全选' : '全选当前 (${vis.length})',
                    style: TextStyle(fontSize: 12.5, color: Cat.roseDeep),
                  ),
                ),
                const SizedBox(width: 4),
                FilledButton.icon(
                  onPressed: _pickedOrder.isEmpty ? null : _confirm,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(104, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  icon: const Icon(Icons.check_rounded, size: 16),
                  label: Text('确认 (${_pickedOrder.length})'),
                ),
              ],
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(Icons.close_rounded, size: 20, color: Cat.muted),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          if (_groups.length > 1) ...[
            const SizedBox(height: 6),
            SizedBox(
              height: 34,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _groups.length + 1,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final isAll = idx == 0;
                  final g = isAll ? null : _groups[idx - 1];
                  final active =
                      isAll ? _selectedDay == null : _selectedDay == g!.dayKey;
                  final label = isAll
                      ? '全部 (${widget.entries.length})'
                      : '${g!.shortLabel} (${g.items.length})';
                  return GestureDetector(
                    onTap: () => setState(
                      () => _selectedDay = isAll ? null : g!.dayKey,
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: active ? Cat.roseDeep : Cat.creamDeep,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: active ? Cat.roseDeep : Cat.line,
                        ),
                      ),
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              active ? FontWeight.w600 : FontWeight.w400,
                          color: active ? Colors.white : Cat.ink,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 10),
          Expanded(
            child: GridView.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: .72,
              ),
              itemCount: vis.length,
              itemBuilder: (_, i) {
                final it = vis[i];
                final pickIdx = _pickedOrder.indexOf(it.id);
                final picked = pickIdx >= 0;
                return GestureDetector(
                  onTap: () {
                    if (widget.multi) {
                      _toggle(it.id);
                    } else {
                      Navigator.of(context).pop(<GalleryEntry>[it]);
                    }
                  },
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          color: Cat.creamDeep,
                          child: it.localFullPath != null
                              ? Image.file(
                                  File(it.localFullPath!),
                                  cacheWidth: 320,
                                  fit: BoxFit.cover,
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),
                      if (picked)
                        Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Cat.roseDeep, width: 2.6),
                            color: Cat.roseDeep.withValues(alpha: 0.14),
                          ),
                        ),
                      if (widget.multi)
                        Positioned(
                          top: 6,
                          right: 6,
                          child: Container(
                            width: 22,
                            height: 22,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: picked ? Cat.roseDeep : Colors.black38,
                              border: Border.all(color: Colors.white, width: 1.5),
                            ),
                            child: picked
                                ? Text(
                                    '${pickIdx + 1}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  )
                                : null,
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          if (widget.multi) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _pickedOrder.isEmpty
                        ? '点击图片多选（按选择顺序导入）'
                        : '已选 ${_pickedOrder.length} 张',
                    style: TextStyle(fontSize: 12.5, color: Cat.muted),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (_pickedOrder.isNotEmpty)
                  TextButton(
                    onPressed: () => setState(() => _pickedOrder.clear()),
                    child: const Text('清空'),
                  ),
                const SizedBox(width: 6),
                FilledButton.icon(
                  onPressed: _pickedOrder.isEmpty ? null : _confirm,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(118, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  icon: const Icon(Icons.check_rounded, size: 17),
                  label: Text('确认导入 (${_pickedOrder.length})'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
