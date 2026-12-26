import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../bus.dart';
import '../theme.dart';
import '../widgets/char_position_grid.dart';

/// 全功能保姆级新手教程与互动演示中心
class GuidePage extends StatefulWidget {
  const GuidePage({super.key});

  @override
  State<GuidePage> createState() => _GuidePageState();
}

class _ChapterMeta {
  final int index;
  final String shortTitle;
  final String fullTitle;
  final String subtitle;
  final IconData icon;
  final String searchBlob;

  const _ChapterMeta({
    required this.index,
    required this.shortTitle,
    required this.fullTitle,
    required this.subtitle,
    required this.icon,
    required this.searchBlob,
  });
}

class _RecipeTemplate {
  final int id;
  final String title;
  final String tag;
  final int width;
  final int height;
  final String idea;
  final String prompt;
  final String negative;

  const _RecipeTemplate({
    required this.id,
    required this.title,
    required this.tag,
    required this.width,
    required this.height,
    required this.idea,
    required this.prompt,
    required this.negative,
  });
}

class _QaItem {
  final String question;
  final String answer;
  final String tip;

  const _QaItem({
    required this.question,
    required this.answer,
    required this.tip,
  });
}

class _SearchHit {
  final int chapterIndex;
  final String chapterTitle;
  final String itemTitle;
  final String snippet;

  const _SearchHit({
    required this.chapterIndex,
    required this.chapterTitle,
    required this.itemTitle,
    required this.snippet,
  });
}

class _GuidePageState extends State<GuidePage> {
  int _chapter = 0;
  final _searchCtl = TextEditingController();
  final _scrollCtl = ScrollController();
  String _query = '';

  // 第 7 章 Q&A 展开状态
  final Set<int> _expandedQa = {0, 1};

  static const List<_ChapterMeta> _chapters = [
    _ChapterMeta(
      index: 0,
      shortTitle: '1. 全景地图',
      fullTitle: '第 1 章 · 全站功能全景地图',
      subtitle: '新手必读与老用户 3.0 升级速查，3 分钟摸清全部高效工具',
      icon: Icons.map_outlined,
      searchBlob:
          '全景地图 新手必读 老用户 升级速查 8大神器 双语芯片 14万词库 自动中文翻译 实时推荐词 多角色 5x5 站位棋盘 互动标签 胶片条 拉杆对比 连抽队列 随机抽卡 拖PNG 复刻参数 图库检索 标星收藏 工具箱 4x超分 涂抹 批量多选 失败重试 页面定位',
    ),
    _ChapterMeta(
      index: 1,
      shortTitle: '2. 从零上手',
      fullTitle: '第 2 章 · 从零上手：AI 绘图原理与 3 步出图',
      subtitle: '零基础大白话讲透核心概念，照着 3 步走就能画出第一张满意作品',
      icon: Icons.rocket_launch_outlined,
      searchBlob:
          '从零上手 原理 正面提示词 负面提示词 画风预设 步数 steps 引导系数 scale 尺寸 竖图 横图 方图 种子 seed 锁种子 3步流程 832x1216 1216x832 1024x1024 黄金参数',
    ),
    _ChapterMeta(
      index: 2,
      shortTitle: '3. 提示词与权重',
      fullTitle: '第 3 章 · 提示词与权重保姆级教学',
      subtitle: '掌握 5 层写词公式，在互动沙盒里亲手点两下秒懂权重与停用',
      icon: Icons.tune_rounded,
      searchBlob:
          '提示词 tag 权重 沙盒 演示 芯片 5层公式 画质 人数 角色 外貌 服饰 动作 表情 场景 光影 1.25:: :: 停用 /* */ 移到最前 一键整理 负面防坑 画崩急救 崩手 水印 脸崩 画风跑偏',
    ),
    _ChapterMeta(
      index: 3,
      shortTitle: '4. 进阶创作',
      fullTitle: '第 4 章 · 进阶创作：多角色、参考图与抽卡流',
      subtitle: '多角色不串色、5×5 站位体验、双人互动、图生图局部重绘与连抽',
      icon: Icons.layers_outlined,
      searchBlob:
          '进阶创作 多角色 串色 5x5 站位棋盘 source# target# mutual# 互动标签 精准参考 仅角色 角色画风 服装 图生图 局部重绘 蒙版 重绘强度 0.45 0.65 胶片条 对比上一张 连抽队列 随机抽卡 词包 通配符 拖PNG 复刻',
    ),
    _ChapterMeta(
      index: 4,
      shortTitle: '5. 全功能详解',
      fullTitle: '第 5 章 · 全软件功能逐一详解',
      subtitle: '灵感法典、图库、历史记录、本地图片工具箱与批量流水线全拆解',
      icon: Icons.widgets_outlined,
      searchBlob:
          '灵感法典 词典 双词源 追加 正面 负面 收藏 个人词包 通配符 图库 历史记录 按天索引 标星 构图筛选 本地缓存 复用参数 发往图生图 图片工具箱 4x超分 长按原图 AI打码 手动缩放平移 画笔预览圈 六重核弹 去隐私 防炸图 Gilbert混淆 PNG伪装 水印 裁切 分类导出 相册 批量流水线 失败重试',
    ),
    _ChapterMeta(
      index: 5,
      shortTitle: '6. 一键抄作业',
      fullTitle: '第 6 章 · 一键抄作业实战配方库',
      subtitle: '8 套高质量开箱即用模板，点一下自动填好提示词与尺寸直接出图',
      icon: Icons.auto_awesome_outlined,
      searchBlob:
          '抄作业 配方库 模板 一键填入 清新二次元 立绘 夕阳逆光 电影感 异色瞳 头像 夜间柔光 卧室 双人互动 不串色 赛博霓虹 机能风 水彩手绘 童话插画 随机抽卡 盲盒',
    ),
    _ChapterMeta(
      index: 6,
      shortTitle: '7. 避坑 Q&A',
      fullTitle: '第 7 章 · 新手高频避坑 Q&A',
      subtitle: '10 个大家最常遇到的痛点与速解方案，遇到问题先翻这里',
      icon: Icons.help_outline_rounded,
      searchBlob:
          '避坑 qa 问答 崩手 画风稳 发群吞图 炸图 保存几天 防丢 英文不会 词序 最前面 复刻原图参数 电脑端 手机端 局部重绘 蒙版 模型下载慢',
    ),
  ];

