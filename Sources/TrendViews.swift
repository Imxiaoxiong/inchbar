import SwiftUI

struct ProjectHistory: View {
  @ObservedObject var m: Model
  let id: String
  @State private var trend: LoadTrend?
  @State private var failure = false
  func chart(_ name: String, _ values: [Double?], _ format: @escaping (Double) -> String)
    -> some View
  {
    let peak = values.compactMap { $0 }.max()
    return HStack {
      Text(name).font(.caption).frame(width: 42, alignment: .leading)
      HStack(alignment: .bottom, spacing: 2) {
        ForEach(values.indices, id: \.self) { i in
          let n = values[i]
          let value: CGFloat = CGFloat(n.map { max(2, 21 * $0 / max(0.01, peak ?? 0)) } ?? 1)
          let minute = (trend?.end ?? 0) - (23 - i) * 15
          let hint = stamp(Double(minute) * 60) + " 截止 · " + (n.map(format) ?? "未采样")
          RoundedRectangle(cornerRadius: 1.6).fill(
            n == nil ? Color.secondary.opacity(0.18) : fcTint
          )
          .frame(height: value).help(hint)
        }
      }.frame(height: 22, alignment: .bottom)
      Text(peak.map(format) ?? "—").font(.caption.monospacedDigit()).frame(
        width: 87, alignment: .trailing)
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text("近 6 小时").font(.callout.bold())
        Spacer()
        Text("每 15 分钟均值 · 峰值").foregroundStyle(.secondary).font(.caption)
      }
      if let trend {
        if trend.bins.allSatisfy({ $0.isEmpty }) {
          Text("等待项目采样，旧版记录不补零").font(.caption)
        } else {
          chart("CPU", trend.series(\.cpu)) { String(format: "%.1f%%", $0) }
          chart("内存", trend.series(\.memory), size)
          chart("写入", trend.series(\.rate)) { size($0) + "/s" }
          Text("每分钟末次采样 · 灰色表示缺测").font(.caption2).foregroundStyle(.secondary)
        }
      } else if failure {
        Text("读取历史失败").foregroundStyle(.orange)
      } else {
        ProgressView().controlSize(.small)
      }
    }
    .task(id: Int(m.sample.t / 60)) {
      let minute = Int(m.sample.t / 60)
      let result: LoadTrend? = await withCheckedContinuation { continuation in
        m.queue.async { continuation.resume(returning: try? m.backend.trend(id, minute: minute)) }
      }
      guard !Task.isCancelled else { return }
      failure = result == nil
      trend = result
    }
  }
}
