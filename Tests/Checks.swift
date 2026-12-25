import Foundation
import Carbon.HIToolbox

@main struct Checks {
  static func main() throws {
    do {
      var keys = ShortcutSettings()
      precondition(ShortcutAction.allCases.compactMap { keys[$0]?.label } == ["⌥A", "⌃⌥⌘B"])
      let key = Shortcut(kVK_ANSI_B, shiftKey | optionKey)
      precondition(key.invalid == nil && key.label == "⌥⇧B")
      keys[.pin] = key
      keys[.area] = nil
      keys[.brightness] = nil
      let decoded = try JSONDecoder().decode(ShortcutSettings.self, from: JSONEncoder().encode(keys))
      precondition(decoded == keys && decoded[.area] == nil && decoded[.brightness] == nil)
      precondition(keys.error(key, for: .panel)?.contains("固定置顶") == true)
      precondition(keys.error(key, for: .pin) == nil)
      keys.restore(.pin)
      keys.restore(.brightness)
      keys.restore(.area)
      precondition(keys == ShortcutSettings())
      precondition(Shortcut(kVK_F20, 0).invalid == nil && Shortcut(kVK_ANSI_A, 0).invalid != nil)
      for code in [kVK_ANSI_Q, kVK_ANSI_W, kVK_ANSI_A, kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_Z] {
        precondition(Shortcut(code, cmdKey).invalid != nil)
      }
      let suite = "shortcut-check-" + UUID().uuidString
      let defaults = UserDefaults(suiteName: suite)!
      defer { defaults.removePersistentDomain(forName: suite) }
      var old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Personal())) as! [String: Any]
      old["shortcuts"] = ["显示或收起": "Q", "保持亮屏": "9", "隐藏桌面": "Z", "服务额度": "P"]
      old["caption"] = 1
      defaults.set(try JSONSerialization.data(withJSONObject: old), forKey: "personal28")
      defaults.set(false, forKey: "shot.optionA")
      let prefs = Personal.load(defaults)
      precondition(prefs.caption == 1 && prefs.shortcuts[.area] == nil)
      precondition(prefs.shortcuts[.panel] == Shortcut(kVK_ANSI_Q, Shortcut.legacyMask))
      precondition(prefs.shortcuts[.awake] == Shortcut(kVK_ANSI_9, Shortcut.legacyMask))
      precondition(prefs.shortcuts[.desktop]?.label == "⌃⌥⌘Z" && prefs.shortcuts[.quota]?.label == "⌃⌥⌘P")
      precondition(prefs.shortcuts[.brightness]?.label == "⌃⌥⌘B")
      defaults.set(true, forKey: "shot.optionA")
      precondition(Personal.load(defaults).shortcuts == prefs.shortcuts)
      print("Shortcut coding, migration, conflicts and defaults PASS")
    }
    do {
      let m = Model()
      precondition(m.samplingInterval == 15)
      m.select(3)
      m.setting = "概览布局"
      precondition(m.page == 4 && m.editingLayout && m.setting.isEmpty)
      m.select(3)
      precondition(m.page == 3 && !m.editingLayout && m.setting.isEmpty)
      m.visible = true
      m.pinned = true
      precondition(m.samplingInterval == 3)
      m.occluded = true
      precondition(m.samplingInterval == 15)
      m.occluded = false
      m.scheduleSampling()
      let active = m.timer!
      precondition(active.timeInterval == 3)
      m.visible = false
      precondition(!active.isValid && m.timer?.timeInterval == 15)
      m.timer?.invalidate()
      precondition(ServiceStatus.classify("workbuddy session").reason.contains("浏览器"))
      for file in ["App", "Capture", "Dimming", "Brightness", "QuotaPanel", "ServiceStatus", "Personal", "Controls",
                   "Panel", "Console", "Home", "Resources", "Monitor"] {
        let source = try String(contentsOfFile: "Sources/" + file + ".swift", encoding: .utf8)
        for line in source.components(separatedBy: .newlines) {
          let code = line.trimmingCharacters(in: .whitespaces)
          if file == "Brightness" && (code.hasPrefix("static let binary = ")
            || code.hasPrefix("static let helperID = ")) { continue }
          for name in ["BetterDisplay", "iShot", "CodexBar", "Chrome"] {
            precondition(!line.localizedCaseInsensitiveContains(name), "Unexpected UI name in " + file)
          }
        }
      }
      print("Sampling cadence and native UI copy PASS")
    }
    do {
      let m = Model()
      var changes = [Bool]()
      m.onPinChanged = { changes.append($0) }
      precondition(!m.pinned && m.canReleasePanel)
      m.select(3)
      m.visible = true
      precondition(!m.canReleasePanel)
      m.pinned.toggle()
      m.pinned = true
      precondition(m.pinned && changes == [true])
      m.visible = false
      precondition(!m.canReleasePanel)
      m.visible = true
      m.pinned.toggle()
      precondition(!m.pinned && changes == [true, false] && m.page == 3)
      precondition(!m.canReleasePanel)
      m.visible = false
      precondition(m.canReleasePanel)
      print("Panel pin transitions, tab retention and delayed release gate PASS")
    }
    do {
      var prefs = Personal()
      let first = prefs.sections[0]
      let second = prefs.sections[1]
      prefs.moveCard(first, second)
      precondition(prefs.sections[1] == first)
      prefs.resize(first)
      prefs.hidden.insert(second)
      let restored = try JSONDecoder().decode(Personal.self, from: JSONEncoder().encode(prefs))
      precondition(restored.dense?.contains(first) == true && !restored.visible.contains(second))
      prefs.resetCards()
      precondition(prefs.visible == Personal.sections && prefs.dense == nil)
      var e = Engine()
      var live = Sample(t: 100000)
      for i in 0..<313 {
        live.t += 15
        live.writers[7] = Writer(
          pid: 7, started: i < 245 ? 0 : 1, name: "task", group: "方寸", bytes: Double(i * 1001))
        _ = e.step(live, Limits(), day: 0)
        var raw = [String: Double]()
        for v in e.history { for (k, n) in v.byID { raw[k, default: 0] += n } }
        precondition(raw == e.hourBytes && e.history.count <= 240)
      }
      live.t += 41
      _ = e.step(live, Limits(), day: 0)
      precondition(e.hourBytes.isEmpty)
      print("Layout, resize, hide, reset, hour window, PID reuse and sample gap PASS")
    }
    do {
      let s = try Store(":memory:")
      var point = Bucket(minute: 1000)
      point.activity = ["方寸": MinuteLoad(cpu: 52, ram: 1024, rate: nil)]
      try s.save(point, [])
      let backend = Backend()
      backend.store = s
      let trend = try backend.trend("方寸", minute: 1002)
      precondition(trend.series(\.cpu).last! == 52 && trend.series(\.rate).allSatisfy { $0 == nil })
      print("Load persistence and history gaps PASS")
    }
    try ServiceTests.run()
    do {
      precondition(ResourceLoad.cpu(497.5, cores: 10) == 49.75)
      precondition(ResourceLoad.cpu(1200, cores: 10) == 100)
      precondition(ResourceLoad.cpu(-1) == 0 && ResourceLoad.cpu(nil) == nil)
      precondition(ResourceLoad.memoryLevel(ResourceLoad.memory * 0.4) == 2)
      let cpu = 25 * Double(ResourceLoad.cores)
      precondition(ResourceLoad.cpuLevel(cpu) == 1 && ResourceLoad.cpuLevel(cpu * 2) == 2)
      var engine = Engine()
      var sample = Sample(t: 100)
      func load(_ value: Double, ram: Double = 0, interval: Double = 15) -> Bool {
        sample.t += interval
        sample.projects = [ProjectLoad(id: "ExampleApp", cpu: value, ram: ram)]
        _ = engine.step(sample, Limits(), day: 0)
        return engine.otherRisks.contains { $0.key == "project/ExampleApp" }
      }
      precondition(!load(cpu) && !load(0) && !load(cpu) && load(cpu))
      precondition(!load(cpu, interval: 60) && !load(0))
      let ram = ResourceLoad.memory / 4
      precondition(!load(0, ram: ram) && load(0, ram: ram))
      precondition(!ProcessControl.allowed(Writer(pid: getpid(), started: startTime(getpid()),
                                                name: "check", group: "", bytes: 0)))
      var cache = ProbeCache()
      var calls = 0
      func lookup() -> String? { calls += 1; return "/test" }
      precondition(cache.path(3, 10, query: lookup) == "/test")
      precondition(cache.path(3, 10, query: lookup) == "/test" && calls == 1)
      _ = cache.path(3, 11, query: lookup)
      precondition(calls == 2)
      cache.prune([:])
      _ = cache.path(3, 11, query: lookup)
      precondition(calls == 3)
      var disk = Engine()
      var reads = 0
      for t in stride(from: 0, through: 300, by: 15) {
        var shot = Sample(t: Double(t))
        shot.disk = cache.readDisk(at: shot.t) {
          reads += 1
          var health = Health()
          health.bytes = Int64(t)
          return health
        }
        shot.diskTime = cache.checked
        let bucket = disk.step(shot, Limits(), day: 0).0
        if t == 300 { precondition(bucket.disk == 300 && bucket.seconds == 300) }
        else { precondition(bucket.disk == nil) }
      }
      precondition(reads == 2)
      var env = ["http_proxy": "explicit"]
      Bridge.applyProxies(["HTTPEnable": 1, "HTTPProxy": "localhost", "HTTPPort": 80,
                           "HTTPSEnable": 1, "HTTPSProxy": "localhost", "HTTPSPort": 7890,
                           "SOCKSEnable": 1, "SOCKSProxy": "localhost", "SOCKSPort": 1080], to: &env)
      precondition(env["HTTP_PROXY"] == nil && env["http_proxy"] == "explicit")
      precondition(env["HTTPS_PROXY"] == "http://localhost:7890" && env["ALL_PROXY"] == "socks5://localhost:1080")
      let detail = Bridge.summary("timeout Authorization: Bearer secret ~/Projects/demo user@example.com")
      precondition(detail == "timeout")
      print("CPU normalization, sustained load, PID cache, SMART interval, proxies and diagnostics PASS")
    }
    let live = Sample.read()
    print(
      "Visible", live.writers.count, "unavailable", live.denied, "disk", live.disk?.bytes ?? -1,
      "free", live.free ?? -1)
    do {
      var x = Engine()
      var v = Sample(t: 50_000, disk: Health(), free: 20 * GB)
      func test(_ total: Double) -> [Alert] {
        v.t += 15
        return x.step(v, Limits(), day: total * GB).1
      }
      _ = test(0)
      precondition(!x.measuredDay)
      precondition(test(220).contains { $0.key == "day" })
      precondition(x.lowSpace && x.active?.key == "space")
      precondition(test(600).contains { $0.key == "day" && $0.level == 2 })
      precondition(x.dayRisk?.level == 2 && x.lowSpace)
      _ = test(0)
      precondition(x.measuredDay && x.dayRisk == nil)
      precondition(test(600).contains { $0.key == "day" })
      precondition(test(0).allSatisfy { $0.key != "space" })
      v.free = 90 * GB
      _ = test(0)
      v.free = 20 * GB
      precondition(test(0).contains { $0.key == "space" })
      print("Day level, secondary risk and rearm PASS")
    }
    var engine = Engine()
    var s = Sample(t: 60000, disk: Health())
    s.writers[1] = Writer(pid: 1, started: 123, name: "A", group: "B", bytes: 50 * GB)
    func step(_ rate: Double, _ dt: Double = 15) -> (Bucket, [Alert], Int) {
      s.t += dt
      s.writers[1]!.bytes += rate * dt * 1e6
      s.disk!.bytes += Int64(rate * dt * 1e6)
      return engine.step(s, Limits(), day: 0)
    }
    precondition(step(0).0.disk == nil)
    for _ in 0..<19 { precondition(step(11).1.isEmpty) }
    let slow = step(11)
    precondition(slow.2 == 1)
    for _ in 0..<3 { precondition(step(110).1.allSatisfy { $0.key.hasPrefix("hour") }) }
    let fast = step(110)
    precondition(fast.1.first?.level == 2)
    precondition(step(110).1.allSatisfy { $0.key.hasPrefix("hour") })
    precondition(step(110, 45).0.disk == nil)
    s.writers[1]!.started = 124
    precondition(step(110).0.writers.isEmpty)
    s.disk!.wear = 2
    s.free = 1
    precondition(step(0).1.count == 2)
    s.t += 15
    precondition(engine.step(s, Limits(), day: 501 * GB).2 == 2)
    let db = try Store(":memory:")
    try db.save(slow.0, slow.1)
    try db.save(fast.0, fast.1)
    let a = try db.recent()
    precondition(a.count == 2)
    try db.load(fast.0.minute, fast.0.minute) { precondition($0.disk == fast.0.disk) }
    try db.save(Bucket(minute: fast.0.minute + 43200), [])
    let totals = try db.totals(0)
    precondition(totals.isEmpty)
    let backend = Backend()
    backend.store = db
    let minute = Int(Date().timeIntervalSince1970 / 60)
    for age in [0, 2, 15, 31] {
      var b = Bucket(minute: minute - age * 1440, disk: GB)
      b.add(Writer(pid: 8, started: 100, name: "workerd", group: "project", bytes: GB))
      b.add(Writer(pid: 9, started: 100, name: "workerd", group: "project", bytes: GB))
      try db.save(b, [])
    }
    for (period, expected) in [(1, 1.0), (7, 2.0), (30, 3.0)] {
      let report = backend.report(period)
      precondition(report.summary.disk == expected * GB)
      precondition(report.groups.count == 1 && report.groups[0].2 == expected * 2 * GB)
      precondition(report.bars.values.reduce(0, +) == expected * GB)
    }
    let project = "~/Projects/demo/"
    precondition(
      Sample.group(project + "app/node_modules/workerd")
        != Sample.group(project + "app-v3.0/node_modules/workerd"))
    let json =
      #"[{"provider":"codex","usage":{"primary":null,"secondary":{"windowMinutes":10080,"usedPercent":93,"resetsAt":"2026-12-22T00:12:50Z"}}}]"#
    let reading = try Bridge.parse(Data(json.utf8), "codex")
    precondition(
      reading.lowest?.remaining == 7 && reading.lowest?.reset != nil && reading.pools.count == 1)
    let empty = #"[{"provider":"codex","usage":{"primary":null}}]"#
    precondition((try? Bridge.parse(Data(empty.utf8), "codex")) == nil)
    let ag =
      #"[{"provider":"antigravity","usage":{"primary":{"usedPercent":10},"extraRateWindows":[{"title":"Gemini weekly","window":{"usedPercent":30}},{"title":"Claude/GPT weekly","window":{"usedPercent":90}}]}}]"#
    let pools = try Bridge.parse(Data(ag.utf8), "antigravity")
    precondition(pools.pools.count == 2 && pools.lowest?.remaining == 10)
    let suite = "io.github.imxiaoxiong.inchbar.check." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let q = Quotas(defaults: defaults)
    var notifications = 0
    q.alert = { _ in notifications += 1 }
    q.apply("fixture", .success(reading))
    q.apply("fixture", .success(reading))
    precondition(notifications == 1)
    q.apply("fixture", .failure(QuotaFailure("test")))
    var failure = QuotaFailure("test")
    failure.diagnostic = "耗时 30 秒 · 超时"
    q.apply("fixture", .failure(failure))
    precondition(q.diagnostics["fixture"] == failure.diagnostic)
    precondition(defaults.string(forKey: "quotaDiagnostic.fixture") == failure.diagnostic)
    precondition(
      q.current["fixture"]?.lowest?.remaining == 7 && q.next["fixture"]!.timeIntervalSinceNow > 590)
    precondition(q.errors["fixture"] == "test")
    let first = reading.lowest!
    q.decide("fixture", first)
    precondition(Quotas(defaults: defaults).decision("fixture", first) != nil)
    precondition(q.decision("other", first) == nil)
    var risky = first
    risky.remaining = 1
    precondition(q.decision("fixture", risky) == nil)
    risky = first
    risky.reset = first.reset!.addingTimeInterval(86400)
    precondition(q.decision("fixture", risky) == nil)
    q.decide("fixture", first, seconds: -1)
    q.apply("fixture", .success(reading))
    precondition(notifications == 2)
    precondition(q.diagnostics["fixture"] == nil && defaults.object(forKey: "quotaDiagnostic.fixture") == nil)
    for n in 0...100 {
      let v = Double(n) / 100
      let hw = Curve.hardware(v)
      precondition(
        (0...1).contains(hw) && abs(Curve.displayed(hw) * (1 - Curve.opacity(v)) - v) < 0.0001)
    }
    var r = Resources()
    let a0 = Machine(busy: 5, idle: 10, memory: 2, swap: 1, received: 100, sent: 10)
    let a1 = Machine(busy: 15, idle: 40, memory: 2, swap: 1, received: 250, sent: 40)
    r.update(a1, previous: a0, interval: 15)
    precondition(r.cpu == 25 && r.incoming == 10 && r.outgoing == 2)
    r.update(a0, previous: a1, interval: 15)
    precondition(r.cpu == nil && r.incoming == nil && r.outgoing == nil)
    r.update(a1, previous: a0, interval: 60)
    precondition(r.cpu == nil && r.incoming == nil)
    let missing = ScreenTarget(number: 0, id: "offline", name: "test", builtin: false)
    precondition(!missing.valid && missing.read() == nil && missing.write(1.5) == nil)
    var prefs = Personal()
    prefs.sections.swapAt(0, 2)
    prefs.pins.insert("id/second")
    prefs.disabled.insert("额度")
    prefs.hidden.insert("屏幕亮度")
    prefs.caption = 1
    prefs.save(defaults)
    let read = Personal.load(defaults)
    precondition(
      read.caption == 1 && read.visible.first == "服务额度" && !read.visible.contains("屏幕亮度"))
    let windows = [
      LimitPool(title: "first", remaining: 98, reset: nil),
      LimitPool(title: "second", remaining: 88, reset: nil),
    ]
    precondition(
      read.ordered("id", windows).first?.title == "second"
        && read.ordered("other", windows).first?.title == "first")
    precondition(!read.allowed("quota/a") && read.allowed("smart"))
    var diskOff = Personal()
    diskOff.disabled.insert("磁盘")
    for key in ["space", "day", "smart", "cpu", "read", "history/x"] {
      precondition(read.allowsOverviewAlert(key, notices: true))
      precondition(!read.allowsOverviewAlert(key, notices: false))
      precondition(!diskOff.allowsOverviewAlert(key, notices: true))
    }
    precondition(diskOff.allowsOverviewAlert("quota/a", notices: true))
    precondition(ProjectLoad.identify("~/Projects/ExampleApp/src") == "ExampleApp")
    print("Overview notice preferences and project grouping PASS")
  }
}
