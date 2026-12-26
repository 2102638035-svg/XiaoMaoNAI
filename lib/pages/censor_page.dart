import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../local_gallery_io.dart';
import '../save.dart';
import '../theme.dart';
import '../utils/nuclear_strip.dart';

/// 一张待打码的图：各自有自己的选区，互不影响
class _Item {
  _Item({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
  final List<Rect> rects = <Rect>[];
  Uint8List? done;

  ui.Image? _decoded;
  Future<ui.Image?>? _job;

  Future<ui.Image?> decode() {
    if (_decoded != null) return Future<ui.Image?>.value(_decoded);
    return _job ??= () async {
      try {
        final codec = await ui.instantiateImageCodec(bytes);
        final f = await codec.getNextFrame();
        _decoded = f.image;
        return _decoded;
      } catch (_) {
        return null;
      }
    }();
  }

  void dispose() {
    _decoded?.dispose();
    _decoded = null;
    _job = null;
  }
}

/// 批量打码：列出一堆图，一张张画选区，每张互不影响
class CensorPage extends StatefulWidget {
  const CensorPage({super.key});

  @override
  State<CensorPage> createState() => _CensorPageState();
}

class _CensorPageState extends State<CensorPage> {
  final List<_Item> _items = <_Item>[];
  int _cur = 0;
  Rect? _dragging;
  Offset? _dragStart;
  int _block = 18;
  bool _busy = false;
  String _hint = '';

  _Item? get _item =>
      _items.isEmpty ? null : _items[_cur.clamp(0, _items.length - 1)];
  List<_Item> get _finished =>
      _items.where((e) => e.done != null).toList(growable: false);

  @override
  void dispose() {
    for (final it in _items) {
      it.dispose();
    }
    super.dispose();
  }

  // ---------------- 添加 ----------------

  Future<void> _add() async {
    final how = await showModalBottomSheet<String>(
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
              Text('添加图片',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Cat.ink)),
              const SizedBox(height: 16),
              _choose(ctx, Icons.phone_android_rounded, '从手机相册选（可多选）',
                  '本机照片，不上传', 'local'),
              const SizedBox(height: 10),
              _choose(ctx, Icons.cloud_outlined, '从本地图库选', '已经画好的图',
                  'server'),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (how == 'local') await _addLocal();
    if (how == 'server') await _addServer();
  }

  Widget _choose(
      BuildContext ctx, IconData icon, String title, String sub, String v) {
    return Material(
      color: Cat.blushSoft.withValues(alpha: .5),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.of(ctx).pop(v),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Icon(icon, size: 20, color: Cat.roseDeep),
              const SizedBox(width: 12),
              Column(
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
              const Spacer(),
              Icon(Icons.chevron_right_rounded, size: 20, color: Cat.muted),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _addLocal() async {
    setState(() => _busy = true);
    try {
      final xs = await ImagePicker().pickMultiImage(
        maxWidth: 4096,
        maxHeight: 4096,
      );
      var n = 0;
      for (final x in xs) {
        final b = await x.readAsBytes();
        _items.add(_Item(
            name: x.name.isEmpty ? 'photo_${_items.length + 1}.png' : x.name,
            bytes: b));
        n++;
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        if (n > 0) _cur = _items.length - n;
        _hint = n > 0 ? '加了 $n 张' : '';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _hint = '读取失败：$e';
      });
    }
  }

  Future<void> _addServer() async {
    setState(() => _busy = true);
    List<File> files;
    try {
      files = await LocalGalleryIO.listLocalImages();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _hint = e.toString();
      });
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (files.isEmpty) {
      setState(() => _hint = '本地图库是空的');
      return;
    }
    final sel = <String>{};
    final picked = await showModalBottomSheet<List<String>>(
      context: context,
      backgroundColor: Cat.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (c2, setSt) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(children: [
                  Text('从本地图库选图（可多选）',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Cat.ink)),
                  const Spacer(),
                  Text('已选 ${sel.length}',
                      style: TextStyle(fontSize: 12, color: Cat.roseDeep)),
                ]),
                const SizedBox(height: 12),
                SizedBox(
                  height: 300,
                  child: GridView.builder(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: .72,
                    ),
                    itemCount: files.length,
                    itemBuilder: (_, i) {
                      final f = files[i];
                      final on = sel.contains(f.path);
                      return GestureDetector(
                        onTap: () => setSt(() {
                          if (on) {
                            sel.remove(f.path);
                          } else {
                            sel.add(f.path);
                          }
                        }),
                        child: Stack(fit: StackFit.expand, children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.file(
                              f,
                              fit: BoxFit.cover,
                              cacheWidth: 240,
                            ),
                          ),
                          if (on)
                            Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                border:
                                    Border.all(color: Cat.roseDeep, width: 2.6),
                                color: Cat.roseDeep.withValues(alpha: .18),
                              ),
                            ),
                        ]),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: sel.isEmpty
                        ? null
                        : () => Navigator.of(c2).pop(sel.toList()),
                    child:
                        Text(sel.isEmpty ? '至少选一张' : '确定（${sel.length} 张）'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (picked == null || picked.isEmpty) return;
    setState(() => _busy = true);
    var n = 0;
    for (final p in picked) {
      try {
        final b = await File(p).readAsBytes();
        if (b.isEmpty) continue;
        _items.add(_Item(name: p.split(Platform.pathSeparator).last, bytes: b));
        n++;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (n > 0) _cur = _items.length - n;
      _hint = n > 0 ? '加了 $n 张' : '未能读取选中的图片';
    });
  }

  // ---------------- 处理 ----------------

  Future<void> _runOne() async {
    final it = _item;
    if (it == null) return;
    if (it.rects.isEmpty) {
      setState(() => _hint = '这张还没画选区');
      return;
    }
    setState(() {
      _busy = true;
      _hint = '处理中…';
    });
    try {
      final ok = await _bake(it);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _hint = ok ? '这张好了' : '这张失败';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _hint = '失败：$e';
      });
    }
  }

  Future<bool> _bake(_Item it) async {
    final src = await it.decode();
    if (src == null) return false;
    final out = await _censor(src, it.rects, _block);
    final png = await out.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) return false;
    it.done = png.buffer.asUint8List();
    return true;
  }

