import Foundation

let GB = 1_000_000_000.0
func size(_ x: Double) -> String {
  for (unit, m) in [("TB", GB * 1000), ("GB", GB), ("MB", 1e6), ("KB", 1e3)] where x >= m {
    return String(format: x / m >= 100 ? "%.0f %@" : "%.2f %@", x / m, unit)
  }
  return "\(Int(x)) B"
}
func stamp(_ t: Double) -> String {
  Date(timeIntervalSince1970: t).formatted(.dateTime.month().day().hour().minute().second())
}
struct Writer: Codable, Identifiable {
  var pid: Int32, started: Int64, name: String, group: String, bytes: Double
  var id: String { "\(pid)-\(started)" }
}
// Private to the serial sampler. Also cache inaccessible working directories.
struct ProbeCache {
  private var paths = [Int32: (started: Int64, path: String?)]()
  private(set) var checked: Double?
  private var disk: Health?
  mutating func readDisk(at now: Double, query: () -> Health?) -> Health? {
    if let checked, now >= checked, now - checked < 300 { return disk }
    checked = now
    disk = query()
    return disk
  }
  mutating func path(_ pid: Int32, _ started: Int64, query: () -> String?) -> String? {
    if let hit = paths[pid], hit.started == started { return hit.path }
    let value = query()
    paths[pid] = (started, value)
    return value
  }
  mutating func prune(_ writers: [Int32: Writer]) {
    paths = paths.filter { writers[$0.key]?.started == $0.value.started }
  }
}
struct Sample {
  var t = Date().timeIntervalSince1970
  var machine = Machine(busy: -1, idle: -1, memory: -1, swap: -1, received: -1, sent: -1)
  var rates = Resources()
  var usage = [Int32: Load]()
  var projects = [ProjectLoad]()
  var tracked = Set<String>()
  var disk: Health?
  var diskTime: Double?
  var free: Double?, capacity: Double?
  var writers = [Int32: Writer]()
  var denied: Int32 = 0
  static func group(_ path: String) -> String? {
    if let root = path.components(separatedBy: "/node_modules/").first, root != path {
      let folder = (root as NSString).lastPathComponent
      return (root as NSString).deletingLastPathComponent.components(separatedBy: "/").last.map {
        $0 + " / " + folder
      }
    }
    if path.contains("/CodexCLI.app/") || path.hasSuffix("/codex") { return "Codex" }
    if path.lowercased().contains("antigravity") { return "Antigravity" }
    if let suffix = path.range(of: ".app/") {
      return (String(path[..<suffix.lowerBound]) as NSString).lastPathComponent
    }
    return nil
  }
  static func read() -> Sample {
    var cache = ProbeCache()
    return read(&cache)
  }
  static func read(_ cache: inout ProbeCache) -> Sample {
    var s = Sample()
    s.machine = machineRead()
    s.disk = cache.readDisk(at: s.t) {
      var h = Health()
      return health(&h) == 0 ? h : nil
    }
    s.diskTime = cache.checked
    if let a = try? FileManager.default.attributesOfFileSystem(forPath: "/System/Volumes/Data") {
      s.free = (a[.systemFreeSize] as? NSNumber)?.doubleValue
      s.capacity = (a[.systemSize] as? NSNumber)?.doubleValue
    }
    let rows = UnsafeMutablePointer<Row>.allocate(capacity: 4096)
    defer { rows.deallocate() }
    let count = processes(rows, 4096, &s.denied)
    var parents = [Int32: Int32]()
    var groups = [Int32: String]()
    for i in 0..<Int(count) {
      var r = rows[i]
      let path = withUnsafeBytes(of: &r.path) {
        String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
      }
      let name = (path as NSString).lastPathComponent
      parents[r.pid] = r.parent
      s.usage[r.pid] = Load(cpuTime: Double(r.cpu), ram: Double(r.ram))
      groups[r.pid] = ProjectLoad.identify(path) ?? group(path)
      if [
        "node", "deno", "bun", "workerd", "uvicorn", "bash", "zsh", "java", "ruby", "npm", "rg",
        "sh",
      ].contains(name) || name.lowercased().hasPrefix("python") {
        let cwd = cache.path(r.pid, r.started) {
          var buffer = [CChar](repeating: 0, count: 4096)
          return workingPath(r.pid, &buffer, 4096) > 0 ? String(cString: buffer) : nil
        }
        if let project = cwd.flatMap(ProjectLoad.identify) { groups[r.pid] = project }
      }
      s.writers[r.pid] = Writer(
        pid: r.pid, started: r.started, name: name, group: name, bytes: Double(r.bytes))
    }
    cache.prune(s.writers)
    s.tracked = Set(groups.values)
    for pid in Array(s.writers.keys) {
      var p = pid
      for _ in 0..<10 {
        if let g = groups[p] {
          s.writers[pid]?.group = g
          break
        }
        guard let a = parents[p], a > 1, a != p else { break }
        p = a
      }
    }
    return s
  }
}
struct Bucket: Codable {
  var minute: Int
  var activity: [String: MinuteLoad]?
  var disk: Double?
  var writers = [String: Writer]()
  var wear: Int?
  var seconds = 0.0
  mutating func add(_ w: Writer) {
    let key = w.id
    if writers[key] != nil { writers[key]?.bytes += w.bytes } else { writers[key] = w }
  }
  mutating func merge(_ b: Bucket) {
    if let v = b.disk { disk = (disk ?? 0) + v }
    for w in b.writers.values { add(w) }
    seconds += b.seconds
    wear = b.wear ?? wear
  }
}
struct Alert: Codable, Identifiable {
  var id = UUID().uuidString
  var t: Double, key: String, level: Int, title: String, body: String
  var writer: Writer?

}
struct Limits: Codable {
  var slow = 10.0, fast = 100.0, hour = 10.0, day = 200.0, critical = 500.0, free = 30.0
}
struct Gate {
  var last = [String: (Double, Int)]()
  func allowed(_ a: Alert) -> Bool {
    guard let (t, l) = last[a.key] else { return true }
    return a.level > l || a.t - t >= 3600
  }
}
struct Delta {
  var t: Double, dt: Double, total: Double?, byID: [String: Double]
}
struct Engine {
  var prev: Sample?, history = [Delta]()
  private(set) var hourBytes = [String: Double]()
  var wear: Int?, errors: Int64?
  var gate = Gate()
  var active: Alert?
  var otherRisks = [Alert]()
  var dayRisk: Alert?
  var measuredDay = false
  var lowSpace = false
  mutating func step(_ s: Sample, _ limits: Limits, day: Double) -> (Bucket, [Alert], Int) {
    active = nil
    otherRisks.removeAll(keepingCapacity: true)
    dayRisk = nil
    measuredDay = false
    var b = Bucket(minute: Int(s.t / 60), wear: s.disk.map { Int($0.wear) })
    var events = [Alert]()
    var level = 0
    func test(_ key: String, _ severity: Int, _ title: String, _ body: String, _ w: Writer? = nil) {
      level = max(level, severity)
      let a = Alert(t: s.t, key: key, level: severity, title: title, body: body, writer: w)
      if active == nil || active!.level < severity { active = a }
      if key == "day" {
        dayRisk = a
      } else if key != "space" {
        otherRisks.append(a)
      }
      if key == "space" ? !lowSpace : gate.allowed(a) {
        events.append(a)
        gate.last[key] = (s.t, severity)
      }
    }
    if let f = s.free {
      if f < limits.free * GB {
        test("space", 1, "可用空间不足", "剩余 " + size(f) + "，低于 " + size(limits.free * GB))
      }
      lowSpace = f < limits.free * GB
    }
    if let d = s.disk {
      if d.critical || (errors != nil && d.errors > errors!) || (errors == nil && d.errors > 0) {
        test("smart", 2, "SSD 健康警告", "控制器警告 \(d.warning) · 介质错误 \(d.errors)")
      }
      if let v = wear, d.wear > v { test("wear", 1, "SSD 磨损增加", "已用寿命从 \(v)% 增至 \(d.wear)%") }
      wear = Int(d.wear)
      errors = d.errors
    }
    defer { prev = s }
    guard let p = prev, s.t - p.t > 0, s.t - p.t < 40 else {
      history = []
      hourBytes.removeAll(keepingCapacity: true)
      return (b, events, level)
    }
    let dt = s.t - p.t
    let diskInterval = (s.diskTime ?? s.t) - (p.diskTime ?? p.t)
    if diskInterval > 0, let a = s.disk?.bytes, let z = p.disk?.bytes, a >= z {
      b.disk = Double(a - z)
      b.seconds = diskInterval
      let sum = day + Double(a - z)
      measuredDay = true
      if sum < limits.day * GB { gate.last.removeValue(forKey: "day") }
      if sum >= limits.day * GB {
        test("day", sum >= limits.critical * GB ? 2 : 1, "近 24 小时写入偏高", size(sum) + " · 内置 SSD")
      }
    }
    for (project, severity) in sustainedProjects(s, previous: p) {
      let cpu = ResourceLoad.cpu(project.cpu).map { String(format: "%.1f%%", $0) } ?? "—"
      test("project/" + project.id, severity, project.id + " 持续高负载",
           "整机 CPU " + cpu + " · 内存 " + size(project.ram))
    }
    for (pid, var w) in s.writers {
      guard let old = p.writers[pid], old.started == w.started, w.bytes > old.bytes else {
        continue
      }
      w.bytes -= old.bytes
      b.add(w)
    }
    gate.last = gate.last.filter { s.t - $0.value.0 < 3600 }
    // Maintain the same open-left hour without summing 240 intervals per writing PID.
    let expired = history.prefix(while: { $0.t <= s.t - 3600 }).count
    for entry in history.prefix(expired) {
      for (key, value) in entry.byID {
        let left = (hourBytes[key] ?? 0) - value
        hourBytes[key] = left > 0 ? left : nil
      }
    }
    if expired > 0 { history.removeFirst(expired) }
    for w in b.writers.values { hourBytes[w.id, default: 0] += w.bytes }
    history.append(Delta(t: s.t, dt: dt, total: b.disk, byID: b.writers.mapValues { $0.bytes }))
    for w in b.writers.values {
      let key = w.id
      let hour = hourBytes[key] ?? 0
      func sustained(_ rate: Double, _ duration: Double) -> (Double, Double)? {
        var elapsed = 0.0
        var sum = 0.0
        for h in history.reversed() {
          let x = h.byID[key] ?? 0
          if x / h.dt < rate * 1e6 { return nil }
          elapsed += h.dt
          sum += x
          if elapsed >= duration { return (elapsed, sum) }
        }
        return nil
      }
      if let (t, v) = sustained(limits.fast, 60) ?? sustained(limits.slow, 300) {
        test(
          "rate" + key, v / t >= limits.fast * 1e6 ? 2 : 1, w.group + " 持续高速写入",
          "\(Int(t)) 秒写入 " + size(v) + " · " + size(v / t) + "/s · 折合每小时 " + size(v / t * 3600), w)
      }
      if hour >= limits.hour * GB {
        test("hour" + key, 1, w.group + " 小时写入偏高", "近一小时 " + size(hour) + " · PID \(w.pid)", w)
      }
    }
    return (b, events, level)
  }
}
extension Health { var critical: Bool { warning != 0 || wear >= 100 } }
