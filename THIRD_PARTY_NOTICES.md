# 第三方开源组件、模型与数据致谢（Third-Party Notices）

XiaoMaoNAI（GPL-3.0）在开发与离线资源内置过程中使用了以下优秀的开源项目、AI 模型权重及社区整理数据。我们在此明确标注来源仓库与协议，向原作者及社区贡献者致以诚挚感谢。

---

## 1. 内置本地 AI 模型（`assets/models/`）

| 文件名 | 模型来源 | 原仓库 / 主页 | 开源协议 |
|---|---|---|---|
| `animev3_256.onnx` | Real-ESRGAN AnimeVideo v3 | https://github.com/xinntao/Real-ESRGAN | BSD-3-Clause |
| `anime_6b.onnx` | Real-ESRGAN x4plus_anime_6B | https://github.com/xinntao/Real-ESRGAN | BSD-3-Clause |
| `animesharp_4x.onnx` | 4x-AnimeSharp | https://openmodeldb.info/models/4x-AnimeSharp | CC-BY-NC-SA-4.0 / 开源社区模型（仅限非商业学习研究） |
| `censor_v1_s.onnx` | DeepGHS anime_censor_detection (`censor_detect_v1.0_s`) | https://huggingface.co/deepghs/anime_censor_detection | Apache-2.0 / 参见原仓库说明 |

> 如上述模型原作者对二次分发有特殊要求或希望撤除内置权重文件，请通过 GitHub Issue 联系我们，我们将在第一时间响应并替换为引导下载方式。

---

## 2. 内置离线标签词库与法典数据（`assets/data/`）

| 资源 | 说明 | 来源与原作者 |
|---|---|---|
| `tagdict.db.gz.part0` / `part1` | Danbooru 中英双语标签补全 SQLite 词库 | 基于公开 Danbooru 标签体系与社区开源中英对照词表整理（参见 [Danbooru](https://danbooru.donmai.us/) 与各开源 Tag 翻译社区） |
| `codex.json.gz` | 离线灵感法典纯文本词条索引（已去除全部外站图片链接，仅保留文本标签与分类） | 源自社区公开整理并授权共享的 NovelAI 法典/画师词典（如 QuickTagCloud 公开索引、所长法典、解构原典、渡鸦构图鉴、梦神/社区精选词条等，具体各书目原作者署名均完整保留在每本书的 `author` 字段中） |

> **版权声明**：本项目绝不主张对任何第三方模型权重或社区整理词条的著作权。若任何法典/词库原作者不希望其公开词条被离线收录，请提交 Issue，我们将立即移除对应书目。

---

## 3. 核心开源框架与 Dart / Flutter 依赖

- **Flutter** — https://github.com/flutter/flutter (BSD-3-Clause)
- **ONNX Runtime / flutter_onnxruntime** — https://github.com/microsoft/onnxruntime (MIT)
- **image** — https://github.com/brendan-duncan/image (MIT)
- **archive** — https://github.com/brendan-duncan/archive (MIT)
- **http** — https://github.com/dart-lang/http (BSD-3-Clause)
- **gal** — https://github.com/natsuk4ze/gal (MIT)
- **shared_preferences / path_provider / image_picker / url_launcher** — https://github.com/flutter/packages (BSD-3-Clause)
- **desktop_drop** — https://github.com/MixinNetwork/flutter-plugins (Apache-2.0)

---

## 4. 商标与非官方免责声明

- **NovelAI** 是 Anlatan Inc. 的注册商标。**XiaoMaoNAI 是一个完全独立的社区开源第三方前端客户端，与 Anlatan Inc. / NovelAI 官方无任何隶属、合作或背书关系。**
- 使用本应用调用 NovelAI API 时，请用户自行遵守 NovelAI 官方服务条款（Terms of Service）与当地法律法规，切勿用于任何违法或侵权用途。
