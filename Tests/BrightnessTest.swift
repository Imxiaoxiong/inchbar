import AppKit

@main struct CheckDimming {
  static func wait(_ t: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(t)) }
  static func main() {
    _ = NSApplication.shared
    guard
      let s = ScreenTarget.attached().first(where: { $0.name == "DELL P2423DE" && !$0.builtin }),
      NativeControl.value(s) == 0
    else {
      print("external baseline unavailable")
      exit(2)
    }
    let b = Brightness()
    b.shades.register()
    guard b.shades.safe else {
      print("hotkey unavailable")
      exit(3)
    }
    b.screens = [s]
    b.schedule(s, nil)
    for _ in 0..<50 where !b.busy.isEmpty { wait(0.1) }
    guard b.levels[s.id] == 0.2 else { exit(4) }
    var values = [Double]()
    var frames = 0
    let start = Date()
    for i in (0...20).reversed() {
      let v = Double(i) / 100
      b.schedule(s, v)
      wait(0.022)
      if let w = b.shades.windows[s.id] {
        values.append(w.alphaValue)
        if w.isVisible { frames += 1 }
      }
    }
    wait(0.15)
    let full = b.shades.windows[s.id]?.alphaValue
    let writes = b.writes
    let elapsed = Date().timeIntervalSince(start)
    for i in 1...20 {
      b.schedule(s, Double(i) / 100)
      wait(0.017)
    }
    wait(0.15)
    print(
      "frames", frames, "distinct", Set(values).count, "duration", elapsed, "DDC writes", writes,
      "full", full ?? -1, "clear", b.shades.windows[s.id]?.alphaValue ?? -1)
    guard values == values.sorted(), Set(values).count >= 10, full == 1, writes == 0,
      b.shades.windows[s.id]?.alphaValue == 0
    else { exit(5) }
    b.schedule(s, 0.22)
    wait(1.4)
    let above = b.levels[s.id] ?? -1
    b.schedule(s, 0.17)
    wait(0.05)
    let immediate = b.shades.windows[s.id]?.alphaValue ?? 0
    b.schedule(s, 0.19)
    wait(1.4)
    let settled = b.shades.windows[s.id]?.alphaValue ?? -1
    b.schedule(s, 0.2)
    wait(0.35)
    b.shades.clear()
    if NativeControl.value(s) != 0 { _ = NativeControl.value(s, 0) }
    print(
      "cross", above, immediate, settled, "writes", b.writes, "returned",
      NativeControl.value(s) ?? -1)
    precondition(immediate > 0 && abs(settled - 0.05) < 0.02 && NativeControl.value(s) == 0)
  }
}
