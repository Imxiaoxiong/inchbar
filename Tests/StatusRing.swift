import SwiftUI

extension App {
  @MainActor func checkRing() async {
    if CommandLine.arguments.contains("--verify-icon-relaunch") {
      precondition(OverviewState(model).style == Glyph.Style.bars.rawValue)
      precondition(model.prefs.ringPool == "antigravity/Claude/GPT 每周")
      print("Non-default style and selected pool restored across launches PASS")
    }
    model.notices = true
    model.backend.store = try! Store(":memory:")
    model.sample = Sample(disk: Health())
    model.select(7)
    model.prefs = Personal()
    let q = model.quotas
    q.order = ["codex", "antigravity"]
    q.used = false
    q.points = [:]
    q.decisions = [:]
    q.errors = [:]
    let weekly = LimitPool(title: "每周", remaining: 17, reset: nil)
    let other = LimitPool(title: "Claude/GPT 每周", remaining: 68, reset: nil)
    let fresh = Reading(date: Date(), source: "fixture", pools: [weekly], credits: nil)
    var old = fresh
    old.date = Date().addingTimeInterval(-901)
    q.current = ["codex":old, "antigravity": Reading(date: Date(), source: "fixture", pools: [other], credits: nil)]
    func state() -> OverviewState { OverviewState(model) }
    func dismiss() {
      precondition(state().close != nil)
      state().close?(model)
    }
    update()
    precondition(state().progress == .unavailable && state().title == "Codex 额度数据过期")
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: Panel.width, height: 648),
                          styleMask: [.titled], backing: .buffered, defer: false)
    window.title = "方寸 · 提醒与进度预览"
    window.center()
    model.panelHeight = 648
    window.contentView = NSHostingView(rootView: Panel(m: model).background(Color(nsColor: .windowBackgroundColor)))
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    func settle() async { try? await Task.sleep(nanoseconds: 350_000_000) }
    func snap(_ name: String) async {
      await settle()
      let view = window.contentView!
      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: rep)
      try! rep.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: "build/ring-" + name + ".png"))
    }
    func click(_ x: CGFloat, _ y: CGFloat) async {
      if !window.isKeyWindow {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        await settle()
      }
      guard window.isKeyWindow else { print("Preview has no focus"); exit(4) }
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: 648 - y),
          modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        NSApp.postEvent(event, atStart: false)
      }
      await settle()
    }
    await snap("before")
    await click(209, 25)
    guard model.provider == "codex" else { print("Missing quota detail"); exit(2) }
    await snap("detail")
    await click(281, 25)
    await snap("closed")
    guard q.staleDecision("codex") != nil, state().quiet else { print("Missing dismissal"); exit(3) }
    await click(313, 202)
    guard state().level == 1 else { print("Missing restore"); exit(5) }
    dismiss()
    q.apply("codex", .success(fresh))
    precondition(state().level == 1 && state().progress == .value(0.17))
    let first = item.button!.image!
    model.prefs.ringPool = "antigravity/Claude/GPT 每周"
    precondition(state().progress == .value(0.68) && first !== item.button!.image)
    precondition(item.button!.toolTip!.contains("68%"))
    model.select(3)
    model.setting = "菜单栏与外观"
    await snap("settings")
    precondition(state().style == Glyph.Style.fangcun.rawValue)
    for i in [0, 1, 2, 4, 3] {
      let style = Glyph.Style.choices[i]
      let prior = item.button!.image!
      await click(54 + CGFloat(i) * 63, 190)
      guard state().style == style.rawValue, Personal.load().icon == style.rawValue,
        state().progress == .value(0.68), item.button!.image !== prior,
        item.button!.image?.size == NSSize(width: 19, height: 19),
        item.button!.toolTip?.contains("68%") == true
      else {
        print("Style mismatch", style.title, model.prefs.icon)
        exit(6)
      }
      print("Icon selection, menu refresh and preferences PASS", style.title)
      if style == .bars && CommandLine.arguments.contains("--save-icon-for-relaunch") {
        precondition(UserDefaults.standard.synchronize())
        exit(0)
      }
    }
    q.used = true
    q.changed?()
    precondition(state().progress == .value(0.32) && item.button!.toolTip!.contains("已用 32%"))
    model.prefs.ringPool = ""
    precondition(state().progress == .off)
    model.prefs.ringPool = "codex/每周"
    q.used = false
    dismiss()
    precondition(state().quiet && state().progress == .value(0.17))
    await snap("quiet")
    q.apply("codex", .failure(QuotaFailure("超时")))
    precondition(state().level == 1 && state().progress == .unavailable)
    dismiss()
    q.apply("codex", .failure(QuotaFailure("重试")))
    precondition(state().quiet && q.decision("codex", weekly) != nil)
    q.apply("codex", .success(fresh))
    precondition(state().quiet && q.staleDecision("codex") == nil)
    q.apply("codex", .failure(QuotaFailure("新一轮")))
    precondition(state().level == 1)
    q.current = [:]
    model.sample.rates.cpu = 97
    dismiss()
    precondition(state().level == 0)
    model.sample.rates.cpu = 90
    model.receiveRisks(day: nil, others: [], measured: true)
    model.sample.rates.cpu = 96
    precondition(state().level == 1)
    let a = Alert(t: 1, key: "wear", level: 1, title: "磨损", body: "")
    let b = Alert(t: 1, key: "smart", level: 2, title: "健康", body: "1")
    model.receiveRisks(day: nil, others: [a,b], measured: true)
    precondition(state().level == 2)
    dismiss()
    precondition(state().title == a.title)
    dismiss()
    precondition(state().title == "CPU 负载超过 95%")
    dismiss()
    precondition(state().level == 0)
    var changed = b
    changed.body = "2"
    model.receiveRisks(day: nil, others: [changed], measured: true)
    precondition(state().level == 2)
    model.receiveRisks(day: nil, others: [], measured: true)
    model.sample.free = 12 * GB
    model.knownLow = false
    dismiss()
    model.sample.free = 4 * GB
    precondition(state().level == 2)
    dismiss()
    precondition(state().level == 0)
    model.knownLow = false
    model.sample.free = 80 * GB
    model.sample.rates.cpu = 20
    model.issue = "历史保存失败，记录可能不完整"
    model.sample.disk = nil
    model.sample.writers[9] = Writer(pid: 9, started: 3, name: "test", group: "test", bytes: 0)
    dismiss()
    precondition(state().title == "磁盘读数不可用")
    dismiss()
    precondition(state().quiet)
    state().destination?(model)
    precondition(model.page == 2)
    await snap("restoration")
    model.sample.disk = Health()
    model.issue = ""
    for key in ["rate42", "hour42", "wear"] {
      let alert = Alert(t: 2, key: key, level: 1, title: key, body: "")
      model.receiveRisks(day: nil, others: [alert], measured: true)
      precondition(state().title == key)
      dismiss()
      precondition(state().level == 0)
    }
    model.prefs = Personal()
    q.restoreStale("codex")
    q.decisions = [:]
    q.saveDecisions()
    print("PASS header navigation, dismissal, restore, ring change, stale and low, concurrent risks, CPU rearm, SMART changes, space escalation")
    exit(0)
  }
}
