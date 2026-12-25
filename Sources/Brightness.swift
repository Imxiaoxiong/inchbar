import AppKit
import SwiftUI

struct ScreenTarget: Identifiable, Equatable {
  let number: CGDirectDisplayID
  let id: String
  let name: String
  let builtin: Bool
  static func uuid(_ number: CGDirectDisplayID) -> String? {
    guard let ref = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else {
      return nil
    }
    return CFUUIDCreateString(nil, ref) as String
  }
  static func attached() -> [ScreenTarget] {
    NSScreen.screens.compactMap { s -> ScreenTarget? in
      guard let number = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32,
        let uuid = uuid(number)
      else { return nil }
      return ScreenTarget(
        number: number, id: uuid, name: s.localizedName, builtin: CGDisplayIsBuiltin(number) != 0)
    }.sorted { !$0.builtin && $1.builtin }
  }
  var valid: Bool {
    CGDisplayIsOnline(number) != 0 && Self.uuid(number) == id
      && (CGDisplayIsBuiltin(number) != 0) == builtin
  }
  static let helperID = "pro.betterdisplay.BetterDisplay"
  static let binary = "/Applications/BetterDisplay.app/Contents/MacOS/BetterDisplay"
  static var running: Bool {
    !NSRunningApplication.runningApplications(
      withBundleIdentifier: ScreenTarget.helperID
    ).isEmpty
  }
  func command(_ op: String, _ field: String) -> String? {
    guard valid, Self.running else { return nil }
    let p = Process()
    let pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: Self.binary)
    p.arguments = [op, "-type=Display", "-displayID=\(number)", "-UUID=" + id, field]
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    p.standardInput = FileHandle.nullDevice
    do { try p.run() } catch { return nil }
    let timeout = DispatchWorkItem { if p.isRunning { p.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + 4, execute: timeout)
    defer { timeout.cancel() }
    p.waitUntilExit()
    guard p.terminationStatus == 0, valid else { return nil }
    return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }
  func read() -> Double? {
    guard let raw = command("get", "-brightness"), let value = Double(raw), (0...1).contains(value)
    else { return nil }
    return value
  }
  func write(_ value: Double) -> Double? {
    guard (0...1).contains(value), command("get", "-identifier=displayID") == String(number),
      command("set", "-brightness=" + String(value)) != nil
    else { return nil }
    Thread.sleep(forTimeInterval: 0.25)
    return read()
  }
}

