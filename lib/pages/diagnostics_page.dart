import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../ai_censor_engine.dart';
import '../ai_upscale_engine.dart';
import '../app_info.dart';
import '../nai_client.dart';
import '../store.dart';
import '../tagdict.dart';
import '../theme.dart';

/// 本地环境与 NovelAI 连通性诊断页
class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key});

  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  bool _testing = false;
  String _pingText = '尚未测试';
  int _dictBytes = 0;
  Map<String, bool> _upModels = const {};
  bool _censorReady = false;

  @override
  void initState() {
    super.initState();
    _loadLocal();
  }

  Future<void> _loadLocal() async {
    final dbSz = await TagDictService.dbSizeBytes();
    final up = await AiUpscaleEngine.cachedMap();
    final cen = await AiCensorEngine.isModelCached();
    if (!mounted) return;
    setState(() {
      _dictBytes = dbSz;
      _upModels = up;
      _censorReady = cen;
    });
  }

  Future<void> _testNai() async {
    setState(() {
      _testing = true;
      _pingText = '正在连接 NovelAI…';
    });
    final sw = Stopwatch()..start();
    final r = await NaiClient.checkToken(
      Store.naiToken,
      accountBase: Store.naiAccountBase,
    );
    sw.stop();
    if (!mounted) return;
    setState(() {
      _testing = false;
      if (r['ok'] == true) {
        _pingText =
            '连通成功（${sw.elapsedMilliseconds} ms）· ${r['tier'] ?? ''} · Anlas: ${r['anlas'] ?? '-'}';
      } else {
        _pingText = '未连通（${sw.elapsedMilliseconds} ms）：${r['message']}';
      }
    });
  }

  List<List<String>> _rows() {
    final tk = Store.naiToken;
    final masked = tk.isEmpty
        ? '未配置'
        : (tk.length <= 10
            ? '***'
            : '${tk.substring(0, 6)}...${tk.substring(tk.length - 4)}');
    final dictMb = _dictBytes > 0
        ? '${(_dictBytes / 1024 / 1024).toStringAsFixed(1)} MB（已就绪）'
        : '内置待释放';
    return [
      ['应用版本', '$appName v$appVersionName+$appVersionCode'],
      ['包名', appPackageName],
      ['运行平台', defaultTargetPlatform.name],
      ['开源协议', appLicense],
      ['NAI 生图地址', NaiClient.normalizeBase(Store.naiImageBase, NaiClient.defaultImageBase)],
      ['NAI 账号地址', NaiClient.normalizeBase(Store.naiAccountBase, NaiClient.defaultAccountBase)],
      ['NAI Token', masked],
      ['离线词库', dictMb],
      ['AI 超分模型已释放', _upModels.entries.where((e) => e.value).map((e) => e.key).join(', ').isEmpty ? '按需从内置资源释放' : _upModels.entries.where((e) => e.value).map((e) => e.key).join(', ')],
      ['AI 打码模型', _censorReady ? '已释放就绪' : '按需从内置资源释放'],
      ['连通性测试', _pingText],
    ];
  }

  Future<void> _copyAll() async {
    final text = _rows().map((e) => '${e[0]}: ${e[1]}').join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('诊断信息已复制')));
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows();
    return Scaffold(
      appBar: AppBar(
        title: const Text('环境与连通性诊断'),
        actions: [
          IconButton(
            tooltip: '复制全部',
            icon: const Icon(Icons.copy_rounded),
            onPressed: _copyAll,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Cat.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Cat.line),
            ),
            child: Column(
              children: rows
                  .map(
                    (e) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 118,
                            child: Text(e[0],
                                style:
                                    TextStyle(fontSize: 12.5, color: Cat.muted)),
                          ),
                          Expanded(
                            child: Text(e[1],
                                style: TextStyle(fontSize: 12.5, color: Cat.ink)),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _testing ? null : _testNai,
            icon: _testing
                ? const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.network_check_rounded, size: 18),
            label: Text(_testing ? '测试中…' : '一键测试 NovelAI 连通性'),
          ),
        ],
      ),
    );
  }
}
