import Carbon.HIToolbox
import SwiftUI

let fcTint = Color(red: 0.02, green: 0.54, blue: 0.50)

extension View {
  func tile(vertical: CGFloat = 10) -> some View {
    padding(.horizontal, 10).padding(.vertical, vertical).background(.background.opacity(0.78), in: RoundedRectangle(cornerRadius: 13))
      .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color.secondary.opacity(0.13)))
  }
}

struct Personal: Codable {
  static let sections = ["快捷开关", "屏幕亮度", "服务额度", "本机资源"]
  static let categories = ["额度", "磁盘"]
  static let colors: [NSColor] = [
    NSColor(calibratedRed: 0.02, green: 0.70, blue: 0.60, alpha: 1), .systemOrange, .systemRed,
    .systemBlue, .systemPurple, .systemYellow, .systemPink,
  ]
  static let labels = ["青绿", "橙色", "红色", "蓝色", "紫色", "黄色", "粉色"]
  var sections = Self.sections
  var hidden: Set<String> = []
  var dense: Set<String>?
  mutating func moveCard(_ card: String, _ target: String) {
    guard card != target, let a = sections.firstIndex(of: card),
      let b = sections.firstIndex(of: target)
    else { return }
    sections.remove(at: a)
    sections.insert(card, at: b)
  }
  mutating func resize(_ card: String) {
    var values = dense ?? []
    if !values.insert(card).inserted { values.remove(card) }
    dense = values
  }
  mutating func resetCards() {
    sections = Self.sections
    hidden = []
    dense = nil
  }

  var pins = Set<String>()
  var pinLowQuota: Bool?
  var disabled = Set<String>()
  var palette = [0, 1, 2]
  var icon = Glyph.Style.fangcun.rawValue
  // Older preferences have no ring key. An empty key explicitly switches it off.
  var ringPool: String?
  func ringSelection(_ q: Quotas) -> String {
    ringPool ?? (q.order.contains("codex") ? "codex/每周" : "")
  }
  var caption = 0
  var shortcuts = ShortcutSettings()
  static func load(_ d: UserDefaults = .standard) -> Self {
    guard let data = d.data(forKey: "personal28"),
      let value = try? JSONDecoder().decode(Self.self, from: data),
      Set(value.sections) == Set(Self.sections), value.sections.count == Self.sections.count,
      value.palette.count == 3, value.palette.allSatisfy(Self.colors.indices.contains)
    else {
      var initial = Self()
      if d.object(forKey: "shot.optionA") as? Bool == false { initial.shortcuts[.area] = nil }
      return initial
    }
    var clean = value
    if clean.shortcuts.legacy {
      if d.object(forKey: "shot.optionA") as? Bool == false { clean.shortcuts[.area] = nil }
      clean.shortcuts.legacy = false
      clean.save(d)
    }
    return clean
  }
  func save(_ d: UserDefaults = .standard) {
    if let data = try? JSONEncoder().encode(self) { d.set(data, forKey: "personal28") }
  }
  func allowed(_ key: String) -> Bool {
    let category = key.hasPrefix("quota/") ? 0 : 1
    return !disabled.contains(Self.categories[category])
  }
  func allowsOverviewAlert(_ key: String, notices: Bool) -> Bool { notices && allowed(key) }
  var visible: [String] { sections.filter { !hidden.contains($0) } }
  func ordered(_ id: String, _ pools: [LimitPool]) -> [LimitPool] {
    func pinned(_ row: LimitPool) -> Bool { pins.contains(id + "/" + row.title) }
    return pools.filter(pinned) + pools.filter { !pinned($0) }
  }
}
enum ShortcutAction: String, CaseIterable {
  case panel = "显示或收起", pin = "固定置顶", awake = "保持亮屏", desktop = "隐藏桌面"
  case quota = "服务额度", area = "区域截图", window = "窗口截图", screen = "全屏截图"
  case long = "滚动长截图", brightness = "恢复外接屏亮度"

  var title: String {
    switch self {
    case .panel: return "呼出或收起面板"
    case .quota: return "打开服务额度"
    default: return rawValue
    }
  }
  var defaultKey: Shortcut? {
    switch self {
    case .area: return Shortcut(kVK_ANSI_A, optionKey)
    case .brightness: return Shortcut(kVK_ANSI_B, Shortcut.legacyMask)
    default: return nil
    }
  }
}

