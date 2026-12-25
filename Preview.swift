import SwiftUI

extension App {
  func preview() {
    if CommandLine.arguments.contains("--ring-test") {
      Task { @MainActor in await self.checkRing() }
      return
    }
    if CommandLine.arguments.contains("--sort-test") {
      Task { @MainActor in await self.checkSort() }
      return
    }
    if CommandLine.arguments.contains("--cpu-test") {
      checkCPU()
      exit(0)
    }
    if CommandLine.arguments.contains("--status-test") {
      Task { @MainActor in await self.checkStatus() }
      return
    }
    if CommandLine.arguments.contains("--settings-test") {
      Task { @MainActor in await self.checkSettingsRows() }
      return
    }
    if CommandLine.arguments.contains("--layout-test") {
      model.notices = false
      model.backend.store = try! Store(":memory:")
      model.sample = Sample.read()
      model.sample.measure(nil)
      model.prefs = Personal()
      model.select(4)
      model.editingLayout = true
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
        self.show()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
          guard let view = self.pop.contentViewController?.view, let w = view.window else {
            NSApp.terminate(nil)
            return
          }
          let rect = w.convertToScreen(view.convert(view.bounds, to: nil))
          print(
            "Layout", Int(rect.minX), Int((NSScreen.screens.first?.frame.height ?? 0) - rect.maxY),
            Int(rect.width), Int(rect.height))
          Task { @MainActor in
            @MainActor func find(_ item: NSView) -> GripView? {
              if let grip = item as? GripView, grip.card == Personal.sections.first { return grip }
              for child in item.subviews { if let grip = find(child) { return grip } }
              return nil
            }
            guard let grip = find(view) else {
              print("Missing grip")
              return
            }
            let start = grip.convert(CGPoint(x: grip.bounds.midX, y: grip.bounds.midY), to: nil)
            print("Grip", start, grip.bounds)
            @MainActor func event(_ type: NSEvent.EventType, _ dy: CGFloat) {
              let pos = CGPoint(x: start.x, y: start.y - dy)
              let e = NSEvent.mouseEvent(
                with: type, location: pos, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
              w.sendEvent(e)
            }
            event(.leftMouseDown, 0)
            for n in 1...15 {
              try? await Task.sleep(nanoseconds: 40_000_000)
              event(.leftMouseDragged, CGFloat(n * 4))
            }
            event(.leftMouseUp, 60)
          }
          fflush(stdout)
        }
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
        print("Dragged", self.model.prefs.sections)
        let id = Personal.sections.first!
        print(
          self.model.prefs.sections.firstIndex(of: id) == 1
            ? "Actual layout drag PASS" : "Drag did not change")
        self.model.prefs.resetCards()
        NSApp.terminate(nil)
      }
      return
    }
    if CommandLine.arguments.contains("--check212") {
      model.notices = false
      model.backend.store = try! Store(":memory:")
      model.sample = Sample.read()
      model.sample.measure(nil)
      model.prefs = Personal()
      Task { @MainActor in
        try? await Task.sleep(nanoseconds: 800_000_000)
        self.show()
        let normalHeight = self.model.panelHeight
        let originalAlert = self.model.active
        let heights: [String: CGFloat] = ["shortHome": 495, "midHome": 580, "standardHome": 600]
        for (index, page) in [
          (4, "home"), (4, "alertHome"), (4, "standardHome"), (4, "midHome"), (4, "shortHome"),
          (7, "quota"), (2, "alerts"), (9, "tools"), (0, "ssd"), (1, "history"), (3, "settings"), (4, "layout"), (5, "center"), (6, "resources"),
          (3, "notifications"),
        ] {
          self.model.panelHeight = heights[page] ?? normalHeight
          self.pop.contentSize = NSSize(width: Panel.width, height: self.model.panelHeight)
          self.model.active = page.hasSuffix("Home")
            ? Alert(t: 1, key: "day", level: 1, title: "近 24 小时写入偏高", body: "") : originalAlert
          self.model.select(index)
          if page == "layout" { self.model.editingLayout = true }
          if page == "notifications" { self.model.setting = "通知管理" }
          try? await Task.sleep(nanoseconds: 900_000_000)
          let view = self.pop.contentViewController!.view
          precondition(view.bounds.size == NSSize(width: Panel.width, height: self.model.panelHeight))
          if index == 4 && !self.model.editingLayout {
            @MainActor func scroll(_ v: NSView) -> NSScrollView? {
              if let s = v as? NSScrollView { return s }
              for child in v.subviews {
                if let found = scroll(child) { return found }
              }
              return nil
            }
            guard let s = scroll(view), let doc = s.documentView else { exit(8) }
            print(page, "content", doc.frame.height, "viewport", s.contentSize.height)
            if self.model.panelHeight >= 495 && doc.frame.height > s.contentSize.height { exit(9) }
          }
          let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
          view.cacheDisplay(in: view.bounds, to: image)
          NSGraphicsContext.saveGraphicsState()
          NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
          NSColor.windowBackgroundColor.setFill()
          NSRect(x: 0, y: 0, width: image.pixelsWide, height: image.pixelsHigh).fill(
            using: .destinationOver)
          NSGraphicsContext.restoreGraphicsState()
          try! image.representation(using: .png, properties: [:])!.write(
            to: URL(fileURLWithPath: "build/" + page + "216.png"))
        }
        NSApp.terminate(nil)
      }
      return
    }
    if CommandLine.arguments.contains("--popover-test") {
      model.notices = false
      model.backend.store = try! Store(":memory:")
      let day = Alert(t: 1, key: "day", level: 1, title: "day", body: "")
      let red = Alert(t: 2, key: "day", level: 2, title: "red", body: "")
      let smart = Alert(t: 3, key: "smart", level: 2, title: "smart", body: "")
      model.receiveRisks(day: day, others: [], measured: true)
      model.acknowledgeDay(true)
      precondition(Model().knownDay == 1 && model.daySilenced(day) && model.active == nil)
      model.receiveRisks(day: red, others: [], measured: true)
      precondition(!model.daySilenced(red) && model.active?.level == 2)
      model.acknowledgeDay(true)
      model.receiveRisks(day: nil, others: [smart], measured: false)
      precondition(
        model.active?.key == "smart" && model.dayAcknowledged && !model.daySilenced(smart))
      model.receiveRisks(day: nil, others: [], measured: true)
      precondition(Model().knownDay == 0)
      model.receiveRisks(day: red, others: [], measured: true)
      precondition(model.active?.level == 2)
      model.acknowledgeDay(true)
      precondition(model.active == nil)
      model.acknowledgeDay(false)
      precondition(model.active?.level == 2)
      model.receiveRisks(day: nil, others: [], measured: true)
      print(
        "Acknowledge, persistence, independent SMART, missed sample, escalation, reset, undo PASS")
      fflush(stdout)
      model.select(7)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
        self.show()
        Task { @MainActor in await ShotSession.shared.verifyPopup(self.pop) }
      }
      return
    }
    if CommandLine.arguments.contains("--service-ui") {
      model.notices = false
      model.backend.store = try! Store(":memory:")
      model.sample = Sample.read()
      let q = model.quotas
      q.merge(
        Bridge.Pref(
          enabledProviders: ["codex", "gemini", "antigravity", "zai", "doubao", "workbuddy"],
          usageBarsShowUsed: false))
      let adding = CommandLine.arguments.contains("--service-add")
      if adding {
        q.order.removeAll { $0 == "codex" }
        q.current["codex"] = nil
      }
      model.select(7)
      print("Preparing service preview")
      fflush(stdout)
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
        self.show()
        print("Service preview shown", self.pop.isShown)
        fflush(stdout)
      }
      var last = ""
      Timer.scheduledTimer(withTimeInterval: 0.45, repeats: true) { timer in
        let state =
          self.model.serviceReturn == nil
          ? "page-" + String(self.model.page)
          : "manager-" + String(q.order.count) + "-" + String(q.checks.count)
        guard state != last, self.pop.isShown, let view = self.pop.contentViewController?.view,
          let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        else { return }
        view.cacheDisplay(in: view.bounds, to: image)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        NSColor.windowBackgroundColor.setFill()
        NSRect(x: 0, y: 0, width: image.pixelsWide, height: image.pixelsHigh).fill(
          using: .destinationOver)
        NSGraphicsContext.restoreGraphicsState()
        try! image.representation(using: .png, properties: [:])!.write(
          to: URL(fileURLWithPath: (adding ? "build/add-" : "build/services-") + state + ".png"))
        last = state
        print("Service panel", state, "Codex", q.status("codex").condition.rawValue)
        fflush(stdout)
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 75) { NSApp.terminate(nil) }
      return
    }
    if CommandLine.arguments.contains("--reuse-test") {
      Task { @MainActor in await ShotSession.shared.verifyReuse() }
      return
    }
    if CommandLine.arguments.contains("--screen-test") {
      Task { @MainActor in await verifyScreenFrames() }
      return
    }
    let saved = model.showsRate
    for state in [false, true, false] {
      model.showsRate = state
      let button = item.button!
      precondition(button.image != nil && button.title.isEmpty == !state)
      precondition(UserDefaults.standard.bool(forKey: "showMenuRate") == state)
      print("Menu", state, button.imagePosition.rawValue, button.title)
    }
    model.showsRate = saved
    model.notices = true
    let baseline = model.sample
    let savedReadings = model.quotas.current
    model.quotas.current = [:]
    model.sample.disk = Health()
    for n in 0...2 {
      model.active = n == 0 ? nil : Alert(t: 0, key: "preview", level: n, title: "状态测试", body: "")
      precondition(OverviewState(model).level == n)
    }
    model.active = nil
    model.quotas.current = savedReadings
    model.sample = baseline
    let b = model.backend
    b.store = try! Store(":memory:")
    model.notices = false
    model.visible = true
    model.tick()
    model.quotas.load()
    model.quotas.decisions = [:]
    UserDefaults.standard.set(true, forKey: "expandResourceRow")
    if CommandLine.arguments.contains("--cached") {
      DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
        self.model.tick()
        self.togglePanel()
        self.capture(0)
      }
    } else {
      round(1)
    }
  }
  func round(_ n: Int) {
    let q = model.quotas
    for id in q.order { q.refresh(id) }
    waitForRound(n)
  }
  func waitForRound(_ n: Int) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
      let q = self.model.quotas
      if !q.working.isEmpty {
        self.waitForRound(n)
        return
      }
      for id in q.order {
        print(
          n, id, q.errors[id] ?? "OK", q.current[id]?.pools.map { $0.remaining } ?? [],
          q.current[id]?.date.description ?? "--")
      }
      if n == 1 {
        self.model.tick()
        self.round(2)
      } else {
        self.model.tick()
        self.togglePanel()
        self.capture(0)
      }
    }
  }
  func capture(_ i: Int) {
    if i == 16 {
      NSApp.appearance = NSAppearance(named: .darkAqua)
      pop.contentViewController = NSHostingController(
        rootView: Panel(m: model).environment(\.colorScheme, .dark))
      model.panelHeight = 495
      pop.contentSize = NSSize(width: Panel.width, height: 495)
    }
    if i == 18 {
      model.prefs.sections.swapAt(0, 1)
      model.prefs.hidden.insert("屏幕亮度")
      precondition(model.prefs.visible.first == "快捷开关" && !model.prefs.visible.contains("屏幕亮度"))
    }
    if i == 19 {
      model.prefs.sections.swapAt(0, 1)
      model.prefs.hidden.remove("屏幕亮度")
      NSApp.appearance = nil
      print(
        "Screens",
        NSScreen.screens.map { [$0.frame.width, $0.frame.height, $0.backingScaleFactor] })
      pop.performClose(nil)
      ShotSession.shared.verifyEditor()
      return
    }
    if i == 8 {
      for (id, reading) in model.quotas.current {
        for pool in reading.pools where model.quotas.band(pool) > 0 {
          model.quotas.decide(id, pool)
        }
      }
      print(
        "Acknowledged", OverviewState(model).quiet, OverviewState(model).title,
        self.item.button?.image?.isTemplate ?? false)
    }
    model.select([4, 5, 7, 0, 3, 7, 7, 2, 4, 6, 0, 9, 7, 1, 5, 6, 4, 1, 4][i])
    if let id = [2: "antigravity", 5: "codex", 6: "gemini"][i] {
      model.provider = id
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
      if i == 0 {
        print("Display", self.model.brightness.method.values, self.model.brightness.levels.values)
      }
      guard let view = self.pop.contentViewController?.view else {
        print("No preview")
        NSApp.terminate(nil)
        return
      }
      let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: bitmap)
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
      (i >= 16 ? NSColor(white: 0.13, alpha: 1) : NSColor.windowBackgroundColor).setFill()
      NSRect(x: 0, y: 0, width: bitmap.pixelsWide, height: bitmap.pixelsHigh).fill(
        using: .destinationOver)
      NSGraphicsContext.restoreGraphicsState()
      try! bitmap.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: "build/view\(i).png"))
      self.capture(i + 1)
    }
  }
}

