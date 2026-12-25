import Foundation

extension ServiceDirectory {
  private static let aliases = [
    "codex": "代码 OpenAI", "gemini": "谷歌 双子座", "antigravity": "反重力 谷歌",
    "openai": "ChatGPT", "doubao": "字节 火山 方舟", "claude": "Anthropic 克劳德",
    "workbuddy": "腾讯", "copilot": "GitHub 微软", "kimi": "月之暗面 月之暗面AI",
    "deepseek": "深度求索", "siliconflow": "硅基流动", "qwen-cloud": "通义 千问 阿里",
    "alibaba-coding-plan": "阿里 百炼", "alibaba-token-plan": "阿里 百炼",
    "zai": "GLM 智谱", "minimax": "海螺", "moonshot": "月之暗面",
    "mimo": "小米", "stepfun": "阶跃星辰", "traecn": "字节 Trae 国内版",
  ]
  static func matches(_ id: String, _ term: String) -> Bool {
    let text = [id, Bridge.title(id), aliases[id] ?? ""].joined(separator: " ").lowercased()
    return term.lowercased().split(whereSeparator: { $0.isWhitespace }).allSatisfy {
      text.contains($0)
    }
  }
  static func unique(_ ids: [String]) -> [String] {
    var seen = Set<String>()
    return ids.filter { supported.contains($0) && seen.insert($0).inserted }
  }
}

enum QuotaCondition: String {
  case available = "可用"
  case auth = "需授权"
  case limited = "限流"
  case unsupported = "查询受限"
  case empty = "未返回额度"
  case failed = "连接失败"
  case stale = "旧数据"
  case unknown = "未测试"
  case timeout = "超时"
}

struct ServiceStatus {
  let condition: QuotaCondition
  var detail = ""
  var time: Date?
  static func classify(_ message: String) -> QuotaFailure {
    let v = message.lowercased().replacingOccurrences(of: "_", with: " ")
    if v.contains("429") || v.contains("rate limit") || v.contains("too many requests") {
      return QuotaFailure("服务限流，请稍后重试。", .limited)
    }
    if v.contains("no longer supports") || v.contains("not supported") || v.contains("unsupported")
    {
      return QuotaFailure("当前账号或查询方式不支持此服务。", .unsupported)
    }
    if v.contains("timed out") || v.contains("timeout") {
      return QuotaFailure("额度查询超时，请稍后重试。", .timeout)
    }
    if v.contains("arkcli") { return QuotaFailure("请先登录火山方舟 或配置火山方舟额度凭据。", .auth) }
    if v.contains("workbuddy session") { return QuotaFailure("请在浏览器登录 WorkBuddy 后重试。", .auth) }
    if [
      "unauthorized", "401", "not logged in", "login required", "log in", "please login",
      "not authenticated", "authentication required", "invalid api key", "no credentials",
      "missing credentials", "no api key", "api key required", "missing api key", "no token",
      "token expired", "未登录", "授权过期", "no api token", "not signed in",
      "missing cookie", "missing token", "invalid token", "authentication failed", "auth required",
      "missing api token", "no session cookie", "sign in required",
    ].contains(where: v.contains) {
      return QuotaFailure("请在该服务的官方应用或查询组件中完成登录或授权，再测试。", .auth)
    }
    if v.contains("403") || v.contains("forbidden") {
      return QuotaFailure("服务拒绝访问，请核对账号权限。", .unsupported)
    }
    return QuotaFailure("未能核实授权，请检查网络和服务配置。")
  }
  static func reading(_ reading: Reading, at now: Date = Date()) -> Self {
    let age = now.timeIntervalSince(reading.date)
    if age > 900 || age < -60 {
      return Self(condition: .stale, detail: "只读到旧值或时间异常，授权状态待核实。", time: reading.date)
    }
    let count = reading.pools.count
    let detail = count > 0
      ? "已读取 " + String(count) + " 个额度池"
      : reading.credits != nil ? "已读取余额" : "已读取账户明细"
    return Self(condition: .available, detail: detail, time: reading.date)
  }
}

// A stopped service invalidates its request even if a late result arrives after re-enabling.
final class ServiceRequest: @unchecked Sendable {
  private let lock = NSLock()
  private var child: Process?
  private var stopped = false
  var cancelled: Bool {
    lock.lock()
    defer { lock.unlock() }
    return stopped
  }
  func run(_ p: Process) throws {
    lock.lock()
    defer { lock.unlock() }
    guard !stopped else { throw CancellationError() }
    try p.run()
    child = p
  }
  func cancel() {
    lock.lock()
    stopped = true
    let process = child
    lock.unlock()
    if let process, process.isRunning { process.terminate() }
  }
}