  static const List<_RecipeTemplate> _recipes = [
    _RecipeTemplate(
      id: 1,
      title: '清新二次元单人立绘',
      tag: '入门首选 · 日系通透',
      width: 832,
      height: 1216,
      idea:
          '用高画质起手锁定清晰线条，搭配「银发蓝瞳 + 学院水手服 + 樱花校园」经典组合，自然光与浅景深让人物主体立得住，几乎不挑画风预设。',
      prompt:
          'masterpiece, best quality, 1girl, solo, silver hair, long hair, sapphire blue eyes, gentle smile, looking at viewer, white sailor uniform, navy ribbon, standing, breeze, floating hair, cherry blossoms, sunlit school courtyard, soft daylight, depth of field, vibrant colors',
      negative:
          'lowres, bad anatomy, bad hands, extra fingers, missing fingers, text, watermark, signature, blurry, jpeg artifacts, worst quality, low quality',
    ),
    _RecipeTemplate(
      id: 2,
      title: '电影感夕阳逆光大片',
      tag: '横幅构图 · 情绪氛围',
      width: 1216,
      height: 832,
      idea:
          '横图 1216×832 最适合展示环境纵深；用 1.2 权重强调夕阳金光与镜头光晕，人物侧颜回眸配合海边护栏，画面立刻有动画电影剧照的质感。',
      prompt:
          'masterpiece, best quality, 1girl, solo, side profile, looking back, windswept brown hair, summer sundress, standing by seaside railing, 1.2::golden hour sunset::, rim lighting, lens flare, glowing clouds, shimmering ocean, warm orange sky, cinematic composition, atmospheric perspective',
      negative:
          'lowres, bad anatomy, bad hands, cropped head, text, watermark, dull colors, flat lighting, blurry, worst quality, low quality',
    ),
    _RecipeTemplate(
      id: 3,
      title: '精致特写异色瞳头像',
      tag: '1:1 头像 · 眼神细节',
      width: 1024,
      height: 1024,
      idea:
          '方图搭配 portrait 与 upper body 把镜头拉近到面部，用 heterochromia 明确左右瞳色，配合柔和柔光与细碎星点高光，特别适合做社交头像。',
      prompt:
          'masterpiece, best quality, 1girl, solo, portrait, close-up, upper body, 1.15::heterochromia::, amber eye, turquoise eye, delicate eyelashes, short white hair, hair ornament, slight blush, soft smile, looking at viewer, dreamy bokeh background, pastel lighting, ultra detailed eyes',
      negative:
          'lowres, asymmetrical face, bad eyes, cross-eyed, bad hands, text, watermark, grainy, worst quality, low quality',
    ),
    _RecipeTemplate(
      id: 4,
      title: '夜间柔光卧室氛围',
      tag: '私密光影 · 温暖治愈',
      width: 832,
      height: 1216,
      idea:
          '通过「窗外月色冷光 + 床头台灯暖光」形成冷暖对比，再用毛绒靠枕、针织开衫和散落书本堆出生活气息，画面层次非常细腻。',
      prompt:
          'masterpiece, best quality, 1girl, solo, sitting on bed, cozy oversized knit cardigan, messy dark hair, warm sleepy expression, holding mug, warm bedside lamp glow, cool moonlight through window, sheer curtains, plush pillows, scattered books, soft shadows, intimate night atmosphere',
      negative:
          'lowres, bad anatomy, bad hands, harsh lighting, overexposed, text, watermark, messy artifacts, worst quality, low quality',
    ),
    _RecipeTemplate(
      id: 5,
      title: '双人互动不串色模板',
      tag: '双人横图 · 互动示范',
      width: 1216,
      height: 832,
      idea:
          '主提示词交代总人数与场景互动，建议填入后进一步在「多角色」面板拆分为左右两个角色卡片（分别放 B3 与 D3 站位），搭配 mutual#holding hands 效果更稳。',
      prompt:
          'masterpiece, best quality, 2girls, mutual#holding hands, mutual#looking at another, cheerful smiles, left girl with short blonde hair and red scarf, right girl with long black hair and blue coat, walking along snowy street, winter evening, glowing street lamps, falling snow, warm breath, cinematic lighting',
      negative:
          'lowres, bad anatomy, bad hands, fused bodies, extra limbs, color bleeding, text, watermark, worst quality, low quality',
    ),
    _RecipeTemplate(
      id: 6,
      title: '赛博霓虹夜景机能风',
      tag: '潮酷视觉 · 高对比度',
      width: 832,
      height: 1216,
      idea:
          '青蓝与洋红霓虹光打在雨夜湿漉漉的柏油路面上，配合机能风外套与透明雨伞，高反差光影让角色轮廓极其锐利。',
      prompt:
          'masterpiece, best quality, 1girl, solo, techwear jacket, headphones around neck, sleek black bob hair, glowing cyan visor, holding clear umbrella, rainy cyberpunk alley at night, 1.2::neon lights::, magenta and cyan reflections on wet asphalt, volumetric mist, dynamic low angle, sharp focus',
      negative:
          'lowres, bad anatomy, bad hands, muddy colors, daytime, text, watermark, blurry, worst quality, low quality',
    ),
    _RecipeTemplate(
      id: 7,
      title: '水彩手绘童话插画',
      tag: '绘本风 · 柔和质感',
      width: 1024,
      height: 1024,
      idea:
          '显式写入 watercolor medium、paper texture 与 soft ink lines，把画面从常见厚涂拉向清透的水彩绘本风，搭配森林花环与萤火虫很有童话感。',
      prompt:
          'masterpiece, best quality, watercolor medium, traditional media, textured watercolor paper, delicate ink outlines, 1girl, solo, flower crown, flowing linen dress, sitting in enchanted forest clearing, glowing fireflies, tiny white rabbit, dappled sunlight, pastel sage and gold palette, storybook illustration',
      negative:
          '3d, photorealistic, harsh shadows, neon colors, bad anatomy, bad hands, text, watermark, worst quality, low quality',
    ),
    _RecipeTemplate(
      id: 8,
      title: '随机发色瞳色抽卡盲盒',
      tag: '抽卡玩法 · 配合 ×4 连抽',
      width: 832,
      height: 1216,
      idea:
          '利用 {A|B|C} 随机语法把发色、瞳色、服饰和场景全部做成盲盒，切到「×4」连抽一次，每张都会自动开出完全不同风格的新设定！',
      prompt:
          'masterpiece, best quality, 1girl, solo, {silver hair|sakura pink hair|midnight blue hair|honey blonde hair}, {emerald eyes|amber eyes|violet eyes}, {victorian lace dress|cozy autumn sweater|fantasy mage cloak}, {sunlit greenhouse|starry rooftop|autumn maple park}, expressive pose, looking at viewer, rich lighting, intricate details',
      negative:
          'lowres, bad anatomy, bad hands, extra fingers, text, watermark, blurry, worst quality, low quality',
    ),
  ];

  static const List<_QaItem> _qaItems = [
    _QaItem(
      question: '1. 手指画崩、多指或肢体扭曲怎么救？',
      answer:
          '先检查负面提示词里是否包含 `bad hands, extra fingers, missing fingers, bad anatomy`。如果已经出了一张构图很满意、唯独手部有点小瑕疵的图，不需要整张重画：直接点「发往图生图」→ 打开蒙版编辑器，只把崩掉的手部稍微涂大一圈，重绘强度设为 `0.50 ~ 0.60` 局部重绘即可。',
      tip: '提示：人物手部动作越简单自然（如自然下垂、扶帽檐、拿杯子），一次成图的成功率越高。',
    ),
    _QaItem(
      question: '2. 怎么让画风一直保持稳定、不忽好忽坏？',
      answer:
          '最稳的方法是固定使用同一款「画风预设」，并把引导系数（Scale）维持在 `5.5 ~ 6.5`、步数固定为 `28`。同时避免在正面词里混入互相打架的风格词（比如同时写 `watercolor` 和 `3d render`）。想做系列套图时，还可以把常用画质与光影词存成「我的预设」反复调用。',
      tip: '提示：如果发现换了个场景画风突然变淡，可以把画风预设模式设为前置（prepend）增强风格锚定。',
    ),
    _QaItem(
      question: '3. 图片发到聊天群总是被吞、变糊或炸图怎么办？',
      answer:
          '社交平台常会读取 PNG 里的 AI 生成元数据，或者对原图做二次重压导致发糊甚至拦截。发图前在图库点「发往工具箱」，使用「六重核弹去隐私」一键清除全部隐形元数据与特征；如果图面敏感或容易误判，可搭配「智能/手动打码」或「PNG 伪装 / Gilbert 混淆」再分享。',
      tip: '提示：去隐私处理全程在你的设备本地完成，既保护隐私又保留肉眼几乎无损的清晰度。',
    ),
    _QaItem(
      question: '4. 图库里的作品会保存多久？怎么防止心爱的图丢失？',
      answer:
          '云端图库会按天为你归档近期作品，但云端空间有保留周期，建议看到特别喜欢的成品第一时间点「标星收藏」并「保存到相册」。App 也会做本地缓存对齐，不会误报过期；想长期珍藏的作品，直接存进手机相册「小猫绘图」或电脑本地目录最稳妥。',
      tip: '提示：保存原图 PNG 会自带参数信息，以后随时能把原图拖回画布复刻同款。',
    ),
    _QaItem(
      question: '5. 我完全不懂英文，也能写出好看的提示词吗？',
      answer:
          '完全可以！有两个零英文门槛的用法：① 在出图页把提示词切换成「芯片模式」，输入中文（比如“银发”“海边”“晚霞”），实时推荐词会立刻弹出对应的标准英文 Tag，点一下就上屏，而且每颗芯片下方都会自动显示中文翻译；② 去「灵感法典」按中文分类直接点「+ 正面 / + 负面」往里加词。',
      tip: '提示：第 6 章的 8 套实战配方也支持一键填入，先抄作业再改几个词是最快的上手方式。',
    ),
    _QaItem(
      question: '6. 为什么大家都推荐把最核心的词放在最前面？',
      answer:
          'AI 读提示词是有“注意力衰减”的：排在最前面的词会获得最高优先级，用来定下画质、主体人物和核心构图；越往后的词权重越偏向细节补充。所以如果你发现某个想要的服装或发色老是画不出来，可以先在芯片模式里点「移到最前」，再微调权重到 `1.15 ~ 1.25`。',
      tip: '提示：单个词权重一般控制在 0.75 ~ 1.35 之间最自然，超过 1.5 容易导致画面过曝或色彩炸裂。',
    ),
    _QaItem(
      question: '7. 看到以前画好的原图，怎么快速复刻同款参数？',
      answer:
          '有三种超快方式：① 电脑端直接把 PNG 原图拖进主画布松手，所有正负面词、尺寸、步数、引导系数和种子会自动填好；② 在图库或历史记录点开作品，点「复用参数」一键回填；③ 在「我的 → 解析元数据」选任意带参数的原图读取并套用。',
      tip: '提示：微信/QQ 转发过的压缩图通常会丢失元数据，务必保留原图文件。',
    ),
    _QaItem(
      question: '8. 电脑端和手机端在操作上有哪些贴心差异？',
      answer:
          '电脑端采用三栏沉浸工作台，支持 `Ctrl + Enter` 快捷键直接出图、把 PNG 拖进画布秒复刻参数、滚轮缩放对比图与双栏目录阅读；手机端则针对单手与输入法做了流式优化，通过底部胶囊条一键唤出参数与画风面板，并在打码与对比时支持双指缩放和平移。',
      tip: '提示：同一账号在手机和电脑登录，云端图库、历史记录与我的预设会自动同步。',
    ),
    _QaItem(
      question: '9. 局部重绘的蒙版应该怎么涂抹，边界才不会生硬？',
      answer:
          '涂抹蒙版时不要严丝合缝地卡着边缘描，建议比目标区域稍微向外多涂一圈（留出 10% ~ 20% 的过渡余量），方便 AI 把新画的部分与周围光影自然融在一起。同时重绘强度控制在 `0.45 ~ 0.65`，既能改掉瑕疵又不会让接缝发虚。',
      tip: '提示：涂错地方随时可以切橡皮擦修边，或双指放大画面精细涂抹。',
    ),
    _QaItem(
      question: '10. 首次使用工具箱 AI 功能时，模型下载慢或中断怎么办？',
      answer:
          '4× 超分和 AI 自动识别打码模型只需首次下载一次，之后完全离线秒开。如果下载速度较慢或中途断开，可以先保持页面在前台并切到稳定的 Wi-Fi 环境重试，断点会重新拉取；下载完成前，去隐私、混淆、伪装、水印、裁切和手动精准涂抹打码都已经可以直接使用，不受影响。',
      tip: '提示：本地运行不消耗出图额度，且处理批量图片时可放心挂在流水线里自动跑。',
    ),
  ];

