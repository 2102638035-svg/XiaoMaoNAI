import 'dart:convert';

import 'store.dart';

/// 一条组合词
class Combo {
  final String id;
  String title;
  String text;

  Combo({required this.id, required this.title, required this.text});

  Map<String, dynamic> toJson() => {'id': id, 't': title, 'x': text};

  static Combo fromJson(Map<String, dynamic> m) => Combo(
        id: (m['id'] ?? '').toString(),
        title: (m['t'] ?? '').toString(),
        text: (m['x'] ?? '').toString(),
      );
}

/// 本地组合库：预设片段 / 固定场景词 / 固定人物词
///
/// 全部存在本机（一个 JSON 字符串），不上传服务器。
class ComboLib {
  static List<Combo>? _cache;

  static List<Combo> get items {
    if (_cache != null) return _cache!;
    final raw = Store.comboJson;
    final out = <Combo>[];
    if (raw.isNotEmpty) {
      try {
        final v = jsonDecode(raw);
        if (v is List) {
          for (final e in v) {
            if (e is Map) {
              final c = Combo.fromJson(Map<String, dynamic>.from(e));
              if (c.text.trim().isNotEmpty) out.add(c);
            }
          }
        }
      } catch (_) {}
    }
    _cache = out;
    return out;
  }

  static Future<void> _persist() async {
    final list = _cache ?? <Combo>[];
    final s = jsonEncode(list.map((e) => e.toJson()).toList());
    await Store.setComboJson(s);
  }

  static Future<void> add(String title, String text) async {
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    items.insert(0, Combo(id: id, title: title.trim(), text: text.trim()));
    await _persist();
  }

  static Future<void> update(String id, String title, String text) async {
    final i = items.indexWhere((e) => e.id == id);
    if (i < 0) return;
    items[i]
      ..title = title.trim()
      ..text = text.trim();
    await _persist();
  }

  static Future<void> remove(String id) async {
    items.removeWhere((e) => e.id == id);
    await _persist();
  }

  static Future<void> moveUp(String id) async {
    final i = items.indexWhere((e) => e.id == id);
    if (i <= 0) return;
    final x = items.removeAt(i);
    items.insert(i - 1, x);
    await _persist();
  }
}