  Future<void> _runAll() async {
    if (_items.isEmpty) return;
    setState(() {
      _busy = true;
      _hint = '';
    });
    var ok = 0, skip = 0, fail = 0;
    for (var i = 0; i < _items.length; i++) {
      final it = _items[i];
      if (it.rects.isEmpty) {
        skip++;
        continue;
      }
      if (!mounted) return;
      setState(() {
        _cur = i;
        _hint = '正在打码 ${i + 1} / ${_items.length}';
      });
      try {
        final good = await _bake(it);
        if (good) {
          ok++;
        } else {
          fail++;
        }
      } catch (_) {
        fail++;
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _hint = '完成 $ok 张' +
          (skip > 0 ? '，$skip 张没画选区已跳过' : '') +
          (fail > 0 ? '，$fail 张失败' : '');
    });
  }

  Future<ui.Image> _censor(ui.Image src, List<Rect> rects, int block) async {
    final w = src.width;
    final h = src.height;
    final raw = await src.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (raw == null) throw Exception('读不到像素');
    final px = Uint8List.fromList(raw.buffer.asUint8List());
    final b = block.clamp(4, 128);

    for (final nr in rects) {
      final x0 = (nr.left * w).floor().clamp(0, w);
      final y0 = (nr.top * h).floor().clamp(0, h);
      final x1 = (nr.right * w).ceil().clamp(0, w);
      final y1 = (nr.bottom * h).ceil().clamp(0, h);
      if (x1 - x0 < 2 || y1 - y0 < 2) continue;

      for (var by = y0; by < y1; by += b) {
        for (var bx = x0; bx < x1; bx += b) {
          final bw = (bx + b > x1) ? x1 - bx : b;
          final bh = (by + b > y1) ? y1 - by : b;
          var sr = 0, sg = 0, sb = 0, sa = 0, n = 0;
          for (var yy = 0; yy < bh; yy++) {
            var o = ((by + yy) * w + bx) * 4;
            for (var xx = 0; xx < bw; xx++) {
              sr += px[o];
              sg += px[o + 1];
              sb += px[o + 2];
              sa += px[o + 3];
              n++;
              o += 4;
            }
          }
          if (n == 0) continue;
          final ar = sr ~/ n, ag = sg ~/ n, ab = sb ~/ n, aa = sa ~/ n;
          for (var yy = 0; yy < bh; yy++) {
            var o = ((by + yy) * w + bx) * 4;
            for (var xx = 0; xx < bw; xx++) {
              px[o] = ar;
              px[o + 1] = ag;
              px[o + 2] = ab;
              px[o + 3] = aa;
              o += 4;
            }
          }
        }
      }
    }

    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(px, w, h, ui.PixelFormat.rgba8888, done.complete);
    return done.future;
  }

  // ---------------- 导出 ----------------

  String _stem(_Item it) {
    final base = it.name.split('/').last;
    final dot = base.lastIndexOf('.');
    return dot > 0 ? base.substring(0, dot) : base;
  }

