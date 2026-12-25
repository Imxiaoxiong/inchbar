import AppKit

enum Curve {
  static func hardware(_ v: Double) -> Double { max(0, (v - 0.2) / 0.8) }
  static func displayed(_ v: Double) -> Double { 0.2 + v * 0.8 }
  static func opacity(_ v: Double) -> Double { max(0, 1 - v / 0.2) }
}

final class Shades {
  private(set) var windows = [String: NSWindow]()
  private var goals = [String: CGFloat]()
  private var timer: Timer?
  private func fade(_ id: String, _ w: NSWindow, _ alpha: CGFloat) {
    goals[id] = alpha
    guard timer == nil else { return }
    let t = Timer(timeInterval: 1 / 90.0, repeats: true) { [weak self] t in
      guard let self else {
        t.invalidate()
        return
      }
      for (key, end) in Array(self.goals) {
        guard let window = self.windows[key] else {
          self.goals[key] = nil
          continue
        }
        let delta = end - window.alphaValue
        if abs(delta) <= 0.115 {
          window.alphaValue = end
          self.goals[key] = nil
          if end == 0 { window.orderOut(nil) }
        } else {
          window.alphaValue += delta > 0 ? 0.115 : -0.115
        }
      }
      if self.goals.isEmpty {
        t.invalidate()
        self.timer = nil
      }
    }
    timer = t
    RunLoop.main.add(t, forMode: .common)
  }
  let keys = KeyBindings()
  var safe: Bool { keys.active[.brightness] != nil }
  var restore: (() -> Void)?
  func register() {
    guard keys.handler == nil else { return }
    keys.handler = { [weak self] action in
      if action == .brightness { self?.restore?() }
    }
    var settings = ShortcutSettings()
    settings[.area] = nil
    settings[.brightness] = Personal.load().shortcuts[.brightness]
    configure(settings)
  }
  func configure(_ settings: ShortcutSettings) {
    keys.update(settings)
    if !safe && !windows.isEmpty {
      clear()
      restore?()
    }
  }
  func remove(_ id: String) {
    goals[id] = nil
    windows.removeValue(forKey: id)?.orderOut(nil)
  }
  func clear() { for id in Array(windows.keys) { remove(id) } }
  func set(_ s: ScreenTarget, _ value: Double) -> Bool {
    let alpha = Curve.opacity(value)
    guard alpha > 0 else {
      if let w = windows[s.id], w.isVisible { fade(s.id, w, 0) }
      return true
    }
    if let w = windows[s.id], w.isVisible, w.screen?.frame == w.frame, s.valid,
      (w.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32)
        == s.number,
      CGDisplayIsInMirrorSet(s.number) == 0
    {
      fade(s.id, w, alpha)
      return true
    }
    guard safe, s.valid, !s.builtin, CGDisplayIsInMirrorSet(s.number) == 0,
      let screen = NSScreen.screens.first(where: {
        ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32) == s.number
      })
    else {
      remove(s.id)
      return false
    }
    let w =
      windows[s.id]
      ?? NSWindow(
        contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.hasShadow = false
    w.backgroundColor = .black
    w.ignoresMouseEvents = true
    w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    w.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue - 1)
    w.setFrame(screen.frame, display: false)
    w.alphaValue = 0
    w.orderFrontRegardless()
    windows[s.id] = w
    fade(s.id, w, alpha)
    return true
  }
}
