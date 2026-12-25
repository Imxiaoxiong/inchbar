import AppKit

@main struct Smoke {
  static func main() {
    _ = NSApplication.shared
    let t = QuickTools()
    t.start()
    print("Initial assertion", t.otherAwake)
    defer { t.releaseAll() }
    t.keep(15)
    precondition(t.awake && t.until != nil)
    t.keep(0)
    precondition(t.awake && t.until == nil)
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
    p.arguments = ["-g", "assertions"]
    let output = Pipe()
    p.standardOutput = output
    try! p.run()
    let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    p.waitUntilExit()
    let own = text.split(separator: "\n").filter { $0.contains("pid " + String(getpid()) + "(") }
    print("Own assertion", own.map { String($0.prefix(146)) })
    precondition(own.contains { $0.contains("PreventUserIdleDisplaySleep") })
    for s in NSScreen.screens {
      let u = NSWorkspace.shared.desktopImageURL(for: s)
      print(
        "Picture kind", u?.pathExtension ?? "missing",
        u.map { FileManager.default.isReadableFile(atPath: $0.path) } ?? false)
    }
    t.stopAwake()
    precondition(!t.awake)
    print("Other assertion after stop", t.otherAwake)
    let original = t.hidden
    guard !original else {
      print("already hidden")
      return
    }
    t.setDesktop(true)
    RunLoop.main.run(until: Date().addingTimeInterval(0.42))
    print("Desktop", NSScreen.screens.count, t.desktopCoverage)
    let valid = t.desktopCoverage
    t.setDesktop(false)
    precondition(!t.hidden && valid)
    print("Restored")
  }
}
