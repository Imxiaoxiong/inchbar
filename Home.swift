import SwiftUI

struct Meter: View {
  let value: Double
  var tint = fcTint
  var body: some View {
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        Capsule().fill(Color.secondary.opacity(0.12))
        Capsule().fill(tint).frame(width: geo.size.width * min(1, max(0, value)))
      }
    }.accessibilityHidden(true)
  }
}
// Reserve space for the daily alert and both display controls before expanding the cards.
private func homeCardPadding(_ height: CGFloat) -> CGFloat { height < 624 ? 7 : 10 }

struct MachineSummary: View {
  @ObservedObject var m: Model
  var compact: Bool
  var s: Sample { m.sample }
  func gauge(_ label: String, _ v: Double?, _ inverse: Bool = false) -> some View {
    let fraction = min(1, max(0, (v ?? 0) / 100))
    let warning = inverse ? fraction < 0.2 : fraction > 0.9
    let text = v.map { String(format: "%.0f%%", $0) } ?? "—"
    if compact && m.panelHeight < 565 {
      return AnyView(
        VStack(spacing: 3) {
          HStack(spacing: 3) {
            Text(label).font(.caption2)
            Text(text).font(.caption.bold())
          }
          Meter(value: fraction, tint: warning ? .orange : fcTint).frame(height: 4)
        }.frame(maxWidth: .infinity))
    }
    return AnyView(
      VStack(spacing: 4) {
        ZStack {
          Circle().stroke(Color.secondary.opacity(0.14), lineWidth: 5)
          Circle().trim(from: 0, to: fraction).stroke(
            warning ? Color.orange : fcTint, style: StrokeStyle(lineWidth: 5, lineCap: .round)
          ).rotationEffect(.degrees(-90))
          Text(text).font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit()
        }.frame(width: 50, height: 50)
        Text(label).font(.caption).foregroundStyle(.secondary)
      }.frame(maxWidth: .infinity).accessibilityElement(children: .ignore).accessibilityLabel(
        label + " " + text))
  }
  var body: some View {
    VStack(spacing: 9) {
      HStack(spacing: 3) {
        if m.page == 6 {
          Text("系统").font(.headline)
        } else {
          Button("系统") { m.select(6) }.font(.headline)
        }
        Spacer()
        Button {
          m.select(0)
        } label: {
          HStack(spacing: 4) {
            Text(s.free.map { "可用 " + size($0) } ?? "磁盘空间")
            Image(systemName: "chevron.right")
          }.foregroundStyle(fcTint)
        }
      }.buttonStyle(.plain).lineLimit(1).minimumScaleFactor(0.82)
      HStack(spacing: 4) {
        gauge("CPU", s.rates.cpu)
        gauge(
          "内存估算",
          s.machine.memory < 0
            ? nil : Double(s.machine.memory) * 100 / Double(ProcessInfo.processInfo.physicalMemory))
        gauge("SSD 寿命估算", s.disk.map { max(0, 100 - Double($0.wear)) }, true)
      }
      if !compact {
        if let f = s.free, let cap = s.capacity, cap > 0 {
          Meter(value: 1 - f / cap, tint: f < m.limits.free * GB ? .orange : fcTint).frame(
            height: 7)
        }
        HStack {
          Button("写入 " + (m.rate.map { size($0) + "/s" } ?? "—") + " ›") { m.select(0) }
          Spacer()
        }.font(.callout).buttonStyle(.link)
      }
    }.tile(vertical: compact ? homeCardPadding(m.panelHeight) : 10)
  }
}
struct CompactHome: View {
  @ObservedObject var m: Model
  @ObservedObject var q: Quotas
  struct Entry: Identifiable {
    let service: String, pool: LimitPool, priority: Int, order: Int
    var id: String { service + "/" + pool.title }
  }
  func dense(_ name: String) -> Bool { m.prefs.dense?.contains(name) == true }
  var featured: [Entry] {
    var entries = [Entry]()
    var index = 0
    let autoPinLow = m.prefs.pinLowQuota == true
    for id in q.order {
      guard let reading = q.current[id] else { continue }
      for row in m.prefs.ordered(id, reading.pools) {
        if row.title.lowercased().hasPrefix("offline") { continue }
        let pinned = m.prefs.pins.contains(id + "/" + row.title)
        let needs =
          autoPinLow && q.band(row) > 0 && q.decision(id, row) == nil && !q.stale(id)
        entries.append(
          Entry(service: id, pool: row, priority: pinned ? 0 : needs ? 1 : 2, order: index))
        index += 1
      }
    }
    return Array(
      entries.sorted {
        $0.priority == $1.priority ? $0.order < $1.order : $0.priority < $1.priority
      }.prefix(dense("服务额度") ? 1 : 4))
  }
  var homePadding: CGFloat { m.page == 4 ? homeCardPadding(m.panelHeight) : 10 }
  var quota: some View {
    let items = featured
    let panel = QuotaPanel(q: q, m: m)
    return VStack(spacing: m.panelHeight < 624 ? 5 : 8) {
      HStack(spacing: 8) {
        Text("额度").font(.headline)
        Button {
          q.used.toggle()
          q.save()
        } label: {
          HStack(spacing: 3) {
            Text(q.used ? "已用" : "剩余")
            Image(systemName: "arrow.left.arrow.right").font(.system(size: 10))
          }.font(.caption).foregroundStyle(fcTint)
        }.buttonStyle(.plain).help("切换已用 / 剩余比例")
        Spacer()
        Text("每 5 分钟").font(.caption).foregroundStyle(.secondary)
        Button {
          for id in q.order { q.refresh(id) }
        } label: {
          if q.working.isEmpty {
            Label("立即刷新", systemImage: "arrow.clockwise").font(.caption)
          } else {
            ProgressView().controlSize(.mini)
          }
        }.buttonStyle(.plain).foregroundStyle(fcTint)
          .disabled(q.order.isEmpty || !q.working.isEmpty).help("立即刷新全部额度")
        Button("查看全部 ›") { m.select(7) }.buttonStyle(.link)
      }
      if items.isEmpty { Text(ServiceDirectory.ids.isEmpty ? Bridge.missingCLI : "暂无额度数据").foregroundStyle(.secondary) }
      ForEach(items) { e in
        let id = e.service
        let row = e.pool
        let title = (id == "antigravity" ? "" : Bridge.title(id) + " · ") + row.title
        Button {
          m.select(7)
          m.provider = id
        } label: {
          HStack(spacing: 6) {
            Text(title).font(.callout).frame(width: 142, alignment: .leading).lineLimit(1)
              .truncationMode(.middle)
            panel.bar(row, panel.stale(id))
            Text(panel.stale(id) ? "旧值" : percent(panel.value(row))).monospacedDigit().frame(
              width: 52, alignment: .trailing
            ).foregroundStyle(panel.stale(id) ? Color.secondary : panel.tint(row.remaining))
          }.contentShape(Rectangle())
        }.buttonStyle(.plain).help(title + " · " + panel.countdown(row.reset))
      }
    }.tile(vertical: homePadding)
  }
  var body: some View {
    VStack(spacing: m.panelHeight < 624 ? 5 : 8) {
      if let a = m.active {
        HStack {
          Button(a.title) { m.open(a) }.lineLimit(1).buttonStyle(.link)
          if a.key == "day" {
            Spacer()
            Button("本轮已知晓") { m.acknowledgeDay(true) }.controlSize(.small)
          }
        }
      }
      if m.editingLayout {
        LayoutEditor(m: m)
      } else {
        ForEach(m.prefs.visible, id: \.self) { card in
          switch card {
          case "快捷开关": Switches(tools: m.tools, compact: true)
          case "服务额度": quota
          case "本机资源":
            if dense(card) {
              Button {
                m.select(6)
              } label: {
                HStack {
                  Label("系统资源", systemImage: "desktopcomputer")
                  Spacer()
                  Text("CPU " + (m.sample.rates.cpu.map { String(format: "%.0f%%", $0) } ?? "—"))
                  Text("可用 " + (m.sample.free.map(size) ?? "—"))
                }.contentShape(Rectangle())
              }.buttonStyle(.plain).tile(vertical: homePadding)
            } else {
              MachineSummary(m: m, compact: true)
            }
          case "屏幕亮度": BrightnessView(b: m.brightness, compact: true).tile(vertical: homePadding)
          default: EmptyView()
          }
        }
      }
    }
  }
}
