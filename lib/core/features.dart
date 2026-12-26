/// 功能开关（XiaoMaoNAI 开源离线优先版）
class Features {
  /// 关于页
  static bool about = true;

  /// 打码（本地处理，支持 AI 自动打码 + 手动打码）
  static bool censor = true;

  /// NovelAI 原生 Token 配置
  static bool ownNai = true;

  /// 可选：通用 OpenAI 兼容出图接口
  static bool ownApi = true;

  /// 元数据解析（本地读 PNG/JPEG 文本块）
  static bool metaParse = true;

  /// 本地组合库
  static bool comboLib = true;

  /// 诊断页（纯本地环境信息与 NAI 连通性测试）
  static bool diagnostics = true;

  /// 我的预设管理（纯本地持久化）
  static bool presets = true;

  /// 图库多选批量存相册
  static bool galleryBatchSave = true;
}
