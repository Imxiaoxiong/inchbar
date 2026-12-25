import SwiftUI

struct Resources {
  var cpu: Double?, incoming: Double?, outgoing: Double?
  mutating func update(_ now: Machine, previous: Machine?, interval: Double) {
    self = Resources()
    guard let old = previous, interval > 0, interval < 40 else { return }
    let active = now.busy - old.busy
    let idle = now.idle - old.idle
    if old.busy >= 0 && old.idle >= 0 && active >= 0 && idle >= 0 && active + idle > 0 {
      cpu = Double(active) * 100 / Double(active + idle)
    }
    if old.received >= 0 && now.received >= old.received {
      incoming = Double(now.received - old.received) / interval
    }
    if old.sent >= 0 && now.sent >= old.sent { outgoing = Double(now.sent - old.sent) / interval }
  }
}
struct ResourceRow: View {
  let sample: Sample
  @AppStorage("expandResourceRow") private var expanded = false
  var machine: Machine { sample.machine }
  var rates: Resources { sample.rates }
  func memory(_ bytes: Int64) -> String {
    bytes < 0 ? "—" : String(format: "%.1f GiB", Double(bytes) / 1_073_741_824)
  }
  var body: some View {
    VStack(spacing: 6) {
      Button {
        expanded.toggle()
      } label: {
        HStack {
          Image(systemName: expanded ? "chevron.down" : "chevron.right").foregroundStyle(.secondary)
          Text("网络与内存详情").font(.headline)
          Spacer()
        }.font(.caption).monospacedDigit().contentShape(Rectangle())
      }.buttonStyle(.plain)
      if expanded {
        VStack(alignment: .leading, spacing: 6) {
          HStack {
            Text("交换空间  " + memory(machine.swap))
            Spacer()
            Text("内存总量  " + memory(Int64(ProcessInfo.processInfo.physicalMemory)))
          }
          HStack {
            Text("下载  " + (rates.incoming.map { size($0) + "/s" } ?? "—"))
            Spacer()
            Text("上传  " + (rates.outgoing.map { size($0) + "/s" } ?? "—"))
          }
          Text("内存为估算值。网络统计 en 系列接口，包含局域网流量。").foregroundStyle(.secondary).fixedSize(
            horizontal: false, vertical: true)
        }.font(.caption).monospacedDigit().padding(.top, 5)
      }
    }
  }
}
