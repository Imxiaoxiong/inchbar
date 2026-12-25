import SwiftUI

extension App {
  @MainActor func checkSettingsRows() async {
    model.notices = false
    model.backend.store = try! Store(":memory:")
    model.select(3)
    model.panelHeight = 648
    model.login = true
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: Panel.width, height: 648),
                          styleMask: [.titled], backing: .buffered, defer: false)
    window.title = "方寸 · 设置交互预览"
    window.center()
    window.contentView = NSHostingView(rootView: Panel(m: model).background(Color(nsColor: .windowBackgroundColor)))
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    func settle() async { try? await Task.sleep(nanoseconds: 240_000_000) }
    func click(_ x: CGFloat, _ y: CGFloat) async {
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = NSEvent.mouseEvent(
          with: type, location: NSPoint(x: x, y: 648 - y), modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
          context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        NSApp.postEvent(event, atStart: false)
      }
      await settle()
    }
    await settle()
    let view = window.contentView!
    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: "build/settings-rows.png"))
    let names = SettingsIndex.sections.flatMap { $0.1.map { $0.0 } }
    guard names.count == Set(names).count,
      Set(names).isDisjoint(with: ["启动与运行", "截图与标注", "显示器与亮度", "快捷工具"])
    else { exit(2) }
    for (entry, back) in [(80, 93), (180, 200), (Int(Panel.width) - 30, 20)] {
      await click(CGFloat(entry), 162)
      print("entry", entry, model.setting)
      guard model.setting == "菜单栏与外观" else { exit(3) }
      await click(CGFloat(back), 105)
      print("back", back, model.setting)
      guard model.setting.isEmpty else { exit(4) }
    }
    model.select(9)
    await settle()
    view.cacheDisplay(in: view.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: "build/settings-tools.png"))
    model.select(7)
    await settle()
    await click(108, 105)
    guard model.page == 5 else { exit(6) }
    print("Quota title return PASS")
    model.manageServices()
    await settle()
    await click(98, 105)
    guard model.page == 5, model.serviceReturn == nil else { exit(7) }
    print("Service title return PASS")
    var expanded = false
    let group = DisclosureGroup("使用说明", isExpanded: Binding(
      get: { expanded }, set: { expanded = $0 })) { Text("内容") }
      .disclosureGroupStyle(PanelDisclosureStyle())
      .frame(width: Panel.width, height: 648, alignment: .topLeading)
    window.contentView = NSHostingView(rootView: group)
    await settle()
    for (x, expected) in [(36, true), (250, false), (6, true)] {
      await click(CGFloat(x), 13)
      print("expand", x, expanded)
      guard expanded == expected else { exit(5) }
    }
    print("Settings row, title return and disclosure PASS")
    NSApp.terminate(nil)
  }
}