final class Brightness: ObservableObject {
  @Published var screens: [ScreenTarget] = []
  @Published var levels = [String: Double]()
  @Published var issues = [String: String]()
  @Published var busy = Set<String>()
  @Published var method = [String: String]()
  private let work = DispatchQueue(label: "local.display.controls", qos: .userInitiated)
  private var changes = [String: DispatchWorkItem]()
  // Access only from work. A stale UI completion may still have changed the physical screen.
  private var hardware = [String: Double]()
  private(set) var writes = 0
  private var versions = [String: UUID]()
  let shades = Shades()
  private var restoreOnRead = Set<String>()
  private var wakeRetries = [DispatchWorkItem]()
  private var lockedLevels = [String: Double]()
  private var isLocked = false
  func start() {
    shades.restore = { [weak self] in self?.recover() }
    shades.register()
    NotificationCenter.default.addObserver(
      self, selector: #selector(reconnect),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
    let ws = NSWorkspace.shared.notificationCenter
    ws.addObserver(
      self, selector: #selector(handleWake),
      name: NSWorkspace.screensDidWakeNotification, object: nil)
    ws.addObserver(
      self, selector: #selector(handleWake),
      name: NSWorkspace.didWakeNotification, object: nil)
    let dnc = DistributedNotificationCenter.default()
    dnc.addObserver(
      self, selector: #selector(handleLock),
      name: Notification.Name("com.apple.screenIsLocked"), object: nil)
    dnc.addObserver(
      self, selector: #selector(handleWake),
      name: Notification.Name("com.apple.screenIsUnlocked"), object: nil)
    reconnect()
  }
  private var gammaBlacked = false
  private func restoreGamma() {
    guard gammaBlacked else { return }
    gammaBlacked = false
    CGDisplayRestoreColorSyncSettings()
  }
  @objc func handleLock() {
    isLocked = true
    for item in wakeRetries { item.cancel() }
    wakeRetries.removeAll()
    let targets = screens.filter { !$0.builtin && $0.valid }
    for s in targets {
      if let lvl = levels[s.id] {
        lockedLevels[s.id] = lvl
      } else if let saved = UserDefaults.standard.object(forKey: "display." + s.id) as? Double {
        lockedLevels[s.id] = saved
      }
      CGSetDisplayTransferByFormula(s.number, 0, 0, 1, 0, 0, 1, 0, 0, 1)
      gammaBlacked = true
      _ = shades.set(s, 0)
    }
    work.async {
      for s in targets { _ = NativeControl.value(s, 0) }
    }
  }
  @objc func handleWake() {
    isLocked = false
    restoreGamma()
    for item in wakeRetries { item.cancel() }
    wakeRetries.removeAll()
    for (id, level) in lockedLevels {
      UserDefaults.standard.set(level, forKey: "display." + id)
      restoreOnRead.insert(id)
    }
    lockedLevels.removeAll()
    for delay in [1.5, 4.0, 8.0] {
      let item = DispatchWorkItem { [weak self] in self?.reconnect() }
      wakeRetries.append(item)
      DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }
  }
  @objc func reconnect() {
    guard !isLocked else { return }
    NativeControl.resetCache()
    work.async { self.hardware.removeAll() }
    let old = screens
    for id in Array(versions.keys) { changes[id]?.cancel() }
    screens.filter { !$0.valid }.forEach {
      levels[$0.id] = nil
      method[$0.id] = nil
    }
    versions.removeAll()
    changes.removeAll()
    busy.removeAll()
    let list = ScreenTarget.attached()
    if !isLocked {
      for id in Array(shades.windows.keys) {
        guard let s = list.first(where: { $0.id == id }), let level = levels[id] else {
          shades.remove(id)
          continue
        }
        _ = shades.set(s, level)
      }
    }
    for s in list where !old.contains(s) { restoreOnRead.insert(s.id) }
    reload()
  }
  func recover() {
    restoreGamma()
    shades.clear()
    for s in screens where !s.builtin && (levels[s.id] ?? 1) < 0.2 {
      UserDefaults.standard.removeObject(forKey: "display." + s.id)
      schedule(s, 0.2)
    }
  }
  private var lastRead = Date.distantPast
  func reload(force: Bool = true) {
    let list = ScreenTarget.attached()
    if !force && list == screens && Date().timeIntervalSince(lastRead) < 60 { return }
    lastRead = Date()
    if list != screens { screens = list }

    for id in Array(versions.keys) where !list.contains(where: { $0.id == id }) {
      changes[id]?.cancel()
      changes[id] = nil
      versions[id] = nil
      levels[id] = nil
      issues[id] = nil
      busy.remove(id)
    }

    for screen in list where !busy.contains(screen.id) { schedule(screen, nil) }
  }
  func schedule(_ screen: ScreenTarget, _ target: Double?) {
    let id = screen.id
    let v = UUID()
    versions[id] = v
    changes[id]?.cancel()
    issues[id] = nil
    if let target { levels[id] = target }
    busy.insert(id)
    let prior = method[id] ?? ""
    let saved = UserDefaults.standard.object(forKey: "display." + id) as? Double
    let preferred = saved.flatMap { (0...1).contains($0) ? $0 : nil }
    let mixed = !screen.builtin && prior != "external"
    let desired = target.map { mixed ? Curve.hardware($0) : $0 }
    if prior == "DDC", let target {
      // Tracking must never wait for the DDC read-after-write delay.
      if !shades.set(screen, target) && target < 0.2 {
        levels[id] = 0.2
        issues[id] = "当前无法安全使用软件调暗，保留硬件最低亮度。"
      }
    }
    let item = DispatchWorkItem { [weak self] in
      guard let self else { return }
      let result: Double?
      var mode = screen.builtin ? "系统" : "DDC"
      if let target = desired {
        if prior == "external", ScreenTarget.running {
          mode = prior
          result = screen.write(target)
        } else {
          if mixed && target == 0 && self.hardware[id] == 0 && screen.valid {
            result = 0
          } else {
            self.writes += 1
            result = NativeControl.value(screen, target)
          }
        }
      } else if let value = NativeControl.value(screen) {
        result = value
      } else if ScreenTarget.running, let value = screen.read() {
        mode = "external"
        result = value
      } else {
        result = nil
      }
      self.hardware[id] = mode == "DDC" ? result : nil
      let method = mode
      DispatchQueue.main.async { [weak self] in
        guard let self, self.versions[id] == v else { return }
        self.busy.remove(id)
        self.changes[id] = nil
        self.method[id] = method
        let key = "display." + id
        let first = self.restoreOnRead.remove(id) != nil
        let hybrid = method == "DDC" && !screen.builtin
        if first, target == nil, let preferred, let result, method != "external",
          abs(result - (hybrid ? Curve.hardware(preferred) : preferred)) > 0.025
        {
          self.schedule(screen, preferred)
          return
        }
        var shown = result
        if hybrid, let result {
          let low = target ?? preferred ?? 0.2
          shown = result == 0 && low < 0.2 ? low : Curve.displayed(result)
          if !self.shades.set(screen, shown!) {
            shown = Curve.displayed(result)
            self.issues[id] = "镜像模式或恢复快捷键不可用，已保留硬件最低亮度。"
          }
        } else {
          self.shades.remove(id)
        }
        self.levels[id] = shown
        if let shown, method != "external",
          target != nil || preferred != nil && preferred != shown
        {
          UserDefaults.standard.set(shown, forKey: key)
        }
        if result == nil {
          self.issues[id] = "无法读取该显示器亮度，请检查连接或稍后刷新。"
        } else if self.issues[id] == nil, let target, let shown, abs(shown - target) > 0.025 {
          self.issues[id] = "显示器返回的亮度与目标不同，已显示实测值。"
        }
      }
    }
    changes[id] = item
    work.asyncAfter(deadline: .now() + (target == nil ? 0 : (mixed ? 0.075 : 0.15)), execute: item)
  }
}
struct BrightnessView: View {
  @ObservedObject var b: Brightness
  var compact = false
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Label("屏幕亮度", systemImage: "sun.max").font(.headline)
        Spacer()
        if !b.busy.isEmpty { Image(systemName: "hourglass").foregroundStyle(.secondary) }
        Button {
          b.reload()
        } label: {
          Image(systemName: "arrow.clockwise")
        }.buttonStyle(.plain).help("重新读取显示器亮度")
      }
      if b.screens.isEmpty {
        Text("未发现可控制的屏幕").font(.caption)
      } else {
        ForEach(compact ? Array(b.screens.prefix(2)) : b.screens) { s in
          HStack(spacing: 8) {
            Text(s.builtin ? "内建显示屏" : s.name).lineLimit(1).frame(width: 112, alignment: .leading)
              .help(s.name + " · " + (b.method[s.id] ?? "读取中"))
            if let val = b.levels[s.id] {
              Slider(
                value: Binding(
                  get: { b.levels[s.id] ?? val }, set: { b.schedule(s, ($0 * 100).rounded() / 100) }
                ),
                in: 0...1
              ).controlSize(.small).accessibilityLabel(s.name + "亮度")
              Text(String(Int((val * 100).rounded())) + "%").monospacedDigit().frame(
                width: 42, alignment: .trailing)
            } else {
              Text(b.busy.contains(s.id) ? "正在读取…" : "不可用").foregroundStyle(.secondary)
            }
          }
          if !s.builtin && b.method[s.id] == "DDC" && (!compact || (b.levels[s.id] ?? 1)<0.2) {
            HStack {
              Text("20% 以下软件调暗 · ⌃⌥⌘B 恢复").foregroundStyle(.secondary)
              Spacer()
              if (b.levels[s.id] ?? 1) < 0.2 { Button("恢复亮度") { b.recover() }.buttonStyle(.link) }
            }.font(.caption)
          }
          if let issue = b.issues[s.id] {
            Text(issue).font(.caption).foregroundStyle(.orange)
          }
        }
      }
    }.onAppear { b.reload(force: false) }
      .onReceive(
        NotificationCenter.default.publisher(
          for: NSApplication.didChangeScreenParametersNotification)
      ) { _ in b.reload() }
      .onReceive(
        NSWorkspace.shared.notificationCenter.publisher(
          for: NSWorkspace.didLaunchApplicationNotification)
      ) { n in
        if (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
          .bundleIdentifier == ScreenTarget.helperID
        {
          DispatchQueue.main.asyncAfter(deadline: .now() + 2) { b.reload() }
        }
      }
  }
}
