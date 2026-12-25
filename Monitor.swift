import ServiceManagement
import SwiftUI
import UserNotifications

struct Report {
  var summary = Bucket(minute: 0)
  var bars = [Int: Double]()

  var start = 0, end = 0, width = 1
  var groups: [(String, [Writer], Double)] = []

  var before: Int?, after: Int?
  mutating func add(_ b: Bucket) {
    summary.merge(b)
    if let w = b.wear {
      before = before ?? w
      after = w
    }
    if let v = b.disk {
      let i = (b.minute - start) / width
      bars[i, default: 0] += v
    }
  }
  mutating func rank() {
    groups = Dictionary(grouping: summary.writers.values, by: { $0.group }).map { key, values in
      (key, values.sorted { $0.bytes > $1.bytes }, values.reduce(0) { $0 + $1.bytes })
    }.sorted { $0.2 > $1.2 }
  }
}
func sustainedProjects(_ sample: Sample, previous: Sample) -> [(ProjectLoad, Int)] {
  func severity(_ p: ProjectLoad) -> Int {
    max(ResourceLoad.cpuLevel(p.cpu), ResourceLoad.memoryLevel(p.ram))
  }
  let high = Set(previous.projects.lazy.filter { $0.tracked && severity($0) > 0 }.map(\.id))
  return sample.projects.compactMap { p in
    guard high.contains(p.id), severity(p) > 0 else { return nil }
    return (p, severity(p))
  }
}
final class Backend {
  private var probes = ProbeCache()
  private var lastRate: Double?
  var store: Store?, engine = Engine(), pending: Bucket?, all = [Int: Double](), events = [Alert]()
  var issue = "", unsaved = [Alert]()
  let defaults = UserDefaults.standard
  func start() {
    do {
      let url = try FileManager.default.url(
        for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
      ).appendingPathComponent("InchBar")
      try FileManager.default.createDirectory(
        at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      let db = try Store(url.appendingPathComponent("history.sqlite").path)
      let m = Int(Date().timeIntervalSince1970 / 60)
      all = try db.totals(m - 1440)
      events = try db.recent()
      for a in events.reversed() { engine.gate.last[a.key] = (a.t, a.level) }
      try db.load(m, m) { pending = $0 }
      if defaults.object(forKey: "wear") != nil { engine.wear = defaults.integer(forKey: "wear") }
      if defaults.object(forKey: "errors") != nil {
        engine.errors = Int64(defaults.integer(forKey: "errors"))
      }
      engine.lowSpace = defaults.bool(forKey: "space.incidentLow")
      store = db
    } catch { issue = "历史库无法打开，正在临时监测" }
  }
  func flush(_ b: Bucket?) {
    guard let db = store else { return }
    do {
      try db.save(b, unsaved)
      unsaved = []
      issue = ""
    } catch { issue = "历史保存失败，记录可能不完整" }
  }
  func sample(_ limits: Limits, refreshPage: Int? = nil) -> (Sample, Double?, Int, [Alert]) {
    if refreshPage == 0 || refreshPage == 1 { probes = ProbeCache() }
    var s = Sample.read(&probes)
    let refreshed = s.diskTime != engine.prev?.diskTime
    s.measure(engine.prev)
    s.rates.update(
      s.machine, previous: engine.prev?.machine, interval: s.t - (engine.prev?.t ?? s.t))
    let m = Int(s.t / 60)
    if let p = pending, p.minute != m {
      flush(p)
      pending = nil
    }
    if pending == nil { all = all.filter { $0.key > m - 1440 && $0.key <= m } }
    let (delta, new, level) = engine.step(s, limits, day: all.values.reduce(0, +))
    if engine.lowSpace != defaults.bool(forKey: "space.incidentLow") {
      defaults.set(engine.lowSpace, forKey: "space.incidentLow")
    }
    if let h = s.disk {
      if defaults.object(forKey: "wear") == nil || defaults.integer(forKey: "wear") != h.wear {
        defaults.set(Int(h.wear), forKey: "wear")
      }
      if defaults.object(forKey: "errors") == nil || defaults.integer(forKey: "errors") != h.errors
      {
        defaults.set(Int(h.errors), forKey: "errors")
      }
    }
    if pending == nil { pending = Bucket(minute: m) }
    pending?.merge(delta)
    pending?.activity = MinuteLoad.snapshot(s.projects)
    all[m] = pending?.disk
    if !new.isEmpty {
      events = Array((new + events).prefix(500))
      unsaved = Array((unsaved + new).prefix(500))
      flush(nil)
    }
    if refreshed { lastRate = delta.disk.map { $0 / delta.seconds } }
    return (s, lastRate, level, new)
  }
  func report(_ span: Int) -> Report {
    var r = Report()
    let now = Date()
    let m = Int(now.timeIntervalSince1970 / 60)
    r.start =
      span == 0
      ? Int(Calendar.current.startOfDay(for: now).timeIntervalSince1970 / 60) : m - span * 1440 + 1
    r.width = span < 2 ? 60 : span == 7 ? 360 : 1440
    r.end = m
    do {
      try store?.load(r.start, m) { if $0.minute != pending?.minute { r.add($0) } }
    } catch { issue = "部分历史无法读取" }
    if let b = pending, b.minute >= r.start { r.add(b) }
    r.rank()
    return r
  }
}
final class Model: ObservableObject {
  let queue = DispatchQueue(label: "monitor.io", qos: .utility)
  let backend = Backend()
  // Publish the sample and derived fields together on the main thread.
  private var batching = false
  private func invalidate() { if !batching { objectWillChange.send() } }
  var sample = Sample() { willSet { invalidate() } }
  var spaceSeverity: Int {
    guard let free = sample.free else { return 0 }
    return free < 5 * GB ? 2 : free < limits.free * GB ? 1 : 0
  }
  private var knownCritical = UserDefaults.standard.bool(forKey: "space.knownCritical")
  private var spaceConfirmed = UserDefaults.standard.bool(forKey: "space.knownLow") {
    willSet { invalidate() }
    didSet {
      UserDefaults.standard.set(spaceConfirmed, forKey: "space.knownLow")
      UserDefaults.standard.set(knownCritical, forKey: "space.knownCritical")
      if !batching { onUpdate?() }
    }
  }
  var spaceLow: Bool { spaceSeverity > 0 }
  var knownLow: Bool {
    get { spaceConfirmed && (spaceSeverity < 2 || knownCritical) }
    set {
      knownCritical = newValue && spaceSeverity == 2
      spaceConfirmed = newValue
    }
  }
  var active: Alert? { willSet { invalidate() } }
  private(set) var dayRisk: Alert? { willSet { invalidate() } }
  private var otherRisks = [Alert]()
  // These conditions are observed live. Never carry a confirmation across a monitoring gap.
  private(set) var confirmedRisks = [String: Date]() { willSet { invalidate() } }
  func riskID(_ a: Alert) -> String {
    if a.key == "smart" { return a.key + "/" + a.body }
    return a.key + "/" + String(a.level)
  }
  var liveRisks: [Alert] {
    var result = otherRisks
    if !issue.isEmpty {
      result.append(Alert(t: sample.t, key: "history/" + issue, level: 1, title: issue, body: issue))
    }
    if sample.disk == nil && !sample.writers.isEmpty {
      result.append(Alert(t: sample.t, key: "read", level: 1, title: "磁盘读数不可用", body: "暂时无法读取 SSD 健康数据"))
    }
    if sample.rates.cpu ?? 0 > 95 {
      result.append(Alert(t: sample.t, key: "cpu", level: 1, title: "CPU 负载超过 95%", body: "查看系统资源"))
    }
    return result
  }
  func confirmed(_ a: Alert) -> Bool { (confirmedRisks[riskID(a)] ?? .distantPast) > Date() }
  func confirm(_ a: Alert, _ yes: Bool) {
    let id = riskID(a)
    guard !yes || liveRisks.contains(where: { riskID($0) == id }) else { return }
    confirmedRisks[id] = yes ? (a.key == "smart" ? Date().addingTimeInterval(7200) : .distantFuture) : nil
    updateRisk()
    onUpdate?()
  }
  private(set) var knownDay = UserDefaults.standard.integer(forKey: "ssd.knownDay") { willSet { invalidate() } }
  var dayAcknowledged: Bool { dayRisk.map { knownDay >= $0.level } ?? false }
  func receiveRisks(day: Alert?, others: [Alert], measured: Bool) {
    otherRisks = others
    if !confirmedRisks.isEmpty {
      let ids = Set(liveRisks.map(riskID))
      confirmedRisks = confirmedRisks.filter { ids.contains($0.key) && $0.value > Date() }
    }
    if measured {
      dayRisk = day
      if knownDay > 0 && (day == nil || day!.level > knownDay) {
        knownDay = 0
        UserDefaults.standard.removeObject(forKey: "ssd.knownDay")
      }
    }
    updateRisk()
  }
  private func updateRisk() {
    active = otherRisks.filter { !confirmed($0) }.max { $0.level < $1.level }
    if let dayRisk, !dayAcknowledged, dayRisk.level > (active?.level ?? 0) { active = dayRisk }
    level = active?.level ?? 0
  }
  func acknowledgeDay(_ yes: Bool) {
    guard let dayRisk else { return }
    knownDay = yes ? dayRisk.level : 0
    if yes {
      UserDefaults.standard.set(knownDay, forKey: "ssd.knownDay")
    } else {
      UserDefaults.standard.removeObject(forKey: "ssd.knownDay")
    }
    updateRisk()
    onUpdate?()
  }
  func daySilenced(_ a: Alert) -> Bool {
    a.key == "day" && knownDay >= a.level
  }
  var rate: Double? { willSet { invalidate() } }
  var level = 0 { willSet { invalidate() } }
  var events = [Alert]() { willSet { invalidate() } }
  @Published var report = Report()
  var issue = "" { willSet { invalidate() } }
  @Published var showsRate = UserDefaults.standard.bool(forKey: "showMenuRate") {
    didSet {
      UserDefaults.standard.set(showsRate, forKey: "showMenuRate")
      onUpdate?()
    }
  }
  @Published var expanded = false
  @Published var pinned: Bool = false {
    didSet {
      if pinned != oldValue { onPinChanged?(pinned) }
    }
  }
  var onPinChanged: ((Bool) -> Void)?
  var canReleasePanel: Bool { !pinned && !visible }
  @Published var panelHeight: CGFloat = 600
  let quotas = Quotas()
  let brightness = Brightness()
  let tools = QuickTools()
  @Published var prefs = Personal.load() {
    didSet {
      prefs.save()
      if oldValue.shortcuts != prefs.shortcuts { configureShortcuts?() }
      onUpdate?()
    }
  }
  var configureShortcuts: (() -> Void)?
  @Published var shortcutError = ""

