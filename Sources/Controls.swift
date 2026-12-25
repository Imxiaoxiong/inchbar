import SwiftUI

struct Switches: View {
  @ObservedObject var tools: QuickTools
  let compact: Bool
  func key(_ symbol: String, _ name: String, _ active: Bool, _ action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) {
      VStack(spacing: 6) {
        Image(systemName: symbol).font(.system(size: 18, weight: .medium)).frame(height: 21)
        Text(name).font(.system(size: 12, weight: .medium)).lineLimit(1)
      }.foregroundStyle(active ? Color.white : Color.primary)
        .frame(maxWidth: .infinity).padding(.vertical, compact ? 7 : 10)
        .background(
          active ? Color(red: 0.01, green: 0.46, blue: 0.44) : Color.primary.opacity(0.055),
          in: RoundedRectangle(cornerRadius: 11)
        )
        .contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack(spacing: 8) {
        key(tools.awake ? "sun.max.fill" : "sun.max", "保持亮屏", tools.awake) {
          if tools.awake { tools.stopAwake() } else { tools.keep(0) }
        }
        key(
          tools.hidden ? "eye.slash.fill" : "eye.slash", tools.hidden ? "显示桌面" : "隐藏桌面",
          tools.hidden
        ) { tools.setDesktop(!tools.hidden) }
        if compact { key("viewfinder", "截图", false) { ShotSession.shared.begin(.area) } }
      }
      if !compact {
        HStack {
          Text(
            tools.awake
              ? (tools.until.map { "保持亮屏至 " + $0.formatted(.dateTime.hour().minute()) }
                ?? "持续亮屏，直到手动关闭") : "定时保持亮屏"
          ).font(.callout)
          Spacer()
          Menu("选择时长") {
            Button("15 分钟") { tools.keep(15) }
            Button("30 分钟") { tools.keep(30) }
            Button("1 小时") { tools.keep(60) }
            Button("2 小时") { tools.keep(120) }
            Button("直到手动关闭") { tools.keep(0) }
          }.fixedSize().controlSize(.small)
        }
      }
      if !compact {
        Toggle("启动时恢复保持亮屏", isOn: $tools.restoreAwake)
          .toggleStyle(.switch).controlSize(.small)
          .help("定时亮屏沿用原截止时间，手动关闭后不再恢复")
      }
      if !compact && tools.otherAwake {
        Label("其他应用正在保持亮屏", systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
      }
      if !tools.message.isEmpty { Text(tools.message).foregroundStyle(.orange) }
    }.onAppear { tools.inspect() }
  }
}
struct ToolsPanel: View {
  @ObservedObject var m: Model
  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      Text("快捷操作").font(.headline)
      Switches(tools: m.tools, compact: false)
      Divider()
      ScreenshotPanel(m: m)
      Divider()
      BrightnessView(b: m.brightness)
      Divider()
      DisclosureGroup("使用说明") {
        info("moon", "保持亮屏", "阻止闲置时自动息屏和休眠。合盖、主动睡眠与低电量保护仍然有效。")
        info("eye.slash", "隐藏桌面", "使用系统开关隐藏桌面图标，保留壁纸。再次点击或退出方寸即可恢复。")
      }
    }
  }
  func info(_ symbol: String, _ name: String, _ hint: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Label(name, systemImage: symbol).font(.callout.bold())
      Text(hint).font(.callout).foregroundStyle(.secondary).fixedSize(
        horizontal: false, vertical: true)
    }
  }
}
struct NavigationBar: View {
  @ObservedObject var m: Model
  var top: Int { [0, 1].contains(m.page) ? 6 : (m.page == 7 ? 5 : m.page) }
  var body: some View {
    VStack(spacing: 10) {
      HStack(spacing: 5) {
        tab("概览", "square.grid.2x2", 4)
        tab("AI 中心", "sparkles", 5)
        tab("系统", "desktopcomputer", 6)
        tab("工具", "switch.2", 9)
      }.padding(3).background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 11))
      if top == 6 {
        Picker("系统", selection: Binding(get: { m.page }, set: { m.select($0) })) {
          Text("资源").tag(6)
          Text("SSD").tag(0)
          Text("历史").tag(1)
        }.labelsHidden().pickerStyle(.segmented)
      }
    }
  }
  func tab(_ title: String, _ icon: String, _ target: Int) -> some View {
    Button {
      m.select(target)
    } label: {
      HStack(spacing: 5) {
        Image(systemName: icon)
        Text(title).lineLimit(1).minimumScaleFactor(0.86)
      }
      .font(.system(size: 13, weight: .medium)).frame(maxWidth: .infinity, minHeight: 30)
      .foregroundStyle(top == target ? Color.white : Color.primary)
      .background(
        top == target ? Color(red: 0.015, green: 0.47, blue: 0.45) : Color.clear,
        in: RoundedRectangle(cornerRadius: 8)
      )
      .contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
}

struct BackHeading: View {
  let parent: String
  let title: String
  var hint: String = ""
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 8) {
        Image(systemName: "chevron.left").foregroundStyle(fcTint)
        Text(parent).foregroundStyle(fcTint).fixedSize()
        Text(title).font(.headline).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        if !hint.isEmpty { Text(hint).font(.caption).foregroundStyle(.secondary) }
      }.frame(minHeight: 28).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityLabel("返回" + (parent.hasPrefix("返回") ? String(parent.dropFirst(2)) : parent) + "，" + title)
  }
}

struct PanelDisclosureStyle: DisclosureGroupStyle {
  func makeBody(configuration: Configuration) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Button {
        configuration.isExpanded.toggle()
      } label: {
        HStack(spacing: 6) {
          Image(systemName: configuration.isExpanded ? "chevron.down" : "chevron.right")
            .font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(width: 12)
          configuration.label
          Spacer(minLength: 0)
        }.frame(maxWidth: .infinity, minHeight: 26, alignment: .leading).contentShape(Rectangle())
      }.buttonStyle(.plain)
        .accessibilityValue(configuration.isExpanded ? "已展开" : "已收起")
      if configuration.isExpanded {
        configuration.content.padding(.leading, 18)
      }
    }
  }
}
