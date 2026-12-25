import AppKit
import IOKit.pwr_mgt
import SwiftUI

final class QuickTools: ObservableObject {
  @Published var awake = false
  @Published var otherAwake = false
  @Published var until: Date?
  @Published var hidden = false
  @Published var message = ""

  private let defaults: UserDefaults
  private static let deadlineKey = "tools.awakeUntil"
  @Published var restoreAwake: Bool {
    didSet {
      defaults.set(restoreAwake, forKey: "tools.restoreAwake")
      remember()
    }
  }
  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    restoreAwake = defaults.object(forKey: "tools.restoreAwake") as? Bool ?? true
  }
  // Missing means off, zero means indefinite. A timed session never gets a new duration.
  private func remember() {
    if restoreAwake && awake {
      defaults.set(until?.timeIntervalSince1970 ?? 0, forKey: Self.deadlineKey)
    } else {
      defaults.removeObject(forKey: Self.deadlineKey)
    }
  }
  func resumeIfRequested() {
    guard restoreAwake, let saved = defaults.object(forKey: Self.deadlineKey) as? Double else {
      return
    }
    if saved == 0 {
      keep(0)
    } else if saved.isFinite && saved > Date().timeIntervalSince1970
      && saved <= Date().timeIntervalSince1970 + 7201
    {
      hold(until: Date(timeIntervalSince1970: saved))
    } else {
      defaults.removeObject(forKey: Self.deadlineKey)
    }
  }
  private var assertion = IOPMAssertionID(0)
  private var awakeTimer: Timer?
  private let desktopDomain = "com.apple.WindowManager" as CFString
  private let iconKey = "StandardHideDesktopIcons" as CFString
  private let restoreKey = "desktop.iconRestore"
  private var changedDesktop: Bool { UserDefaults.standard.object(forKey: restoreKey) != nil }
  private func desktopValue() -> Bool? {
    CFPreferencesAppSynchronize(desktopDomain)
    return CFPreferencesCopyAppValue(iconKey, desktopDomain) as? Bool
  }
  func inspect() {
    hidden = desktopValue() ?? false
    var flags: Unmanaged<CFDictionary>?
    if IOPMCopyAssertionsStatus(&flags) == kIOReturnSuccess,
      let values = flags?.takeRetainedValue() as? [String: NSNumber]
    {
      otherAwake = !awake && (values["PreventUserIdleDisplaySleep"]?.intValue ?? 0) > 0
    }
  }
  func keep(_ minutes: Int) {
    hold(until: minutes > 0 ? Date().addingTimeInterval(Double(minutes) * 60) : nil)
  }
  private func hold(until deadline: Date?) {
    message = ""
    if !awake {
      let rc = IOPMAssertionCreateWithName(
        kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
        IOPMAssertionLevel(kIOPMAssertionLevelOn), "方寸 · 保持亮屏" as CFString, &assertion)
      guard rc == kIOReturnSuccess else {
        message = "系统未允许保持亮屏"
        return
      }
    }
    awake = true
    otherAwake = false
    awakeTimer?.invalidate()
    until = deadline
    remember()
    if let until {
      let timer = Timer(fire: until, interval: 0, repeats: false) { [weak self] _ in
        self?.stopAwake()
      }
      awakeTimer = timer
      RunLoop.main.add(timer, forMode: .common)
    }
  }
  func stopAwake(preserve: Bool = false) {
    awakeTimer?.invalidate()
    guard awake else { return }
    if IOPMAssertionRelease(assertion) != kIOReturnSuccess {
      message = "请检查系统的防休眠状态"
      return
    }
    awake = false
    until = nil
    if !preserve { remember() }
    inspect()
  }
  @objc func screenChange() {
    if let until, Date() >= until { stopAwake() }
    inspect()
  }
  func start() {
    if changedDesktop { setDesktop(false) }
    if CommandLine.arguments.contains("--resume-awake") { keep(0) } else { resumeIfRequested() }
    inspect()
    for name in [
      NSWorkspace.didWakeNotification, NSWorkspace.willSleepNotification,
      NSWorkspace.sessionDidResignActiveNotification,
    ] {
      NSWorkspace.shared.notificationCenter.addObserver(
        self, selector: #selector(screenChange), name: name, object: nil)
    }
  }
  func setDesktop(_ hide: Bool) {
    message = ""
    let previous = desktopValue()
    if (previous ?? false) == hide {
      hidden = hide
      if !hide { UserDefaults.standard.removeObject(forKey: restoreKey) }
      return
    }
    if hide && !changedDesktop {
      UserDefaults.standard.set(previous == nil ? "unset" : "shown", forKey: restoreKey)
    }
    let unset = !hide && UserDefaults.standard.string(forKey: restoreKey) == "unset"
    CFPreferencesSetAppValue(
      iconKey, unset ? nil : (hide ? kCFBooleanTrue : kCFBooleanFalse), desktopDomain)
    let success = CFPreferencesAppSynchronize(desktopDomain)
    hidden = desktopValue() ?? false
    if !success || hidden != hide {
      message = "未能切换桌面图标，请检查系统的桌面与程序坞设置。"
      return
    }
    if !hide { UserDefaults.standard.removeObject(forKey: restoreKey) }
  }
  var desktopCoverage: Bool { hidden && desktopValue() == true }
  func releaseAll() {
    if changedDesktop { setDesktop(false) }
    stopAwake(preserve: true)
  }
}
