import Foundation

// proc_pid_rusage returns Mach ticks. 100% here means one logical CPU.
let nanosecondsPerCPUTick: Double = {
  var info = mach_timebase_info_data_t()
  mach_timebase_info(&info)
  return Double(info.numer) / Double(info.denom)
}()

// Keep the single-core percentages in historical data.
enum ResourceLoad {
  static let cores = ProcessInfo.processInfo.processorCount
  static let memory = Double(ProcessInfo.processInfo.physicalMemory)
  static func cpu(_ raw: Double?, cores: Int = cores) -> Double? {
    raw.map { min(100, max(0, $0 / Double(max(1, cores)))) }
  }
  static func cpuLevel(_ raw: Double?) -> Int {
    let percent = cpu(raw) ?? 0
    return percent >= 50 ? 2 : percent >= 25 ? 1 : 0
  }
  static func memoryLevel(_ bytes: Double) -> Int {
    bytes >= memory * 0.4 ? 2 : bytes >= memory * 0.25 ? 1 : 0
  }
}
enum ProcessControl {
  static func allowed(_ writer: Writer) -> Bool {
    let pid = writer.pid
    guard pid > 1, pid != getpid(), writer.started > 0, geteuid() != 0 else { return false }
    var info = proc_bsdinfo()
    let count = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, count) == count,
          info.pbi_uid == geteuid(), info.pbi_ruid == getuid() else { return false }
    var buffer = [CChar](repeating: 0, count: 4096)
    guard proc_pidpath(pid, &buffer, 4096) > 0 else { return false }
    let path = String(cString: buffer)
    let name = (path as NSString).lastPathComponent
    guard name == writer.name,
          !["kernel_task", "launchd", "WindowServer", "loginwindow", "Finder", "Dock",
            "SystemUIServer", "ControlCenter", "coreaudiod", "runningboardd", "syslogd",
            "notifyd", "cfprefsd", "securityd", "distnoted", "logd"].contains(name)
    else { return false }
    let userProgram = ["/Applications/", NSHomeDirectory() + "/", "/opt/", "/usr/local/", "/Volumes/"]
      .contains(where: path.hasPrefix)
    let shell = ["/bin/bash", "/bin/zsh", "/bin/sh", "/usr/bin/python3", "/usr/bin/ruby"].contains(path)
    return (userProgram || shell) && startTime(pid) == writer.started
  }
}

struct Load {
  var cpuTime: Double, ram: Double
  var cpu: Double?, rate: Double?
}
struct ProjectLoad: Identifiable {
  var id: String
  var pids = [Int32]()
  var cpu: Double?, ram = 0.0, rate: Double?
  var tracked = true
  static func identify(_ path: String) -> String? {
    let parts = path.split(separator: "/")
    guard let root = parts.lastIndex(of: "Projects"), root + 1 < parts.count else { return nil }
    return String(parts[root + 1])
  }
}
extension Sample {
  mutating func measure(_ prev: Sample?) {
    var table = [String: ProjectLoad]()
    let dt = t - (prev?.t ?? t)
    for (pid, w) in writers {
      guard var load = usage[pid] else { continue }
      if let old = prev?.writers[pid], old.started == w.started, let last = prev?.usage[pid],
        dt > 0, dt < 40
      {
        if load.cpuTime >= last.cpuTime {
          load.cpu = (load.cpuTime - last.cpuTime) * nanosecondsPerCPUTick / (dt * 1e7)
        }
        if w.bytes >= old.bytes { load.rate = (w.bytes - old.bytes) / dt }
        usage[pid] = load
      }
      var p = table[w.group] ?? ProjectLoad(id: w.group, tracked: tracked.contains(w.group))
      p.pids.append(pid)
      p.ram += load.ram
      if let x = load.cpu { p.cpu = (p.cpu ?? 0) + x }
      if let x = load.rate { p.rate = (p.rate ?? 0) + x }
      table[w.group] = p
    }
    projects = Array(table.values)
  }
}
