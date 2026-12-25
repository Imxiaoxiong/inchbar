import SwiftUI

private let jade = Color(red: 0.03, green: 0.57, blue: 0.54)
struct QuotaPanel: View {
  @ObservedObject var q: Quotas
  @ObservedObject var m: Model
  func tint(_ v: Double) -> Color {
    v <= q.threshold ? .red : v <= max(20, q.threshold) ? .orange : jade
  }
  func value(_ row: LimitPool) -> Double { q.used ? 100 - row.remaining : row.remaining }
  func stale(_ id: String) -> Bool {
    q.stale(id)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if m.serviceReturn != nil {
        ServiceManagementView(q: q, model: m)
      } else if let id = m.provider, q.order.contains(id) {
        detail(id)
      } else {
        overview
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
  @State private var showOffline = false
  func countdown(_ reset: Date?) -> String {
    guard let reset else { return "未提供" }
    let t = reset.timeIntervalSinceNow
    if t <= 0 { return "待更新" }
    let minutes = Int(ceil(t / 60))
    if minutes < 60 { return "\(minutes)分" }
    if minutes < 1440 { return "\(minutes/60)时\(minutes%60)分" }
    return "\(minutes/1440)天\(minutes%1440/60)时"
  }
  func bar(_ row: LimitPool, _ old: Bool) -> some View {
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        Capsule().fill(Color.secondary.opacity(0.15))
        Capsule().fill(old ? Color.gray : tint(row.remaining))
          .frame(width: max(0, geo.size.width * min(1, max(0, value(row) / 100))))
      }
    }.frame(height: 5)
  }
  func service(_ id: String, _ reading: Reading) -> some View {
    Button {
      m.provider = id
    } label: {
      VStack(alignment: .leading, spacing: 7) {
        HStack(spacing: 6) {
          Text(Bridge.title(id)).font(.system(size: 13, weight: .semibold))
          if let account = reading.account, reading.pools.isEmpty {
            Text(account)
              .font(.system(size: 10, weight: .medium))
              .foregroundStyle(.secondary)
              .padding(.horizontal, 5).padding(.vertical, 1.5)
              .background(Color.primary.opacity(0.06), in: Capsule())
          }
          if stale(id) {
            Text("旧值")
              .font(.system(size: 10, weight: .medium))
              .foregroundStyle(.orange)
              .padding(.horizontal, 5).padding(.vertical, 1.5)
              .background(Color.orange.opacity(0.12), in: Capsule())
              .help(q.errors[id] ?? "读数超过 15 分钟未更新")
          }
          Spacer()
          if q.working.contains(id) { ProgressView().controlSize(.mini) }
          Text(reading.date.formatted(.dateTime.hour().minute()))
            .font(.caption2.monospacedDigit()).foregroundStyle(.tertiary)
          Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(.tertiary)
        }
        ForEach(reading.pools.indices, id: \.self) { i in
          let row = reading.pools[i]
          VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
              if m.prefs.pins.contains(id + "/" + row.title) {
                Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(jade)
              }
              Text(row.title).font(.caption).foregroundStyle(.primary.opacity(0.85))
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(width: 98, alignment: .leading).help(row.title)
              bar(row, stale(id))
              Text(percent(value(row))).font(.system(size: 12, weight: .semibold, design: .rounded))
                .lineLimit(1).monospacedDigit().frame(width: 56, alignment: .trailing).foregroundStyle(
                  stale(id) ? Color.secondary : tint(row.remaining))
              Text(countdown(row.reset)).font(.caption2).monospacedDigit().frame(
                width: 56, alignment: .trailing
              ).foregroundStyle(.secondary).help(
                row.reset.map { stamp($0.timeIntervalSince1970) + " 重置" } ?? "服务未提供重置时间")
            }
            if !stale(id), q.band(row) > 0 {
              controls(id, row)
            }
          }
        }
        if reading.pools.isEmpty {
          if let c = reading.credits {
            Text("余额 " + String(format: "%.2f", c)).font(.caption).foregroundStyle(.secondary)
          }
          if let details = reading.details, !details.isEmpty {
            ForEach(details.indices, id: \.self) { i in
              let item = details[i]
              HStack(spacing: 8) {
                Text(item.label).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(item.value)
                  .font(.system(size: 12, weight: .semibold, design: .rounded))
                  .monospacedDigit()
                  .foregroundStyle(item.value == "暂无" ? Color.secondary : .primary)
              }.help(item.note ?? "")
            }
          }
        }
      }.contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
  func staleControls(_ id: String) -> some View {
    HStack(spacing: 8) {
      if let d = q.staleDecision(id) {
        Text(d.until.map { $0.formatted(.dateTime.hour().minute()) + " 再提醒" } ?? "已忽略")
          .foregroundStyle(.tertiary)
        Spacer()
        Button("恢复") { q.restoreStale(id) }.buttonStyle(.link)
      } else {
        Text(q.errors[id] == nil ? "超过 15 分钟未更新" : "刷新失败")
          .foregroundStyle(.orange).help(q.errors[id] ?? "")
        Spacer()
        if m.provider != id {
          Button("重试") { q.refresh(id) }.buttonStyle(.link).disabled(q.working.contains(id))
        }
        Button("知晓") { q.acknowledgeStale(id) }.buttonStyle(.link)
        Button("2h") { q.acknowledgeStale(id, seconds: 7200) }.buttonStyle(.link).help("2 小时后再提示")
      }
    }.font(.caption2).padding(.top, 2)
  }
  @ViewBuilder func controls(_ id: String, _ row: LimitPool) -> some View {
    HStack(spacing: 8) {
      Spacer()
      if let d = q.decision(id, row) {
        Text(d.until.map { $0.formatted(.dateTime.hour().minute()) + " 再提醒" } ?? "已忽略")
          .foregroundStyle(.tertiary)
        Button("撤销") {
          q.decisions[q.key(id, row)] = nil
          q.saveDecisions()
        }.buttonStyle(.link)
      } else {
        Button("知晓") { q.decide(id, row) }.buttonStyle(.link)
        Button("2h") { q.decide(id, row, seconds: 7200) }.buttonStyle(.link)
          .help("2 小时后提醒，风险升级时提前提醒")
      }
    }.font(.caption2)
  }
  @ViewBuilder var overview: some View {
    if m.page == 4 {
      CompactHome(m: m, q: q)
    } else {
      quotaSection
    }
  }
  @ViewBuilder var quotaSection: some View {
    HStack(spacing: 8) {
      if m.page == 4 {
        Button {
          m.select(7)
        } label: {
          HStack(spacing: 4) {
            Text("额度").font(.headline)
            Image(systemName: "chevron.right").font(.caption)
          }
        }.buttonStyle(.plain)
      } else if m.page != 7 {
        Text("额度").font(.headline)
      }
      Button {
        q.used.toggle()
        q.save()
      } label: {
        HStack(spacing: 4) {
          Text(q.used ? "已用" : "剩余").font(.caption.weight(.medium))
          Image(systemName: "arrow.left.arrow.right").font(.system(size: 10))
        }
        .foregroundStyle(jade)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(jade.opacity(0.10), in: Capsule())
      }.buttonStyle(.plain).help("切换已用 / 剩余比例")
      Spacer()
      Button {
        m.manageServices()
      } label: {
        Label("管理", systemImage: "slider.horizontal.3").font(.caption.weight(.medium))
          .padding(.horizontal, 8).padding(.vertical, 4)
          .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
      }.buttonStyle(.plain).foregroundStyle(.primary.opacity(0.85)).help("管理已启用额度服务")
      Button {
        for id in q.order { q.refresh(id) }
      } label: {
        HStack(spacing: 4) {
          if q.working.isEmpty {
            Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .medium))
          } else {
            ProgressView().controlSize(.mini)
          }
          Text("刷新").font(.caption.weight(.medium))
        }
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(Color.accentColor.opacity(q.working.isEmpty ? 0.14 : 0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
      }.buttonStyle(.plain).foregroundStyle(q.working.isEmpty ? Color.accentColor : Color.secondary)
        .help("刷新全部额度 · 每 5 分钟自动更新").disabled(q.order.isEmpty || !q.working.isEmpty)
    }
    if ServiceDirectory.ids.isEmpty { Text(Bridge.missingCLI).foregroundStyle(.secondary) }
    else if q.order.isEmpty { Button("选择要监控的服务") { m.manageServices() } }
    let all = q.order.filter { q.current[$0] != nil }
    let top = all.filter { id in
      q.current[id]?.pools.contains { m.prefs.pins.contains(id + "/" + $0.title) } == true
    }
    let available = top + all.filter { !top.contains($0) }
    let unavailable = q.order.filter { q.current[$0] == nil }
    VStack(spacing: 8) {
      ForEach(available, id: \.self) { id in
        if let reading = q.current[id] {
          VStack(alignment: .leading, spacing: 4) {
            let sorted = Reading(
              date: reading.date, source: reading.source, pools: m.prefs.ordered(id, reading.pools),
              credits: reading.credits, account: reading.account, details: reading.details)
            service(id, sorted)
            if stale(id) {
              Divider().opacity(0.45)
              staleControls(id)
            }
          }
          .padding(10)
          .background(
            Color.primary.opacity(0.038),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
      }
    }
    if m.page == 7 && !unavailable.isEmpty {
      DisclosureGroup(isExpanded: $showOffline) {
        ForEach(unavailable, id: \.self) { id in
          Button {
            m.provider = id
          } label: {
            HStack {
              Text(Bridge.title(id))
              Spacer()
              Text(
                q.working.contains(id)
                  ? "正在连接" : q.status(id).condition.rawValue
              ).font(.caption).foregroundStyle(.secondary)
              Image(systemName: "chevron.right").font(.caption2)
            }.padding(.vertical, 4).contentShape(Rectangle())
          }.buttonStyle(.plain)
        }
      } label: {
        Text("暂未取到额度 · " + unavailable.map { Bridge.title($0) }.joined(separator: "、")).font(
          .caption
        ).foregroundStyle(.secondary).lineLimit(2)
      }
    }
    if m.page == 4 && !unavailable.isEmpty {
      Button("另有 " + String(unavailable.count) + " 项待连接，查看服务额度 ›") { m.select(7) }.buttonStyle(
        .link
      ).font(.caption)
    }
  }
  @ViewBuilder func detail(_ id: String) -> some View {
    HStack {
      BackHeading(parent: "全部服务", title: Bridge.title(id)) { m.provider = nil }
      Button {
        q.refresh(id)
      } label: {
        HStack(spacing: 4) {
          if q.working.contains(id) {
            ProgressView().controlSize(.mini)
          } else {
            Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .medium))
          }
          Text("刷新").font(.caption.weight(.medium))
        }
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(
          Color.accentColor.opacity(q.working.contains(id) ? 0.08 : 0.14),
          in: RoundedRectangle(cornerRadius: 6, style: .continuous))
      }.buttonStyle(.plain)
        .foregroundStyle(q.working.contains(id) ? Color.secondary : Color.accentColor)
        .disabled(q.working.contains(id))
    }
    Menu("切换服务") {
      ForEach(q.order, id: \.self) { other in Button(Bridge.title(other)) { m.provider = other } }
    }.fixedSize()
    if let error = q.errors[id] {
      Text(error).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
      DisclosureGroup("查看报错详情") {
        Text(q.diagnostics[id] ?? "上次查询没有留下诊断记录。")
          .font(.caption).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
      }.id(id)
    }
    if id == "gemini" && q.order.contains("antigravity") {
      Button("查看 Antigravity 的 Gemini 额度") { m.provider = "antigravity" }
    }
    if id == "workbuddy" {
      Link("前往 WorkBuddy 官网", destination: URL(string: "https://www.workbuddy.cn")!)
    }
    if let reading = q.current[id] {
      let accountSuffix = reading.account.map { " · " + $0 } ?? ""
      Text(
        (stale(id) ? "上次成功 · " : "更新于 ") + stamp(reading.date.timeIntervalSince1970) + " · "
          + reading.source.uppercased() + accountSuffix
      ).font(.caption).foregroundStyle(.secondary)
      if stale(id) { staleControls(id) }
      ForEach(reading.pools.indices, id: \.self) { i in
        let row = reading.pools[i]
        VStack(alignment: .leading, spacing: 6) {
          HStack {
            Text(row.title).font(.headline)
            Spacer()
            Text((q.used ? "已用 " : "剩余 ") + percent(value(row))).lineLimit(1).monospacedDigit()
          }
          bar(row, stale(id))
          if !stale(id), q.band(row) > 0 { controls(id, row) }
          Text(
            row.reset.map { stamp($0.timeIntervalSince1970) + " 重置 · " + countdown($0) }
              ?? "未提供重置时间"
          ).font(
            .caption
          ).foregroundStyle(.secondary)
          if let old = q.points[id]?.dropLast().last?.pools.first(where: { $0.title == row.title })
          {
            Text("上次记录剩余 " + percent(old.remaining)).font(.caption).foregroundStyle(.secondary)
          }
        }.padding(10).background(
          Color.primary.opacity(0.038), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
      }
      if let details = reading.details, !details.isEmpty {
        VStack(alignment: .leading, spacing: 8) {
          ForEach(details.indices, id: \.self) { i in
            let item = details[i]
            VStack(alignment: .leading, spacing: 2) {
              HStack {
                Text(item.label).font(.subheadline.weight(.medium))
                Spacer()
                Text(item.value).font(.subheadline.weight(.semibold)).monospacedDigit()
                  .foregroundStyle(item.value == "暂无" ? Color.secondary : .primary)
              }
              if let note = item.note {
                Text(note).font(.caption).foregroundStyle(.secondary)
                  .fixedSize(horizontal: false, vertical: true)
              }
            }
            if i < details.count - 1 { Divider().opacity(0.45) }
          }
        }.padding(10).background(
          Color.primary.opacity(0.038), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
      }
      if let c = reading.credits { Text("可用积分 " + String(format: "%.2f", c)) }
      if let points = q.points[id]?.filter({ !$0.pools.isEmpty }), points.count > 1 {
        Divider()
        Text("近期额度变化 · 剩余").font(.headline)
        ForEach(Array(points.suffix(8).reversed()), id: \.date) { v in
          Text(
            stamp(v.date.timeIntervalSince1970) + "   "
              + v.pools.map { $0.title + " " + percent($0.remaining) }.joined(separator: " · ")
          ).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    if let t = q.next[id] {
      Text("下次查询 " + t.formatted(.dateTime.hour().minute())).font(.caption).foregroundStyle(
        .secondary)
    }
  }
}
struct QuotaSettings: View {
  @ObservedObject var m: Model
  @ObservedObject var q: Quotas
  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack {
        Text("额度与服务").font(.headline)
        Spacer()
        Button("管理服务") { m.manageServices() }.buttonStyle(.link)
      }
      Toggle(
        "显示已用比例",
        isOn: Binding(
          get: { q.used },
          set: {
            q.used = $0
            q.save()
          }))
      Stepper(
        "剩余不超过 " + percent(q.threshold) + " 时提醒",
        value: Binding(
          get: { q.threshold },
          set: {
            q.threshold = $0
            q.save()
          }), in: 0...50, step: 5)
      Toggle(
        "低额度时自动置顶",
        isOn: Binding(
          get: { m.prefs.pinLowQuota == true },
          set: { m.prefs.pinLowQuota = $0 }))
      Text("上下箭头调整显示顺序；点击图钉可将对应额度池固定在首页和 AI 中心最前。").font(.caption)
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      VStack(spacing: 6) {
        ForEach(q.order, id: \.self) { id in
          VStack(alignment: .leading, spacing: 4) {
            HStack {
              Text(Bridge.title(id)).font(.callout.weight(.medium))
              Spacer()
              Button {
                move(id, -1)
              } label: {
                Image(systemName: "arrow.up")
              }.disabled(id == q.order.first).help("上移")
              Button {
                move(id, 1)
              } label: {
                Image(systemName: "arrow.down")
              }.disabled(id == q.order.last).help("下移")
            }
            if let pools = q.current[id]?.pools.filter({ !$0.title.lowercased().hasPrefix("offline") }),
              !pools.isEmpty
            {
              ForEach(pools, id: \.title) { pool in
                let key = id + "/" + pool.title
                let pinned = m.prefs.pins.contains(key)
                HStack {
                  Text(pool.title).font(.caption).foregroundStyle(.secondary)
                  Spacer()
                  Button {
                    if pinned {
                      m.prefs.pins.remove(key)
                    } else {
                      m.prefs.pins.insert(key)
                    }
                  } label: {
                    HStack(spacing: 3) {
                      Image(systemName: pinned ? "pin.fill" : "pin").font(.system(size: 10))
                      Text(pinned ? "已置顶" : "置顶").font(.caption2)
                    }
                    .foregroundStyle(pinned ? jade : .secondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(
                      pinned ? jade.opacity(0.12) : Color.primary.opacity(0.05),
                      in: Capsule())
                  }.buttonStyle(.plain)
                    .help(pinned ? "取消置顶" : "固定到首页和 AI 中心最前")
                }.padding(.leading, 10)
              }
            }
          }
          if id != q.order.last { Divider().opacity(0.4) }
        }
      }
      Button("合并已启用服务和顺序") {
        q.load()
        q.due()
      }
      if !q.info.isEmpty {
        Text(q.info).font(.caption).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      Text("仅本地查询额度，不调用模型或保存密钥。").font(.caption)
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }
  func move(_ id: String, _ offset: Int) {
    if let i = q.order.firstIndex(of: id), q.order.indices.contains(i + offset) {
      q.order.swapAt(i, i + offset)
      q.save()
    }
  }
}
