import AppKit
import SwiftUI

struct OverviewState {
  var level = 0, title = "运行平稳", notes = [String]()
  var destination: ((Model) -> Void)?
  var close: ((Model) -> Void)?
  var closeHint = "本轮已知晓"
  var acknowledged = false
  var quiet: Bool { acknowledged && level == 0 }
  private let palette: [Int]
  let style: Int
  let ring: Quotas.Ring?
  var progress: Glyph.Progress {
    guard let ring else { return .off }
    return ring.fraction.map(Glyph.Progress.value) ?? .unavailable
  }
  private static let images: NSCache<NSString, NSImage> = {
    let cache = NSCache<NSString, NSImage>()
    cache.countLimit = 32
    return cache
  }()
  var image: NSImage {
    let key = "\(style)/\(palette[level])/\(quiet)/\(progress)" as NSString
    if let image = Self.images.object(forKey: key) { return image }
    let image = Glyph.menu(color, quiet: quiet, style: style, progress: progress)
    Self.images.setObject(image, forKey: key)
    return image
  }
  var color: NSColor { quiet ? .labelColor : Personal.colors[palette[level]] }
  init(_ m: Model) {
    palette = m.prefs.palette
    style = m.prefs.icon
    ring = m.quotas.ring(m.prefs.ringSelection(m.quotas))
    func add(_ severity: Int, _ message: String, page: Int = 2, alert: Alert? = nil,
             provider: String? = nil, close action: ((Model) -> Void)? = nil) {
      if severity > level {
        level = severity
        title = message
        close = action
        closeHint = alert?.key == "smart" ? "暂时关闭 2 小时" : "本轮已知晓"
        destination = { model in
          if let alert { model.open(alert) } else { model.select(page); model.provider = provider }
        }
      }
      notes.append(message)
    }
    let diskOn = m.prefs.allowsOverviewAlert("space", notices: m.notices)
    let quotaOn = m.prefs.allowsOverviewAlert("quota/id", notices: m.notices)
    if diskOn && m.dayAcknowledged {
      acknowledged = true
      if level == 0 { destination = { $0.select(1) } }
      notes.append("已知晓 · 近 24 小时写入偏高")
    }
    if let a = m.active, a.key != "space", m.prefs.allowsOverviewAlert(a.key, notices: m.notices) {
      add(a.level, a.title, alert: a) { model in
        if a.key == "day" { model.acknowledgeDay(true) } else { model.confirm(a, true) }
      }
    }
    if diskOn && m.spaceLow && !m.knownLow {
      add(m.spaceSeverity, m.spaceSeverity == 2 ? "磁盘可用空间不足 5 GB" : "可用空间不足", page: 0) {
        $0.knownLow = true
      }
    }
    if m.sample.disk == nil && m.sample.writers.isEmpty { add(1, "正在采样") }
    var systemAcknowledged = false
    for risk in m.liveRisks where m.prefs.allowsOverviewAlert(risk.key, notices: m.notices) {
      if m.confirmed(risk) {
        systemAcknowledged = true
        acknowledged = true
        if destination == nil { destination = { $0.select(2) } }
        notes.append("已知晓 · " + risk.title)
      } else if risk.key == "cpu" || risk.key == "read" || risk.key.hasPrefix("history/") {
        add(1, risk.title, page: risk.key == "cpu" ? 6 : 0) { $0.confirm(risk, true) }
      }
    }
    let q = m.quotas
    if quotaOn {
      for id in q.order {
        guard let reading = q.current[id] else { continue }
        if q.stale(id) {
          let text = Bridge.title(id) + (q.errors[id] == nil ? " 额度数据过期" : " 额度刷新失败")
          if q.staleDecision(id) != nil {
            acknowledged = true
            notes.append("已知晓 · " + text)
            if destination == nil { destination = { $0.select(7); $0.provider = id } }
          } else {
            add(1, text, page: 7, provider: id) { $0.quotas.acknowledgeStale(id) }
          }
          continue
        }
        for row in reading.pools where q.band(row) > 0 {
          if q.decision(id, row) != nil {
            acknowledged = true
            if destination == nil { destination = { $0.select(7) } }
            notes.append("已知晓 · " + Bridge.title(id) + " " + row.title + " " + percent(row.remaining))
            continue
          }
          add(
            row.remaining <= q.threshold ? 2 : 1,
            Bridge.title(id) + " · " + row.title + " 剩余 " + percent(row.remaining), page: 7, provider: id
          ) { $0.quotas.decide(id, row) }
        }
      }
    }
    if quiet {
      title = diskOn && m.dayAcknowledged ? "写入提醒已知晓" : systemAcknowledged ? "系统提醒已知晓" : "额度提醒已知晓"
    }
  }
}
private struct PanelDragArea: NSViewRepresentable {
  final class Handle: NSView {
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
  }
  func makeNSView(context: Context) -> Handle { Handle() }
  func updateNSView(_ view: Handle, context: Context) {}
}