struct Shortcut: Codable, Equatable {
  let keyCode: Int
  let modifiers: Int
  static let legacyMask = controlKey | optionKey | cmdKey
  private static let flags: [(NSEvent.ModifierFlags, Int, String)] = [
    (.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")
  ]
  private static let functions = [
    122,120,99,118,96,97,98,100,101,109,103,111,105,107,113,106,64,79,80,90
  ]
  static let names: [Int: String] = {
    var keys = [
      10:"§", 36:"↩", 48:"⇥", 49:"空格", 50:"`", 51:"⌫", 53:"Esc", 65:"小键盘.",
      67:"小键盘*", 69:"小键盘+", 71:"清除", 75:"小键盘/", 76:"⌤", 78:"小键盘-",
      81:"小键盘=", 114:"帮助", 115:"↖", 116:"⇞", 117:"⌦", 119:"↘", 121:"⇟",
      123:"←", 124:"→", 125:"↓", 126:"↑", 93:"¥", 94:"_", 95:"小键盘,"
    ]
    for (i, c) in "ASDFHGZXCV".enumerated() { keys[i] = String(c) }
    for (i, c) in "BQWERYT123465=97-80]OU[IP".enumerated() { keys[i+11] = String(c) }
    for (i, c) in "LJ'K;\\,/NM.".enumerated() { keys[i+37] = String(c) }
    for (i, code) in functions.enumerated() { keys[code] = "F" + String(i+1) }
    for (i, code) in [82,83,84,85,86,87,88,89,91,92].enumerated() {
      keys[code] = "小键盘" + String(i)
    }
    return keys
  }()
  init(_ code: Int, _ mask: Int) { keyCode = code; modifiers = mask }
  init(_ event: NSEvent) {
    self.init(Int(event.keyCode), Self.flags.reduce(0) {
      event.modifierFlags.contains($1.0) ? $0 | $1.1 : $0
    })
  }
  var label: String {
    Self.flags.filter { modifiers & $0.1 != 0 }.map { $0.2 }.joined()
      + (Self.names[keyCode] ?? "未知按键")
  }
  var invalid: String? {
    guard let name = Self.names[keyCode], modifiers & ~(Self.legacyMask | shiftKey) == 0
    else { return "不支持此按键，请更换" }
    if modifiers == 0 && !Self.functions.contains(keyCode) { return "请同时按住至少一个修饰键" }
    let reserved = [
      cmdKey: ["Q","W","A","C","V","Z","X","S","N","O","P","F","H","M","T","R",",","空格","⇥","`","⌫"],
      cmdKey | shiftKey: ["3","4","5","6","Z","Q","⇥"],
      cmdKey | optionKey: ["Esc","空格","H","W"],
      cmdKey | controlKey: ["Q","空格","F"],
      controlKey: ["空格","↑","↓","←","→"]
    ]
    return reserved[modifiers]?.contains(name) == true ? "系统常用快捷键，请更换" : nil
  }
}

struct ShortcutSettings: Codable, Equatable {
  private var bindings: [String: Shortcut] = [:]
  var legacy = false
  init() {
    for action in ShortcutAction.allCases { restore(action) }
  }
  subscript(action: ShortcutAction) -> Shortcut? {
    get { bindings[action.rawValue] }
    set { bindings[action.rawValue] = newValue }
  }
  mutating func restore(_ action: ShortcutAction) { self[action] = action.defaultKey }
  func error(_ key: Shortcut, for action: ShortcutAction) -> String? {
    if let issue = key.invalid { return issue }
    if let other = ShortcutAction.allCases.first(where: { $0 != action && self[$0] == key }) {
      return "与「" + other.title + "」冲突，请更换"
    }
    return nil
  }
  // Distinguish an explicitly cleared set from an empty legacy map.
  private enum CodingKeys: String, CodingKey { case bindings }
  init(from decoder: Decoder) throws {
    let box = try decoder.container(keyedBy: CodingKeys.self)
    if box.contains(.bindings) {
      bindings = try box.decode([String: Shortcut].self, forKey: .bindings)
    } else {
      let old = try [String: String](from: decoder)
      for action in ShortcutAction.allCases {
        if let letter = old[action.rawValue], let code = Shortcut.names.first(where: { $0.value == letter })?.key {
          self[action] = Shortcut(code, Shortcut.legacyMask)
        } else { restore(action) }
      }
      legacy = true
    }
  }
}
final class KeyBindings: ObservableObject {
  private var refs = [ShortcutAction: EventHotKeyRef]()
  private(set) var active = [ShortcutAction: Shortcut]()
  private var listener: EventHandlerRef?
  @Published private(set) var errors = [ShortcutAction: String]()
  var handler: ((ShortcutAction) -> Void)?
  var recording: ((Shortcut) -> Void)?

