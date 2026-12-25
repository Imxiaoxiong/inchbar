import Foundation
import CFNetwork
import SwiftUI

struct LimitPool: Codable {
  var title: String, remaining: Double, reset: Date?
}
struct DetailItem: Codable, Equatable {
  var label: String, value: String, note: String?
}
struct Reading: Codable {
  var date: Date, source: String, pools: [LimitPool], credits: Double?
  var account: String? = nil
  var details: [DetailItem]? = nil
  var lowest: LimitPool? { pools.min { $0.remaining < $1.remaining } }
}
struct QuotaFailure: Error {
  let reason: String
  let condition: QuotaCondition
  var diagnostic: String?
  init(_ reason: String, _ condition: QuotaCondition = .failed) {
    self.reason = reason
    self.condition = condition
  }
}
private final class DiagnosticBuffer: @unchecked Sendable {
  private let lock = NSLock()
  private var data = Data()
  private var timedOut = false
  func append(_ chunk: Data) {
    lock.lock()
    defer { lock.unlock() }
    data.append(chunk.prefix(4096 - data.count))
  }
  func markTimeout() {
    lock.lock()
    timedOut = true
    lock.unlock()
  }
  func snapshot() -> (String, Bool) {
    lock.lock()
    defer { lock.unlock() }
    return (String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines), timedOut)
  }
}
enum Bridge {
  static let missingCLI = "未安装 CodexBarCLI，请配置可选组件后重新编译。"
  static let home = FileManager.default.homeDirectoryForCurrentUser
  static let names = [
    "codex": "Codex", "gemini": "Gemini", "antigravity": "Antigravity", "doubao": "豆包",
    "openai": "OpenAI", "azure-openai": "Azure OpenAI", "copilot": "GitHub Copilot",
    "claudeplatform": "Claude Platform",
    "deepseek": "DeepSeek", "moonshot": "Moonshot", "minimax": "MiniMax", "xai": "xAI",
    "qwen-cloud": "Qwen Cloud",
    "vertexai": "Vertex AI", "openrouter": "OpenRouter", "siliconflow": "SiliconFlow",
    "litellm": "LiteLLM",
    "alibaba-coding-plan": "Alibaba Coding Plan", "alibaba-token-plan": "Alibaba Token Plan",
    "elevenlabs": "ElevenLabs",
    "mimo": "MiMo", "stepfun": "StepFun", "opencode": "OpenCode", "huggingface": "Hugging Face",
    "traecn": "Trae CN",
    "zai": "智谱 Z.ai", "workbuddy": "WorkBuddy", "claude": "Claude",
  ]
  static func title(_ id: String) -> String { names[id] ?? id.capitalized }
  static let widget = home.appendingPathComponent(
    "Library/Group Containers/Y5PE65HELJ.com.steipete.codexbar/widget-snapshot.json")
  struct Selection: Decodable {
    var providers: [Flag]
    struct Flag: Decodable {
      var id: String
      var enabled: Bool?
    }
  }
  struct Pref: Decodable {
    var enabledProviders: [String]
    var usageBarsShowUsed: Bool?
  }
  static func imported() -> Pref? {
    let decoder = JSONDecoder()
    let snapshot = try? decoder.decode(Pref.self, from: Data(contentsOf: widget))
    let config = home.appendingPathComponent(".config/codexbar/config.json")
    guard let list = try? decoder.decode(Selection.self, from: Data(contentsOf: config)) else {
      return snapshot
    }
    return Pref(
      enabledProviders: list.providers.filter { $0.enabled == true }.map { $0.id },
      usageBarsShowUsed: snapshot?.usageBarsShowUsed)
  }
  typealias Obj = [String: Any]
  static func parse(_ data: Data, _ id: String) throws -> Reading {
    guard let result = (try? JSONSerialization.jsonObject(with: data)) as? [Obj],
      let one = result.first(where: { ($0["provider"] as? String) == id })
    else { throw QuotaFailure("未收到该服务的有效数据。") }
    if let error = one["error"] as? Obj {
      let fields = ["code", "type", "status", "message"].compactMap { key -> String? in
        if let n = error[key] as? NSNumber { return n.stringValue }
        return error[key] as? String
      }
      let failure = ServiceStatus.classify(fields.joined(separator: " "))
      if id == "gemini" && failure.condition == .unsupported {
        throw QuotaFailure("当前 Gemini CLI 账户不支持独立查询。可在 Antigravity 中查看 Gemini 额度池。", .unsupported)
      }
      throw failure
    }
    let u = one["usage"] as? Obj ?? [:]
    let iso = ISO8601DateFormatter()
    let precise = ISO8601DateFormatter()
    precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    func date(_ raw: Any?) -> Date? {
      guard let t = raw as? String else { return nil }
      return iso.date(from: t) ?? precise.date(from: t)
    }
    var rows = [LimitPool]()
    func add(_ w: Obj, _ label: String?) {
      if label?.lowercased().hasPrefix("offline") == true { return }
      guard let used = w["usedPercent"] as? Double, used.isFinite, used >= 0 else { return }
      let mins = w["windowMinutes"] as? Int
      let fallback = mins == 10080 ? "每周" : mins == 300 ? "5 小时" : "额度"
      let title = (label ?? fallback).replacingOccurrences(of: "Weekly", with: "每周")
        .replacingOccurrences(of: "weekly", with: "每周").replacingOccurrences(
          of: "5-hour", with: "5 小时")
      rows.append(
        LimitPool(title: title, remaining: max(0, 100 - used), reset: date(w["resetsAt"])))
    }
    let extra = u["extraRateWindows"] as? [Obj] ?? []
    if id != "antigravity" || extra.isEmpty {
      for key in ["primary", "secondary", "tertiary"] {
        if let w = u[key] as? Obj { add(w, (one["rateWindowLabels"] as? Obj)?[key] as? String) }
      }
    }
    for e in extra { if let w = e["window"] as? Obj { add(w, e["title"] as? String) } }
    let c = one["credits"] as? Obj
    let balance = (c?["balanceReadSucceeded"] as? Bool) == true ? c?["remaining"] as? Double : nil
    let rawAccount = (one["account"] as? String) ?? (u["accountEmail"] as? String)
    let account = rawAccount?.trimmingCharacters(in: .whitespacesAndNewlines)
    let cleanAccount = (account?.isEmpty == false) ? account : nil
    var detailItems = [DetailItem]()
    for section in (u["details"] as? [Obj] ?? []) {
      for item in (section["rows"] as? [Obj] ?? []) {
        guard let rawLabel = item["label"] as? String,
          let rawValue = item["value"] as? String
        else { continue }
        let label = rawLabel
          .replacingOccurrences(of: "Coding Plan usage", with: "Coding Plan")
          .replacingOccurrences(of: "Account balance", with: "账户余额")
        let value = rawValue == "Unavailable" ? "暂无" : rawValue
        let rawNote = (item["secondaryValue"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = rawNote.flatMap { text -> String? in
          guard !text.isEmpty else { return nil }
          return text
            .replacingOccurrences(of: "Check Usage Dashboard for complete plan usage.", with: "当前套餐未返回百分比用量，可在控制台查看。")
            .replacingOccurrences(of: "recharged ", with: "充值 ")
            .replacingOccurrences(of: "spent ", with: "已消费 ")
        }
        detailItems.append(DetailItem(label: label, value: value, note: note))
      }
    }
    guard !rows.isEmpty || balance != nil || !detailItems.isEmpty else {
      throw QuotaFailure("当前未提供可用额度，无法确认授权状态。", .empty)
    }
    return Reading(
      date: date(u["updatedAt"]) ?? Date(), source: one["source"] as? String ?? "CLI", pools: rows,
      credits: balance, account: cleanAccount, details: detailItems.isEmpty ? nil : detailItems)
  }
  static func applyProxies(_ settings: [String: Any], to env: inout [String: String]) {
    for (kind, key) in [("HTTP", "HTTP_PROXY"), ("HTTPS", "HTTPS_PROXY"), ("SOCKS", "ALL_PROXY")] {
      guard env[key] == nil, env[key.lowercased()] == nil,
            (settings[kind + "Enable"] as? NSNumber)?.boolValue == true,
            let host = settings[kind + "Proxy"] as? String, !host.isEmpty,
            host.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
            let port = settings[kind + "Port"] as? Int, (1...65535).contains(port)
      else { continue }
      var url = URLComponents()
      url.scheme = kind == "SOCKS" ? "socks5" : "http"
      url.host = host.contains(":") && !host.hasPrefix("[") ? "[" + host + "]" : host
      url.port = port
      env[key] = url.url?.absoluteString
    }
  }

  // Only expose known diagnostic phrases. Arbitrary CLI text can include credentials.
  static func summary(_ stderr: String) -> String {
    guard !stderr.isEmpty else { return "无标准错误输出" }
    let text = stderr.lowercased()
    let phrases = ["timeout", "timed out", "connection refused", "connection reset", "proxy",
                   "network", "offline", "dns", "certificate", "tls", "unauthorized", "forbidden",
                   "rate limit", "invalid token", "not logged in", "401", "403", "429", "500", "502", "503"]
    let matches = phrases.filter(text.contains)
    return matches.isEmpty ? ServiceStatus.classify(stderr).condition.rawValue + "（原文已隐藏）"
      : matches.prefix(5).joined(separator: " · ")
  }

  static func query(_ id: String, _ request: ServiceRequest) throws -> Reading {
    guard ServiceDirectory.supported.contains(id) else {
      throw QuotaFailure("查询组件不支持此服务。", .unsupported)
    }
    let p = Process()
    let pipe = Pipe()
    let errPipe = Pipe()
    p.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/CodexBarCLI")
    p.arguments = ["usage", "--provider", id, "--json", "--no-color"]
    var env = ProcessInfo.processInfo.environment
    env["PATH"] =
      home.path + "/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    if let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] {
      applyProxies(settings, to: &env)
    }
    p.environment = env
    p.standardInput = FileHandle.nullDevice
    p.standardOutput = pipe
    p.standardError = errPipe
    let start = ProcessInfo.processInfo.systemUptime
    func elapsed() -> Double { ProcessInfo.processInfo.systemUptime - start }
    let stderr = DiagnosticBuffer()
    do { try request.run(p) } catch {
      var failure = QuotaFailure("内置额度组件不可用。")
      failure.diagnostic = String(format: "耗时 %.2f 秒 · 启动失败（%d）", elapsed(), (error as NSError).code)
      throw failure
    }
    let drained = DispatchGroup()
    DispatchQueue.global(qos: .utility).async(group: drained) {
      let handle = errPipe.fileHandleForReading
      while true {
        let chunk = handle.availableData
        if chunk.isEmpty { break }
        stderr.append(chunk)
      }
    }
    let timeout = DispatchWorkItem {
      if p.isRunning {
        stderr.markTimeout()
        p.terminate()
      }
    }
    DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: timeout)
    defer { timeout.cancel() }
    var data = Data()
    var oversized = false
    while true {
      let d = pipe.fileHandleForReading.availableData
      if d.isEmpty { break }
      if oversized { continue }
      if data.count + d.count > 2_000_000 {
        oversized = true
        if p.isRunning { p.terminate() }
        continue
      }
      data.append(d)
    }
    p.waitUntilExit()
    _ = drained.wait(timeout: .now() + 0.25)
    let (text, timedOut) = stderr.snapshot()
    let exit = p.terminationReason == .uncaughtSignal ? "终止信号" : "退出码"
    do {
      if oversized { throw QuotaFailure("返回数据过大，已停止读取。") }
      if timedOut { throw QuotaFailure("查询超时，稍后重试。", .timeout) }
      if p.terminationReason == .uncaughtSignal { throw QuotaFailure("查询进程被中断。") }
      if data.isEmpty && !text.isEmpty { throw ServiceStatus.classify(text) }
      let reading = try parse(data, id)
      guard p.terminationStatus == 0 else { throw ServiceStatus.classify(text) }
      return reading
    } catch var failure as QuotaFailure {
      let reason = timedOut ? "超时 · " : ""
      failure.diagnostic = String(format: "耗时 %.2f 秒 · ", elapsed()) + reason
        + exit + " " + String(p.terminationStatus) + "\nstderr 摘要 · " + summary(text)
      throw failure
    }
  }
}
final class Quotas: ObservableObject {
  @Published var order: [String] = []
  @Published private(set) var disabled = Set<String>()
  @Published private(set) var checks = [String: ServiceStatus]()
  private var requests = [String: ServiceRequest]()
  private let query: (String, ServiceRequest) throws -> Reading
  @Published var used = false
  @Published var current = [String: Reading]()
  @Published var points = [String: [Reading]]()
  @Published private(set) var diagnostics = [String: String]()
  @Published var errors = [String: String]()
  @Published var working = Set<String>()
  @Published var next = [String: Date]()
  @Published var info = ""
  @Published var threshold = 10.0
  var failures = [String: Int]()
  let workers = OperationQueue()
  var timer: Timer?
  var changed: (() -> Void)?
  var alert: ((Alert) -> Void)?
  struct Decision: Codable {
    let band: Int
    let reset: Date?
    let until: Date?
  }
  @Published var decisions = [String: Decision]()
  var poolKeys: [String] {
    var seen = Set<String>()
    return order.flatMap { id in
      (current[id]?.pools ?? []).map { id + "/" + $0.title }
    }.filter { seen.insert($0).inserted }
  }
  static func poolName(_ key: String) -> String {
    let parts = key.split(separator: "/", maxSplits: 1).map(String.init)
    guard parts.count == 2 else { return key }
    return Bridge.title(parts[0]) + " · " + parts[1]
  }
  struct Ring {
    let label: String
    let fraction: Double?
  }
  func ring(_ key: String) -> Ring? {
    guard !key.isEmpty else { return nil }
    let id = String(key.prefix { $0 != "/" })
    let name = Self.poolName(key)
    let rows = current[id]?.pools.filter { id + "/" + $0.title == key } ?? []
    guard order.contains(id), !stale(id), rows.count == 1, let pool = rows.first,
      pool.remaining.isFinite, (0...100).contains(pool.remaining),
      (pool.reset ?? .distantFuture) > Date()
    else { return Ring(label: name + " · 暂无有效读数", fraction: nil) }
    let value = used ? 100 - pool.remaining : pool.remaining
    return Ring(label: name + (used ? " · 已用 " : " · 剩余 ") + percent(value), fraction: value / 100)
  }
  func stale(_ id: String) -> Bool {
    guard let reading = current[id], errors[id] == nil else { return true }
    return ServiceStatus.reading(reading).condition == .stale
  }
  func staleDecision(_ id: String) -> Decision? {
    guard stale(id), let d = decisions["stale/" + id],
      (d.until ?? .distantFuture) > Date() else { return nil }
    return d
  }
  func acknowledgeStale(_ id: String, seconds: Double? = nil) {
    guard order.contains(id), current[id] != nil, stale(id) else { return }
    decisions["stale/" + id] = Decision(
      band: 1, reset: nil, until: seconds.map { Date().addingTimeInterval($0) })
    saveDecisions()
  }
  func restoreStale(_ id: String) {
    if decisions.removeValue(forKey: "stale/" + id) != nil { saveDecisions() }
  }
  func band(_ row: LimitPool) -> Int {
    if row.remaining == 0 { return 4 }
    if row.remaining <= 1 { return 3 }
    if row.remaining <= threshold { return 2 }
    return row.remaining <= max(20, threshold) ? 1 : 0
  }
  func key(_ id: String, _ row: LimitPool) -> String { "quota/" + id + "/" + row.title }
  func decision(_ id: String, _ row: LimitPool) -> Decision? {
    guard let d = decisions[key(id, row)], band(row) > 0, band(row) <= d.band,
      (d.until ?? .distantFuture) > Date(), sameCycle(d.reset, row.reset)
    else { return nil }
    return d
  }
  func sameCycle(_ a: Date?, _ b: Date?) -> Bool {
    if let a, let b { return abs(a.timeIntervalSince(b)) < 120 }
    return a == b
  }
  func decide(_ id: String, _ row: LimitPool, seconds: Double? = nil) {
    decisions[key(id, row)] = Decision(
      band: band(row), reset: row.reset, until: seconds.map { Date().addingTimeInterval($0) })
    saveDecisions()
  }
  func saveDecisions() {
    defaults.set(try? JSONEncoder().encode(decisions), forKey: "quotaDecisions")
    changed?()
  }
  func remind(_ id: String, _ row: LimitPool) {
    let stage = band(row)
    alert?(
      Alert(
        t: Date().timeIntervalSince1970, key: key(id, row) + "/stage" + String(stage),
        level: stage >= 3 ? 2 : 1, title: Bridge.title(id) + " 额度提醒",
        body: row.title + " 剩余 " + percent(row.remaining)))
  }
  func expire() {
    guard !decisions.isEmpty else { return }
    for id in order {
      if let until = decisions["stale/" + id]?.until, until <= Date() { restoreStale(id) }
      guard let r = current[id], !stale(id) else {
        continue
      }
      for row in r.pools {
        let k = key(id, row)
        if let deadline = decisions[k]?.until, deadline <= Date() {
          decisions[k] = nil
          saveDecisions()
          if band(row) > 0 && (row.reset ?? .distantFuture) > Date() { remind(id, row) }
        }
      }
    }
  }
  let defaults: UserDefaults
  init(
    defaults: UserDefaults = .standard,
    query: @escaping (String, ServiceRequest) throws -> Reading = Bridge.query
  ) {
    self.query = query
    self.defaults = defaults
    guard !ServiceDirectory.ids.isEmpty else { info = Bridge.missingCLI; return }
    disabled = Set(ServiceDirectory.unique(defaults.stringArray(forKey: "quotaDisabled") ?? []))
    if let data = defaults.data(forKey: "quotaDecisions"),
      let saved = try? JSONDecoder().decode([String: Decision].self, from: data)
    {
      decisions = saved
    }
    workers.maxConcurrentOperationCount = 2
    workers.qualityOfService = .utility
    if let saved = defaults.stringArray(forKey: "providers") {
      order = ServiceDirectory.unique(saved).filter { !disabled.contains($0) }
      used = defaults.bool(forKey: "usageUsed")
    } else {
      load()
    }
    if let t = defaults.object(forKey: "quotaLimit") as? Double { threshold = t }
    for id in order { restore(id) }
  }
  private func restore(_ id: String) {
    if let detail = defaults.string(forKey: "quotaDiagnostic." + id) {
      diagnostics[id] = detail
      errors[id] = "上次刷新失败，等待重新查询。"
    }
    guard points[id] == nil else { return }
    if let data = defaults.data(forKey: "quota." + id),
      let a = try? JSONDecoder().decode([Reading].self, from: data)
    {
      let valid = a.compactMap { stored -> Reading? in
        var row = stored
        row.pools.removeAll { $0.title.lowercased().hasPrefix("offline") }
        return row.pools.isEmpty && row.credits == nil && (row.details?.isEmpty ?? true) ? nil : row
      }
      points[id] = valid
      current[id] = valid.last
      if current[id] != nil && defaults.bool(forKey: "quotaFailed." + id) {
        errors[id] = "上次刷新失败，等待重新查询。"
      }
    }
  }
  func status(_ id: String) -> ServiceStatus {
    if let last = checks[id] {
      if last.condition == .available, let time = last.time, time.timeIntervalSinceNow < -900 {
        return ServiceStatus(condition: .stale, detail: "请重新测试连接。", time: time)
      }
      return last
    }
    if let r = current[id] {
      return ServiceStatus(condition: .stale, detail: "仅有上次记录，请重新测试。", time: r.date)
    }
    return ServiceStatus(condition: .unknown)
  }
  func enable(_ id: String) {
    guard ServiceDirectory.supported.contains(id), !order.contains(id) else { return }
    cancel(id)
    disabled.remove(id)
    order.append(id)
    checks[id] = nil
    restore(id)
    save()
    refresh(id)
  }
  func disable(_ id: String) {
    guard order.contains(id) else { return }
    cancel(id)
    order.removeAll { $0 == id }
    disabled.insert(id)
    restoreStale(id)
    defaults.removeObject(forKey: "quotaFailed." + id)
    defaults.removeObject(forKey: "quotaDiagnostic." + id)
    diagnostics[id] = nil
    checks[id] = nil
    errors[id] = nil
    next[id] = nil
    failures[id] = nil
    save()
  }
  private func cancel(_ id: String) {
    requests.removeValue(forKey: id)?.cancel()
    working.remove(id)
  }
  func merge(_ pref: Bridge.Pref) {
    let incoming = ServiceDirectory.unique(pref.enabledProviders).filter { !disabled.contains($0) }
    let newIDs = incoming.filter { !order.contains($0) }
    for id in newIDs {
      cancel(id)
      restore(id)
    }
    order = incoming + order.filter { !incoming.contains($0) }
    used = pref.usageBarsShowUsed ?? used
    save()
    info = "导入 " + String(incoming.count) + " 项，新增 " + String(newIDs.count) + " 项。保留本机添加与停用设置。"
  }
  func load() {
    guard !ServiceDirectory.ids.isEmpty else { info = Bridge.missingCLI; return }
    guard let pref = Bridge.imported(), !pref.enabledProviders.isEmpty else {
      info = "没有读到启用项，保留当前列表。"
      return
    }
    merge(pref)
  }
  func save() {
    guard !ServiceDirectory.ids.isEmpty else { return }
    changed?()
    defaults.set(order, forKey: "providers")
    defaults.set(disabled.sorted(), forKey: "quotaDisabled")
    defaults.set(used, forKey: "usageUsed")
    defaults.set(threshold, forKey: "quotaLimit")
  }
  func start() {
    guard !ServiceDirectory.ids.isEmpty else { return }
    due()
    timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in self?.due()
    }
    timer?.tolerance = 2
  }
  func due() {
    expire()
    for id in order where (next[id] ?? .distantPast) <= Date() { refresh(id) }
  }
  func refresh(_ id: String) {
    guard order.contains(id) else { return }
    check(id)
  }
  func check(_ id: String) {
    guard ServiceDirectory.supported.contains(id), requests[id] == nil else { return }
    let request = ServiceRequest()
    let enabled = order.contains(id)
    requests[id] = request
    working.insert(id)
    let run = query
    workers.addOperation {
      guard !request.cancelled else { return }
      let result = Result { try run(id, request) }
      DispatchQueue.main.async {
        guard self.requests[id] === request else { return }
        self.requests[id] = nil
        self.working.remove(id)
        switch result {
        case .success(let reading): self.checks[id] = .reading(reading)
        case .failure(let e):
          let f = e as? QuotaFailure ?? QuotaFailure("未能核实连接。")
          self.checks[id] = ServiceStatus(condition: f.condition, detail: f.reason, time: Date())
        }
        if enabled && self.order.contains(id) { self.apply(id, result) }
      }
    }
  }
  func apply(_ id: String, _ result: Result<Reading, Error>) {
    let now = Date()
    defer { changed?() }
    switch result {
    case .failure(let e):
      if current[id] != nil { defaults.set(true, forKey: "quotaFailed." + id) }
      let count = min(5, (failures[id] ?? 0) + 1)
      failures[id] = count
      let failure = e as? QuotaFailure
      diagnostics[id] = failure?.diagnostic
      defaults.set(failure?.diagnostic, forKey: "quotaDiagnostic." + id)
      errors[id] = failure?.reason ?? "未能更新额度"
      let transient = failure?.condition == .timeout || failure?.condition == .failed
      let delay = (transient && count == 1) ? 45 : min(3600, 300 * pow(2, Double(count - 1)))
      next[id] = now.addingTimeInterval(delay)
    case .success(let reading):
      diagnostics[id] = nil
      defaults.removeObject(forKey: "quotaDiagnostic." + id)
      failures[id] = 0
      errors[id] = nil
      next[id] = now.addingTimeInterval(300)
      let old = current[id]
      current[id] = reading
      var history = points[id] ?? []
      if let prev = history.last,
        reading.date.timeIntervalSince(prev.date) < 900 && prev.credits == reading.credits
          && prev.pools.map({ $0.remaining }) == reading.pools.map({ $0.remaining })
          && prev.details == reading.details
      {
        history.removeLast()
      }
      history.append(reading)
      points[id] = Array(history.filter { now.timeIntervalSince($0.date) < 30 * 86400 }.suffix(180))
      if let data = try? JSONEncoder().encode(points[id]) {
        defaults.set(data, forKey: "quota." + id)
      }
      defaults.removeObject(forKey: "quotaFailed." + id)
      if !stale(id) {
        restoreStale(id)
        for row in reading.pools {
          let prior = old?.pools.first { $0.title == row.title }
          let newCycle = prior.map { !sameCycle($0.reset, row.reset) } ?? false
          let k = key(id, row)
          let expired = decisions[k]?.until.map { $0 <= now } ?? false
          if decisions[k] != nil && (decision(id, row) == nil || newCycle) {
            decisions[k] = nil
            saveDecisions()
          }
          if decision(id, row) == nil
            && ((band(row) >= 2 && (newCycle || band(row) > (prior.map(band) ?? 0)))
              || (expired && band(row) > 0))
          {
            remind(id, row)
          }
        }
      }
    }
  }
}
func percent(_ v: Double) -> String {
  if v > 0 && v < 0.1 { return "<0.1%" }
  if v > 99.9 && v < 100 { return ">99.9%" }
  return String(format: v.rounded() == v ? "%.0f%%" : "%.1f%%", v)
}