struct TopLine: View {
  @ObservedObject var m: Model
  @ObservedObject var q: Quotas
  var body: some View {
    let state = OverviewState(m)
    HStack(spacing: 7) {
      Image(nsImage: state.image).help(state.ring?.label ?? "方寸")
      Text("方寸").font(.system(size: 16, weight: .bold)).fixedSize()
        .overlay {
          if m.pinned { PanelDragArea().help("拖动浮窗") }
        }
      if m.page == 4 {
        Button(m.editingLayout ? "完成" : "编辑布局") { m.editingLayout.toggle() }.buttonStyle(.link)
          .font(.caption)
      }
      Spacer()
      let status = HStack(spacing: 7) {
        Circle().fill(Color(nsColor: state.color)).frame(width: 7, height: 7)
        Text(state.title).font(.callout).lineLimit(1).truncationMode(.middle).minimumScaleFactor(0.78)
      }.frame(height: 24).contentShape(Rectangle())
      if let navigate = state.destination {
        Button { navigate(m) } label: { status }
          .buttonStyle(.plain).help("点击查看详情\n" + state.notes.joined(separator: "\n"))
      } else {
        status
      }
      if let close = state.close {
        Button { close(m) } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 18, height: 24)
        }.buttonStyle(.plain).help(state.closeHint).accessibilityLabel(state.closeHint + " · " + state.title)
      }
      Button {
        m.pinned.toggle()
      } label: {
        Image(systemName: m.pinned ? "pin.fill" : "pin")
          .foregroundStyle(m.pinned ? fcTint : Color.primary)
          .frame(width: 22, height: 24)
      }.buttonStyle(.plain).help(m.pinned ? "取消置顶常显" : "固定置顶常显")
      Button {
        m.select(m.page == 2 ? 4 : 2)
      } label: {
        Image(systemName: m.page == 2 ? "bell.fill" : "bell").frame(width: 22, height: 24)
      }.buttonStyle(.plain).help("通知中心")
      Button {
        m.select(m.page == 3 ? 4 : 3)
      } label: {
        Image(systemName: m.page == 3 ? "gearshape.fill" : "gearshape").frame(width: 22, height: 24)
      }.buttonStyle(.plain).help("设置")
    }
  }
}
struct ResourceSort {
  enum Column: String { case name = "项目 / 进程", cpu = "CPU", memory = "内存", write = "写入" }
  var column: Column = .cpu
  var ascending = false

