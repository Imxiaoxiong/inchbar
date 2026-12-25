import SwiftUI

struct ServiceManagementView: View {
  @ObservedObject var q: Quotas
  @ObservedObject var model: Model
  @State private var scope = 0
  @State private var search = ""
  @State private var feedback = ""
  @State private var shown = 16
  @State private var detail: String?

  private var searching: Bool { !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  private var options: [String] {
    let on = Set(q.order)
    if searching {
      let term = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      return ServiceDirectory.ids.filter { ServiceDirectory.matches($0, term) }.sorted {
        let a = ($0 == term ? 0 : $0.hasPrefix(term) ? 1 : 2)
        let b = ($1 == term ? 0 : $1.hasPrefix(term) ? 1 : 2)
        return a == b ? $0 < $1 : a < b
      }
    }
    if scope == 0 { return q.order }
    if scope == 2 { return q.disabled.sorted() }
    return ServiceDirectory.ids.filter { !on.contains($0) && !q.disabled.contains($0) }
  }
  var body: some View {
    let ids = options
    return VStack(alignment: .leading, spacing: 11) {
      BackHeading(parent: "返回", title: "额度服务", hint: String(q.order.count) + " 项启用") {
        model.select(model.serviceReturn ?? 7)
      }
      HStack(spacing: 7) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField("搜索全部 " + String(ServiceDirectory.ids.count) + " 项服务", text: $search)
          .textFieldStyle(.plain)
          .onChange(of: search) {
            shown = 16
            feedback = ""
            detail = nil
          }
        if !search.isEmpty {
          Button {
            search = ""
          } label: {
            Image(systemName: "xmark.circle.fill")
          }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("清空搜索")
        }
      }.padding(.horizontal, 10).frame(height: 32).background(
        Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
      if searching {
        Text("全部服务中匹配 " + String(ids.count) + " 项").font(.caption).foregroundStyle(.secondary)
      } else {
        Picker("服务范围", selection: $scope) {
          Text("已启用 " + String(q.order.count)).tag(0)
          Text(
            "可添加 " + String(max(0, ServiceDirectory.ids.count - q.order.count - q.disabled.count))
          ).tag(1)
          Text("已停用 " + String(q.disabled.count)).tag(2)
        }.pickerStyle(.segmented).labelsHidden().onChange(of: scope) {
          shown = 16
          detail = nil
          feedback = ""
        }
      }
      if !feedback.isEmpty {
        HStack {
          Image(systemName: "checkmark.circle.fill").foregroundStyle(fcTint)
          Text(feedback).font(.caption)
          Spacer()
          Button {
            feedback = ""
          } label: {
            Image(systemName: "xmark")
          }.buttonStyle(.plain).accessibilityLabel("收起提示")
        }
      }
      if ServiceDirectory.ids.isEmpty {
        Text(Bridge.missingCLI).foregroundStyle(.secondary)
      } else if ids.isEmpty {
        VStack(spacing: 7) {
          Image(systemName: searching ? "magnifyingglass" : "square.stack").font(.title2)
          Text(searching ? "没有匹配的服务" : scope == 0 ? "还没有启用服务" : scope == 1 ? "暂无可添加的服务" : "暂无停用的服务")
          if searching { Text("可换用英文名，或检查内置组件是否支持。").font(.caption) }
          if !searching && scope == 0 { Button("浏览可添加服务") { scope = 1 } }
        }.frame(maxWidth: .infinity).foregroundStyle(.secondary).padding(.vertical, 28)
      } else {
        LazyVStack(spacing: 0) {
        ForEach(Array(ids.prefix(shown)), id: \.self) { id in
            row(id)
            if id != ids.prefix(shown).last { Divider().padding(.leading, 40) }
          }
          if ids.count > shown {
            Button("显示更多") { shown += 20 }.buttonStyle(.link).padding(.vertical, 9)
          }
        }.padding(.horizontal, 10).background(
          Color.primary.opacity(0.038), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
      }
      Text("测试仅查询当前服务，不会自动加入监控；停用保留历史与提醒设置。").font(.caption)
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }

  private func color(_ state: QuotaCondition) -> Color {
    switch state {
    case .available: return fcTint
    case .stale, .unknown: return .secondary
    default: return .orange
    }
  }
  private func row(_ id: String) -> some View {
    let on = q.order.contains(id)
    let paused = q.disabled.contains(id)
    let state = q.status(id)
    let busy = q.working.contains(id)
    let title = Bridge.title(id)
    let label = on ? "停用" : paused ? "恢复" : "添加"
    return VStack(alignment: .leading, spacing: 5) {
      HStack(spacing: 9) {
        Button {
          detail = detail == id ? nil : id
        } label: {
          HStack(spacing: 9) {
            Text(String(title.prefix(1)).uppercased()).font(.system(size: 15, weight: .semibold))
              .foregroundStyle(on ? fcTint : Color.secondary)
              .frame(width: 31, height: 31).background(
                (on ? fcTint : Color.secondary).opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 3) {
              Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(
                .middle)
              HStack(spacing: 5) {
                Circle().fill(busy ? Color.secondary : color(state.condition)).frame(
                  width: 6, height: 6)
                Text(busy ? "查询中" : state.condition.rawValue)
                if !busy, let date = state.time {
                  Text(date.formatted(.dateTime.hour().minute())).monospacedDigit()
                }
              }.font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: detail == id ? "chevron.up" : "chevron.down").font(.caption2)
              .foregroundStyle(.tertiary)
          }.contentShape(Rectangle())
        }.buttonStyle(.plain).help("查看 " + title + " 的授权与连接状态")
        Button("测试") {
          detail = id
          feedback = ""
          q.check(id)
        }.buttonStyle(.link).disabled(busy).accessibilityLabel("测试 " + title)
        Button(label) {
          if on {
            q.disable(id)
            feedback = "已停用 " + title + "，保留历史"
          } else {
            q.enable(id)
            feedback = "已启用 " + title
          }
          detail = on ? nil : id
        }.controlSize(.small).frame(width: 49).disabled(!on && busy).accessibilityLabel(
          label + " " + title)
      }
      if detail == id {
        VStack(alignment: .leading, spacing: 4) {
          Text(id + "  ·  " + (on ? "已启用" : paused ? "已停用" : "尚未添加")).font(.caption)
            .foregroundStyle(.secondary)
          if busy {
            Text("正在核实额度访问权限…")
          } else {
            Text(state.detail.isEmpty ? "点“测试”检查能否读取额度。使用已有授权，无需在方寸输入密钥。" : state.detail)
            if on, let next = q.next[id] {
              Text("下次刷新 " + next.formatted(.dateTime.hour().minute())).foregroundStyle(.secondary)
            }
          }
        }.font(.caption).fixedSize(horizontal: false, vertical: true).padding(.leading, 40)
      }
    }.padding(.vertical, 10)
  }
}
