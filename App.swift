import AppKit
import ServiceManagement
import SwiftUI
import UserNotifications

private final class PinnedPanel: NSPanel {
  override var canBecomeKey: Bool { true }

  init(frame: NSRect) {
    super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
               backing: .buffered, defer: false)
    isReleasedWhenClosed = false
    isMovableByWindowBackground = true
    level = .floating
    hidesOnDeactivate = false
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
  }
}

final class App: NSObject, NSApplicationDelegate, NSPopoverDelegate,
  UNUserNotificationCenterDelegate
{
  let model = Model()
  private func trigger(_ action: ShortcutAction) {
    let tools = model.tools
    switch action {
    case .panel: togglePanel()
    case .awake: if tools.awake { tools.stopAwake() } else { tools.keep(0) }
    case .desktop:
      tools.inspect()
      tools.setDesktop(!tools.hidden)
    case .quota:
      model.select(7)
      show()
    case .pin:
      guard shotObserver == nil, !ShotSession.shared.isCapturing else { return }
      if !model.pinned && !pop.isShown { show() }
      model.pinned.toggle()
    case .window: ShotSession.shared.begin(.window)
    case .screen: ShotSession.shared.begin(.screen)
    case .long: ShotSession.shared.begin(.long)
    case .brightness: model.brightness.recover()
    case .area:
      // The shortcut path freezes the screen before calling dismiss.
      ShotSession.shared.begin(.area, shortcut: floating?.isVisible != true)
    }
  }

  let pop = NSPopover()
  private var floating: PinnedPanel?
  private var shotObserver: NSObjectProtocol?
  private var shotPresented = false
  private var restoreWork: DispatchWorkItem?
  var item: NSStatusItem!
  private var outside: Any?
  private var local: Any?
  private func dismissOutside() {
    guard pop.isShown, let window = pop.contentViewController?.view.window,
      let button = item.button, let status = button.window
    else { return }
    let p = NSEvent.mouseLocation
    guard !window.frame.contains(p),
      !status.convertToScreen(button.convert(button.bounds, to: nil)).contains(p)
    else { return }
    pop.performClose(nil)
  }
  func popoverDidShow(_ notification: Notification) {
    if let window = pop.contentViewController?.view.window {
      model.occluded = !window.occlusionState.contains(.visible)
    }
    clearListeners()
    let down: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    outside = NSEvent.addGlobalMonitorForEvents(matching: down) { [weak self] _ in
      self?.dismissOutside()
    }
    local = NSEvent.addLocalMonitorForEvents(matching: down) { [weak self] e in
      if let w = e.window, w.isKind(of: NSPanel.self) == false,
        w.level.rawValue < NSWindow.Level.popUpMenu.rawValue
      {
        self?.dismissOutside()
      }
      return e
    }
  }
  func applicationDidResignActive(_ notification: Notification) {
    if pop.isShown { pop.performClose(nil) }
  }
  private func clearListeners() {
    if let outside { NSEvent.removeMonitor(outside) }
    if let local { NSEvent.removeMonitor(local) }
    outside = nil
    local = nil
  }
  func applicationDidFinishLaunching(_ note: Notification) {
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.button?.target = self
    item.button?.action = #selector(togglePanel)
    item.button?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)

    pop.behavior = .transient
    pop.animates = false
    pop.delegate = self
    model.onPinChanged = { [weak self] pinned in self?.changePin(pinned) }
    ShotSession.shared.dismiss = { [weak self] in self?.dismissForShot() }
    model.onUpdate = { [weak self] in self?.update() }
    model.quotas.changed = { [weak self] in self?.update() }
    update()
    model.center.delegate = self
    let mute = UNNotificationAction(identifier: "mute", title: "同级静音 2 小时")
    let show = UNNotificationAction(identifier: "show", title: "查看详情", options: .foreground)
    model.center.setNotificationCategories([
      UNNotificationCategory(identifier: "ssd", actions: [show, mute], intentIdentifiers: []),
    ])
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(reset), name: NSWorkspace.didWakeNotification, object: nil)
    #if PREVIEW
      preview()
    #else
      ShotSession.shared.watchMemory { [weak self] in
        if let m = self?.model { if m.visible { m.releaseIdleData() } else { m.dropViewCaches() } }
      }
      model.brightness.shades.keys.handler = { [weak self] in self?.trigger($0) }
      model.configureShortcuts = { [weak self] in
        guard let self else { return }
        self.model.brightness.shades.configure(self.model.prefs.shortcuts)
      }
      model.configureShortcuts?()
      NotificationCenter.default.addObserver(
        forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main
      ) { [weak self] note in
        guard let self, let window = note.object as? NSWindow,
          window === self.floating || (self.floating == nil && self.pop.isShown
            && window === self.pop.contentViewController?.view.window)
        else { return }
        self.model.occluded = !window.occlusionState.contains(.visible)
      }
      model.tools.start()
      model.brightness.start()
      model.start()
      model.quotas.alert = { [weak self] a in self?.model.quotaAlert(a) }
      model.quotas.start()
    #endif
  }
  @objc func reset() {
    model.brightness.reconnect()
    model.queue.async { self.model.backend.engine.prev = nil }
    model.tick()
  }
  private var iconKey = ""
  func update() {
    guard let button = item.button else { return }
    let state = OverviewState(model)
    let next = String(describing: state.color) + String(state.quiet) + String(model.prefs.icon) + String(describing: state.progress)
    if iconKey != next {
      iconKey = next
      button.image = state.image
    }

    let speed = model.rate.map { size($0) + "/s" } ?? "—"
    var captions = [String]()
    if model.prefs.caption == 1 {
      let q = model.quotas
      var label = "—"
      for id in q.order {
        guard let r = q.current[id],
          let pool = r.pools.first(where: { model.prefs.pins.contains(id + "/" + $0.title) })
        else { continue }
        if !q.stale(id) && (pool.reset ?? .distantFuture) > Date() {
          label = percent(pool.remaining)
        }
        break
      }
      captions.append(label)
    }
    if model.showsRate { captions.append(speed) }
    button.imagePosition = captions.isEmpty ? .imageOnly : .imageLeading
    let caption = captions.joined(separator: " · ")
    if button.title != caption { button.title = caption }
    button.toolTip =
      (["方寸 · " + state.title, state.ring?.label, "SSD 写入 " + speed].compactMap { $0 }
        + state.notes.filter { $0 != state.title })
      .joined(separator: "\n")
    button.setAccessibilityLabel(button.toolTip)
  }
  private func changePin(_ pinned: Bool) {
    if pinned {
      guard let controller = pop.contentViewController, let window = controller.view.window else {
        model.pinned = false
        return
      }
      let frame = window.convertToScreen(controller.view.convert(controller.view.bounds, to: nil))
      let panel = PinnedPanel(frame: frame)
      floating = panel
      pop.close()
      pop.contentViewController = nil
      panel.contentViewController = controller
      panel.setFrame(frame, display: true)
      panel.makeKeyAndOrderFront(nil)
      model.occluded = !panel.occlusionState.contains(.visible)
    } else if let panel = floating {
      let controller = panel.contentViewController
      panel.orderOut(nil)
      panel.contentViewController = nil
      floating = nil
      pop.contentViewController = controller
      show()
    }
  }

  private func dismissForShot() {
    guard let panel = floating, panel.isVisible else {
      pop.performClose(nil)
      return
    }
    panel.orderOut(nil)
    model.visible = false
    // ShotSession has no completion callback. Watch window transitions only while hidden.
    shotPresented = false
    shotObserver = NotificationCenter.default.addObserver(
      forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main
    ) { [weak self] note in
      // stop() clears the editor delegate before ordering its window out.
      guard let self, let window = note.object as? NSWindow,
        self.shotPresented || self.isShotWindow(window) || window.level == .modalPanel
      else { return }
      self.shotPresented = true
      self.scheduleShotRestore()
    }
    // A failed capture can exit before presenting any selection or editor window.
    scheduleShotRestore(after: 10)
  }

  private func isShotWindow(_ window: NSWindow) -> Bool {
    if window.level == .screenSaver { return true }
    if window.delegate === ShotSession.shared { return window.level != .floating }
    // The scrolling capture controls remain visible between selection and editing.
    return window.level == .floating && window.contentView?.subviews.contains {
      ($0 as? NSButton)?.target === ShotSession.shared
    } == true
  }

  private func scheduleShotRestore(after delay: TimeInterval = 1) {
    restoreWork?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self, self.shotObserver != nil else { return }
      let capturing = NSApp.windows.contains { $0.isVisible && self.isShotWindow($0) }
      if !capturing {
        self.endShotObservation()
        self.model.visible = true
        self.floating?.orderFrontRegardless()
      }
    }
    restoreWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
  }

  private func endShotObservation() {
    restoreWork?.cancel()
    restoreWork = nil
    if let shotObserver { NotificationCenter.default.removeObserver(shotObserver) }
    shotObserver = nil
  }

  @objc func togglePanel() {
    if let panel = floating {
      if panel.isVisible {
        panel.orderOut(nil)
        model.visible = false
      } else {
        show()
      }
    } else if pop.isShown {
      pop.performClose(nil)
    } else {
      model.select(4)
      show()
    }
  }
  func show() {
    if let panel = floating {
      guard shotObserver == nil else { return }
      model.visible = true
      panel.makeKeyAndOrderFront(nil)
      return
    }
    guard let button = item.button else { return }
    let screen = button.window?.screen ?? NSScreen.main
    let available = screen?.visibleFrame.height ?? 700
    model.panelHeight = max(300, min(648, floor(available - 50)))
    if pop.contentViewController == nil {
      pop.contentViewController = NSHostingController(rootView: Panel(m: model))
    }
    pop.contentSize = NSSize(width: Panel.width, height: model.panelHeight)
    model.visible = true

    model.permissions()
    model.login = SMAppService.mainApp.status == .enabled
    if model.page < 2 { model.refresh() }
    NSApp.activate(ignoringOtherApps: true)
    if !pop.isShown { pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY) }
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    show()
    return true
  }
  func popoverDidClose(_ notification: Notification) {
    clearListeners()
    guard !model.pinned else { return }
    #if PREVIEW
      return
    #else
      model.visible = false
      DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
        guard let self, !self.pop.isShown, self.model.canReleasePanel else { return }
        self.pop.contentViewController = nil
        self.model.dropViewCaches()
      }
    #endif
  }
  func applicationWillTerminate(_ notification: Notification) {
    endShotObservation()
    ShotSession.shared.stop()
    model.tools.releaseAll()
    model.queue.sync {
      let b = model.backend
      b.flush(b.pending)
    }
  }
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void
  ) { done([.banner, .list, .sound]) }
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler done: @escaping () -> Void
  ) {
    DispatchQueue.main.async {
      defer { done() }
      let content = response.notification.request.content
      if content.userInfo["route"] as? String == "space", response.actionIdentifier != "mute" {
        self.model.select(0)
        self.show()
        return
      }
      guard
        let a = self.model.events.first(where: { $0.id == response.notification.request.identifier }
        )
      else {
        self.model.select(2)
        self.show()
        return
      }
      if response.actionIdentifier == "mute" {
        self.model.mute(a)
      } else {
        self.model.open(a)
        self.show()
      }
    }
  }
}
@main struct Main {
  static func main() {
    if CommandLine.arguments.contains("--local-ocr") { runLocalOCR() }
    if CommandLine.arguments.contains("--status") {
      print("Screen capture preflight", CGPreflightScreenCaptureAccess())
      print(
        "Login enabled", SMAppService.mainApp.status == .enabled, "status",
        SMAppService.mainApp.status.rawValue)
      UNUserNotificationCenter.current().getNotificationSettings { settings in
        print("Notification status", settings.authorizationStatus.rawValue)
        exit(0)
      }
      dispatchMain()
    }
    let app = NSApplication.shared
    let delegate = App()
    app.setActivationPolicy(.accessory)
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
  }
}