  mutating func select(_ next: Column) {
    ascending = next == column ? !ascending : next == .name
    column = next
  }
  func metric(_ cpu: Double?, _ ram: Double, _ rate: Double?) -> Double? {
    switch column {
    case .name: return nil
    case .cpu: return cpu
    case .memory: return ram
    case .write: return rate
    }
  }
  func value(_ p: ProjectLoad) -> Double? { metric(p.cpu, p.ram, p.rate) }
  func before(_ a: Double?, _ b: Double?, _ left: String, _ right: String) -> Bool {
    if a != b {
      guard let a else { return false }
      guard let b else { return true }
      return ascending ? a < b : a > b
    }
    let result = left.localizedStandardCompare(right)
    return column == .name && !ascending ? result == .orderedDescending : result == .orderedAscending
  }
  func groups(_ rows: [ProjectLoad]) -> [ProjectLoad] {
    rows.sorted { before(value($0), value($1), $0.id, $1.id) }
  }
  func processes(_ ids: [Int32], in sample: Sample) -> [Int32] {
    func reading(_ id: Int32) -> Double? {
      sample.usage[id].flatMap { metric($0.cpu, $0.ram, $0.rate) }
    }
    return ids.sorted { a, b in
      let x = sample.writers[a]?.name ?? "", y = sample.writers[b]?.name ?? ""
      let u = reading(a), v = reading(b)
      if x == y && u == v { return a < b }
      return before(u, v, x, y)
    }
  }
}

struct ResourceHeaders: View {
  @Binding var sort: ResourceSort
  func header(_ column: ResourceSort.Column, _ width: CGFloat? = nil) -> some View {
    let active = sort.column == column
    return Button { sort.select(column) } label: {
      HStack(spacing: 3) {
        Text(column.rawValue)
        if active {
          Image(systemName: sort.ascending ? "chevron.up" : "chevron.down")
            .font(.system(size: 9, weight: .bold))
        }
      }.foregroundStyle(active ? fcTint : Color.secondary)
        .frame(width: width, height: 24, alignment: .trailing)
        .frame(maxWidth: width == nil ? .infinity : width, alignment: .leading)
        .contentShape(Rectangle())
    }.buttonStyle(.plain)
      .accessibilityValue(active ? (sort.ascending ? "升序" : "降序") : "未排序")
      .help(active ? "点击反向排序" : "按" + column.rawValue + "排序")
  }
  var body: some View {
    HStack(spacing: 5) {
      header(.name)
      header(.cpu, 51)
      header(.memory, 63)
      header(.write, 77)
    }.font(.caption)
  }
}

