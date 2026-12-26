import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Windows / 桌面端原生系统工具（选文件夹、打开资源管理器、定位文件）
class DesktopUtils {
  static bool get isDesktop =>
      !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  static bool get isWindows => !kIsWeb && Platform.isWindows;

  /// 把脚本编码为 PowerShell `-EncodedCommand` 所需的 UTF-16LE Base64
  static String _toUtf16LeBase64(String script) {
    final units = script.codeUnits;
    final bytes = Uint8List(units.length * 2);
    for (var i = 0; i < units.length; i++) {
      bytes[i * 2] = units[i] & 0xFF;
      bytes[i * 2 + 1] = (units[i] >> 8) & 0xFF;
    }
    return base64Encode(bytes);
  }

  /// 弹出 Windows 原生文件夹选择对话框（STA 线程，无黑框）
  ///
  /// 命令行使用 `-EncodedCommand`（UTF-16LE Base64），返回值使用 UTF-8 Base64，
  /// 全程纯 ASCII，彻底规避 Windows 换行/引号转义与 GBK 乱码问题。
  static Future<String?> pickFolder({String? initialDir}) async {
    if (!isWindows) return null;
    final initB64 = (initialDir != null && initialDir.isNotEmpty)
        ? base64Encode(utf8.encode(initialDir))
        : '';
    final descB64 = base64Encode(utf8.encode('选择 XiaoMaoNAI 图片保存文件夹'));
    final script = '''
Add-Type -AssemblyName System.Windows.Forms
\$dlg = New-Object System.Windows.Forms.FolderBrowserDialog
\$dlg.Description = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('$descB64'))
\$dlg.ShowNewFolderButton = \$true
\$initB64 = '$initB64'
if (\$initB64 -ne '') {
  try {
    \$initPath = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(\$initB64))
    if (Test-Path -LiteralPath \$initPath) { \$dlg.SelectedPath = \$initPath }
  } catch {}
}
\$res = \$dlg.ShowDialog()
if (\$res -eq [System.Windows.Forms.DialogResult]::OK -and \$dlg.SelectedPath) {
  Write-Output ([Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(\$dlg.SelectedPath)))
}
''';
    try {
      final enc = _toUtf16LeBase64(script);
      final r = await Process.run(
        'powershell',
        ['-NoProfile', '-STA', '-WindowStyle', 'Hidden', '-EncodedCommand', enc],
        runInShell: false,
      );
      if (r.exitCode == 0) {
        final b64 = (r.stdout ?? '').toString().trim();
        if (b64.isNotEmpty) {
          return utf8.decode(base64Decode(b64));
        }
      }
    } catch (_) {}
    return null;
  }

  /// 用系统资源管理器打开指定文件夹
  static Future<void> openFolder(String dirPath) async {
    if (dirPath.isEmpty) return;
    try {
      final d = Directory(dirPath);
      if (!await d.exists()) await d.create(recursive: true);
      if (Platform.isWindows) {
        await Process.start('explorer.exe', [d.path]);
      } else if (Platform.isMacOS) {
        await Process.start('open', [d.path]);
      } else if (Platform.isLinux) {
        await Process.start('xdg-open', [d.path]);
      }
    } catch (_) {}
  }

  /// 用系统资源管理器打开文件夹并高亮选中指定文件
  static Future<void> revealFile(String filePath) async {
    if (filePath.isEmpty) return;
    try {
      if (Platform.isWindows) {
        await Process.start('explorer.exe', ['/select,$filePath']);
      } else {
        await openFolder(File(filePath).parent.path);
      }
    } catch (_) {}
  }
}