  @override
  void dispose() {
    _searchCtl.dispose();
    _scrollCtl.dispose();
    super.dispose();
  }

  void _selectChapter(int idx) {
    setState(() {
      _chapter = idx.clamp(0, _chapters.length - 1);
      if (_query.isNotEmpty) {
        _query = '';
        _searchCtl.clear();
      }
    });
    if (_scrollCtl.hasClients) {
      _scrollCtl.animateTo(
        0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _applyRecipe(_RecipeTemplate r) {
    pendingParams.value = {
      'prompt': r.prompt,
      'negative': r.negative,
      'width': r.width,
      'height': r.height,
      'steps': 28,
      'scale': 6.0,
    };
    shellTab.value = 0;
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('已填入配方，直接点开始生成即可出图！')),
      );
    nav.maybePop();
  }

  void _copyText(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('已复制$label')));
  }

  List<_SearchHit> _buildSearchHits(String rawQuery) {
    final q = rawQuery.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final hits = <_SearchHit>[];

    for (final c in _chapters) {
      if (c.fullTitle.toLowerCase().contains(q) ||
          c.subtitle.toLowerCase().contains(q) ||
          c.searchBlob.toLowerCase().contains(q)) {
        hits.add(_SearchHit(
          chapterIndex: c.index,
          chapterTitle: c.shortTitle,
          itemTitle: c.fullTitle,
          snippet: c.subtitle,
        ));
      }
    }

    for (final r in _recipes) {
      if (r.title.toLowerCase().contains(q) ||
          r.tag.toLowerCase().contains(q) ||
          r.idea.toLowerCase().contains(q) ||
          r.prompt.toLowerCase().contains(q)) {
        hits.add(_SearchHit(
          chapterIndex: 5,
          chapterTitle: '6. 一键抄作业',
          itemTitle: '配方 #${r.id} · ${r.title}（${r.width}×${r.height}）',
          snippet: r.idea,
        ));
      }
    }

    for (final qa in _qaItems) {
      if (qa.question.toLowerCase().contains(q) ||
          qa.answer.toLowerCase().contains(q) ||
          qa.tip.toLowerCase().contains(q)) {
        hits.add(_SearchHit(
          chapterIndex: 6,
          chapterTitle: '7. 避坑 Q&A',
          itemTitle: qa.question,
          snippet: qa.answer,
        ));
      }
    }

    return hits;
  }

  Color get _accent => Cat.studio ? const Color(0xFF60A5FA) : Cat.roseDeep;

  Color get _accentSoft => Cat.studio
      ? const Color(0xFF60A5FA).withValues(alpha: 0.16)
      : Cat.blushSoft;

  Color get _cardBg => Cat.studio ? const Color(0xC8141824) : Cat.card;

  Color get _subBg => Cat.studio
      ? Colors.white.withValues(alpha: 0.05)
      : (Cat.dark
          ? Colors.white.withValues(alpha: 0.04)
          : Cat.creamDeep.withValues(alpha: 0.72));

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final wide = width >= 900;

    return Scaffold(
      appBar: AppBar(
        title: const Text('新手教程与全功能指南'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: TextButton.icon(
              onPressed: () => _selectChapter(5),
              style: TextButton.styleFrom(
                foregroundColor: _accent,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                minimumSize: const Size(0, 34),
              ),
              icon: const Icon(Icons.auto_awesome_outlined, size: 16),
              label: const Text('抄作业配方', style: TextStyle(fontSize: 12.5)),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: wide ? _buildDesktopLayout() : _buildMobileLayout(),
      ),
    );
  }

  Widget _buildDesktopLayout() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: 264,
          decoration: BoxDecoration(
            color: _cardBg,
            border: Border(right: BorderSide(color: Cat.line)),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                child: _buildSearchField(),
              ),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 14),
                  itemCount: _chapters.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 4),
                  itemBuilder: (_, i) {
                    final c = _chapters[i];
                    final active = _query.trim().isEmpty && _chapter == i;
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _selectChapter(i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 11),
                        decoration: BoxDecoration(
                          color: active ? _accentSoft : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: active
                                ? _accent.withValues(alpha: 0.45)
                                : Colors.transparent,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              c.icon,
                              size: 18,
                              color: active ? _accent : Cat.muted,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    c.shortTitle,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: active
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: active ? Cat.ink : Cat.ink.withValues(alpha: 0.82),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    c.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Cat.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: Cat.line)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.lightbulb_outline_rounded,
                        size: 16, color: _accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '共 7 章 · 含沙盒与 8 套一键配方',
                        style: TextStyle(fontSize: 11.5, color: Cat.muted),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _buildMainContent(wide: true),
        ),
      ],
    );
  }

  Widget _buildMobileLayout() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          child: _buildSearchField(),
        ),
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            itemCount: _chapters.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final c = _chapters[i];
              final active = _query.trim().isEmpty && _chapter == i;
              return InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => _selectChapter(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: active ? _accentSoft : _cardBg,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: active
                          ? _accent.withValues(alpha: 0.65)
                          : Cat.line,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        c.icon,
                        size: 15,
                        color: active ? _accent : Cat.muted,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        c.shortTitle,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight:
                              active ? FontWeight.w700 : FontWeight.w500,
                          color: active ? _accent : Cat.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: _buildMainContent(wide: false),
        ),
      ],
    );
  }

  Widget _buildSearchField() {
    return TextField(
      controller: _searchCtl,
      onChanged: (v) => setState(() => _query = v),
      style: TextStyle(fontSize: 13.5, color: Cat.ink),
      decoration: InputDecoration(
        hintText: '搜索功能、权重、多角色、配方或 Q&A…',
        prefixIcon: Icon(Icons.search_rounded, size: 18, color: Cat.muted),
        suffixIcon: _query.isNotEmpty
            ? IconButton(
                icon: Icon(Icons.close_rounded, size: 17, color: Cat.muted),
                onPressed: () {
                  _searchCtl.clear();
                  setState(() => _query = '');
                },
              )
            : null,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
    );
  }

  Widget _buildMainContent({required bool wide}) {
    if (_query.trim().isNotEmpty) {
      return _buildSearchResults(wide: wide);
    }

    final meta = _chapters[_chapter];
    return SingleChildScrollView(
      controller: _scrollCtl,
      padding: EdgeInsets.fromLTRB(
        wide ? 28 : 14,
        wide ? 22 : 10,
        wide ? 28 : 14,
        36,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildChapterBanner(meta),
              const SizedBox(height: 16),
              _buildChapterBody(_chapter, wide: wide),
              const SizedBox(height: 24),
              _buildChapterPager(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchResults({required bool wide}) {
    final hits = _buildSearchHits(_query);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        wide ? 28 : 14,
        16,
        wide ? 28 : 14,
        32,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.manage_search_rounded, size: 19, color: _accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '搜索「${_query.trim()}」找到 ${hits.length} 条相关内容',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Cat.ink,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (hits.isEmpty)
                _card(
                  child: Column(
                    children: [
                      Icon(Icons.search_off_rounded,
                          size: 32, color: Cat.muted),
                      const SizedBox(height: 8),
                      Text(
                        '没有找到直接匹配的条目',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Cat.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '试试搜「权重」「多角色」「超分」「打码」「配方」或「崩手」',
                        style: TextStyle(fontSize: 12.5, color: Cat.muted),
                      ),
                    ],
                  ),
                )
              else
                ...hits.map((h) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => _selectChapter(h.chapterIndex),
                        child: _card(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  _tagPill(h.chapterTitle, accent: true),
                                  const Spacer(),
                                  Icon(Icons.arrow_forward_rounded,
                                      size: 16, color: Cat.muted),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                h.itemTitle,
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  color: Cat.ink,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                h.snippet,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.5,
                                  color: Cat.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildChapterBanner(_ChapterMeta meta) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: _accentSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: Icon(meta.icon, size: 22, color: _accent),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  meta.fullTitle,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: Cat.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  meta.subtitle,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    color: Cat.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChapterPager() {
    return Row(
      children: [
        if (_chapter > 0)
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _selectChapter(_chapter - 1),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 44),
              ),
              icon: const Icon(Icons.arrow_back_rounded, size: 17),
              label: Text(
                '上一章：${_chapters[_chapter - 1].shortTitle}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        if (_chapter > 0 && _chapter < _chapters.length - 1)
          const SizedBox(width: 10),
        if (_chapter < _chapters.length - 1)
          Expanded(
            child: FilledButton.icon(
              onPressed: () => _selectChapter(_chapter + 1),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 44),
              ),
              icon: const Icon(Icons.arrow_forward_rounded, size: 17),
              label: Text(
                '下一章：${_chapters[_chapter + 1].shortTitle}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildChapterBody(int index, {required bool wide}) {
    switch (index) {
      case 0:
        return _buildChapter1(wide: wide);
      case 1:
        return _buildChapter2(wide: wide);
      case 2:
        return _buildChapter3(wide: wide);
      case 3:
        return _buildChapter4(wide: wide);
      case 4:
        return _buildChapter5(wide: wide);
      case 5:
        return _buildChapter6(wide: wide);
      default:
        return _buildChapter7();
    }
  }

  // ===========================================================================
  // 第 1 章 · 全站功能全景地图
  // ===========================================================================
  Widget _buildChapter1({required bool wide}) {
    const tools = <(IconData, String, String)>[
      (
        Icons.translate_rounded,
        '1. 正/负面双语芯片 + 14 万词库自动翻译',
        '一键把整段英文提示词拆成可点选的彩色胶囊，自动标注中文释义，点一下即可调权重、调词序或临时停用。',
      ),
      (
        Icons.bolt_outlined,
        '2. 芯片实时推荐词（打中文秒出英文 Tag）',
        '零英语门槛：直接在芯片框打中文（如“银发”“夕阳”“水手服”），实时弹出标准英文词条，点选即刻上屏。',
      ),
      (
        Icons.grid_view_outlined,
        '3. 多角色 5×5 可视化站位棋盘 + 互动标签',
        '直接在 5×5 棋盘上点选角色站位（A1~E5），配合 source# / target# / mutual# 互动语法，双人同框不串色。',
      ),
      (
        Icons.compare_outlined,
        '4. 本轮出图胶片条 + 同屏拉杆对比上一张',
        '连续生成的作品自动排成胶片条随时回看；点一下对比即可在画布里左右拖动拉杆，逐像素比对细微变化。',
      ),
      (
        Icons.casino_outlined,
        '5. 一键连抽队列（×1 / ×2 / ×4）+ {A|B} 抽卡',
        '选好倍数一次连抽多张不中断，随时可停；用 {红发|银发|金发} 随机语法，每次生成自动开出新组合。',
      ),
      (
        Icons.file_upload_outlined,
        '6. 桌面端拖 PNG 进画布一键复刻参数',
        '电脑端把原图 PNG 直接拖进主画布松手，自动识别并回填正负面词、尺寸、步数、引导系数与种子。',
      ),
      (
        Icons.photo_library_outlined,
        '7. 图库关键词检索 + 标星收藏 + 一键发往工具箱',
        '按日期、提示词、画风或种子快速找图；标星留住精选作品，支持一键发往图生图或后期工具箱。',
      ),
      (
        Icons.auto_fix_high_outlined,
        '8. 工具箱 4× 超分拉杆 + 缩放涂抹 + 批量重试',
        '本地 4× 高清放大支持同屏拉杆对比；打码支持缩放平移精准涂抹；批量流水线支持图库多选导入与失败一键重试。',
      ),
    ];

    const pages = <(IconData, String, String, String)>[
      (
        Icons.brush_outlined,
        '出图',
        '核心创作工作台',
        '输入正负面词、切芯片模式、挑画风预设、配多角色/参考图/图生图、选 ×1/×2/×4 连抽生成。',
      ),
      (
        Icons.collections_outlined,
        '图库',
        '作品归档与精选管理',
        '按天浏览作品、搜提示词/画风/种子、标星收藏、按构图筛选、一键复用参数或发往工具箱。',
      ),
      (
        Icons.history_rounded,
        '历史',
        '出图记录与参数回溯',
        '按时间追溯每次生成的参数组合，点一下即可把当时的提示词重新填回出图页，或定位到图库原图。',
      ),
      (
        Icons.bookmarks_outlined,
        '组合库',
        '常用词组一键拼接',
        '把常用画质、服饰、场景等词组分类整理，点一下直接追加进正面提示词，不用反复手打。',
      ),
      (
        Icons.menu_book_outlined,
        '灵感法典',
        '双词源词典与收藏词包',
        '按中文分类查阅海量标签，一键「+ 正面 / + 负面」安全追加不覆盖，还可管理个人词包与通配符。',
      ),
      (
        Icons.person_outline_rounded,
        '我的与工具箱',
        '后期精修、预设与个性设置',
        '进入本地图片工具箱（超分/打码/去隐私/混淆/批量流水线）、管理我的预设、画风预览与解析元数据。',
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sectionTitle(Icons.explore_outlined, '小猫绘图站能帮你做什么？'),
              const SizedBox(height: 8),
              Text(
                '小猫绘图站是一站式 AI 二次元与插画创作工具：无论你懂不懂英文，都能通过中文搜词、双语芯片、画风预设、多角色站位、参考图与局部重绘快速画出理想画面；出图后还能直接在本机完成 4× 超分放大、精准打码、去隐私防炸图和批量处理，手机与电脑端体验全面打通。',
                style: TextStyle(fontSize: 13.5, height: 1.65, color: Cat.ink),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _tagPill('中文搜词自动转英文', accent: true),
                  _tagPill('多角色 5×5 站位不串色', accent: true),
                  _tagPill('本地后期工具箱免上传', accent: true),
                  _tagPill('手机 / 桌面双端顺滑适配'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _sectionTitle(
            Icons.new_releases_outlined, '老用户升级速查 · 你可能还没用过的 8 大神器'),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (_, constraints) {
            final cols = constraints.maxWidth >= 660 ? 2 : 1;
            const gap = 10.0;
            final itemW = (constraints.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: tools.map((t) {
                return SizedBox(
                  width: itemW,
                  child: _card(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: _accentSoft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          alignment: Alignment.center,
                          child: Icon(t.$1, size: 18, color: _accent),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t.$2,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: Cat.ink,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                t.$3,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.5,
                                  color: Cat.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            );
          },
        ),
        const SizedBox(height: 18),
        _sectionTitle(Icons.dashboard_outlined, '6 大页面定位速查表'),
        const SizedBox(height: 10),
        _card(
          padding: EdgeInsets.zero,
          child: Column(
            children: List.generate(pages.length, (i) {
              final p = pages[i];
              return Column(
                children: [
                  if (i > 0) Divider(height: 1, color: Cat.line),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(p.$1, size: 19, color: _accent),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: wide ? 110 : 86,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.$2,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: Cat.ink,
                                ),
                              ),
                              Text(
                                p.$3,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: _accent,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            p.$4,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.5,
                              color: Cat.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            }),
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // 第 2 章 · 从零上手：AI 绘图原理与 3 步出第一张神图
  // ===========================================================================
  Widget _buildChapter2({required bool wide}) {
    const concepts = <(IconData, String, String)>[
      (
        Icons.add_circle_outline_rounded,
        '正面提示词（想要什么）',
        '告诉 AI 画面里必须画出的元素：人物、发型、穿搭、动作、光影与背景。用英文逗号分隔，越靠前的词权重越高、越容易被准确画出。',
      ),
      (
        Icons.remove_circle_outline_rounded,
        '负面提示词（不要什么）',
        '告诉 AI 尽量避开的雷区：比如多指（extra fingers）、手部畸形（bad hands）、模糊（blurry）、水印文字（watermark, text）等。',
      ),
      (
        Icons.palette_outlined,
        '画风预设（定下画风基调）',
        '不用自己背复杂的画师串，直接在「画风」栏挑一款喜欢的预设，整张图的线条、上色质感与光影氛围立刻统一。',
      ),
      (
        Icons.tune_rounded,
        '步数 / 引导 / 尺寸 / 种子',
        '步数是 AI 细化画面的遍数；引导系数决定 AI 有多“听话”；尺寸决定构图比例；种子是构图的随机编号，锁住它就能在同一构图上微调细节。',
      ),
    ];

    const steps = <(String, IconData, String, String)>[
      (
        'STEP 1',
        Icons.palette_outlined,
        '挑一款喜欢的画风预设',
        '点快捷条里的「画风」，在画风库里挑一款符合心意的预设作为底料，先把整体美感稳住。',
      ),
      (
        'STEP 2',
        Icons.sell_outlined,
        '切芯片模式，搜中文加词',
        '点提示词框右上角的「芯片」，直接输入中文关键词（如“银发”“学院风”“樱花”），点选弹出的英文 Tag 拼出画面。',
      ),
      (
        'STEP 3',
        Icons.crop_portrait_rounded,
        '选竖 / 横 / 方尺寸，点开始生成',
        '单人立绘选 832×1216 竖图，风景或双人选 1216×832 横图，头像选 1024×1024 方图，点「开始生成」等待数秒即出图。',
      ),
    ];

    const goldenRows = <(String, String, String)>[
      ('竖图（2:3）', '832 × 1216', '单人立绘、全身/半身角色展示首选，最稳最不容易裁切。'),
      ('横图（3:2）', '1216 × 832', '双人互动、大场景风景、电影宽屏氛围图首选。'),
      ('方图（1:1）', '1024 × 1024', '社交头像、面部精致特写、对称构图绘本插画。'),
      ('步数（Steps）', '28', '画质细节与出图速度的黄金平衡点，日常直接用 28 即可。'),
      ('引导系数（Scale）', '5.0 ~ 7.0（推荐 6.0）', '过低容易自由发挥跑题；过高容易色彩发灰、线条生硬。'),
      ('种子（Seed）', '留空随机 / 填入锁定', '抽新构图就留空；看到好构图想换衣服或微调表情，就锁住同一串种子。'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(Icons.psychology_outlined, '30 秒听懂 AI 绘图 4 大核心概念'),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (_, constraints) {
            final cols = constraints.maxWidth >= 660 ? 2 : 1;
            const gap = 10.0;
            final w = (constraints.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: concepts.map((c) {
                return SizedBox(
                  width: w,
                  child: _card(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(c.$1, size: 18, color: _accent),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                c.$2,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: Cat.ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          c.$3,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.55,
                            color: Cat.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            );
          },
        ),
        const SizedBox(height: 18),
        _sectionTitle(Icons.route_outlined, '手把手 3 步出第一张神图'),
        const SizedBox(height: 10),
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: List.generate(steps.length, (i) {
              final s = steps[i];
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: i < steps.length - 1 ? 10 : 0),
                  child: _buildStepCard(s.$1, s.$2, s.$3, s.$4),
                ),
              );
            }),
          )
        else
          Column(
            children: steps
                .map((s) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _buildStepCard(s.$1, s.$2, s.$3, s.$4),
                    ))
                .toList(),
          ),
        const SizedBox(height: 18),
        _sectionTitle(Icons.verified_outlined, '新手黄金参数速查表（直接照抄不翻车）'),
        const SizedBox(height: 10),
        _card(
          padding: EdgeInsets.zero,
          child: Column(
            children: List.generate(goldenRows.length, (i) {
              final r = goldenRows[i];
              return Column(
                children: [
                  if (i > 0) Divider(height: 1, color: Cat.line),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 11),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: wide ? 130 : 96,
                          child: Text(
                            r.$1,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Cat.ink,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: _accentSoft,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            r.$2,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _accent,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            r.$3,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.45,
                              color: Cat.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            }),
          ),
        ),
      ],
    );
  }

  Widget _buildStepCard(
      String badge, IconData icon, String title, String desc) {
    return _card(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _tagPill(badge, accent: true),
              const Spacer(),
              Icon(icon, size: 18, color: _accent),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Cat.ink,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            desc,
            style: TextStyle(fontSize: 12.5, height: 1.55, color: Cat.muted),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // 第 3 章 · 提示词（Tag）与权重保姆级教学 + 内嵌互动演示沙盒
  // ===========================================================================
  Widget _buildChapter3({required bool wide}) {
    const formulaLayers = <(Color, String, String, String)>[
      (
        Color(0xFFF59E0B),
        '1. 画质起手',
        '决定精细度与清晰度',
        'masterpiece, best quality',
      ),
      (
        Color(0xFFEC4899),
        '2. 人数与角色',
        '明确画几个人、什么定位',
        '1girl, solo',
      ),
      (
        Color(0xFF60A5FA),
        '3. 外貌与服饰',
        '发色、瞳色、衣着配饰',
        'silver hair, blue eyes, sailor uniform',
      ),
      (
        Color(0xFF34D399),
        '4. 动作与表情',
        '姿势、视线与情绪氛围',
        'gentle smile, looking at viewer, standing',
      ),
      (
        Color(0xFFA78BFA),
        '5. 场景与光影',
        '背景环境、时间与打光',
        'cherry blossoms, cinematic lighting, depth of field',
      ),
    ];

    const rescueList = <(IconData, String, String, String)>[
      (
        Icons.front_hand_outlined,
        '崩手 / 多指',
        '负面补全 bad hands, extra fingers, missing fingers',
        '已有好图则点「发往图生图」涂抹手部蒙版，重绘强度 0.50~0.60 局部重绘。',
      ),
      (
        Icons.palette_outlined,
        '画风跑偏 / 变淡',
        '检查是否混入了冲突画风词（如 3d 与 watercolor 并存）',
        '固定一款画风预设并设为前置，引导系数保持在 5.5 ~ 6.5。',
      ),
      (
        Icons.text_fields_rounded,
        '出现水印 / 乱码文字',
        '负面加入 text, watermark, signature, logo, username',
        '画面里避免写 poster、magazine 等自带排版文字倾向的词。',
      ),
      (
        Icons.face_retouching_natural_outlined,
        '远景脸崩 / 五官模糊',
        '全身远景里脸部像素占比小，容易丢失细节',
        '正面补 detailed eyes，成图后可用工具箱「4× 超分」或局部重绘面部精修。',
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(Icons.view_stream_outlined, '万能写词 5 层黄金公式'),
        const SizedBox(height: 10),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '写提示词不用靠玄学，按下面 5 层从左到右排列，AI 最容易精准理解你的画面：',
                style: TextStyle(fontSize: 13, height: 1.5, color: Cat.muted),
              ),
              const SizedBox(height: 12),
              ...formulaLayers.map((layer) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: layer.$1.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: layer.$1.withValues(alpha: 0.35)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 4,
                            height: 34,
                            margin: const EdgeInsets.only(right: 10, top: 2),
                            decoration: BoxDecoration(
                              color: layer.$1,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  crossAxisAlignment:
                                      WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      layer.$2,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: Cat.ink,
                                      ),
                                    ),
                                    Text(
                                      layer.$3,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: Cat.muted,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  layer.$4,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontFamily: 'monospace',
                                    color: Cat.ink.withValues(alpha: 0.9),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  )),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _sectionTitle(
            Icons.touch_app_outlined, '互动演示沙盒：亲手点两下秒懂芯片、权重与停用'),
        const SizedBox(height: 10),
        _ChipSandboxDemo(
          accent: _accent,
          accentSoft: _accentSoft,
          cardBg: _cardBg,
          subBg: _subBg,
        ),
        const SizedBox(height: 18),
        _sectionTitle(Icons.rule_outlined, '权重语法速查与负面防坑急救指南'),
        const SizedBox(height: 10),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _syntaxBadge('1.2::silver hair::', '增强 20% 存在感'),
                  _syntaxBadge('0.8::flower::', '减弱 20% 存在感'),
                  _syntaxBadge('/*flower*/', '临时停用（发图自动跳过但保留原词）'),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '安全权重区间建议保持在 0.75 ~ 1.35。单个词超过 1.5 容易造成画面过曝、色彩失真或强行吞掉其他元素。',
                style: TextStyle(fontSize: 12.5, height: 1.5, color: Cat.muted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (_, constraints) {
            final cols = constraints.maxWidth >= 660 ? 2 : 1;
            const gap = 10.0;
            final w = (constraints.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: rescueList.map((r) {
                return SizedBox(
                  width: w,
                  child: _card(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(r.$1, size: 18, color: _accent),
                            const SizedBox(width: 8),
                            Text(
                              r.$2,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: Cat.ink,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          r.$3,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _accent,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          r.$4,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.5,
                            color: Cat.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            );
          },
        ),
      ],
    );
  }

  Widget _syntaxBadge(String code, String desc) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: _subBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Cat.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            code,
            style: TextStyle(
              fontSize: 12,
              fontFamily: 'monospace',
              fontWeight: FontWeight.w700,
              color: _accent,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            desc,
            style: TextStyle(fontSize: 12, color: Cat.ink),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // 第 4 章 · 进阶创作：多角色站位、参考图、图生图与抽卡工作流
  // ===========================================================================
  Widget _buildChapter4({required bool wide}) {
    const interactions = <(String, String, String)>[
      (
        'source# 主动发起方',
        '写在「发起动作的角色」卡片里',
        'source#hugging（主动拥抱）、source#patting head（主动摸头）、source#feeding（主动喂食）',
      ),
      (
        'target# 被动接受方',
        '写在「接受动作的角色」卡片里',
        'target#hugging（被拥抱）、target#patting head（被摸头）、target#feeding（被喂食）',
      ),
      (
        'mutual# 双方互相',
        '两位角色各自都写或写在公共互动处',
        'mutual#holding hands（互相牵手）、mutual#looking at another（彼此对视）',
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sectionTitle(Icons.groups_outlined, '多角色不串色秘籍'),
              const SizedBox(height: 8),
              Text(
                '以前把两个角色写进同一个大输入框，经常出现“A 的头发染到 B 身上”的串色现象。正确拆法非常简单：\n'
                '• 主提示词：只写画质、总人数（如 2girls）、公共场景与整体光影；\n'
                '• 多角色卡片：每位角色建一张独立卡片，把各自的发色、瞳色、服饰和专属表情写进各自的卡片，再点选 5×5 站位棋盘拉开距离。',
                style: TextStyle(fontSize: 13, height: 1.65, color: Cat.ink),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _sectionTitle(
            Icons.grid_on_rounded, '互动体验：5×5 可视化角色站位棋盘（点格点实时看坐标）'),
        const SizedBox(height: 10),
        _PositionGridDemo(
          accent: _accent,
          accentSoft: _accentSoft,
          cardBg: _cardBg,
          subBg: _subBg,
        ),
        const SizedBox(height: 16),
        _sectionTitle(Icons.sync_alt_rounded, '双人互动标签中英对照'),
        const SizedBox(height: 10),
        _card(
          padding: EdgeInsets.zero,
          child: Column(
            children: List.generate(interactions.length, (i) {
              final it = interactions[i];
              return Column(
                children: [
                  if (i > 0) Divider(height: 1, color: Cat.line),
                  Padding(
                    padding: const EdgeInsets.all(13),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _tagPill(it.$1, accent: true),
                            Text(
                              it.$2,
                              style: TextStyle(fontSize: 12, color: Cat.muted),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          it.$3,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.5,
                            color: Cat.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            }),
          ),
        ),
        const SizedBox(height: 16),
        _sectionTitle(Icons.photo_filter_outlined, '精准参考图与图生图 / 局部重绘'),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (_, constraints) {
            final cols = constraints.maxWidth >= 660 ? 2 : 1;
            const gap = 10.0;
            final w = (constraints.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                SizedBox(
                  width: w,
                  child: _card(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.person_pin_outlined,
                                size: 18, color: _accent),
                            const SizedBox(width: 8),
                            Text(
                              '精准参考（保持角色一致）',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: Cat.ink,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '• 仅角色：只锁定人物长相、发型与标志特征，画风随你自由换；\n'
                          '• 角色 + 画风：把人物与原图笔触一起搬进新场景；\n'
                          '• 服装参考：保留参考图里的穿搭元素。参考强度建议先从 0.6 起步。',
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.55,
                            color: Cat.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(
                  width: w,
                  child: _card(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.brush_outlined,
                                size: 18, color: _accent),
                            const SizedBox(width: 8),
                            Text(
                              '图生图 & 局部重绘蒙版',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: Cat.ink,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '上传底图或从图库点「发往图生图」，用蒙版画笔涂抹想修改的局部（修手、换表情、换衣服）。\n'
                          '重绘强度黄金区间：0.45 ~ 0.65。低于 0.35 改动极小，高于 0.75 会明显偏离原底图结构。',
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.55,
                            color: Cat.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        _sectionTitle(Icons.burst_mode_outlined, '高频抽卡与复刻工作流'),
        const SizedBox(height: 10),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _bulletRow(Icons.compare_outlined, '胶片条 + 拉杆对比上一张',
                  '本轮连续生成的作品会自动列在画布底部胶片条里，随时点选回看；打开「对比上一张」即可左右滑动拉杆，直观挑出最精致的一张。'),
              const SizedBox(height: 10),
              _bulletRow(Icons.repeat_rounded, '一键连抽队列（×1 / ×2 / ×4）',
                  '在「开始生成」左侧选择 ×2 或 ×4，点一次就会自动连续抽多张；中途想停随时点红色「停止连抽」即可优雅结束。'),
              const SizedBox(height: 10),
              _bulletRow(Icons.shuffle_rounded, '{A|B} 随机抽卡与提示词包',
                  '在提示词里写 {pink hair|silver hair|blonde hair}，每次生成会自动随机抽取其中一项。需要进阶词包/通配符功能时，可在「我的 → 设置 → 显示词包与通配符入口」按需开启。'),
              const SizedBox(height: 10),
              _bulletRow(Icons.file_download_done_outlined, 'PC 端拖入 PNG 一键复刻参数',
                  '电脑端直接把带有元数据的 PNG 原图拖进主画布，松手即刻自动填充正负面提示词、尺寸、步数、引导系数与种子。'),
            ],
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // 第 5 章 · 全软件功能逐一详解
  // ===========================================================================
  Widget _buildChapter5({required bool wide}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _detailBlock(
          icon: Icons.menu_book_outlined,
          title: '灵感法典（词典与词包）',
          subtitle: '不会写英文也能秒拼专业提示词',
          points: const [
            '双词源搜索：同时覆盖海量内置词库与精选分类标签，输入中文或英文片段都能精准命中。',
            '安全追加不覆盖：每条词条都提供「+ 正面」与「+ 负面」一键按钮，直接追加到末尾，绝不误删你辛辛苦苦写好的原词。',
            '我的收藏与个人词包：把常用光影、表情、服饰点星收藏，或者建自己的个人词包与通配符组合，随时一键调用。',
          ],
        ),
        const SizedBox(height: 12),
        _detailBlock(
          icon: Icons.photo_library_outlined,
          title: '图库 & 历史记录',
          subtitle: '找图快、不丢图、随时二次创作',
          points: const [
            '按天索引与多维筛选：按日期快速定位，支持搜索提示词、画风或种子，也可按竖图/横图/方图构图筛选或只看标星收藏。',
            '本地缓存对齐不误报过期：已缓存到本地的作品会智能对齐展示，浏览流畅且不会误报失效。',
            '一键流转：看中任意作品可直接「复用参数」回填出图页、「发往图生图」做局部精修，或「发往工具箱」做超分与后期处理。',
          ],
        ),
        const SizedBox(height: 12),
        _detailBlock(
          icon: Icons.auto_fix_high_outlined,
          title: '图片工具箱（本地离线处理）',
          subtitle: '从高清放大到发群防炸图，全部在设备本地完成',
          points: const [
            '4× 高清超分：内置同屏拉杆对比与「长按看原图」，发丝、眼睛高光与布料纹理提升一眼可见。',
            'AI 自动打码 & 手动精准涂抹：支持 AI 自动识别部位打码；手动模式支持双指/滚轮缩放、平移拖动以及实时画笔预览圈，小细节也能涂得干干净净。',
            '六重核弹去隐私：彻底抹除 PNG/JPG 隐形元数据与特征指纹，有效防止发群被吞图或画质异常压缩。',
            'Gilbert 混淆 / PNG 伪装 / 水印 / 裁切：涵盖创意保护、常规加水印与比例裁切，并按功能自动归类导出目录与独立相册，查找井井有条。',
          ],
        ),
        const SizedBox(height: 12),
        _detailBlock(
          icon: Icons.playlist_play_rounded,
          title: '批量流水线',
          subtitle: '多张作品一次串行跑完，省心省力',
          points: const [
            '支持直接从「我的图库」多选导入，也支持从本机相册/文件夹批量选图。',
            '一次勾选多个步骤（例如：先 4× 超分 → 再去隐私 → 再加自定义水印），全自动按顺序串行跑完。',
            '跑完后点击任意单张即可放大并拖动拉杆对比前后差异；个别图片想换参数或中途失败，支持单张重跑与「失败项一键重试」。',
          ],
        ),
      ],
    );
  }

  Widget _detailBlock({
    required IconData icon,
    required String title,
    required String subtitle,
    required List<String> points,
  }) {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: _accentSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 18, color: _accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Cat.ink,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 12, color: Cat.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...points.map((pt) => Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: _accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        pt,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.55,
                          color: Cat.ink.withValues(alpha: 0.92),
                        ),
                      ),
                    ),
                  ],
                ),
              )),
        ],
      ),
    );
  }

  // ===========================================================================
  // 第 6 章 · 一键抄作业实战配方库（8 套精选模板）
  // ===========================================================================
  Widget _buildChapter6({required bool wide}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _card(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(Icons.tips_and_updates_outlined, size: 18, color: _accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '点任意配方底部的「一键填入出图页」，系统会自动填好正负面提示词、推荐尺寸、步数 28 与引导 6.0，并直接切回出图页！',
                  style: TextStyle(fontSize: 12.5, height: 1.5, color: Cat.ink),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ..._recipes.map((r) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: _accentSoft,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '${r.id}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: _accent,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                r.title,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: Cat.ink,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  _tagPill(r.tag, accent: true),
                                  _tagPill('${r.width} × ${r.height}'),
                                  _tagPill('步数 28 · 引导 6.0'),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '思路拆解：${r.idea}',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.55,
                        color: Cat.muted,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _promptPreviewBox('正面提示词', r.prompt, isNeg: false),
                    const SizedBox(height: 8),
                    _promptPreviewBox('负面提示词', r.negative, isNeg: true),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _copyText(r.prompt, '正面提示词'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 38),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          icon: const Icon(Icons.copy_outlined, size: 15),
                          label: const Text('复制正面词',
                              style: TextStyle(fontSize: 12.5)),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () => _applyRecipe(r),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 38),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 14),
                            ),
                            icon: const Icon(Icons.bolt_rounded, size: 16),
                            label: const Text(
                              '一键填入出图页',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            )),
      ],
    );
  }

  Widget _promptPreviewBox(String label, String content,
      {required bool isNeg}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: _subBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Cat.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: isNeg ? Cat.danger : _accent,
            ),
          ),
          const SizedBox(height: 4),
          SelectableText(
            content,
            style: TextStyle(
              fontSize: 11.5,
              fontFamily: 'monospace',
              height: 1.45,
              color: Cat.ink.withValues(alpha: 0.9),
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // 第 7 章 · 新手高频避坑 Q&A（10 问 10 答）
  // ===========================================================================
  Widget _buildChapter7() {
    final allExpanded = _expandedQa.length == _qaItems.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '点击任意问题展开完整解答（共 ${_qaItems.length} 问）',
                style: TextStyle(fontSize: 12.5, color: Cat.muted),
              ),
            ),
            TextButton.icon(
              onPressed: () {
                setState(() {
                  if (allExpanded) {
                    _expandedQa.clear();
                  } else {
                    _expandedQa
                        .addAll(List.generate(_qaItems.length, (i) => i));
                  }
                });
              },
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              icon: Icon(
                allExpanded
                    ? Icons.unfold_less_rounded
                    : Icons.unfold_more_rounded,
                size: 16,
              ),
              label: Text(
                allExpanded ? '全部收起' : '全部展开',
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ...List.generate(_qaItems.length, (i) {
          final qa = _qaItems[i];
          final open = _expandedQa.contains(i);
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _card(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () {
                      setState(() {
                        if (open) {
                          _expandedQa.remove(i);
                        } else {
                          _expandedQa.add(i);
                        }
                      });
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 13),
                      child: Row(
                        children: [
                          Icon(
                            open
                                ? Icons.help_rounded
                                : Icons.help_outline_rounded,
                            size: 18,
                            color: open ? _accent : Cat.muted,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              qa.question,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: Cat.ink,
                              ),
                            ),
                          ),
                          Icon(
                            open
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            size: 20,
                            color: Cat.muted,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (open) ...[
                    Divider(height: 1, color: Cat.line),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            qa.answer,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.6,
                              color: Cat.ink.withValues(alpha: 0.92),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              color: _accentSoft,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(Icons.lightbulb_outline_rounded,
                                    size: 15, color: _accent),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    qa.tip,
                                    style: TextStyle(
                                      fontSize: 12,
                                      height: 1.45,
                                      color: Cat.ink,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  // ===========================================================================
  // 公共基础组件
  // ===========================================================================
  Widget _card({required Widget child, EdgeInsets? padding}) {
    return Container(
      padding: padding ?? const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Cat.line),
      ),
      child: child,
    );
  }

  Widget _sectionTitle(IconData icon, String title) {
    return Row(
      children: [
        Icon(icon, size: 18, color: _accent),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Cat.ink,
            ),
          ),
        ),
      ],
    );
  }

  Widget _tagPill(String text, {bool accent = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: accent ? _accentSoft : _subBg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: accent ? _accent.withValues(alpha: 0.35) : Cat.line,
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: accent ? _accent : Cat.muted,
        ),
      ),
    );
  }

  Widget _bulletRow(IconData icon, String title, String desc) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: _accent),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: Cat.ink,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                desc,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  color: Cat.muted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// 第 3 章互动演示组件：迷你芯片权重与停用沙盒
// =============================================================================
class _DemoChip {
  final String en;
  final String zh;
  final int orderRank;
  final Color color;
  double weight;
  bool muted;

  _DemoChip({
    required this.en,
    required this.zh,
    required this.orderRank,
    required this.color,
    this.weight = 1.0,
    this.muted = false,
  });

  String toSyntax() {
    final hasW = (weight - 1.0).abs() >= 0.01;
    final wStr = weight.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
    final core = hasW ? '$wStr::$en::' : en;
    return muted ? '/*$core*/' : core;
  }
}

class _ChipSandboxDemo extends StatefulWidget {
  final Color accent;
  final Color accentSoft;
  final Color cardBg;
  final Color subBg;

  const _ChipSandboxDemo({
    required this.accent,
    required this.accentSoft,
    required this.cardBg,
    required this.subBg,
  });

  @override
  State<_ChipSandboxDemo> createState() => _ChipSandboxDemoState();
}

class _ChipSandboxDemoState extends State<_ChipSandboxDemo> {
  late List<_DemoChip> _chips;
  int _selected = 2; // 默认选中 silver hair，方便用户立刻调权重体验
  String _statusTip = '点上方任意演示芯片，试试调权重、停用或移到最前，下方语法会实时变化。';

  @override
  void initState() {
    super.initState();
    _chips = _initialChips();
  }

  List<_DemoChip> _initialChips() => [
        _DemoChip(
          en: 'masterpiece',
          zh: '杰作',
          orderRank: 0,
          color: const Color(0xFFF59E0B),
        ),
        _DemoChip(
          en: '1girl',
          zh: '单人女孩',
          orderRank: 1,
          color: const Color(0xFFEC4899),
        ),
        _DemoChip(
          en: 'silver hair',
          zh: '银发',
          orderRank: 2,
          color: const Color(0xFF60A5FA),
          weight: 1.25,
        ),
        _DemoChip(
          en: 'cinematic lighting',
          zh: '电影光影',
          orderRank: 3,
          color: const Color(0xFFA78BFA),
        ),
        _DemoChip(
          en: 'flower',
          zh: '花朵',
          orderRank: 4,
          color: const Color(0xFF34D399),
          muted: true,
        ),
      ];

  void _adjustWeight(double delta) {
    setState(() {
      final c = _chips[_selected];
      final next = ((c.weight + delta) * 20).round() / 20.0;
      c.weight = next.clamp(0.5, 2.0);
      _statusTip =
          '已将「${c.en}（${c.zh}）」权重调为 ${c.weight.toStringAsFixed(2)}，注意下方 NovelAI 语法变化。';
    });
  }

  void _toggleMute() {
    setState(() {
      final c = _chips[_selected];
      c.muted = !c.muted;
      _statusTip = c.muted
          ? '已临时停用「${c.en}」，语法变为 /*...*/，出图时会自动跳过但保留原词方便随时恢复。'
          : '已重新启用「${c.en}」，它将参与本次出图。';
    });
  }

  void _moveToFront() {
    setState(() {
      if (_selected == 0) {
        _statusTip = '「${_chips[0].en}」已经在最前面，拥有最高词序优先级！';
        return;
      }
      final item = _chips.removeAt(_selected);
      _chips.insert(0, item);
      _selected = 0;
      _statusTip = '已将「${item.en}」移到最前面：越靠前的词越容易被 AI 优先画出。';
    });
  }

  void _demoOrganize() {
    setState(() {
      final currentEn = _chips[_selected].en;
      _chips.sort((a, b) {
        if (a.muted != b.muted) return a.muted ? 1 : -1;
        return a.orderRank.compareTo(b.orderRank);
      });
      _selected = _chips.indexWhere((c) => c.en == currentEn).clamp(0, _chips.length - 1);
      _statusTip = '已完成演示一键整理：按「画质 → 角色 → 外貌 → 光影」归序，停用词统一后置。';
    });
  }

  void _reset() {
    setState(() {
      _chips = _initialChips();
      _selected = 2;
      _statusTip = '已重置演示沙盒。';
    });
  }

  @override
  Widget build(BuildContext context) {
    final cur = _chips[_selected];
    final fullSyntax = _chips.map((c) => c.toSyntax()).join(', ');
    final activeSyntax =
        _chips.where((c) => !c.muted).map((c) => c.toSyntax()).join(', ');

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: widget.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: widget.accent.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.science_outlined, size: 17, color: widget.accent),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  '迷你芯片交互沙盒（可自由点击体验）',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: Cat.ink,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _reset,
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 15),
                label: const Text('重置', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List.generate(_chips.length, (i) {
              final c = _chips[i];
              final sel = i == _selected;
              final hasW = (c.weight - 1.0).abs() >= 0.01;
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(() => _selected = i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: c.muted
                        ? widget.subBg
                        : c.color.withValues(alpha: sel ? 0.24 : 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: sel
                          ? c.color
                          : (c.muted
                              ? Cat.line
                              : c.color.withValues(alpha: 0.35)),
                      width: sel ? 1.6 : 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (c.muted) ...[
                        Icon(Icons.visibility_off_outlined,
                            size: 13, color: Cat.muted),
                        const SizedBox(width: 4),
                      ],
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            c.en,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: c.muted ? Cat.muted : Cat.ink,
                              decoration: c.muted
                                  ? TextDecoration.lineThrough
                                  : TextDecoration.none,
                            ),
                          ),
                          Text(
                            c.zh,
                            style: TextStyle(
                              fontSize: 10.5,
                              color: c.muted ? Cat.muted : Cat.muted,
                            ),
                          ),
                        ],
                      ),
                      if (hasW) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                            color: c.color.withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            c.weight.toStringAsFixed(2),
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: c.muted ? Cat.muted : Cat.ink,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 12),
          // 操作控制区
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: widget.subBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Cat.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '当前选中：${cur.en}（${cur.zh}） · 权重 ${cur.weight.toStringAsFixed(2)}${cur.muted ? " · 已停用" : ""}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Cat.ink,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _adjustWeight(-0.05),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.remove_rounded, size: 15),
                      label:
                          const Text('-0.05', style: TextStyle(fontSize: 12)),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _adjustWeight(0.05),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 15),
                      label:
                          const Text('+0.05', style: TextStyle(fontSize: 12)),
                    ),
                    OutlinedButton.icon(
                      onPressed: _toggleMute,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: Icon(
                        cur.muted
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 15,
                      ),
                      label: Text(
                        cur.muted ? '重新启用' : '临时停用',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _moveToFront,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.vertical_align_top_rounded,
                          size: 15),
                      label:
                          const Text('移到最前', style: TextStyle(fontSize: 12)),
                    ),
                    FilledButton.icon(
                      onPressed: _demoOrganize,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      icon: const Icon(Icons.cleaning_services_outlined,
                          size: 15),
                      label: const Text('演示一键整理',
                          style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _statusTip,
            style: TextStyle(fontSize: 12, color: widget.accent),
          ),
          const SizedBox(height: 10),
          // 实时 NovelAI 语法输出框
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: widget.subBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Cat.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '实时 NovelAI 原生语法输出',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Cat.muted,
                  ),
                ),
                const SizedBox(height: 5),
                SelectableText(
                  fullSyntax,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w600,
                    height: 1.5,
                    color: Cat.ink,
                  ),
                ),
                Divider(height: 16, color: Cat.line),
                Text(
                  '出图时实际发送给 AI（自动剔除 /*...*/ 停用词）',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Cat.success,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  activeSyntax.isEmpty ? '（当前全部词条均已停用）' : activeSyntax,
                  style: TextStyle(
                    fontSize: 12,
                    fontFamily: 'monospace',
                    height: 1.45,
                    color: Cat.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// 第 4 章互动体验组件：5×5 站位棋盘演示（直接复用 CharPositionGrid）
// =============================================================================
class _PositionGridDemo extends StatefulWidget {
  final Color accent;
  final Color accentSoft;
  final Color cardBg;
  final Color subBg;

  const _PositionGridDemo({
    required this.accent,
    required this.accentSoft,
    required this.cardBg,
    required this.subBg,
  });

  @override
  State<_PositionGridDemo> createState() => _PositionGridDemoState();
}

class _PositionGridDemoState extends State<_PositionGridDemo> {
  double _x = 0.3;
  double _y = 0.5;
  bool _autoPos = false;

  String get _zoneHint {
    if (_autoPos) {
      return '当前为 AI 自动站位：由模型自行安排构图，适合单人或不讲究左右顺序的双人图。';
    }
    final horiz = _x <= 0.3
        ? '画面左侧'
        : (_x >= 0.7 ? '画面右侧' : '画面中央');
    final vert = _y <= 0.3
        ? '偏上'
        : (_y >= 0.7 ? '偏下' : '中段');
    return '角色将优先出现在「$horiz · $vert」（坐标 ${_x.toStringAsFixed(1)}, ${_y.toStringAsFixed(1)}）。双人同框时，把角色 A 放 B3、角色 B 放 D3 最稳不易重叠。';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: widget.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: widget.accent.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.my_location_outlined, size: 17, color: widget.accent),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  '点击下方任意格点（A1 ~ E5）体验角色站位变化',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Cat.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          CharPositionGrid(
            x: _x,
            y: _y,
            autoPos: _autoPos,
            onChanged: (nx, ny, na) {
              setState(() {
                _x = nx;
                _y = ny;
                _autoPos = na;
              });
            },
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: widget.subBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Cat.line),
            ),
            child: Text(
              _zoneHint,
              style: TextStyle(fontSize: 12.5, height: 1.5, color: Cat.ink),
            ),
          ),
        ],
      ),
    );
  }
}