extension App {
  @MainActor func checkStatus() async {
    model.notices = true
    model.backend.store = try! Store(":memory:")
    model.select(4)
    model.quotas.current = [:]
    model.sample.disk = Health()
    model.sample.rates.cpu = 95
    precondition(OverviewState(model).destination == nil)
    model.sample.rates.cpu = 96
    precondition(OverviewState(model).title == "CPU 负载超过 95%")
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: Panel.width, height: 40),
                          styleMask: [.titled], backing: .buffered, defer: false)
    window.title = "方寸 · 状态跳转预览"
    window.center()
    window.contentView = NSHostingView(rootView: TopLine(m: model, q: model.quotas).frame(width: Panel.width, height: 40).background(Color(nsColor: .windowBackgroundColor)))
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    func settle() async { try? await Task.sleep(nanoseconds: 600_000_000) }
    func click(_ x: CGFloat, expecting page: Int) async {
      if !window.isKeyWindow {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        await settle()
      }
      guard window.isKeyWindow else { print("Status preview has no focus"); exit(4) }
      let now = ProcessInfo.processInfo.systemUptime
      func event(_ type: NSEvent.EventType) -> NSEvent {
        NSEvent.mouseEvent(
          with: type, location: NSPoint(x: x, y: 20), modifierFlags: [],
          timestamp: now + (type == .leftMouseUp ? 0.05 : 0), windowNumber: window.windowNumber,
          context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
      }
      NSApp.postEvent(event(.leftMouseUp), atStart: true)
      window.sendEvent(event(.leftMouseDown))
      await settle()
      guard model.page == page else {
        print("Click", x, "expected", page, "got", model.page, "window", window.frame, window.isKeyWindow)
        exit(1)
      }
    }
    await settle()
    await click(240, expecting: 6)
    await click(320, expecting: 2)
    await click(186, expecting: 6)
    print("Status navigation passed")
    exit(0)
  }
}

