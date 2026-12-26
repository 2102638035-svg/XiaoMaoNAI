import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:path_provider/path_provider.dart';

// ---------- winsqlite3.dll FFI 类型定义（Windows 10/11 系统内置） ----------
final class _Sqlite3 extends Opaque {}
final class _Sqlite3Stmt extends Opaque {}

typedef _OpenV2Native = Int32 Function(
  Pointer<Uint8> filename,
  Pointer<Pointer<_Sqlite3>> ppDb,
  Int32 flags,
  Pointer<Uint8> zVfs,
);
typedef _OpenV2Dart = int Function(
  Pointer<Uint8> filename,
  Pointer<Pointer<_Sqlite3>> ppDb,
  int flags,
  Pointer<Uint8> zVfs,
);

typedef _CloseNative = Int32 Function(Pointer<_Sqlite3> db);
typedef _CloseDart = int Function(Pointer<_Sqlite3> db);

typedef _PrepareV2Native = Int32 Function(
  Pointer<_Sqlite3> db,
  Pointer<Uint8> zSql,
  Int32 nByte,
  Pointer<Pointer<_Sqlite3Stmt>> ppStmt,
  Pointer<Pointer<Uint8>> pzTail,
);
typedef _PrepareV2Dart = int Function(
  Pointer<_Sqlite3> db,
  Pointer<Uint8> zSql,
  int nByte,
  Pointer<Pointer<_Sqlite3Stmt>> ppStmt,
  Pointer<Pointer<Uint8>> pzTail,
);

typedef _BindTextNative = Int32 Function(
  Pointer<_Sqlite3Stmt> stmt,
  Int32 idx,
  Pointer<Uint8> text,
  Int32 nBytes,
  IntPtr destructor,
);
typedef _BindTextDart = int Function(
  Pointer<_Sqlite3Stmt> stmt,
  int idx,
  Pointer<Uint8> text,
  int nBytes,
  int destructor,
);

typedef _StepNative = Int32 Function(Pointer<_Sqlite3Stmt> stmt);
typedef _StepDart = int Function(Pointer<_Sqlite3Stmt> stmt);

typedef _FinalizeNative = Int32 Function(Pointer<_Sqlite3Stmt> stmt);
typedef _FinalizeDart = int Function(Pointer<_Sqlite3Stmt> stmt);

typedef _ColumnTextNative = Pointer<Uint8> Function(
    Pointer<_Sqlite3Stmt> stmt, Int32 col);
typedef _ColumnTextDart = Pointer<Uint8> Function(
    Pointer<_Sqlite3Stmt> stmt, int col);

typedef _ColumnInt64Native = Int64 Function(
    Pointer<_Sqlite3Stmt> stmt, Int32 col);
typedef _ColumnInt64Dart = int Function(Pointer<_Sqlite3Stmt> stmt, int col);

typedef _ColumnTypeNative = Int32 Function(
    Pointer<_Sqlite3Stmt> stmt, Int32 col);
typedef _ColumnTypeDart = int Function(Pointer<_Sqlite3Stmt> stmt, int col);

typedef _MallocNative = Pointer<Void> Function(IntPtr size);
typedef _MallocDart = Pointer<Void> Function(int size);
typedef _FreeNative = Void Function(Pointer<Void> ptr);
typedef _FreeDart = void Function(Pointer<Void> ptr);

const int _sqliteOk = 0;
const int _sqliteRow = 100;
const int _sqliteNull = 5;
const int _sqliteOpenReadonly = 1;
const int _sqliteTransient = -1;

class _WinSqliteBindings {
  final _OpenV2Dart openV2;
  final _CloseDart close;
  final _PrepareV2Dart prepareV2;
  final _BindTextDart bindText;
  final _StepDart step;
  final _FinalizeDart finalize;
  final _ColumnTextDart columnText;
  final _ColumnInt64Dart columnInt64;
  final _ColumnTypeDart columnType;
  final _MallocDart malloc;
  final _FreeDart free;

  _WinSqliteBindings._(
    this.openV2,
    this.close,
    this.prepareV2,
    this.bindText,
    this.step,
    this.finalize,
    this.columnText,
    this.columnInt64,
    this.columnType,
    this.malloc,
    this.free,
  );

  static _WinSqliteBindings? _inst;

