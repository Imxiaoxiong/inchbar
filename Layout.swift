import ServiceManagement
import SwiftUI

struct AICenter: View {
  @ObservedObject var m: Model
  @ObservedObject var q: Quotas
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Label("AI 中心", systemImage: "sparkles").font(.headline)
        Spacer()
        Button("管理服务") { m.manageServices() }.buttonStyle(.link)
      }
      CompactHome(m: m, q: q).quota
    }
  }
}
struct SettingsIndex: View {
  @ObservedObject var m: Model
  static let sections: [(String, [(String, String, String)])] = [
    ("通用", [
      ("菜单栏与外观", "menubar.rectangle", "图标、进度和颜色"),
      ("概览布局", "rectangle.grid.2x2", "拖动和尺寸"), ("快捷键", "keyboard", "组合键"),
    ]),
    ("服务与监控", [
      ("AI 服务与额度", "sparkles", "服务和置顶"),
      ("通知管理", "bell", "通知类别"), ("SSD 与磁盘空间", "internaldrive", "阈值"),
    ]),
    ("关于", [("关于方寸", "info.circle", AppVersion.label)]),
  ]
  private var loginRow: some View {
    VStack(alignment: .leading, spacing: 4) {
      Toggle(isOn: Binding(get: { m.login }, set: { m.setLogin($0) })) {
        HStack(spacing: 10) {
          Image(systemName: "power").foregroundStyle(fcTint).frame(width: 22)
          Text("登录时启动").font(.body.weight(.medium))
          Spacer()
        }
      }.toggleStyle(.switch).controlSize(.small).frame(minHeight: 35)
      if !m.loginError.isEmpty {
        Text(m.loginError).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        Button("打开登录项") { SMAppService.openSystemSettingsLoginItems() }
          .buttonStyle(.link).padding(.bottom, 6)
      }
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      ForEach(Self.sections, id: \.0) { title, items in
        if title != "关于" {
          Text(title).font(.caption.bold()).foregroundStyle(.secondary).padding(.leading, 6)
        }
        VStack(spacing: 0) {
          if title == "通用" { loginRow.padding(.horizontal, 10) }
          ForEach(items, id: \.0) { name, icon, hint in
            if title == "通用" || name != items.first?.0 { Divider().padding(.leading, 42) }
            Button {
              m.setting = name
            } label: {
              HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(fcTint).frame(width: 22)
                Text(name).font(.body.weight(.medium))
                Spacer()
                Text(hint).foregroundStyle(.secondary).font(.caption)
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
              }.frame(minHeight: 35).padding(.horizontal, 10).contentShape(Rectangle())
            }.buttonStyle(.plain)
          }
        }.padding(.vertical, 3).background(
          .background.opacity(0.85), in: RoundedRectangle(cornerRadius: 11))
      }
    }
  }
}

struct LayoutEditor: View {
  @State private var drag: (id: String, dy: CGFloat)? = nil
  private let stride: CGFloat = 58
  private func target(_ from: Int, _ dy: CGFloat) -> Int {
    min(m.prefs.visible.count - 1, max(0, from + Int((dy / stride).rounded())))
  }
  private func shift(_ id: String) -> CGFloat {
    guard let drag, let start = m.prefs.visible.firstIndex(of: drag.id),
      let i = m.prefs.visible.firstIndex(of: id)
    else { return 0 }
    if id == drag.id { return drag.dy }
    let end = target(start, drag.dy)
    if start < i && i <= end { return -stride }
    if end <= i && i < start { return stride }
    return 0
  }
  @ObservedObject var m: Model
  func name(_ id: String) -> String { id == "服务额度" ? "额度" : id }
  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      Text("拖动左侧手柄调整顺序，点减号隐藏。").font(.callout).foregroundStyle(.secondary)
      ForEach(m.prefs.visible, id: \.self) { id in
        HStack {
          CardGrip(id: id) { dy, ended in
            if ended {
              drag = nil
              guard let from = m.prefs.visible.firstIndex(of: id) else { return }
              let destination = target(from, dy)
              if destination != from { m.prefs.moveCard(id, m.prefs.visible[destination]) }
            } else {
              drag = (id, dy)
            }
          }.frame(width: 27, height: 29).help("拖动排序")
          Text(name(id)).font(.headline)
          Spacer()
          if ["服务额度", "本机资源"].contains(id) {
            Button(m.prefs.dense?.contains(id) == true ? "紧凑" : "标准") { m.prefs.resize(id) }
              .controlSize(.small).help("切换卡片尺寸")
          }
          Button {
            m.prefs.hidden.insert(id)
          } label: {
            Image(systemName: "minus.circle").foregroundStyle(.orange)
          }.disabled(m.prefs.visible.count == 1).buttonStyle(.plain).help("隐藏" + name(id))
        }.tile().shadow(color: Color.black.opacity(drag?.id == id ? 0.14 : 0), radius: 5, y: 2)
          .zIndex(drag?.id == id ? 1 : 0).offset(y: shift(id))
      }
      if !m.prefs.hidden.isEmpty {
        Text("添加模块").font(.caption.bold()).foregroundStyle(.secondary)
        ForEach(m.prefs.sections.filter { m.prefs.hidden.contains($0) }, id: \.self) { id in
          Button {
            m.prefs.hidden.remove(id)
          } label: {
            Label(name(id), systemImage: "plus.circle")
          }.buttonStyle(.link)
        }
      }
      Button("恢复默认布局") { m.prefs.resetCards() }.buttonStyle(.link)
    }
  }
}

struct CardGrip: NSViewRepresentable {
  let id: String
  let update: (CGFloat, Bool) -> Void
  func makeNSView(context: Context) -> GripView { GripView() }
  func updateNSView(_ view: GripView, context: Context) {
    view.card = id
    view.onMove = update
    view.setAccessibilityLabel("拖动排序 " + id)
  }
}
final class GripView: NSView {
  var card = ""
  var onMove: ((CGFloat, Bool) -> Void)?
  var startY: CGFloat?
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func draw(_ dirtyRect: NSRect) {
    NSColor.systemTeal.setFill()
    for offset in [-4, 0, 4] {
      NSBezierPath(
        roundedRect: CGRect(
          x: bounds.midX - 7, y: bounds.midY + CGFloat(offset), width: 14, height: 1.6),
        xRadius: 0.8, yRadius: 0.8
      ).fill()
    }
  }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
  override func mouseDown(with e: NSEvent) { startY = e.locationInWindow.y }
  override func mouseDragged(with e: NSEvent) {
    if let y = startY { onMove?(y - e.locationInWindow.y, false) }
  }
  override func mouseUp(with e: NSEvent) {
    if let y = startY {
      startY = nil
      onMove?(y - e.locationInWindow.y, true)
    }
  }
}