  Future<void> _saveAll() async {
    final list = _finished;
    if (list.isEmpty) {
      setState(() => _hint = '还没有打好码的图');
      return;
    }
    setState(() {
      _busy = true;
      _hint = '正在存相册…';
    });
    var ok = 0;
    try {
      final batchSub = list.length > 1
          ? makeBatchFolderName(list.length, label: '打码批次')
          : null;
      for (final it in list) {
        final r = await saveBytesToGallery(
          it.done!,
          prefix: 'censored_${_stem(it)}',
          format: StripFormat.png,
          nuclearClean: false,
          category: SaveCategory.toolbox,
          subFolder: batchSub,
        );
        if (r.ok) ok++;
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _hint = '已保存 $ok 张到「${SaveCategory.toolbox.folderName}」';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _hint = '存相册失败：$e';
      });
    }
  }

  Future<void> _zipAll() async {
    final list = _finished;
    if (list.isEmpty) {
      setState(() => _hint = '还没有打好码的图');
      return;
    }
    setState(() {
      _busy = true;
      _hint = '正在打包…';
    });
    try {
      final ar = Archive();
      var i = 0;
      for (final it in list) {
        i++;
        final nm =
            'censored_${i.toString().padLeft(3, '0')}_${_stem(it)}.png';
        ar.addFile(ArchiveFile(nm, it.done!.length, it.done!));
      }
      final data = ZipEncoder().encode(ar);
      Directory? extDir;
      if (Platform.isAndroid) {
        try {
          extDir = await getExternalStorageDirectory();
        } catch (_) {}
      }
      final baseDir = extDir ?? await getApplicationDocumentsDirectory();
      final dir = Directory('${baseDir.path}${Platform.pathSeparator}XiaoMaoNAI打码');
      if (!await dir.exists()) await dir.create(recursive: true);
      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(RegExp(r'[:.]'), '-')
          .substring(0, 19);
      final f = File('${dir.path}/censored_$stamp.zip');
      await f.writeAsBytes(data, flush: true);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _hint = '';
      });
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Cat.card,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text('打包好了（${list.length} 张）',
              style: const TextStyle(fontSize: 16)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${(data.length / 1024 / 1024).toStringAsFixed(1)} MB',
                  style: TextStyle(fontSize: 12.5, color: Cat.muted)),
              const SizedBox(height: 8),
              SelectableText(f.path,
                  style: TextStyle(
                      fontSize: 11,
                      color: Cat.ink,
                      fontFamily: 'monospace')),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: f.path));
                Navigator.pop(ctx);
              },
              child: const Text('复制路径'),
            ),
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('好')),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _hint = '打包失败：$e';
      });
    }
  }

  // ---------------- UI ----------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_items.isEmpty ? '批量打码' : '批量打码 · ${_items.length} 张'),
        actions: [
          IconButton(
            onPressed: _busy ? null : _add,
            icon: const Icon(Icons.add_photo_alternate_outlined, size: 21),
            tooltip: '添加图片',
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: _items.isEmpty ? _empty() : _body(),
      ),
    );
  }

  Widget _empty() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.blur_on_rounded, size: 46, color: Cat.blush),
            const SizedBox(height: 16),
            Text('批量打码',
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Cat.ink)),
            const SizedBox(height: 8),
            Text(
              '加几张图进来，一张一张画选区，\n每张的框互不影响。\n手机相册和本地图库都能选，图片全程在本地处理。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: Cat.muted, height: 1.9),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _busy ? null : _add,
              icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
              label: Text(_busy ? '读取中…' : '添加图片'),
            ),
            if (_hint.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(_hint,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: Cat.danger)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _body() {
    final it = _item!;
    return Column(
      children: [
        _strip(),
        Expanded(child: _editor(it)),
        _bottomBar(it),
      ],
    );
  }

  Widget _strip() {
    return Container(
      height: 84,
      color: Cat.card,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        itemCount: _items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final it = _items[i];
          final on = i == _cur;
          return GestureDetector(
            onTap: () => setState(() => _cur = i),
            child: Stack(
              children: [
                Container(
                  width: 56,
                  height: 68,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: on ? Cat.roseDeep : Cat.line,
                      width: on ? 2.2 : 1,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Image.memory(it.bytes, fit: BoxFit.cover),
                ),
                if (it.done != null)
                  Positioned(
                    right: 2,
                    bottom: 2,
                    child: Container(
                      padding: const EdgeInsets.all(1.5),
                      decoration: BoxDecoration(
                        color: Cat.success,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Icon(Icons.check_rounded,
                          size: 11, color: Colors.white),
                    ),
                  ),
                if (it.rects.isNotEmpty)
                  Positioned(
                    left: 2,
                    top: 2,
                    child: Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: Cat.roseDeep,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text('${it.rects.length}',
                          style: const TextStyle(
                              fontSize: 9,
                              color: Colors.white,
                              fontWeight: FontWeight.w700)),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _editor(_Item it) {
    return Padding(
      padding: const EdgeInsets.all(10),
      child: FutureBuilder<ui.Image?>(
        future: it.decode(),
        builder: (context, snap) {
          final img = snap.data;
          if (img == null) {
            return Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Cat.roseDeep)),
              ),
            );
          }
          return LayoutBuilder(builder: (context, box) {
            final iw = img.width.toDouble();
            final ih = img.height.toDouble();
            final scale = (box.maxWidth / iw < box.maxHeight / ih)
                ? box.maxWidth / iw
                : box.maxHeight / ih;
            final dw = iw * scale;
            final dh = ih * scale;
            final ox = (box.maxWidth - dw) / 2;
            final oy = (box.maxHeight - dh) / 2;

            Offset toNorm(Offset p) => Offset(
                  ((p.dx - ox) / dw).clamp(0.0, 1.0),
                  ((p.dy - oy) / dh).clamp(0.0, 1.0),
                );

            return GestureDetector(
              onPanStart: (d) {
                final s = toNorm(d.localPosition);
                setState(() {
                  _dragStart = s;
                  _dragging = Rect.fromPoints(s, s);
                });
              },
              onPanUpdate: (d) {
                final s = _dragStart;
                if (s == null) return;
                setState(() {
                  _dragging = Rect.fromPoints(s, toNorm(d.localPosition));
                });
              },
              onPanEnd: (_) {
                final r = _dragging;
                setState(() {
                  _dragging = null;
                  _dragStart = null;
                  if (r != null && r.width * dw > 6 && r.height * dh > 6) {
                    it.rects.add(r);
                    it.done = null;
                  }
                });
              },
              child: Stack(
                children: [
                  Positioned(
                    left: ox,
                    top: oy,
                    width: dw,
                    height: dh,
                    child: Image.memory(it.done ?? it.bytes, fit: BoxFit.fill),
                  ),
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _MaskPainter(
                        rects: it.rects,
                        dragging: _dragging,
                        dw: dw,
                        dh: dh,
                        ox: ox,
                        oy: oy,
                      ),
                    ),
                  ),
                ],
              ),
            );
          });
        },
      ),
    );
  }

  Widget _bottomBar(_Item it) {
    final finished = _finished.length;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(
        color: Cat.card,
        border: Border(top: BorderSide(color: Cat.line)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text('强度', style: TextStyle(fontSize: 12, color: Cat.muted)),
              Expanded(
                child: Slider(
                  value: _block.toDouble(),
                  min: 4,
                  max: 48,
                  divisions: 44,
                  activeColor: Cat.rose,
                  label: '$_block',
                  onChanged: (v) => setState(() => _block = v.round()),
                ),
              ),
              Text('$_block',
                  style: TextStyle(
                      fontSize: 12,
                      color: Cat.roseDeep,
                      fontWeight: FontWeight.w600)),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                            if (it.rects.isNotEmpty) {
                              it.rects.removeLast();
                              it.done = null;
                            }
                          }),
                  child: const Text('撤销'),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                            it.rects.clear();
                            it.done = null;
                          }),
                  child: const Text('清空本张'),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: _busy ? null : _runOne,
                  icon: const Icon(Icons.blur_on_rounded, size: 16),
                  label: const Text('打码这张'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _runAll,
                  icon: const Icon(Icons.auto_fix_high_rounded, size: 15),
                  label:
                      const Text('全部打码', style: TextStyle(fontSize: 12)),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy || finished == 0 ? null : _saveAll,
                  icon: const Icon(Icons.photo_library_outlined, size: 15),
                  label: Text('存相册($finished)',
                      style: const TextStyle(fontSize: 12)),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy || finished == 0 ? null : _zipAll,
                  icon: const Icon(Icons.archive_outlined, size: 15),
                  label: const Text('打包', style: TextStyle(fontSize: 12)),
                ),
              ),
            ],
          ),
          if (_hint.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(_hint,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  color: _hint.startsWith('已') || _hint.startsWith('完成')
                      ? Cat.success
                      : Cat.muted,
                )),
          ],
        ],
      ),
    );
  }
}

class _MaskPainter extends CustomPainter {
  final List<Rect> rects;
  final Rect? dragging;
  final double dw;
  final double dh;
  final double ox;
  final double oy;

  _MaskPainter({
    required this.rects,
    required this.dragging,
    required this.dw,
    required this.dh,
    required this.ox,
    required this.oy,
  });

  Rect _toScreen(Rect r) => Rect.fromLTWH(
        r.left * dw + ox,
        r.top * dh + oy,
        r.width * dw,
        r.height * dh,
      );

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = Cat.roseDeep.withValues(alpha: .28);
    final stroke = Paint()
      ..color = Cat.roseDeep
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    for (final r in rects) {
      final sr = _toScreen(r);
      canvas.drawRect(sr, fill);
      canvas.drawRect(sr, stroke);
    }
    final d = dragging;
    if (d != null) {
      final sr = _toScreen(d);
      canvas.drawRect(sr, fill);
      canvas.drawRect(sr, stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _MaskPainter old) => true;
}
