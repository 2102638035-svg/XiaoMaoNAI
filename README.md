<div align="center">

<img src="assets/icon.png" width="96" height="96" alt="XiaoMaoNAI Icon" />

# XiaoMaoNAI（小猫 NAI）

**专职 NovelAI · 全内置离线优先 · 零私有服务器的跨平台开源创作前端**

*An open-source, offline-first, privacy-focused NovelAI frontend for Android & Windows.*

[![Release](https://img.shields.io/github/v/release/2102638035-svg/XiaoMaoNAI?style=flat-square&color=ff6b9d)](https://github.com/2102638035-svg/XiaoMaoNAI/releases/latest)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg?style=flat-square)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-Android%20%7C%20Windows-success?style=flat-square)](https://github.com/2102638035-svg/XiaoMaoNAI/releases/latest)
[![Offline First](https://img.shields.io/badge/Network-Zero%20Private%20Server-orange?style=flat-square)](#网络边界与隐私承诺)

[**📦 直接下载安装包 (Releases)**](https://github.com/2102638035-svg/XiaoMaoNAI/releases/latest) · [**📖 第三方致谢与合规声明**](THIRD_PARTY_NOTICES.md) · [**🐛 反馈问题 (Issues)**](https://github.com/2102638035-svg/XiaoMaoNAI/issues)

</div>

---

## ✨ 为什么选择 XiaoMaoNAI？

市面上很多绘图工具要么依赖作者私有后端、要么需要自己折腾配置环境与模型下载。**XiaoMaoNAI 的理念很简单：零私有服务器 + 零额外联网 + 装完即用。**

| 维度 | XiaoMaoNAI 特性 |
|---|---|
| **网络与隐私** | **100% 本地运行**。除你主动发起的 NovelAI / 自定义反代 / 可选 OpenAI 模型请求外，**零其它联网请求、零遥测、零账号体系**。 |
| **NAI 原生协议** | 完整支持 **V5 / V4.5 / V4 / V3 / Furry V3**、多角色自由站位（`char_captions`）、V4.5/V5 精确参考图、图生图与蒙版重绘（`infill`）、NAI 官方超分直连、Anlas 实时查询。 |
| **双端 & 双 UI** | **Android 手机端 + Windows 桌面端**原生适配；内置 **Studio 光学毛玻璃工作台** 与 **经典原版 UI** 一键无损切换。 |
| **开箱即用离线资源** | 完整 **Danbooru 中英 SQLite 标签词库** + **15 本 78,218 条离线灵感法典** + **4 个本地 ONNX 超分/打码模型**全部内置，无需任何额外下载。 |

---

## 📦 快速下载与使用（无需编译）

前往 [**Releases 页面**](https://github.com/2102638035-svg/XiaoMaoNAI/releases/latest) 下载对应平台的成品安装包：

- **Android 手机端**：下载 `XiaoMaoNAI-v1.0.0-Android-arm64.apk` 直接安装。
- **Windows 电脑端**：下载 `XiaoMaoNAI-v1.0.0-Windows-x64.zip`，解压后双击 `XiaoMaoNAI.exe` 绿色免安装运行。

### 30 秒上手
1. 打开应用，进入 **「我的」→「NovelAI 账号与反代配置」**。
2. 填入你的 NovelAI **Persistent API Token**（`pst-` 开头；如需通过自定义反代连接，可一并填入反代地址）。
3. 点击 **「保存并校验 Token」** 确认订阅与 Anlas 余额后，返回 **「出图」** 页即可开始创作！

> 💡 **关于安装包体积（约 250~340 MB）**：因为应用已将完整 Danbooru 词库、7.8 万条离线法典及 4 个 ONNX 神经网络模型全部内置进包内，换来的是**断网也能毫秒检索词库与法典、本地直接跑 AI 超分和自动打码、彻底告别外部资源失效**。

---

## 🛠️ 完整功能一览

### 1. 全功能 NovelAI 原生直连引擎
- **全模型支持**：NAI Diffusion V5 Full/Curated、V4.5 Full/Curated、V4 Full/Curated、V3、Furry V3
- **多角色自由站位**：支持最多 6 位角色独立描述 + 九宫格坐标精准控制（`v4_prompt.char_captions`）
- **V4.5 / V5 精确参考图**：支持多张参考图（角色+画风 / 仅角色 / 仅画风 / V5 专属服装参考）与强度独立调节
- **图生图 & 蒙版重绘**：内置离线画笔/橡皮/撤销/反选蒙版编辑器，自动切换 `-inpainting` 模型
- **反代与扩展**：支持自定义 NovelAI 生图/账号反代 Base URL；同时保留可选 **OpenAI 兼容接口（`/v1/images/generations`）** 备用模式

### 2. 离线提示词与灵感体系
- **内置完整 Danbooru 词库**：Android 原生 SQLite 与 Windows `winsqlite3` FFI 驱动，支持中英文双向毫秒补全与离线 Tag 翻译
- **全量离线灵感法典**：内置 15 本共 **78,218 条**常用法典与画师词典，支持书目切换、分类筛选、关键词秒搜、收藏、个人词包与 `__随机通配符__`
- **芯片权重编辑器 & 组合库**：可视化 Tag 芯片增减权重、本地预设与组合库一键拼装、内置 7 章保姆级图文交互教程

### 3. Studio Lab 本地后期工作台（内置 ONNX AI）
- **三档本地 AI 二次元超分**（ONNX Runtime 分块离线推理）：`AnimeV3`（极速）、`Real-ESRGAN x4plus_anime_6B`（高画质）、`4x-AnimeSharp`（旗舰），并支持直连 NovelAI 官方云端超分
- **本地 AI 自动隐私打码 + 手动打码**：内置 `censor_v1_s.onnx` 自动框选识别与手动涂抹遮挡
- **全能工具链**：六重核弹级去隐私元数据（Nuclear Strip）、PNG/JPEG 元数据解析与一键回填参数、调色裁切、方印/文字/Logo 水印、Gilbert2D 混淆与还原、漫画嵌字、批量流水线与本地 ZIP 打包
- **纯本地图库 & 历史双向联动**：按生成天数分组、收藏与搜索、图库与历史一键互跳、桌面端自定义保存目录与出图自动落盘

---

## 🔒 网络边界与隐私承诺

- 本应用**不存在任何私有后端服务器**。
- 除用户主动触发的 **NovelAI 官方（或用户自填反代）** 与 **可选 OpenAI 兼容接口** 请求外，全代码库无任何其它 HTTP 请求、无检查更新上报、无第三方统计与遥测。
- 你的 Token、提示词、预设、本地图库与历史记录 **100% 存储在你的本机设备中**。

---

## 🌍 English Overview

**XiaoMaoNAI** is an open-source (GPL-3.0), offline-first, cross-platform (**Android & Windows**) frontend dedicated to **NovelAI**.

- **Zero Private Servers / Zero Telemetry**: Direct connection only to NovelAI (`image.novelai.net` / `api.novelai.net`) or your custom reverse proxy.
- **Full NovelAI Native Protocol**: Supports V5 / V4.5 / V4 / V3 / Furry V3, multi-character positioning (`char_captions`), Director Reference, img2img & inpainting mask editor, and official upscaling.
- **All-in-One Offline Assets Bundled**: Ships with a complete bilingual Danbooru SQLite tag dictionary, 78,000+ offline prompt codex entries, and 4 local ONNX Runtime models (3x anime upscalers + 1x auto-censor detector) out of the box.
- **Dual UI**: Switch freely between the modern optical-glass **Studio UI** and the **Classic UI**.

Download prebuilt binaries from [**Releases**](https://github.com/2102638035-svg/XiaoMaoNAI/releases/latest).

---

## 🧑‍💻 从源码构建（Developers）

环境要求：Flutter SDK 3.x、Android SDK（构建 APK）、Visual Studio Build Tools（构建 Windows）。

```bash
git clone https://github.com/2102638035-svg/XiaoMaoNAI.git
cd XiaoMaoNAI
flutter pub get
flutter analyze
flutter test

# 编译 Windows 桌面端
flutter build windows --release

# 编译 Android arm64 APK
flutter build apk --release --target-platform android-arm64
```

---

## 🙏 致谢与合规声明

- **NovelAI** 是 Anlatan Inc. 的注册商标。本项目为社区独立开源的第三方客户端，**与 NovelAI / Anlatan 官方无任何隶属、合作或背书关系**。使用本应用时请遵守 NovelAI 官方服务条款与当地法律法规。
- 内置离线 AI 模型（Real-ESRGAN、4x-AnimeSharp、DeepGHS anime_censor_detection）、离线标签词库及社区法典词条的**原作者、原仓库地址与对应许可协议**均完整列明于 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。如有任何版权或下架需求，欢迎通过 Issue 联系，我们将在第一时间响应处理。

## 📄 开源协议

本项目源代码遵循 **GNU General Public License v3.0 (GPL-3.0)** 协议开源，详见 [LICENSE](LICENSE)。第三方内置模型权重与数据遵循其各自原仓库许可协议，详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