struct ProjectPanel: View {
  @ObservedObject var m: Model
  @State private var sort = ResourceSort()
  @State private var all = false
  @State private var selection: String?
  @State private var cluesID: String?
  var s: Sample { m.sample }
  func tint(_ severity: Int) -> Color {
    severity == 2 ? .red : severity == 1 ? .orange : fcTint
  }
  func writeLevel(_ rate: Double?) -> Int {
    guard let rate else { return 0 }
    return rate >= m.limits.fast * 1e6 ? 2 : rate >= m.limits.slow * 1e6 ? 1 : 0
  }
  @ViewBuilder func meter(_ cpu: Double?, _ ram: Double, _ rate: Double?) -> some View {
    switch sort.column {
    case .cpu, .name:
      if let percent = ResourceLoad.cpu(cpu) {
        Meter(value: percent / 100, tint: tint(ResourceLoad.cpuLevel(cpu)))
      }
    case .memory:
      Meter(value: ram / ResourceLoad.memory, tint: tint(ResourceLoad.memoryLevel(ram)))
    case .write:
      if let rate { Meter(value: rate / max(1, m.limits.fast * 1e6), tint: tint(writeLevel(rate))) }
    }
  }
  func stats(_ cpu: Double?, _ ram: Double, _ rate: Double?) -> some View {
    HStack(spacing: 5) {
      Text(ResourceLoad.cpu(cpu).map { String(format: "%.1f%%", $0) } ?? "—")
        .foregroundStyle(tint(ResourceLoad.cpuLevel(cpu))).frame(width: 51, alignment: .trailing)
        .help(cpu.map { String(format: "约占 %.1f 核 · 单核口径 %.1f%%", $0 / 100, $0) } ?? "等待采样")
      Text(size(ram)).foregroundStyle(tint(ResourceLoad.memoryLevel(ram))).frame(width: 63, alignment: .trailing)
      Text(rate.map { size($0) + "/s" } ?? "—").foregroundStyle(tint(writeLevel(rate))).frame(width: 77, alignment: .trailing)
    }.font(.caption).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
  }
  var body: some View {
    let rows = sort.groups(s.projects.filter { all || $0.tracked })
    VStack(alignment: .leading, spacing: 10) {
      resourceView(rows)
    }
  }
  func resourceView(_ rows: [ProjectLoad]) -> some View {
    VStack(alignment: .leading, spacing: 11) {
      MachineSummary(m: m, compact: false)
      ResourceRow(sample: s)
      let alerts = m.events.filter { $0.writer != nil && $0.t <= s.t && s.t - $0.t <= 86400 }
      if !alerts.isEmpty {
        VStack(alignment: .leading, spacing: 6) {
          Label("近 24 小时异常写入", systemImage: "exclamationmark.triangle").font(.headline)
          ForEach(alerts.prefix(5)) { a in
            if let w = a.writer {
              Button {
                m.open(a)
              } label: {
                HStack {
                  Text(w.group + " · " + w.name).lineLimit(1)
                  Spacer()
                  Text("PID " + String(w.pid))
                  Image(systemName: "chevron.right")
                }
              }.buttonStyle(.plain)
              Text(
                stamp(a.t) + " · "
                  + (s.writers[w.pid]?.started == w.started ? "当前仍在运行" : "已退出或无法核实")
              ).font(.caption).foregroundStyle(.secondary)
            }
          }
        }.tile()
      }
      Divider()
      HStack {
        Text("运行中的进程组").font(.headline)
        Spacer()
        Toggle("全部应用", isOn: $all).toggleStyle(.switch).controlSize(.small)
      }
      Text("CPU 按整机占比显示，悬停数值可查看单核口径。")
        .font(.caption).foregroundStyle(.secondary)
      ResourceHeaders(sort: $sort)
      if rows.isEmpty { Text("暂无可识别的项目进程") }
      LazyVStack(alignment: .leading, spacing: 10) {
        ForEach(rows) { p in
          Button {
            selection = selection == p.id ? nil : p.id
          } label: {
            HStack(spacing: 4) {
              Image(systemName: selection == p.id ? "chevron.down" : "chevron.right").font(
                .caption2)
              Text(p.id).lineLimit(2).fixedSize(horizontal: false, vertical: true)
              Spacer(minLength: 1)
              stats(p.cpu, p.ram, p.rate)
            }.padding(.bottom, 5).background(alignment: .bottomLeading) {
              meter(p.cpu, p.ram, p.rate).frame(height: 3)
            }.contentShape(Rectangle())
          }.buttonStyle(.plain)
          if selection == p.id {
            if p.tracked { ProjectHistory(m: m, id: p.id).id(p.id).tile() }
            ForEach(sort.processes(p.pids, in: s), id: \.self) { pid in
              if let w = s.writers[pid], let r = s.usage[pid] {
                VStack(alignment: .leading, spacing: 4) {
                  Text(w.name + " · PID " + String(pid)).font(.caption.bold()).textSelection(
                    .enabled)
                  Text("启动 " + stamp(Double(w.started) / 1e6)).font(.caption)
                  Button(cluesID == w.id ? "收起路径" : "查看文件线索") {
                    cluesID = cluesID == w.id ? nil : w.id
                    if cluesID == w.id { m.fetch(w) }
                  }.buttonStyle(.link)
                  if cluesID == w.id { Panel(m: m).paths(w) }
                  HStack {
                    Spacer()
                    stats(r.cpu, r.ram, r.rate)
                  }
                  meter(r.cpu, r.ram, r.rate).frame(height: 3)
                  ProcessActions(m: m, writer: w).id(w.id)
                }.padding(7).background(
                  .primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 7))
              }
            }
          }
        }
      }
      Text("按程序路径、工作目录和父进程归组。仅确认进程存在，未检查服务可用性。").font(.caption).foregroundStyle(
        .secondary
      ).fixedSize(horizontal: false, vertical: true)
    }
  }
}
