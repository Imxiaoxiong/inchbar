import SwiftUI

struct ProcessActions: View {
  @ObservedObject var m: Model
  let writer: Writer
  @State private var signal: Int32?
  @State private var failure = ""
  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Button("在活动监视器查看") {
          let workspace = NSWorkspace.shared
          guard let url = workspace.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor")
          else { failure = "未找到活动监视器"; return }
          workspace.openApplication(at: url, configuration: .init()) { _, error in
            if error != nil { DispatchQueue.main.async { failure = "无法打开活动监视器" } }
          }
        }.help("打开后搜索 PID \(writer.pid)")
        Spacer(minLength: 2)
        Button("退出") { request(SIGTERM) }
        Button("强制结束") { request(SIGKILL) }.foregroundStyle(.red)
      }.buttonStyle(.link).font(.caption)
      if !failure.isEmpty { Text(failure).font(.caption).foregroundStyle(.orange) }
    }
    .alert("确认" + (signal == SIGKILL ? "强制结束" : "退出") + "进程？",
           isPresented: Binding(get: { signal != nil }, set: { if !$0 { signal = nil } }),
           presenting: signal) { action in
      Button("取消", role: .cancel) {}
      Button(action == SIGKILL ? "强制结束" : "退出", role: .destructive) {
        guard ProcessControl.allowed(writer), kill(writer.pid, action) == 0 else {
          failure = "进程已变化或无权限，未能结束。"
          return
        }
        m.processSignalSent()
      }
    } message: { action in
      Text("\(writer.name) · PID \(writer.pid)\n" +
           (action == SIGKILL ? "将立即强制停止，未保存的数据可能丢失。" : "将请求进程退出，正在执行的任务可能中断。"))
    }
  }
  private func request(_ action: Int32) {
    guard ProcessControl.allowed(writer) else {
      failure = "受保护、已退出或无法核实身份的进程，禁止结束。"
      return
    }
    failure = ""
    signal = action
  }
}

enum AppVersion {
  static let release = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
  static let label = release.map { "v" + $0 } ?? "开发版"
  static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
}