  deinit {
    for ref in refs.values { UnregisterEventHotKey(ref) }
    if let listener { RemoveEventHandler(listener) }
  }
  private func pressed(_ id: UInt32) {
    let index = Int(id) - 1
    guard ShortcutAction.allCases.indices.contains(index) else { return }
    let action = ShortcutAction.allCases[index]
    guard let key = active[action] else { return }
    // Carbon consumes registered keys before the local event monitor sees them.
    if let recording { recording(key) } else { handler?(action) }
  }
  func update(_ keys: ShortcutSettings) {
    if listener == nil {
      var kind = EventTypeSpec(
        eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
      InstallEventHandler(
        GetApplicationEventTarget(),
        { _, ev, ref in
          var hit = EventHotKeyID()
          guard let ref,
            GetEventParameter(
              ev, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
              MemoryLayout<EventHotKeyID>.size, nil, &hit) == noErr, hit.signature == 0x4643_4D4E
          else { return OSStatus(eventNotHandledErr) }
          Unmanaged<KeyBindings>.fromOpaque(ref).takeUnretainedValue().pressed(hit.id)
          return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &listener)
    }
    var issues = [ShortcutAction: String]()
    for action in ShortcutAction.allCases {
      if let key = keys[action] { issues[action] = keys.error(key, for: action) }
      if active[action] != keys[action] || issues[action] != nil {
        if let ref = refs.removeValue(forKey: action) { UnregisterEventHotKey(ref) }
        active[action] = nil
      }
    }
    for (i, action) in ShortcutAction.allCases.enumerated() {
      guard let key = keys[action], issues[action] == nil, refs[action] == nil else { continue }
      var ref: EventHotKeyRef?
      if listener != nil, RegisterEventHotKey(
        UInt32(key.keyCode), UInt32(key.modifiers),
        EventHotKeyID(signature: 0x4643_4D4E, id: UInt32(i + 1)),
        GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
        refs[action] = ref
        active[action] = key
      } else { issues[action] = "快捷键已被占用，请更换" }
    }
    errors = issues
  }
}

private struct ShortcutEditor: View {
  @ObservedObject var m: Model
  @ObservedObject var keys: KeyBindings
  @State private var editing: ShortcutAction?
  @State private var monitor: Any?
  @State private var warning: (ShortcutAction, String)?

  private func stop() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    keys.recording = nil
    editing = nil
    warning = nil
  }
  private func save(_ key: Shortcut?, for action: ShortcutAction) {
    if let key, let issue = m.prefs.shortcuts.error(key, for: action) {
      warning = (action, issue)
      return
    }
    stop()
    if m.prefs.shortcuts[action] == key {
      m.configureShortcuts?()
    } else {
      m.prefs.shortcuts[action] = key
    }
  }
  private func record(_ action: ShortcutAction) {
    stop()
    NSApp.currentEvent?.window?.makeKey()
    editing = action
    keys.recording = { save($0, for: action) }
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      guard !event.isARepeat else { return nil }
      let key = Shortcut(event)
      if key.keyCode == kVK_Escape && key.modifiers == 0 { stop() }
      else { save(key, for: action) }
      return nil
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("按住 ⌘、⌥、⌃ 或 ⇧ 再按主键，也可单独使用 F1–F20。按 Esc 取消。")
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      ForEach(ShortcutAction.allCases, id: \.self) { action in
        let value = m.prefs.shortcuts[action]
        let recording = editing == action
        VStack(alignment: .leading, spacing: 4) {
          HStack {
            Text(action.title).font(.callout)
            Spacer()
            Button("清除") { save(nil, for: action) }.disabled(value == nil)
            Button("恢复默认") {
              stop()
              save(action.defaultKey, for: action)
            }.help(action.defaultKey?.label ?? "未设置")
          }.buttonStyle(.link).font(.caption)
          Button {
            if recording { stop() } else { record(action) }
          } label: {
            Text(recording ? "请按下快捷键…" : value?.label ?? "未设置")
              .frame(maxWidth: .infinity)
          }.buttonStyle(.bordered).tint(recording ? fcTint : nil)
            .accessibilityLabel(action.title + "快捷键").accessibilityValue(value?.label ?? "未设置")
          if let message = warning?.0 == action ? warning?.1 : keys.errors[action] {
            Text(message).font(.caption).foregroundStyle(.orange)
          }
        }
      }
    }.tint(fcTint)
      .onDisappear { stop() }
      .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
        if editing != nil { stop() }
      }
  }
}