  static _WinSqliteBindings load() {
    final cur = _inst;
    if (cur != null) return cur;
    final lib = DynamicLibrary.open('winsqlite3.dll');
    final crt = DynamicLibrary.open('ucrtbase.dll');
    final b = _WinSqliteBindings._(
      lib.lookupFunction<_OpenV2Native, _OpenV2Dart>('sqlite3_open_v2'),
      lib.lookupFunction<_CloseNative, _CloseDart>('sqlite3_close'),
      lib.lookupFunction<_PrepareV2Native, _PrepareV2Dart>('sqlite3_prepare_v2'),
      lib.lookupFunction<_BindTextNative, _BindTextDart>('sqlite3_bind_text'),
      lib.lookupFunction<_StepNative, _StepDart>('sqlite3_step'),
      lib.lookupFunction<_FinalizeNative, _FinalizeDart>('sqlite3_finalize'),
      lib.lookupFunction<_ColumnTextNative, _ColumnTextDart>('sqlite3_column_text'),
      lib.lookupFunction<_ColumnInt64Native, _ColumnInt64Dart>('sqlite3_column_int64'),
      lib.lookupFunction<_ColumnTypeNative, _ColumnTypeDart>('sqlite3_column_type'),
      crt.lookupFunction<_MallocNative, _MallocDart>('malloc'),
      crt.lookupFunction<_FreeNative, _FreeDart>('free'),
    );
    _inst = b;
    return b;
  }

  Pointer<Uint8> allocUtf8(String s) {
    final encoded = utf8.encode(s);
    final ptr = malloc(encoded.length + 1).cast<Uint8>();
    final view = ptr.asTypedList(encoded.length + 1);
    view.setAll(0, encoded);
    view[encoded.length] = 0;
    return ptr;
  }

  String readCString(Pointer<Uint8> ptr) {
    if (ptr == nullptr) return '';
    var len = 0;
    while (ptr[len] != 0) {
      len++;
    }
    if (len == 0) return '';
    return utf8.decode(ptr.asTypedList(len), allowMalformed: true);
  }
}