private let accent = Color(red: 0.04, green: 0.58, blue: 0.55)
private let pale = Color.primary.opacity(0.045)
private func when(_ m: Int, _ day: Bool) -> String {
  let f = DateFormatter()
  f.dateFormat = day ? "M/d" : "HH:mm"
  return f.string(from: Date(timeIntervalSince1970: Double(m) * 60))
}
struct Plot: View {
  let r: Report
  @State private var hovered: Int?
  var count: Int { r.width == 60 ? 24 : max(1, (r.end - r.start) / r.width + 1) }
  var peak: Double { max(1, r.bars.values.max() ?? 0) }
  var caption: String {
    guard let i = hovered else { return "每" + String(r.width / 60) + "小时写入" }
    let value = r.bars[i].map(size) ?? "未采样"
    return when(r.start + i * r.width, r.width > 60) + " 起  ·  " + value
  }
  func bar(_ i: Int) -> some View {
    let v = r.bars[i]
    let h: CGFloat = v.map { max(3, 57 * $0 / peak) } ?? 2
    let color: Color =
      v == nil ? Color.secondary.opacity(0.25) : (hovered == i ? Color.blue : accent)
    return RoundedRectangle(cornerRadius: 2).fill(color).frame(height: h).frame(
      height: 57, alignment: .bottom
    ).contentShape(Rectangle()).onHover { inside in hovered = inside ? i : nil }
  }
  var body: some View {
    VStack(spacing: 5) {
      HStack {
        Text(caption)
        Spacer()
        Text(r.bars.isEmpty ? "等待有效采样" : "峰值 " + size(peak))
      }.font(.caption).foregroundStyle(.secondary)
      HStack(alignment: .bottom, spacing: 3) { ForEach(0..<count, id: \.self) { i in bar(i) } }
      HStack {
        Text(when(r.start, r.width > 60))
        Spacer()
        Text(when(r.start + count / 2 * r.width, r.width > 60))
        Spacer()
        Text(when(r.start + (count - 1) * r.width, r.width > 60))
      }.font(.caption2).foregroundStyle(.secondary)
    }
  }
}
struct Panel: View {
  static let width: CGFloat = 360
  @ObservedObject var m: Model
  @State var selected: String?
  var r: Report { m.report }
  var s: Sample { m.sample }
  var body: some View {
    VStack(spacing: m.panelHeight < 540 ? 6 : 9) {
      TopLine(m: m, q: m.quotas)
      NavigationBar(m: m)
      if [0, 1, 6].contains(m.page) { refreshBar }
      if !m.issue.isEmpty && !m.liveRisks.contains(where: { $0.title == m.issue && m.confirmed($0) }) { Text(m.issue).foregroundStyle(.orange) }
      if m.page < 2 && m.event == nil && m.group == nil {
        HStack {
          if m.expanded {
            BackHeading(parent: m.page == 0 ? "SSD" : "历史", title: "全部排行 · " + String(r.groups.count) + " 项") {
              m.expanded = false
            }
          } else {
            Text("可读 " + String(s.writers.count) + " 个进程").font(.caption).foregroundStyle(
              .secondary)
            Spacer()
            Button {
              m.expanded = true
            } label: {
              HStack(spacing: 4) {
                Text("全部排行（" + String(r.groups.count) + "）")
                Image(systemName: "arrow.up.left.and.arrow.down.right")
              }.foregroundStyle(accent)
            }.disabled(r.groups.isEmpty)
          }
        }.buttonStyle(.plain)
      }
      ScrollView {
        VStack(alignment: .leading, spacing: 10) {
          pageView
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 2).padding(
          .bottom, 10)
      }.scrollIndicators(.visible)
        .id(
          m.serviceReturn != nil
            ? "service-manager"
            : (m.group ?? m.event?.id
              ?? (String(m.page) + m.setting + String(m.expanded) + (m.provider ?? "")))
        )
      Divider()
      HStack(spacing: 8) {
        HStack(spacing: 5) {
          Circle().fill(Color.green.opacity(0.85)).frame(width: 6, height: 6)
          Text(
            "采样于 "
              + Date(timeIntervalSince1970: s.t).formatted(.dateTime.hour().minute().second())
          )
          .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }.help(
          "上次采样 "
            + Date(timeIntervalSince1970: s.t).formatted(.dateTime.hour().minute().second())
            + " · 本机每 3 秒 · 额度每 5 分钟")
        Spacer()
        Button(AppVersion.label) {
          m.select(3)
          m.setting = "关于方寸"
        }.buttonStyle(.plain).font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
          .fixedSize().help("查看版本和构建号")
        Button {
          NSApp.terminate(nil)
        } label: {
          HStack(spacing: 3) {
            Image(systemName: "power").font(.system(size: 10, weight: .semibold))
            Text("退出").font(.caption.weight(.medium))
          }
          .padding(.horizontal, 7).padding(.vertical, 3)
          .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help("退出方寸")
      }
    }.disclosureGroupStyle(PanelDisclosureStyle()).padding(.vertical, m.panelHeight < 540 ? 8 : 13).padding(.horizontal, 12).frame(width: Panel.width, height: m.panelHeight).tint(accent)
      .background {
        if m.pinned {
          RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.regularMaterial)
        }
      }
  }
  private var refreshBar: some View {
    let time: Double? = switch m.page {
    case 0: s.diskTime
    case 1: m.reportTime
    default: s.t
    }
    let waiting = m.refreshing || (m.page < 2 && m.busy)
    return HStack {
      if m.page == 6 && m.processFeedback {
        Label("已发送结束指令", systemImage: "checkmark.circle").foregroundStyle(fcTint)
      } else if m.page == 6 {
        Text("每 3 秒更新")
      } else if let time, time > 0 {
        let date = Date(timeIntervalSince1970: time)
        Text((m.page == 0 ? "SSD 读取于 " : "更新于 ") + date.formatted(.dateTime.hour().minute().second()))
          .monospacedDigit()
      } else {
        Text("等待读取")
      }
      Spacer()
      Button { m.refreshNow() } label: {
        if waiting {
          ProgressView().controlSize(.mini)
        } else {
          Label("立即刷新", systemImage: "arrow.clockwise")
        }
      }.buttonStyle(.plain).foregroundStyle(fcTint).disabled(waiting)
    }.font(.caption).foregroundStyle(.secondary)
  }
  @ViewBuilder var pageView: some View {
    if m.page == 5 {
      AICenter(m: m, q: m.quotas)
    } else if m.page == 9 {
      ToolsPanel(m: m)
    } else if m.page == 6 {
      ProjectPanel(m: m)
    } else if m.page == 4 || m.page == 7 {
      if m.page == 7 && m.serviceReturn == nil && m.provider == nil {
        BackHeading(parent: "AI 中心", title: "额度") { m.select(5) }
      }
      QuotaPanel(q: m.quotas, m: m)
    } else if let a = m.event {
      alertView(a)
    } else if let group = m.group {
      details(group)
    } else if m.page < 2 {
      if m.busy && r.end == 0 {
        ProgressView("读取写入统计…").frame(maxWidth: .infinity).padding()
      } else if m.expanded {
        ranking
      } else {
        dashboard
      }
    } else if m.page == 2 {
      Text("通知中心").font(.title2.bold())
      alerts
    } else {
      settings
    }
  }
  func metric(_ key: String, _ value: String, _ warn: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(key).font(.caption).foregroundStyle(.secondary)
      Text(value).font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundStyle(
        warn ? Color.orange : .primary
      ).lineLimit(1).minimumScaleFactor(0.75)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
  @ViewBuilder var dashboard: some View {
    if m.page == 0 {
      HStack(spacing: 4) {
        metric("寿命估算", s.disk.map { "\(max(0,100-$0.wear))%" } ?? "—")
        metric("温度", s.disk.map { "\($0.temp)°C" } ?? "—")
        metric("可用空间", s.free.map(size) ?? "—", (s.free ?? .infinity) < m.limits.free * GB)
        metric("累计写入", s.disk.map { size(Double($0.bytes)) } ?? "—")
      }.padding(10).background(pale, in: RoundedRectangle(cornerRadius: 10))
      if s.disk == nil { Text("无法读取内置 SSD，整盘统计暂不可用。").foregroundStyle(.orange) }
      if m.spaceLow {
        HStack {
          Text(m.knownLow ? "可用空间不足 · 已知晓" : "可用空间不足")
          Spacer()
          Button(m.knownLow ? "恢复提醒" : "本轮已知晓") { m.knownLow.toggle() }
        }.font(.caption)
      }
      if m.dayRisk != nil { dayControl }
      if let a = m.active, a.key != "day" {
        Button {
          m.open(a)
        } label: {
          HStack {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(a.title).lineLimit(1)
            Spacer()
            Image(systemName: "chevron.right")
          }.foregroundStyle(m.level == 2 ? Color.red : .orange)
        }.buttonStyle(.plain)
      }
    } else {
      Picker(
        "",
        selection: Binding(
          get: { m.span },
          set: {
            m.span = $0
            m.refresh()
          })
      ) {
        Text("近 24 小时").tag(1)
        Text("近 7 天").tag(7)
        Text("近 30 天").tag(30)
      }.labelsHidden().pickerStyle(.segmented)
    }
    HStack(alignment: .firstTextBaseline) {
      Text(m.page == 0 ? "今日写入" : "时段写入").foregroundStyle(.secondary)
      Text(r.summary.disk.map(size) ?? "—").font(
        .system(size: 25, weight: .semibold, design: .rounded)
      ).monospacedDigit()
      Spacer()
      if m.busy {
        ProgressView().controlSize(.small)
      } else {
        Text("实测 " + duration(r.summary.seconds)).font(.caption).foregroundStyle(.secondary)
      }
    }
    Plot(r: r)
    if m.page == 1, let start = r.before, let end = r.after {
      Text("已用寿命   \(start)% → \(end)%   ·   空白时段未采样").font(.caption).foregroundStyle(.secondary)
    }
    Divider()
    HStack {
      Text("应用与项目写入排行").font(.headline)
      Spacer()
      Text("相对最高写入量").font(.caption).foregroundStyle(.secondary)
    }
    ranking
  }
  @ViewBuilder var ranking: some View {
    if r.groups.isEmpty { Text("等待进程产生可测写入…").foregroundStyle(.secondary) }
    LazyVStack(spacing: 0) {
      ForEach(r.groups.indices, id: \.self) { i in
        let g = r.groups[i]
        Button {
          m.group = g.0
        } label: {
          HStack {
            Text(String(i + 1)).foregroundStyle(.secondary).font(.caption).frame(width: 18)
            Text(g.0).lineLimit(m.expanded ? nil : 1).truncationMode(.middle).fixedSize(
              horizontal: false, vertical: true
            ).help(g.0)
            Spacer()
            Text(size(g.2)).monospacedDigit().fixedSize()
            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
          }.padding(.vertical, 7).background(alignment: .bottomLeading) {
            Meter(value: g.2 / max(1, r.groups.first?.2 ?? 1)).frame(height: 3)
          }.contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
    }
    Text("当前可读 \(s.writers.count) 个进程，\(s.denied) 个不可读。进程统计可能包含外接盘，也会遗漏短时进程，与内置盘总量口径不同。").font(
      .caption
    ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
  }
  func duration(_ seconds: Double) -> String {
    if seconds < 60 { return "\(Int(seconds)) 秒" }
    if seconds < 3600 { return "\(Int(seconds/60)) 分钟" }
    return String(format: "%.1f 小时", seconds / 3600)
  }
  func back(_ parent: String, _ title: String) -> some View {
    BackHeading(parent: parent, title: title) {
      m.group = nil
      m.event = nil
    }.help(title)
  }
  func details(_ name: String) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      back("返回排行", name)
        .contextMenu {
          Button("复制名称") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(name, forType: .string)
          }
        }
      if let g = r.groups.first(where: { $0.0 == name }) {
        Text("时段写入 " + size(g.2) + " · \(g.1.count) 个进程").foregroundStyle(.secondary)
        LazyVStack(alignment: .leading) {
          ForEach(g.1) { w in
            Divider()
            Button {
              selected = selected == w.id ? nil : w.id
              if selected != nil { m.fetch(w) }
            } label: {
              HStack {
                Text(w.name).lineLimit(1)
                Text(verbatim: "#" + String(w.pid)).foregroundStyle(.secondary)
                Spacer()
                Text(size(w.bytes))
                Image(systemName: selected == w.id ? "chevron.up" : "chevron.down")
              }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Text("启动于 " + stamp(Double(w.started) / 1e6)).font(.caption).foregroundStyle(.secondary)
            if selected == w.id { paths(w) }
          }
        }
      } else {
        Text("当前时段无记录")
      }
    }
  }
  @ViewBuilder func paths(_ w: Writer) -> some View {
    Text("当前打开的文件线索 · 无法据此确定写入量").font(.caption).foregroundStyle(.secondary)
    if let list = m.files[w.id] {
      if list.isEmpty { Text("进程已退出、权限不足或未发现文件。") }
      ForEach(list, id: \.self) { p in
        Text(p).font(.caption).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
      }
    } else {
      ProgressView().controlSize(.small)
    }
  }
  @ViewBuilder var alerts: some View {
    let known = m.liveRisks.filter(m.confirmed)
    if !known.isEmpty {
      Text("本轮已知晓").font(.headline)
      ForEach(known, id: \.key) { a in
        HStack {
          Text(a.title).font(.callout)
          Spacer()
          Button("恢复提醒") { m.confirm(a, false) }.controlSize(.small)
        }
      }
    }
    Text("异常记录").font(.title2.bold())
    if m.events.isEmpty { Text("尚无异常记录。").foregroundStyle(.secondary) }
    LazyVStack(alignment: .leading, spacing: 12) {
      ForEach(m.events) { a in
        Button {
          m.open(a)
        } label: {
          VStack(alignment: .leading, spacing: 6) {
            HStack {
              Text(a.title).foregroundStyle(a.level == 2 ? Color.red : .orange)
              Spacer()
              Text(stamp(a.t)).font(.caption)
            }
            Text(a.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
          }.contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
    }
  }
  @ViewBuilder var dayControl: some View {
    if let day = m.dayRisk {
      HStack {
        Button {
          m.open(day)
        } label: {
          Label(
            m.dayAcknowledged ? "写入偏高 · 已知晓" : day.title,
            systemImage: m.dayAcknowledged ? "checkmark.circle" : "exclamationmark.triangle.fill"
          )
          .foregroundColor(m.dayAcknowledged ? .secondary : day.level == 2 ? .red : .orange)
        }.buttonStyle(.plain)
        Spacer()
        Button(m.dayAcknowledged ? "恢复提醒" : "本轮已知晓") {
          m.acknowledgeDay(!m.dayAcknowledged)
        }.controlSize(.small).help("只影响本轮写入提醒。恢复正常后再次超限或风险升级时重新提醒。")
      }
    }
  }
  @ViewBuilder func alertView(_ a: Alert) -> some View {
    back("返回通知中心", a.title)
    Text(stamp(a.t)).foregroundStyle(.secondary)
    Text(a.body).fixedSize(horizontal: false, vertical: true)
    if let w = a.writer {
      Text("\(w.name) · PID \(w.pid) · 启动于 " + stamp(Double(w.started) / 1e6)).textSelection(
        .enabled)
      paths(w)
    }
    if a.key == "day", m.dayRisk != nil {
      dayControl
      Text("只确认本轮写入。恢复正常后再次超限或等级升高时重新提醒。").font(.caption).foregroundStyle(.secondary)
    }
    if let current = m.liveRisks.first(where: { m.riskID($0) == m.riskID(a) }) {
      Button(m.confirmed(current) ? "恢复提醒" : a.key == "smart" ? "暂时关闭 2 小时" : "本轮已知晓") {
        m.confirm(current, !m.confirmed(current))
      }
    }
    if (m.muted[a.key + "-\(a.level)"] ?? 0) > s.t {
      Text("同级提醒已暂时静音").foregroundStyle(.secondary)
    } else {
      Button("同级提醒静音 2 小时") { m.mute(a) }
    }
    if a.key == "space" { Button("查看磁盘空间") { m.select(0) } }
    if a.key.hasPrefix("quota/"), let id = a.key.split(separator: "/").dropFirst().first {
      Button("查看额度详情") {
        m.select(7)
        if m.quotas.order.contains(String(id)) {
          m.provider = String(id)
        } else {
          m.manageServices()
        }
      }
    } else {
      Button("查看近 24 小时写入排行") {
        m.span = 1
        m.select(1)
      }
    }
  }
  @ViewBuilder var settings: some View {
    if m.setting.isEmpty {
      SettingsIndex(m: m)
    } else {
      BackHeading(parent: "设置", title: m.setting) { m.setting = "" }
      VStack(alignment: .leading, spacing: 12) {
        switch m.setting {
        case "通知管理":
          Toggle(
            "系统与额度通知",
            isOn: Binding(
              get: { m.notices },
              set: {
                m.notices = $0
                UserDefaults.standard.set($0, forKey: "notify")
                if $0 { m.ask() }
              }))
          Text(m.permission).foregroundStyle(.secondary)
          Button("打开通知设置") {
            NSWorkspace.shared.open(
              URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
          }
          PersonalView(m: m, q: m.quotas)
        case "SSD 与磁盘空间":
          LimitForm(m: m, draft: m.limits)
          Text("本机保存最多 30 天历史（上限 256 MiB），不自动结束进程。").font(.caption)
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        case "AI 服务与额度":
          QuotaSettings(m: m, q: m.quotas)
        case "关于方寸":
          Text("方寸 " + AppVersion.label).font(.title2)
          if let build = AppVersion.build {
            Text("构建号 " + build).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
          }
          Text("截图识字与系统监测在本机完成。额度查询使用已启用服务的授权。")
        default: PersonalView(m: m, q: m.quotas)
        }
      }.frame(maxWidth: .infinity, alignment: .leading).tile()
    }
  }
}
struct LimitForm: View {
  @ObservedObject var m: Model
  @State var draft: Limits
  @State var saved = false
  func field(_ title: String, _ value: Binding<Double>) -> some View {
    HStack {
      Text(title)
      Spacer()
      TextField(title, value: value, format: .number).labelsHidden().multilineTextAlignment(
        .trailing
      ).frame(width: 72).onChange(of: value.wrappedValue) { _, _ in saved = false }
    }
  }
  var body: some View {
    field("进程持续 5 分钟 · MB/s", $draft.slow)
    field("进程持续 1 分钟 · MB/s", $draft.fast)
    field("进程近 1 小时 · GB", $draft.hour)
    field("整盘近 24 小时提醒 · GB", $draft.day)
    field("整盘近 24 小时警告 · GB", $draft.critical)
    field("可用空间低于 · GB", $draft.free)
    let valid =
      [draft.slow, draft.fast, draft.hour, draft.day, draft.critical, draft.free].allSatisfy {
        $0 > 0 && $0 < 1e7
      } && draft.fast > draft.slow && draft.critical > draft.day
    if !valid { Text("请填写正数，警告值需大于提醒值。").foregroundStyle(.orange) }
    HStack {
      Button("恢复默认") {
        draft = Limits()
        saved = false
      }
      if saved { Text("已保存").font(.caption).foregroundStyle(accent) }
      Spacer()
      Button("保存阈值") {
        saved = true
        m.limits = draft
        UserDefaults.standard.set(try? JSONEncoder().encode(draft), forKey: "limits")
      }.disabled(!valid).buttonStyle(.borderedProminent)
    }
  }
}