  @Published var provider: String?
  @Published var page = 4
  @Published var setting = "" {
    didSet {
      if setting == "概览布局" {
        select(4)
        editingLayout = true
      }
    }
  }
  @Published var editingLayout = false
  func quotaAlert(_ a: Alert) {
    queue.async {
      let b = self.backend
      guard b.engine.gate.allowed(a) else { return }
      b.engine.gate.last[a.key] = (a.t, a.level)
      b.events = Array(([a] + b.events).prefix(500))
      b.unsaved.append(a)
      b.flush(nil)
      let updated = b.events
      DispatchQueue.main.async {
        self.events = updated
        self.notify(a)
      }
    }
  }
  @Published var span = 0
  @Published var busy = false
  @Published var group: String?
  @Published var event: Alert?
  @Published var files = [String: [String]]()
  @Published var permission = "检查中"
  @Published var login = false
  @Published var loginError = ""
  @Published var muted =
    UserDefaults.standard.dictionary(forKey: "muted") as? [String: Double] ?? [:]
  @Published var limits =
    (UserDefaults.standard.data(forKey: "limits").flatMap {
      try? JSONDecoder().decode(Limits.self, from: $0)
    }) ?? Limits()
  @Published var notices = UserDefaults.standard.object(forKey: "notify") as? Bool ?? true
  var onUpdate: (() -> Void)?, timer: Timer?, request = 0
  var visible = false {
    didSet {
      guard visible != oldValue, timer != nil else { return }
      scheduleSampling()
      if visible { tick() }
    }
  }
  var occluded = false {
    didSet {
      guard visible, occluded != oldValue, timer != nil else { return }
      scheduleSampling()
      if !occluded { tick() }
    }
  }
  var samplingInterval: TimeInterval { visible && !occluded ? 3 : 15 }
  func scheduleSampling() {
    timer?.invalidate()
    let next = Timer(timeInterval: samplingInterval, repeats: true) { [weak self] _ in self?.tick() }
    next.tolerance = samplingInterval == 3 ? 0.15 : 0.7
    next.fireDate = Date().addingTimeInterval(samplingInterval)
    RunLoop.main.add(next, forMode: .common)
    timer = next
  }
  var center: UNUserNotificationCenter { .current() }
  func permissions() {
    center.getNotificationSettings { settings in
      DispatchQueue.main.async {
        switch settings.authorizationStatus {
        case .authorized, .provisional: self.permission = "已允许"
        case .denied: self.permission = "系统已禁用，仍保留面板提醒"
        default: self.permission = "等待授权"
        }
      }
    }
  }
  func ask() {
    center.requestAuthorization(options: [.alert, .sound]) { _, _ in self.permissions() }
  }
  func start() {
    queue.async { self.backend.start() }
    tick()
    scheduleSampling()
    login = SMAppService.mainApp.status == .enabled
    if UserDefaults.standard.object(forKey: "loginRequested") == nil {
      setLogin(true)
      UserDefaults.standard.set(true, forKey: "loginRequested")
    }
    permissions()
    if notices { ask() }
  }
  func setLogin(_ yes: Bool) {
    loginError = ""
    do {
      if yes && SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
      if !yes { try SMAppService.mainApp.unregister() }
    } catch { loginError = error.localizedDescription }
    login = SMAppService.mainApp.status == .enabled
    if SMAppService.mainApp.status == .requiresApproval { loginError = "请在系统登录项中允许" }
  }
  private var sampling = false
  func dropViewCaches() {
    releaseIdleData()
    reports.removeAll()
    files.removeAll()
    report = Report()
  }
  func releaseIdleData() {
    reports = reports.filter { visible && page < 2 && $0.key == selectedRange }
    if !visible || (group == nil && event == nil) { files.removeAll() }
  }
  @Published private(set) var refreshing = false
  @Published private(set) var processFeedback = false
  private var feedbackID = 0
  private var pendingRefresh: Int?
  func processSignalSent() {
    feedbackID += 1
    let id = feedbackID
    processFeedback = true
    refreshNow()
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
      if self?.feedbackID == id { self?.processFeedback = false }
    }
  }
  func refreshNow() {
    refreshing = true
    tick(refreshPage: page)
  }
  func tick(refreshPage: Int? = nil) {
    guard !sampling else {
      if let refreshPage { pendingRefresh = refreshPage }
      return
    }
    sampling = true
    let l = limits
    queue.async {
      let (s, rate, _, new) = autoreleasepool { self.backend.sample(l, refreshPage: refreshPage) }
      let issue = self.backend.issue
      let events = self.backend.events
      let day = self.backend.engine.dayRisk
      let others = self.backend.engine.otherRisks
      let measured = self.backend.engine.measuredDay
      DispatchQueue.main.async {
        self.sampling = false
        self.objectWillChange.send()
        self.batching = true
        self.sample = s
        if self.spaceConfirmed, s.free != nil, !self.spaceLow || !self.knownLow {
          self.knownLow = false
        }
        self.rate = rate
        self.events = events
        self.issue = issue
        self.receiveRisks(day: day, others: others, measured: measured)
        self.batching = false
        if refreshPage == 0 || refreshPage == 1 { self.reports.removeAll() }
        if refreshPage != nil { self.refreshing = self.pendingRefresh != nil }
        if let next = self.pendingRefresh {
          self.pendingRefresh = nil
          self.tick(refreshPage: next)
        }
        self.onUpdate?()
        if self.visible && (self.page < 2)
          && !self.busy && !self.hasReport(self.selectedRange)
        {
          self.refresh()
        }
        for a in new { self.notify(a) }
      }
    }
  }
  // Cache by range and sample generation. Never show a different span while waiting.
  private var reports = [Int: (Double, Report)]()
  var reportTime: Double? { reports[selectedRange]?.0 }
  private var loading = Set<Int>()
  private var selectedRange: Int { page == 0 ? 0 : span }
  func refresh() {
    guard page == 0 || page == 1 else { return }
    fetchReport(selectedRange)
  }
  private func hasReport(_ range: Int) -> Bool {
    guard let cached = reports[range] else { return false }
    return floor(cached.0 / 60) == floor(sample.t / 60)
  }
  private func fetchReport(_ range: Int) {
    let show = (page == 0 || page == 1) && selectedRange == range
    if hasReport(range), let value = reports[range] {
      if show {
        report = value.1
        busy = false
      }
      return
    }
    if show {
      if let cached = reports[range] { report = cached.1 } else { report = Report() }
      busy = true
    }
    guard loading.insert(range).inserted else { return }
    let generation = sample.t
    queue.async {
      let r = autoreleasepool { self.backend.report(range) }
      let issue = self.backend.issue
      DispatchQueue.main.async {
        self.loading.remove(range)
        if self.visible && issue.isEmpty {
          if self.reports.count >= 2 && self.reports[range] == nil,
            let oldest = self.reports.min(by: { $0.value.0 < $1.value.0 })?.key
          {
            self.reports[oldest] = nil
          }
          self.reports[range] = (generation, r)
        }
        if self.visible && self.page < 2 && self.selectedRange == range {
          self.report = r
          self.busy = false
          self.issue = issue
          if generation != self.sample.t { self.fetchReport(range) }
        }
      }
    }
  }
  @Published var serviceReturn: Int?
  func manageServices() {
    let from = page
    select(7)
    serviceReturn = from
  }
  func select(_ index: Int) {
    if index != 4 { editingLayout = false }
    if index != 3 && index != 7 { setting = "" }
    serviceReturn = nil
    expanded = false
    provider = nil
    group = nil
    event = nil
    if index == 1 && span == 0 { span = 1 }
    page = index
    if index < 2 {
      refresh()
    } else {
      busy = false

    }
  }
  func fetch(_ w: Writer) {
    files[w.id] = nil
    DispatchQueue.global(qos: .utility).async {
      let paths = clues(w)
      DispatchQueue.main.async { self.files[w.id] = paths }
    }
  }
  func open(_ a: Alert) {
    if a.key.hasPrefix("project/") { select(6); return }
    if a.key == "space" {
      select(0)
      return
    }
    select(2)
    event = a
    if let w = a.writer { fetch(w) }
  }
  func mute(_ a: Alert) {
    let now = Date().timeIntervalSince1970
    muted = muted.filter { $0.value > now }
    muted[a.key + "-\(a.level)"] = now + 7200
    UserDefaults.standard.set(muted, forKey: "muted")
  }
  func notify(_ a: Alert) {
    guard !(a.key == "space" && knownLow), !daySilenced(a), !confirmed(a), notices, prefs.allowed(a.key),
      (muted[a.key + "-\(a.level)"] ?? 0) < a.t
    else { return }
    let c = UNMutableNotificationContent()
    c.title = a.title
    c.body = a.body
    c.categoryIdentifier = "ssd"
    if a.key == "space" { c.userInfo = ["route": "space"] }
    if a.level == 2 { c.sound = .default }
    center.getNotificationSettings { settings in
      if settings.authorizationStatus == .notDetermined {
        self.center.requestAuthorization(options: [.alert, .sound]) { ok, _ in
          if ok {
            self.center.add(UNNotificationRequest(identifier: a.id, content: c, trigger: nil))
          }
          self.permissions()
        }
      } else if settings.authorizationStatus != .denied {
        self.center.add(UNNotificationRequest(identifier: a.id, content: c, trigger: nil))
      }
    }
  }
}
