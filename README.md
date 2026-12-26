# XiaoMaoNAI（小猫 NAI）

一款**专职 NovelAI**、**完全离线优先**、**无任何私有后端服务器**的跨平台开源创作前端（支持 **Android** 与 **Windows**）。

> **网络边界承诺**：本应用除向你主动配置的 NovelAI 官方接口（`image.novelai.net` / `api.novelai.net`，或你填写的自定义反代地址）以及可选的 OpenAI 兼容接口发起模型推理请求外，**不存在任何其它联网请求、遥测上报或私有服务器依赖**。

## 核心特性

### 1. 全功能 NovelAI 原生直连
- 支持 **NAI Diffusion V5 / V4.5 / V4 / V3 / Furry V3** 全系列模型
- 支持 **多角色自由站位**（`v4_prompt.char_captions` + 九宫格坐标）
- 支持 **V4.5 / V5 精确参考图**（Director Reference：角色+画风 / 仅角色 / 仅画风 / V5 服装参考）
- 支持 **图生图（img2img）与蒙版重绘（infill）**，内置离线蒙版涂抹编辑器
- 支持 **自定义反代基址**，实时查询账号订阅等级与剩余 Anlas
- 内置可选 **OpenAI 兼容接口（`/v1/images/generations`）** 备用模式

### 2. 双 UI 工作台 & 双端原生适配
- **Studio 光学毛玻璃工作台**（默认）与 **经典原版 UI** 一键无损切换
- **Android 手机端**与 **Windows 宽屏桌面端**深度适配（侧边导航坞、画布滚轮缩放、快捷键、拖放读图、自定义本地保存目录）

### 3. 全内置离线资源（开箱即用，零额外联网）
- **完整离线 Danbooru 中英标签词库**：内置 SQLite 词库，Android 原生 SQLite 与 Windows `winsqlite3` FFI 毫秒级补全与离线 Tag 翻译
- **全量离线灵感法典**：内置 15 本共 78,000+ 条 NAI 常用法典词条与画师词典，支持离线分类筛选、搜索、收藏、词包与 `__随机通配符__`
- **本地 ONNX AI 后期工作台（Studio Lab）**：
  - 3 档内置二次元超分模型（`AnimeV3`、`Real-ESRGAN x4plus_anime_6B`、`4x-AnimeSharp`）+ 直连 NovelAI 官方超分
  - 内置动漫隐私检测自动打码模型（`censor_v1_s.onnx`）+ 手动框选打码
  - 核弹级去隐私元数据（Nuclear Strip）、调色裁切、方印/文字/Logo 水印、Gilbert2D 混淆还原、漫画嵌字、批量流水线与本地 ZIP 打包
- **纯本地图库 & 历史双向联动**：按天分组、收藏搜索、一键回填完整参数、PNG/JPEG 元数据解析、组合库与图文互动教程

## 本地构建

环境要求：Flutter SDK 3.x、Android SDK（构建 APK）、Visual Studio Build Tools（构建 Windows）。

```bash
flutter pub get
flutter analyze
flutter test

# 编译 Windows 桌面端
flutter build windows --release

# 编译 Android APK
flutter build apk --release
```

## 致谢与合规声明

- 本项目为社区独立开源的第三方 NovelAI 前端，**与 NovelAI / Anlatan 官方无任何隶属或合作关系**，请用户在使用时自行遵守 NovelAI 服务条款及当地法律法规。
- 内置离线 AI 模型（Real-ESRGAN、4x-AnimeSharp、DeepGHS anime_censor_detection）、离线标签词库及社区法典词条的**原作者、原仓库地址与对应许可协议**均完整列明于 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。如有任何版权或下架需求，欢迎通过 Issue 联系，我们将第一时间处理。

## 开源协议

本项目源代码遵循 **GNU General Public License v3.0 (GPL-3.0)** 协议开源，详见 [LICENSE](LICENSE)。第三方内置模型权重与数据遵循其各自原仓库许可协议，详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