/// Windows 端离线标签词库引擎（基于系统内置 winsqlite3.dll + Isolate 子线程）
class TagDictWin {
  static Future<String> getDbPath() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}databases');
    if (!await dir.exists()) await dir.create(recursive: true);
    return '${dir.path}${Platform.pathSeparator}tagdict.db';
  }

  static Future<bool> isReady(String dbPath) async {
    if (dbPath.isEmpty) return false;
    final f = File(dbPath);
    if (!await f.exists() || await f.length() < 4096) return false;
    return Isolate.run(() => _checkDbSync(dbPath));
  }

  static Future<List<Map<String, dynamic>>> search(
    String dbPath,
    String query,
    int limit,
  ) async {
    return Isolate.run(() => _searchSync(dbPath, query, limit));
  }

  static Future<String> md5File(String path) async {
    // 使用 Windows 系统自带 certutil 流式计算 MD5（280MB ~0.7秒，零依赖）
    final r = await Process.run(
      'certutil',
      ['-hashfile', path, 'MD5'],
      runInShell: false,
    );
    if (r.exitCode != 0) return '';
    final lines = (r.stdout ?? '').toString().split(RegExp(r'\r?\n'));
    final hexRe = RegExp(r'^[0-9a-fA-F]{32}$');
    for (final line in lines) {
      final clean = line.replaceAll(RegExp(r'\s+'), '');
      if (hexRe.hasMatch(clean)) return clean.toLowerCase();
    }
    return '';
  }

  static Future<bool> replaceDb(String tempPath, String targetPath) async {
    final tmp = File(tempPath);
    if (!await tmp.exists() || await tmp.length() < 4096) return false;
    final valid = await Isolate.run(() => _checkDbSync(tempPath));
    if (!valid) return false;

    final target = File(targetPath);
    final backup = File('$targetPath.old');
    try {
      if (await backup.exists()) await backup.delete();
      if (await target.exists()) {
        await target.rename(backup.path);
      }
      await tmp.rename(target.path);
      if (await backup.exists()) await backup.delete();
      return await isReady(targetPath);
    } catch (_) {
      try {
        if (!await target.exists() && await backup.exists()) {
          await backup.rename(target.path);
        }
      } catch (_) {}
      return false;
    }
  }

  static Future<bool> deleteDb(String dbPath) async {
    try {
      for (final p in [dbPath, '$dbPath-wal', '$dbPath-shm', '$dbPath-journal']) {
        final f = File(p);
        if (await f.exists()) await f.delete();
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}

// ---------- Isolate 内部纯同步 SQLite 查询实现（严格 1:1 复刻服务端算法） ----------

final RegExp _cjkRe = RegExp(r'[\u3400-\u9fff]');
final RegExp _splitNonCjkRe = RegExp(r'[\s_]+');
const String _cjkFiller = '头子儿的色部们很超小大只些个呢吧啊啦呀';

bool _checkDbSync(String dbPath) {
  final b = _WinSqliteBindings.load();
  final ppDb = b.malloc(sizeOf<Pointer<_Sqlite3>>()).cast<Pointer<_Sqlite3>>();
  final pathPtr = b.allocUtf8(dbPath);
  Pointer<_Sqlite3> db = nullptr;
  try {
    if (b.openV2(pathPtr, ppDb, _sqliteOpenReadonly, nullptr) != _sqliteOk) {
      return false;
    }
    db = ppDb.value;
    return _tableExists(b, db, 'tags');
  } catch (_) {
    return false;
  } finally {
    if (db != nullptr) b.close(db);
    b.free(pathPtr.cast());
    b.free(ppDb.cast());
  }
}

bool _tableExists(_WinSqliteBindings b, Pointer<_Sqlite3> db, String table) {
  final sqlPtr = b.allocUtf8(
    "SELECT name FROM sqlite_master WHERE type='table' AND name=? LIMIT 1",
  );
  final ppStmt =
      b.malloc(sizeOf<Pointer<_Sqlite3Stmt>>()).cast<Pointer<_Sqlite3Stmt>>();
  final argPtr = b.allocUtf8(table);
  Pointer<_Sqlite3Stmt> stmt = nullptr;
  try {
    if (b.prepareV2(db, sqlPtr, -1, ppStmt, nullptr) != _sqliteOk) {
      return false;
    }
    stmt = ppStmt.value;
    b.bindText(stmt, 1, argPtr, -1, _sqliteTransient);
    return b.step(stmt) == _sqliteRow;
  } finally {
    if (stmt != nullptr) b.finalize(stmt);
    b.free(argPtr.cast());
    b.free(sqlPtr.cast());
    b.free(ppStmt.cast());
  }
}

List<String> _cjkVariants(String raw) {
  final out = <String>[];
  final sb = StringBuffer();
  for (var i = 0; i < raw.length; i++) {
    final ch = raw[i];
    if (!_cjkFiller.contains(ch)) sb.write(ch);
  }
  final stripped = sb.toString();
  if (stripped.isNotEmpty && stripped != raw && stripped.length >= 2) {
    out.add(stripped);
  }
  if (raw.length >= 3) {
    for (var i = 0; i < raw.length - 1; i++) {
      final w = raw.substring(i, i + 2);
      if (!out.contains(w)) out.add(w);
    }
  }
  return out;
}

class _WinTagRow {
  final String tag;
  final String tagSp;
  final String cn;
  final String wiki;
  final int cnt;
  final String aliasesSp;
  final List<String> matchedAliases = [];

  _WinTagRow({
    required this.tag,
    required this.tagSp,
    required this.cn,
    required this.wiki,
    required this.cnt,
    required this.aliasesSp,
  });
}

class _WinScored {
  final int score;
  final int cnt;
  final String tag;
  final String cn;
  final String desc;

  const _WinScored(this.score, this.cnt, this.tag, this.cn, this.desc);
}

List<Map<String, dynamic>> _searchSync(String dbPath, String query, int limit) {
  final raw = query.trim();
  if (raw.isEmpty || raw.length > 60) return const [];

  final b = _WinSqliteBindings.load();
  final ppDb = b.malloc(sizeOf<Pointer<_Sqlite3>>()).cast<Pointer<_Sqlite3>>();
  final pathPtr = b.allocUtf8(dbPath);
  Pointer<_Sqlite3> db = nullptr;
  try {
    if (b.openV2(pathPtr, ppDb, _sqliteOpenReadonly, nullptr) != _sqliteOk) {
      throw StateError('open tagdict.db failed');
    }
    db = ppDb.value;
    final hasAlias = _tableExists(b, db, 'cn_alias');

    final exact = _searchExactSync(b, db, hasAlias, raw, limit);
    if (exact.isNotEmpty) return exact;

    if (_cjkRe.hasMatch(raw)) {
      for (final v in _cjkVariants(raw)) {
        final got = _searchExactSync(b, db, hasAlias, v, limit);
        if (got.isNotEmpty) return got;
      }
    } else {
      final pieces = raw
          .toLowerCase()
          .split(_splitNonCjkRe)
          .where((p) => p.length >= 3);
      for (final piece in pieces) {
        final got = _searchExactSync(b, db, hasAlias, piece, limit);
        if (got.isNotEmpty) return got;
      }
    }
    return const [];
  } finally {
    if (db != nullptr) b.close(db);
    b.free(pathPtr.cast());
    b.free(ppDb.cast());
  }
}

void _queryTags(
  _WinSqliteBindings b,
  Pointer<_Sqlite3> db,
  String sql,
  List<String> args,
  void Function(_WinTagRow row) onRow,
) {
  final sqlPtr = b.allocUtf8(sql);
  final ppStmt =
      b.malloc(sizeOf<Pointer<_Sqlite3Stmt>>()).cast<Pointer<_Sqlite3Stmt>>();
  final argPtrs = args.map(b.allocUtf8).toList();
  Pointer<_Sqlite3Stmt> stmt = nullptr;
  try {
    if (b.prepareV2(db, sqlPtr, -1, ppStmt, nullptr) != _sqliteOk) return;
    stmt = ppStmt.value;
    for (var i = 0; i < argPtrs.length; i++) {
      b.bindText(stmt, i + 1, argPtrs[i], -1, _sqliteTransient);
    }
    while (b.step(stmt) == _sqliteRow) {
      final tag = b.readCString(b.columnText(stmt, 0));
      if (tag.isEmpty) continue;
      final tagSp = b.readCString(b.columnText(stmt, 1));
      final cn = b.readCString(b.columnText(stmt, 2));
      final wiki = b.readCString(b.columnText(stmt, 3));
      final cnt = b.columnType(stmt, 4) == _sqliteNull ? 0 : b.columnInt64(stmt, 4);
      final aliasesSp = b.readCString(b.columnText(stmt, 5));
      onRow(_WinTagRow(
        tag: tag,
        tagSp: tagSp,
        cn: cn,
        wiki: wiki,
        cnt: cnt,
        aliasesSp: aliasesSp,
      ));
    }
  } finally {
    if (stmt != nullptr) b.finalize(stmt);
    for (final p in argPtrs) {
      b.free(p.cast());
    }
    b.free(sqlPtr.cast());
    b.free(ppStmt.cast());
  }
}

List<Map<String, dynamic>> _searchExactSync(
  _WinSqliteBindings b,
  Pointer<_Sqlite3> db,
  bool hasCnAlias,
  String raw,
  int limit,
) {
  final isCjk = _cjkRe.hasMatch(raw);
  final norm = raw.toLowerCase().replaceAll('_', ' ');
  final rowMap = <String, _WinTagRow>{};

  if (isCjk) {
    final likeArg = '%$raw%';
    _queryTags(
      b,
      db,
      'SELECT tag, tag_sp, cn, wiki, cnt, aliases_sp FROM tags WHERE cn LIKE ? LIMIT 4000',
      [likeArg],
      (r) => rowMap[r.tag] = r,
    );

    if (hasCnAlias) {
      final aliasByTag = <String, List<String>>{};
      final sqlPtr = b.allocUtf8(
        'SELECT tag, alias FROM cn_alias WHERE alias LIKE ? LIMIT 500',
      );
      final ppStmt = b
          .malloc(sizeOf<Pointer<_Sqlite3Stmt>>())
          .cast<Pointer<_Sqlite3Stmt>>();
      final argPtr = b.allocUtf8(likeArg);
      Pointer<_Sqlite3Stmt> stmt = nullptr;
      try {
        if (b.prepareV2(db, sqlPtr, -1, ppStmt, nullptr) == _sqliteOk) {
          stmt = ppStmt.value;
          b.bindText(stmt, 1, argPtr, -1, _sqliteTransient);
          while (b.step(stmt) == _sqliteRow) {
            final t = b.readCString(b.columnText(stmt, 0));
            final a = b.readCString(b.columnText(stmt, 1));
            if (t.isNotEmpty && a.isNotEmpty) {
              aliasByTag.putIfAbsent(t, () => <String>[]).add(a);
            }
          }
        }
      } finally {
        if (stmt != nullptr) b.finalize(stmt);
        b.free(argPtr.cast());
        b.free(sqlPtr.cast());
        b.free(ppStmt.cast());
      }

      final missing = <String>[];
      for (final e in aliasByTag.entries) {
        final cur = rowMap[e.key];
        if (cur != null) {
          cur.matchedAliases.addAll(e.value);
        } else {
          missing.add(e.key);
        }
      }
      for (var off = 0; off < missing.length; off += 400) {
        final end = off + 400 < missing.length ? off + 400 : missing.length;
        final chunk = missing.sublist(off, end);
        final ph = List.filled(chunk.length, '?').join(',');
        _queryTags(
          b,
          db,
          'SELECT tag, tag_sp, cn, wiki, cnt, aliases_sp FROM tags WHERE tag IN ($ph)',
          chunk,
          (r) {
            final al = aliasByTag[r.tag];
            if (al != null) r.matchedAliases.addAll(al);
            rowMap[r.tag] = r;
          },
        );
      }
    }
  } else {
    final prefixArg = '$norm%';
    final likeArg = '%$norm%';
    _queryTags(
      b,
      db,
      'SELECT tag, tag_sp, cn, wiki, cnt, aliases_sp FROM tags '
      'WHERE tag_sp LIKE ? OR tag_sp LIKE ? OR aliases_sp LIKE ? LIMIT 4000',
      [prefixArg, likeArg, likeArg],
      (r) => rowMap[r.tag] = r,
    );
  }

  final scored = <_WinScored>[];
  for (final row in rowMap.values) {
    if (row.cnt <= 0) continue;
    var score = 0;
    if (isCjk) {
      if (row.cn.isNotEmpty) {
        for (final part in row.cn.split(',')) {
          final c = part.trim();
          if (c.isEmpty) continue;
          if (c == raw) {
            score = 3;
            break;
          } else if (c.startsWith(raw)) {
            if (score < 2) score = 2;
          } else if (c.contains(raw)) {
            if (score < 1) score = 1;
          }
        }
      }
      if (score < 3 && row.matchedAliases.isNotEmpty) {
        for (final al in row.matchedAliases) {
          final c = al.trim();
          if (c.isEmpty) continue;
          if (c == raw) {
            score = 3;
            break;
          } else if (c.startsWith(raw)) {
            if (score < 2) score = 2;
          } else if (c.contains(raw)) {
            if (score < 1) score = 1;
          }
        }
      }
    } else {
      final nm = row.tagSp.toLowerCase();
      if (nm == norm) {
        score = 3;
      } else if (nm.startsWith(norm)) {
        score = 2;
      } else if (nm.contains(norm)) {
        score = 1;
      } else if (row.aliasesSp.isNotEmpty) {
        for (final part in row.aliasesSp.split(',')) {
          final a = part.trim().toLowerCase();
          if (a.isEmpty) continue;
          if (a == norm) {
            score = 3;
            break;
          } else if (a.startsWith(norm)) {
            if (score < 2) score = 2;
          } else if (a.contains(norm)) {
            if (score < 1) score = 1;
          }
        }
      }
    }

    if (score > 0) {
      final displayCn = row.cn.isNotEmpty
          ? row.cn
          : (row.matchedAliases.isNotEmpty ? row.matchedAliases.first : '');
      scored.add(_WinScored(score, row.cnt, row.tag, displayCn, row.wiki));
    }
  }

  scored.sort((a, b) {
    final c = b.score.compareTo(a.score);
    if (c != 0) return c;
    return b.cnt.compareTo(a.cnt);
  });

  final takeCount = limit < scored.length ? limit : scored.length;
  return [
    for (var i = 0; i < takeCount; i++)
      <String, dynamic>{
        'tag': scored[i].tag,
        'cn': scored[i].cn,
        'desc': scored[i].desc,
        'count': scored[i].cnt,
        'score': scored[i].score,
      },
  ];
}