extension App {
  func checkCPU() {
    let old = try! JSONDecoder().decode(MinuteLoad.self, from: Data(#"{"cpu":2.4,"ram":123}"#.utf8))
    let saved = try! JSONEncoder().encode(old)
    let restored = try! JSONDecoder().decode(MinuteLoad.self, from: saved)
    precondition(restored.cpu == old.cpu && old.cpu == 2.4 * nanosecondsPerCPUTick)
    let pid = getpid()
    func sample() -> (Sample, UInt64) {
      var raw = rusage_info_v2()
      let result = withUnsafeMutablePointer(to: &raw) { ptr in
        ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
          proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
        }
      }
      precondition(result == 0)
      let clock = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
      var s = Sample()
      s.writers[pid] = Writer(pid: pid, started: 1, name: "preview", group: "Codex", bytes: 0)
      s.usage[pid] = Load(cpuTime: Double(raw.ri_user_time + raw.ri_system_time), ram: 0)
      return (s, clock)
    }
    let (a, start) = sample()
    while clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - start < 100_000_000 {}
    var (b, end) = sample()
    b.measure(a)
    let expected = Double(end - start) / ((b.t - a.t) * 1e7)
    let value = b.usage[pid]!.cpu!
    print("Process", value, "group", b.projects[0].cpu!, "system", expected, "legacy", restored.cpu!)
    precondition(abs(value - expected) < 1 && b.projects[0].cpu == value)
  }
}

extension App {
  @MainActor func checkSort() async {
    var sort = ResourceSort()
    var sample = Sample()
    let rows = [
      ProjectLoad(id: "A", cpu: 30, ram: 10, rate: nil),
      ProjectLoad(id: "B", cpu: 10, ram: 30, rate: 20),
      ProjectLoad(id: "C", cpu: nil, ram: 20, rate: 10)
    ]
    for (i, row) in rows.enumerated() {
      let pid = Int32(i + 1)
      sample.writers[pid] = Writer(pid: pid, started: 1, name: row.id, group: "test", bytes: 0)
      sample.usage[pid] = Load(cpuTime: 0, ram: row.ram, cpu: row.cpu, rate: row.rate)
    }
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 332, height: 40),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.title = "方寸 · 资源排序测试"
    window.center()
    let binding = Binding(get: { sort }, set: { sort = $0 })
    window.contentView = NSHostingView(rootView: ResourceHeaders(sort: binding).frame(width: 332, height: 40))
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    func settle() async { try? await Task.sleep(nanoseconds: 600_000_000) }
    func click(_ x: CGFloat, expecting order: String) async {
      let now = ProcessInfo.processInfo.systemUptime
      func event(_ type: NSEvent.EventType) -> NSEvent {
        NSEvent.mouseEvent(
          with: type, location: NSPoint(x: x, y: 20), modifierFlags: [],
          timestamp: now + (type == .leftMouseUp ? 0.05 : 0), windowNumber: window.windowNumber,
          context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
      }
      NSApp.postEvent(event(.leftMouseUp), atStart: true)
      window.sendEvent(event(.leftMouseDown))
      await settle()
      let groups = sort.groups(rows).map { $0.id }.joined()
      let children = sort.processes([3,1,2], in: sample).compactMap { sample.writers[$0]?.name }.joined()
      print(sort.column, sort.ascending, groups, children)
      precondition(groups == order && children == order)
    }
    await settle()
    await click(150, expecting: "BAC")
    await click(150, expecting: "ABC")
    await click(220, expecting: "BCA")
    await click(220, expecting: "ACB")
    await click(305, expecting: "BCA")
    await click(305, expecting: "CBA")
    await click(40, expecting: "ABC")
    await click(40, expecting: "CBA")
    exit(0)
  }
}
