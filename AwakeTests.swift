import AppKit

@main struct AwakeTests {
  static func main() {
    _ = NSApplication.shared
    let mode = CommandLine.arguments[1]
    let domain = CommandLine.arguments[2]
    precondition(domain.hasPrefix("local.fangcun.awaketest."))
    let d = UserDefaults(suiteName: domain)!
    let t = QuickTools(defaults: d)
    t.resumeIfRequested()
    func check(_ active: Bool) {
      let p = Process()
      let out = Pipe()
      p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
      p.arguments = ["-g", "assertions"]
      p.standardOutput = out
      try! p.run()
      let output = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
      p.waitUntilExit()
      let own = output.split(separator: "\n").contains {
        $0.contains("pid \(getpid())(") && $0.contains("PreventUserIdleDisplaySleep")
      }
      precondition(t.awake == active && own == active)
    }
    switch mode {
    case "new":
      check(false)
      t.keep(0)
      check(true)
    case "resume":
      check(true)
      precondition(t.until == nil)
      t.stopAwake()
      check(false)
    case "timer":
      check(false)
      t.keep(15)
      check(true)
      d.set(t.until!.timeIntervalSince1970, forKey: "expected")
    case "remaining":
      check(true)
      precondition(abs(t.until!.timeIntervalSince1970 - d.double(forKey: "expected")) < 0.001)
      t.restoreAwake = false
      check(true)
    case "disabled":
      check(false)
      precondition(!t.restoreAwake)
      t.restoreAwake = true
      d.set(Date().timeIntervalSince1970 - 60, forKey: "tools.awakeUntil")
    case "expired":
      check(false)
      precondition(d.object(forKey: "tools.awakeUntil") == nil)
      d.removePersistentDomain(forName: domain)
    default: fatalError()
    }
    t.releaseAll()
    check(false)
    d.synchronize()
    print(mode, "PASS")
  }
}