private struct MenuIconPicker: View {
  @Binding var icon: Int
  var body: some View {
    let selected = Glyph.Style(rawValue: icon) ?? .fangcun
    VStack(spacing: 7) {
      HStack {
        Text("图标样式").font(.headline)
        Spacer()
        Menu(Glyph.Style.legacy.contains(selected) ? selected.title : "经典样式") {
          ForEach(Glyph.Style.legacy, id: \.rawValue) { style in
            Button {
              icon = style.rawValue
            } label: {
              if style == selected {
                Label(style.title, systemImage: "checkmark")
              } else {
                Text(style.title)
              }
            }
          }
        }.menuStyle(.borderlessButton).fixedSize().controlSize(.small)
      }
      HStack(spacing: 4) {
        ForEach(Glyph.Style.choices, id: \.rawValue) { style in
          let chosen = selected == style
          Button {
            icon = style.rawValue
          } label: {
            VStack(spacing: 4) {
              Image(nsImage: Glyph.menu(.labelColor, quiet: true, style: style.rawValue, progress: .value(0.65)))
                .accessibilityHidden(true)
              Text(style.title).font(.caption.weight(chosen ? .semibold : .regular))
            }
            .frame(maxWidth: .infinity).frame(height: 54)
            .foregroundStyle(chosen ? fcTint : Color.primary)
            .background(chosen ? fcTint.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 9))
            .overlay(alignment: .topTrailing) {
              if chosen {
                Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
                  .foregroundStyle(fcTint).padding(4)
              }
            }.contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel(style.title + "图标").accessibilityValue(chosen ? "已选中" : "未选中")
          .accessibilityAddTraits(chosen ? .isSelected : [])
        }
      }
    }
  }
}
struct PersonalView: View {
  @ObservedObject var m: Model
  @ObservedObject var q: Quotas
  func membership(
    _ key: String, _ path: WritableKeyPath<Personal, Set<String>>, inverted: Bool = false
  ) -> Binding<Bool> {
    Binding(
      get: { m.prefs[keyPath: path].contains(key) != inverted },
      set: { value in
        if value != inverted {
          m.prefs[keyPath: path].insert(key)
        } else {
          m.prefs[keyPath: path].remove(key)
        }
      })
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 11) {
      if m.setting == "菜单栏与外观" {
        MenuIconPicker(icon: $m.prefs.icon)
        let key = m.prefs.ringSelection(q)
        let choices = q.poolKeys
        Picker("额度进度", selection: Binding(
          get: { m.prefs.ringSelection(q) }, set: { m.prefs.ringPool = $0 }
        )) {
          Text("关闭").tag("")
          if !key.isEmpty && !choices.contains(key) {
            Text(Quotas.poolName(key) + " · 暂不可用").tag(key)
          }
          ForEach(choices, id: \.self) { id in Text(Quotas.poolName(id)).tag(id) }
        }
        if !key.isEmpty {
          Text(q.ring(key)?.label ?? "").font(.callout).lineLimit(2)
          Text("颜色表示综合状态，进度跟随额度页的已用或剩余比例。虚线表示暂无有效读数。")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        Picker("显示", selection: $m.prefs.caption) {
          Text("仅图标").tag(0)
          Text("已置顶额度").tag(1)
        }.pickerStyle(.segmented)
        Toggle("附加写入速率", isOn: $m.showsRate)
        ForEach(0..<3, id: \.self) { n in
          HStack {
            Circle().fill(Color(nsColor: Personal.colors[m.prefs.palette[n]])).frame(
              width: 9, height: 9)
            Picker(["正常", "提醒", "警告"][n], selection: $m.prefs.palette[n]) {
              ForEach(Personal.labels.indices, id: \.self) { i in Text(Personal.labels[i]).tag(i) }
            }
          }
        }
      }
      if m.setting == "快捷键" {
        ShortcutEditor(m: m, keys: m.brightness.shades.keys)
      }
      if m.setting == "通知管理" {
        ForEach(Personal.categories, id: \.self) { name in
          Toggle(
            name,
            isOn: membership(name, \.disabled, inverted: true)
          ).frame(
            maxWidth: .infinity, alignment: .leading)
        }
      }
    }
  }
}
