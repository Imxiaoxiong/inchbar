import AppKit
import ScreenCaptureKit
import SwiftUI

enum ShotMode: String, CaseIterable {
  case area = "区域"
  case window = "窗口"
  case screen = "全屏"
  case long = "长截图"
}
private func resultCommand(_ window: NSWindow, _ event: NSEvent) -> Bool {
  guard event.type == .keyDown else { return false }
  let session = ShotSession.shared
  if event.keyCode == 53, !(window.firstResponder is NSTextView) { return session.escape(window) }
  guard let tv = window.firstResponder as? SelectionText,
    event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
  else { return false }
  switch event.charactersIgnoringModifiers {
  case "a": tv.selectAll(nil)
  case "c": tv.copyChoice(nil)
  default: return false
  }
  return true
}
private final class SelectionWindow: NSPanel {
  override var canBecomeKey: Bool { true }
  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown && resultCommand(self, event) { return }
    super.sendEvent(event)
  }
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if resultCommand(self, event) { return true }
    if firstResponder is NSTextView
      && (event.keyCode == 36 || event.keyCode == 76 || event.keyCode == 53)
    {
      return false
    }
    return super.performKeyEquivalent(with: event)
  }
  override func cancelOperation(_ sender: Any?) { ShotSession.shared.stop() }
}
private final class SelectRegion: NSView {
  var targets = [CGRect]()
  private func highlight(_ p: CGPoint) {
    guard !editing, !adjust, origin == nil, mode == .area else { return }
    let next = targets.first(where: { $0.contains(p) }) ?? .zero
    if rect != next {
      rect = next
      needsDisplay = true
    }
  }
  override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
  override func mouseMoved(with event: NSEvent) {
    let p = convert(event.locationInWindow, from: nil)
    highlight(p)
    updatePointer(p)
  }
  override func mouseExited(with event: NSEvent) { highlight(CGPoint(x: -2, y: -2)) }
  func prepareWindows(_ windows: [CGRect]) {
    guard let w = window else { return }
    targets = windows.map { w.convertFromScreen($0).intersection(bounds).integral }.filter {
      !$0.isNull && $0.width > 24 && $0.height > 20
    }
    if mode == .area && !bounds.isEmpty {
      let full = bounds.integral
      if !targets.contains(where: { $0.equalTo(full) }) {
        targets.append(full)
      }
    }
    if !targets.isEmpty {
      w.acceptsMouseMovedEvents = true
      addTrackingArea(
        NSTrackingArea(
          rect: .zero,
          options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
          owner: self, userInfo: nil))
      highlight(w.mouseLocationOutsideOfEventStream)
    }
  }
  var frozen: CGImage?
  var editing = false
  var moving = false
  var selectingAgain = false
  override func hitTest(_ point: NSPoint) -> NSView? {
    let hit = super.hitTest(point)
    if editing, hit is CanvasView, moving || !rect.insetBy(dx: 5, dy: 5).contains(point) {
      return self
    }
    return hit
  }
  func resetSelection() {
    editing = false
    adjust = false
    moving = false
    origin = nil
    drag = nil
    rect = .zero
    control = .zero
    selectingAgain = false
    needsDisplay = true
  }
  var origin: CGPoint?
  var rect = CGRect.zero
  let mode: ShotMode
  let display: AreaDisplay?
  let last: CGRect?
  private var adjust = false { didSet { window?.invalidateCursorRects(for: self) } }
  private var drag: AreaDrag?
  private var control = CGRect.zero
  private var noArea = false
  init(_ m: ShotMode, _ frame: CGRect, display: AreaDisplay?) {
    self.display = display
    last = m == .area ? display?.last() : nil
    mode = m
    super.init(frame: frame)
  }
  required init?(coder: NSCoder) { nil }
  override var acceptsFirstResponder: Bool { true }
  private static func diagonalCursor(_ nwse: Bool) -> NSCursor {
    let size = NSSize(width: 18, height: 18)
    let img = NSImage(size: size, flipped: false) { _ in
      guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
      ctx.translateBy(x: 9, y: 9)
      ctx.rotate(by: nwse ? -.pi / 4 : .pi / 4)
      let path = CGMutablePath()
      path.move(to: CGPoint(x: -5.5, y: 0))
      path.addLine(to: CGPoint(x: 5.5, y: 0))
      path.move(to: CGPoint(x: -3.2, y: 2.6))
      path.addLine(to: CGPoint(x: -5.8, y: 0))
      path.addLine(to: CGPoint(x: -3.2, y: -2.6))
      path.move(to: CGPoint(x: 3.2, y: 2.6))
      path.addLine(to: CGPoint(x: 5.8, y: 0))
      path.addLine(to: CGPoint(x: 3.2, y: -2.6))
      ctx.setLineCap(.round)
      ctx.setLineJoin(.round)
      ctx.addPath(path)
      ctx.setStrokeColor(NSColor.white.cgColor)
      ctx.setLineWidth(3.2)
      ctx.strokePath()
      ctx.addPath(path)
      ctx.setStrokeColor(NSColor.black.cgColor)
      ctx.setLineWidth(1.4)
      ctx.strokePath()
      return true
    }
    return NSCursor(image: img, hotSpot: NSPoint(x: 9, y: 9))
  }
  private static let cursorNWSE = diagonalCursor(true)
  private static let cursorNESW = diagonalCursor(false)
  private func overControlBar(_ point: CGPoint) -> Bool {
    if !control.isEmpty && control.contains(point) { return true }
    return subviews.contains { !($0 is CanvasView) && !$0.isHidden && $0.frame.contains(point) }
  }
  private func cursor(for point: CGPoint, pressed: Bool = false) -> NSCursor? {
    if overControlBar(point) { return .arrow }
    guard (adjust || editing), !rect.isEmpty else { return .crosshair }
    guard let hit = AreaDrag.hitKind(rect, at: point, flipped: isFlipped) else { return .crosshair }
    if editing, hit == .move,
      subviews.contains(where: { ($0 is CanvasView) && !$0.isHidden && $0.frame.contains(point) })
    {
      return nil
    }
    switch hit {
    case .move: return pressed ? .closedHand : .openHand
    case .edgeX: return .resizeLeftRight
    case .edgeY: return .resizeUpDown
    case .cornerNWSE: return Self.cursorNWSE
    case .cornerNESW: return Self.cursorNESW
    }
  }
  private func updatePointer(_ p: CGPoint, pressed: Bool = false) {
    if let next = cursor(for: p, pressed: pressed) { next.set() }
  }
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    for area in trackingAreas { removeTrackingArea(area) }
    addTrackingArea(
      NSTrackingArea(
        rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self,
        userInfo: nil))
  }
  override func resetCursorRects() {
    addCursorRect(bounds, cursor: .crosshair)
    if (adjust || editing), !rect.isEmpty {
      let m: CGFloat = 6
      if !editing {
        addCursorRect(rect.insetBy(dx: m, dy: m), cursor: .openHand)
      }
      addCursorRect(CGRect(x: rect.minX - m, y: rect.minY + m, width: m * 2, height: max(0, rect.height - m * 2)), cursor: .resizeLeftRight)
      addCursorRect(CGRect(x: rect.maxX - m, y: rect.minY + m, width: m * 2, height: max(0, rect.height - m * 2)), cursor: .resizeLeftRight)
      addCursorRect(CGRect(x: rect.minX + m, y: rect.minY - m, width: max(0, rect.width - m * 2), height: m * 2), cursor: .resizeUpDown)
      addCursorRect(CGRect(x: rect.minX + m, y: rect.maxY - m, width: max(0, rect.width - m * 2), height: m * 2), cursor: .resizeUpDown)
      let c: CGFloat = 8
      let topBottomIsNW = isFlipped
      addCursorRect(CGRect(x: rect.minX - c, y: rect.minY - c, width: c * 2, height: c * 2), cursor: topBottomIsNW ? Self.cursorNWSE : Self.cursorNESW)
      addCursorRect(CGRect(x: rect.maxX - c, y: rect.maxY - c, width: c * 2, height: c * 2), cursor: topBottomIsNW ? Self.cursorNWSE : Self.cursorNESW)
      addCursorRect(CGRect(x: rect.minX - c, y: rect.maxY - c, width: c * 2, height: c * 2), cursor: topBottomIsNW ? Self.cursorNESW : Self.cursorNWSE)
      addCursorRect(CGRect(x: rect.maxX - c, y: rect.minY - c, width: c * 2, height: c * 2), cursor: topBottomIsNW ? Self.cursorNESW : Self.cursorNWSE)
    }
    if !control.isEmpty { addCursorRect(control, cursor: .arrow) }
    for v in subviews where !(v is CanvasView) && !v.isHidden {
      addCursorRect(v.frame, cursor: .arrow)
    }
  }

  override func mouseDown(with e: NSEvent) {
    if editing {
      let p = convert(e.locationInWindow, from: nil)
      let hit = AreaDrag(rect, at: p)
      guard ShotSession.shared.reselect(hit != nil) else { return }
      if let hit {
        rect = hit.old
        drag = hit
        selectingAgain = true
        return
      }
    }
    if mode == .window {
      ShotSession.shared.windowAt(NSEvent.mouseLocation)
      return
    }
    let p = convert(e.locationInWindow, from: nil)
    if mode == .area, let last, control.contains(p) {
      if adjust {
        submit(rect)
      } else {
        rect = last
        adjust = true
        needsDisplay = true
      }
      return
    }
    if adjust, let hit = AreaDrag(rect, at: p) {
      if e.clickCount == 2 {
        submit(rect)
      } else {
        drag = hit
        updatePointer(p, pressed: true)
      }
      return
    }
    adjust = false
    drag = nil
    noArea = false
    origin = p
    rect = .zero
    needsDisplay = true
  }
  override func mouseDragged(with e: NSEvent) {
    let p = convert(e.locationInWindow, from: nil)
    if let drag {
      rect = drag.updated(p, in: bounds)
      updatePointer(p, pressed: true)
      needsDisplay = true
      return
    }
    guard let a = origin else { return }
    rect =
      CGRect(x: min(a.x, p.x), y: min(a.y, p.y), width: abs(a.x - p.x), height: abs(a.y - p.y))
      .intersection(bounds).integral
    needsDisplay = true
  }
  override func mouseUp(with e: NSEvent) {
    if drag != nil {
      mouseDragged(with: e)
      drag = nil
      window?.invalidateCursorRects(for: self)
      updatePointer(convert(e.locationInWindow, from: nil), pressed: false)
      if selectingAgain {
        selectingAgain = false
        submit(rect)
      }
      return
    }
    guard let start = origin else { return }
    mouseDragged(with: e)
    origin = nil
    let end = convert(e.locationInWindow, from: nil)
    if mode == .area, hypot(start.x - end.x, start.y - end.y) < 3,
      let hit = targets.first(where: { $0.contains(start) })
    {
      rect = hit
    }
    if rect.width > 6 && rect.height > 6 {
      submit(rect)
    } else {
      rect = .zero
      needsDisplay = true
    }
  }
  private func submit(_ region: CGRect) {
    guard let w = window, let s = w.screen else { return }
    if mode == .area, let display, AreaDisplay(s) != display {
      ShotSession.shared.stop()
      return
    }
    ShotSession.shared.selected(w.convertToScreen(region), mode, display: display, local: region)
  }
  func reuse() {
    guard mode == .area, origin == nil, drag == nil else { return }
    guard let last else {
      noArea = true
      needsDisplay = true
      return
    }
    submit(last)
  }
  override func rightMouseDown(with e: NSEvent) { ShotSession.shared.stop() }
  override func keyDown(with e: NSEvent) {
    if e.keyCode == 53 {
      ShotSession.shared.stop()
      return
    }
    guard !editing, mode == .area, !e.isARepeat,
      e.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
    else { return }
    if e.keyCode == 36 && adjust && drag == nil {
      submit(rect)
      return
    }
    if e.charactersIgnoringModifiers?.lowercased() == "d"
      || (e.keyCode == 2 && e.charactersIgnoringModifiers?.isEmpty != false)
    {
      ShotSession.shared.reuseUnderPointer()
    }
  }
  override func draw(_ dirtyRect: NSRect) {
    if let frozen {
      NSGraphicsContext.current?.cgContext.draw(frozen, in: bounds)
    }
    NSColor.black.withAlphaComponent(0.32).setFill()
    let shade = NSBezierPath(rect: bounds)
    shade.windingRule = .evenOdd
    if !rect.isEmpty { shade.append(NSBezierPath(rect: rect)) }
    shade.fill()
    if rect.width > 0 {
      NSColor.systemBlue.setStroke()
      let path = NSBezierPath(rect: rect)
      path.lineWidth = 3.5
      path.stroke()
    }
    if editing {
      NSColor.systemBlue.setFill()
      for c in AreaDrag.corners(rect) { CGRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10).fill() }
      return
    }
    if adjust {
      NSColor.systemTeal.setFill()
      for c in AreaDrag.corners(rect) {
        NSBezierPath(ovalIn: CGRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10)).fill()
      }
    }
    let dimensions = String(Int(rect.width)) + " × " + String(Int(rect.height))
    let hint: String
    if adjust {
      hint = dimensions + "   ·   拖动移动，拖角缩放"
    } else if origin != nil {
      hint = dimensions
    } else if mode == .window {
      hint = "点击目标窗口"
    } else if mode == .long {
      hint = "框选滚动区域"
    } else if !targets.isEmpty {
      hint = "单击截窗口 · 拖动框选" + (last == nil ? "" : " · D 复用")
    } else if last != nil {
      hint = "拖动框选    ·    D 复用上次区域"
    } else {
      hint = noArea ? "此屏幕暂无可复用区域，请重新框选" : "拖动框选，下次按 D 复用"
    }
    let t = hint + "    ·    Esc 取消"
    let hasButton = last != nil && origin == nil
    let s = NSAttributedString(
      string: t,
      attributes: [
        .font: NSFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: NSColor.white,
      ])
    let r = CGRect(
      x: bounds.midX - s.size().width / 2 - 14 - (hasButton ? 31 : 0), y: bounds.maxY - 98,
      width: s.size().width + 28 + (hasButton ? 62 : 0),
      height: 36)
    NSColor.black.withAlphaComponent(0.8).setFill()
    NSBezierPath(roundedRect: r, xRadius: 11, yRadius: 11).fill()
    s.draw(at: CGPoint(x: r.minX + 14, y: r.minY + 9))
    control = .zero
    if hasButton {
      control = CGRect(x: r.maxX - 62, y: r.minY + 5, width: 55, height: 26)
      NSColor(white: 1, alpha: 0.2).setFill()
      NSBezierPath(roundedRect: control, xRadius: 7, yRadius: 7).fill()
      (adjust ? "截取" : "微调" as NSString).draw(
        at: CGPoint(x: control.minX + 14, y: control.minY + 5),
        withAttributes: [
          .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white,
        ])
    }
  }
}
private final class CanvasView: NSView, NSTextFieldDelegate {
  private var input: NSTextField?
  private var anchor = CGPoint.zero
  func finishText(_ commit: Bool = true) {
    guard let field = input else { return }
    input = nil
    let value = field.stringValue
    field.delegate = nil
    field.removeFromSuperview()
    if commit && !value.isEmpty && marks.count < 500 {
      marks.append(
        Ink(
          mode: .text, points: [anchor], text: String(value.prefix(300)), hue: hue,
          fontSize: fontSize, bold: bold))
      needsDisplay = true
    }
  }
  func controlTextDidEndEditing(_ obj: Notification) { finishText() }
  func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
    if sel == #selector(cancelOperation(_:)) || sel == #selector(insertNewline(_:)) {
      finishText(sel != #selector(cancelOperation(_:)))
      window?.makeFirstResponder(superview)
      return true
    }
    return false
  }
  let base: CGImage, w: Int, h: Int
  var hue = 0, fontSize: CGFloat = 28, solid = false, bold = true
  var maskMode = 1, maskSize = 1
  var thickness: CGFloat = 4
  var arrowStyle: ArrowStyle = .filled
  var mode: InkMode = .arrow
  var marks = [Ink]()
  var draft: Ink?
  override var isFlipped: Bool { true }
  func savePrefs() {
    let d = UserDefaults.standard
    d.set(mode.rawValue, forKey: "shot.pref.mode")
    d.set(hue, forKey: "shot.pref.hue")
    d.set(Double(thickness), forKey: "shot.pref.thickness")
    d.set(arrowStyle.rawValue, forKey: "shot.pref.arrowStyle")
    d.set(Double(fontSize), forKey: "shot.pref.fontSize")
    d.set(bold, forKey: "shot.pref.bold")
    d.set(solid, forKey: "shot.pref.solid")
    d.set(maskMode, forKey: "shot.pref.maskMode")
    d.set(maskSize, forKey: "shot.pref.maskSize")
  }
  private func loadPrefs() {
    let d = UserDefaults.standard
    if let raw = d.string(forKey: "shot.pref.mode"), let m = InkMode(rawValue: raw) { mode = m }
    if d.object(forKey: "shot.pref.hue") != nil {
      let v = d.integer(forKey: "shot.pref.hue")
      if Ink.palette.indices.contains(v) { hue = v }
    }
    if d.object(forKey: "shot.pref.thickness") != nil {
      let v = d.double(forKey: "shot.pref.thickness")
      if [2.0, 4.0, 5.0, 10.0].contains(v) { thickness = CGFloat(v) }
    }
    if let raw = d.string(forKey: "shot.pref.arrowStyle"), let s = ArrowStyle(rawValue: raw) {
      arrowStyle = s
    }
    if d.object(forKey: "shot.pref.fontSize") != nil {
      let v = d.double(forKey: "shot.pref.fontSize")
      if [18.0, 28.0, 42.0].contains(v) { fontSize = CGFloat(v) }
    }
    if d.object(forKey: "shot.pref.bold") != nil { bold = d.bool(forKey: "shot.pref.bold") }
    if d.object(forKey: "shot.pref.solid") != nil { solid = d.bool(forKey: "shot.pref.solid") }
    if d.object(forKey: "shot.pref.maskMode") != nil {
      let v = d.integer(forKey: "shot.pref.maskMode")
      if (0...2).contains(v) { maskMode = v }
    }
    if d.object(forKey: "shot.pref.maskSize") != nil {
      let v = d.integer(forKey: "shot.pref.maskSize")
      if (0...2).contains(v) { maskSize = v }
    }
  }
  init(_ image: CGImage, _ doc: ShotDocument) {
    base = image
    w = doc.width
    h = doc.height
    super.init(frame: .zero)
    loadPrefs()
  }
  required init?(coder: NSCoder) { nil }
  private static func toolCursor(_ mode: InkMode, thickness: CGFloat, maskMode: Int) -> NSCursor {
    switch mode {
    case .text: return .iBeam
    case .step: return .pointingHand
    case .pen:
      let d = max(8, min(20, thickness + 6))
      let size = NSSize(width: d + 4, height: d + 4)
      let img = NSImage(size: size, flipped: false) { _ in
        let r = CGRect(x: 2, y: 2, width: d, height: d)
        let p = NSBezierPath(ovalIn: r)
        NSColor.white.withAlphaComponent(0.9).setStroke()
        p.lineWidth = 2.4
        p.stroke()
        NSColor.black.withAlphaComponent(0.85).setStroke()
        p.lineWidth = 1.1
        p.stroke()
        return true
      }
      return NSCursor(image: img, hotSpot: NSPoint(x: size.width / 2, y: size.height / 2))
    case .mask:
      let size = NSSize(width: 18, height: 18)
      let img = NSImage(size: size, flipped: false) { _ in
        let r = CGRect(x: 3, y: 3, width: 12, height: 12)
        let p = NSBezierPath(roundedRect: r, xRadius: 2, yRadius: 2)
        if maskMode != 0 { p.setLineDash([3, 2], count: 2, phase: 0) }
        NSColor.white.withAlphaComponent(0.95).setStroke()
        p.lineWidth = 2.6
        p.stroke()
        NSColor.black.withAlphaComponent(0.9).setStroke()
        p.lineWidth = 1.2
        p.stroke()
        return true
      }
      return NSCursor(image: img, hotSpot: NSPoint(x: 9, y: 9))
    default: return .crosshair
    }
  }
  override func resetCursorRects() {
    addCursorRect(bounds, cursor: Self.toolCursor(mode, thickness: thickness, maskMode: maskMode))
  }
  override func draw(_ dirtyRect: NSRect) {
    guard let ctx = NSGraphicsContext.current?.cgContext else { return }
    ctx.saveGState()
    ctx.translateBy(x: 0, y: bounds.height)
    ctx.scaleBy(x: 1, y: -1)
    ctx.draw(base, in: bounds)
    ctx.restoreGState()
    ctx.saveGState()
    ctx.scaleBy(x: bounds.width / CGFloat(w), y: bounds.height / CGFloat(h))
    for m in marks where m.mode != .mask { m.paint(ctx) }
    if let draft, draft.mode != .mask { draft.paint(ctx) }
    for m in marks where m.mode == .mask { m.paint(ctx) }
    if let draft, draft.mode == .mask {
      if maskMode != 0 && draft.texture == nil, let a = draft.points.first, let b = draft.points.last {
        let box = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
        ctx.saveGState()
        ctx.setStrokeColor(NSColor.systemBlue.cgColor)
        ctx.setLineDash(phase: 0, lengths: [6, 4])
        ctx.setLineWidth(2)
        ctx.stroke(box)
        ctx.restoreGState()
      } else {
        draft.paint(ctx)
      }
    }
    ctx.restoreGState()
  }
  func point(_ e: NSEvent) -> CGPoint {
    let p = convert(e.locationInWindow, from: nil)
    return CGPoint(x: p.x * CGFloat(w) / bounds.width, y: p.y * CGFloat(h) / bounds.height)
  }
  override func mouseDown(with e: NSEvent) {
    guard !ShotSession.shared.busyDrawing else { return }
    finishText()
    let a = point(e)
    guard marks.count < 500 else {
      NSSound.beep()
      return
    }
    if mode == .text {
      guard let host = superview else { return }
      let p = host.convert(e.locationInWindow, from: nil)
      let width = min(240, host.bounds.width)
      let field = NSTextField(
        frame: NSRect(
          x: min(max(0, p.x), host.bounds.width - width),
          y: min(max(0, p.y - (host.isFlipped ? 0 : 26)), host.bounds.height - 26),
          width: width, height: 26))
      field.placeholderString = "输入文字，回车确认"
      field.delegate = self
      anchor = a
      input = field
      host.addSubview(field)
      window?.makeFirstResponder(field)
      return
    }
    let index = mode == .step ? String(marks.filter { $0.mode == .step }.count + 1) : ""
    draft = Ink(
      mode: mode, points: [a, a], text: index, thickness: thickness, style: arrowStyle, hue: hue,
      solid: solid)
  }
  override func mouseDragged(with e: NSEvent) {
    if mode == .pen {
      if (draft?.points.count ?? 0) < 8192 { draft?.points.append(point(e)) }
    } else {
      draft?.points[1] = point(e)
      if draft?.mode == .mask && maskMode != 0 {
        draft?.obscure(base, w, h, block: [12, 24, 40][maskSize], blur: maskMode == 2)
      }
    }
    needsDisplay = true
  }
  override func mouseUp(with e: NSEvent) {
    mouseDragged(with: e)
    if var draft {
      if draft.mode == .mask && maskMode != 0 {
        draft.obscure(base, w, h, block: [12, 24, 40][maskSize], blur: maskMode == 2)
      }
      marks.append(draft)
    }
    draft = nil
    needsDisplay = true
  }
}
private final class EditWindow: NSWindow {
  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown && resultCommand(self, event) { return }
    super.sendEvent(event)
  }
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    resultCommand(self, event) || super.performKeyEquivalent(with: event)
  }
  override func cancelOperation(_ sender: Any?) { if isMovable { performClose(sender) } }
}
final class ShotSession: NSObject, ObservableObject, NSWindowDelegate {
  static let shared = ShotSession()
  @Published var message = ""
  @Published var needsPermission = false
  var dismiss: (() -> Void)?
  private let worker = DispatchQueue(label: "fangcun.image", qos: .userInitiated)
  private var overlays = [NSWindow](), pins = [NSWindow]()
  private var editor: NSWindow?, canvas: CanvasView?, doc: ShotDocument?, floating: NSPanel?
  private var label: NSTextField?, notice: NSTextField?
  private var generation = 0, active = false, processing = false, finishing = false
  var isCapturing: Bool { active }
  private var scrollRect = CGRect.zero, started = Date(), timer: Timer?
  private var source: DispatchSourceMemoryPressure?
  private var pressured = false
  func watchMemory(_ reduce: @escaping () -> Void) {
    let monitor = DispatchSource.makeMemoryPressureSource(
      eventMask: [.normal, .warning, .critical], queue: .main)
    monitor.setEventHandler { [weak self] in
      guard let self, let src = self.source else { return }
      self.pressured = !src.data.contains(.normal)
      if self.pressured {
        reduce()
        self.windowRects = []
        for panel in self.overlays {
          if let area = panel.contentView as? SelectRegion {
            area.targets.removeAll()
            if panel !== NSApp.keyWindow
              && panel.screen?.frame.contains(NSEvent.mouseLocation) != true
            {
              area.frozen = nil
              area.needsDisplay = true
            }
          }
        }
        if self.timer != nil { self.finishScroll() }
      }
    }
    source = monitor
    monitor.resume()
  }
  private var displayHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }
  private func flip(_ r: CGRect) -> CGRect {
    CGRect(x: r.minX, y: displayHeight - r.maxY, width: r.width, height: r.height)
  }
  func reuseUnderPointer() {
    let p = NSEvent.mouseLocation
    guard let w = overlays.first(where: { $0.frame.contains(p) }),
      let view = w.contentView as? SelectRegion
    else { return }
    view.reuse()
  }
  private func hideSelections() {
    for w in overlays { w.orderOut(nil) }
    overlays = []
  }
  func stop() {
    generation += 1
    active = false
    processing = false
    finishing = false
    timer?.invalidate()
    timer = nil
    hideSelections()
    windowRects = []
    resultView = nil
    pendingMarks = nil
    toolHost = nil
    styleHost = nil
    editor?.delegate = nil
    editor?.orderOut(nil)
    editor = nil
    canvas = nil
    doc = nil
    floating?.orderOut(nil)
    floating = nil
    label = nil
    notice = nil
  }
  func begin(_ mode: ShotMode, shortcut: Bool = false) {
    if let editor {
      editor.makeKeyAndOrderFront(nil)
      return
    }
    guard !active else { return }
    message = ""
    needsPermission = false
    guard CGPreflightScreenCaptureAccess() else {
      needsPermission = true
      message = "需允许方寸录制屏幕，授权后重新打开方寸。"
      if !UserDefaults.standard.bool(forKey: "capture.requested") {
        UserDefaults.standard.set(true, forKey: "capture.requested")
        if CGRequestScreenCaptureAccess() && CGPreflightScreenCaptureAccess() {
          needsPermission = false
          begin(mode, shortcut: shortcut)
          return
        }
      }
      showProblem(message)
      return
    }
    active = true
    generation += 1
    let token = generation
    let screen =
      NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    // Keep the current responder and transient menus alive until the hotkey snapshot completes.
    if !shortcut { dismiss?() }
    DispatchQueue.main.asyncAfter(deadline: .now() + (shortcut ? 0 : 0.12)) { [self] in
      guard token == generation else { return }
      if mode == .area, let screen {
        freeze(screen, token, shortcut)
      } else {
        presentSelections(mode, screen, token, [:])
      }
    }
  }
  private var windowRects = [CGRect]()
  private func windowSnapshot() -> [CGRect] {
    guard !pressured, UserDefaults.standard.object(forKey: "shot.autoWindow") as? Bool != false
    else { return [] }
    let list =
      CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
      as? [[String: Any]] ?? []
    return list.prefix(192).compactMap { row -> CGRect? in
      guard let layer = row[kCGWindowLayer as String] as? Int, layer >= 0,
        layer <= Int(NSWindow.Level.popUpMenu.rawValue),
        (row[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
        let raw = row[kCGWindowBounds as String] as? NSDictionary,
        let box = CGRect(dictionaryRepresentation: raw),
        box.width > 24, box.height > 20
      else { return nil }
      return flip(box)
    }
  }
  private func freeze(_ screen: NSScreen, _ token: Int, _ shortcut: Bool) {
    windowRects = windowSnapshot()
    let screens = [screen] + NSScreen.screens.filter { $0 != screen }
    var frames = [String: CGImage]()
    var budget = pressured ? 10_000_000 : 28_000_000
    func next(_ i: Int) {
      guard generation == token else { return }
      if i == screens.count {
        if shortcut { dismiss?() }
        presentSelections(.area, screen, token, frames)
        return
      }
      let s = screens[i]
      guard let display = AreaDisplay(s) else {
        next(i + 1)
        return
      }
      let pixels = Int(s.frame.width * s.frame.height * display.scale * display.scale)
      if i > 0 && (pixels > budget || pressured) {
        next(i + 1)
        return
      }
      budget -= pixels
      capture(flip(s.frame), token) { image in
        frames[display.id] = image
        next(i + 1)
      }
    }
    next(0)
  }
  private func presentSelections(
    _ mode: ShotMode, _ screen: NSScreen?, _ token: Int,
    _ frames: [String: CGImage]
  ) {
    do {
      guard token == self.generation else { return }
      if mode == .screen, let screen {
        self.selected(screen.frame, mode)
        return
      }
      NSApp.activate(ignoringOtherApps: true)
      for s in NSScreen.screens {
        let w = SelectionWindow(
          contentRect: s.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.level = .screenSaver
        w.isReleasedWhenClosed = false
        w.backgroundColor = .clear
        w.isOpaque = false
        w.hasShadow = false
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        w.hidesOnDeactivate = false
        let v = SelectRegion(
          mode, CGRect(origin: .zero, size: s.frame.size), display: AreaDisplay(s))
        if let id = v.display?.id { v.frozen = frames[id] }
        w.contentView = v
        if mode == .area && v.frozen != nil { v.prepareWindows(windowRects) }
        w.orderFrontRegardless()
        self.overlays.append(w)
        if s == screen {
          w.makeKey()
          w.makeFirstResponder(v)
        }
      }
    }
  }
  private func showProblem(_ reason: String) {
    message = reason
    let alert = NSAlert()
    alert.messageText = "方寸 · 截图"
    alert.informativeText = reason
    alert.addButton(withTitle: "知道了")
    if needsPermission { alert.addButton(withTitle: "打开设置") }
    if alert.runModal() == .alertSecondButtonReturn { access() }
  }
  func access() {
    NSWorkspace.shared.open(
      URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
  }
  @MainActor static func windowImage(_ id: UInt32) async throws -> CGImage {
    let content = try await SCShareableContent.excludingDesktopWindows(
      true, onScreenWindowsOnly: true)
    guard let w = content.windows.first(where: { $0.windowID == id }) else {
      throw ShotError.failed
    }
    let f = SCContentFilter(desktopIndependentWindow: w)
    let c = SCStreamConfiguration()
    c.width = Int(w.frame.width * CGFloat(f.pointPixelScale))
    c.height = Int(w.frame.height * CGFloat(f.pointPixelScale))
    guard c.width * c.height <= 40_000_000 else { throw ShotError.large }
    c.showsCursor = false
    c.ignoreShadowsSingleWindow = true
    return try await SCScreenshotManager.captureImage(contentFilter: f, configuration: c)
  }
  func windowAt(_ point: CGPoint) {
    guard !overlays.isEmpty else { return }
    let p = CGPoint(x: point.x, y: displayHeight - point.y)
    hideSelections()
    let windows =
      CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
      as? [[String: Any]] ?? []
    guard
      let id = windows.first(where: { w in
        guard w[kCGWindowLayer as String] as? Int == 0,
          let d = w[kCGWindowBounds as String] as? NSDictionary,
          let frame = CGRect(dictionaryRepresentation: d)
        else { return false }
        return frame.contains(p)
      })?[kCGWindowNumber as String] as? UInt32
    else {
      stop()
      showProblem("未找到可截取的窗口")
      return
    }
    let token = generation
    Task { @MainActor in
      do {
        let image = try await Self.windowImage(id)
        if self.generation == token { self.edit(ShotDocument(image)) }
      } catch {
        if self.generation == token {
          self.stop()
          self.showProblem(error.localizedDescription)
        }
      }
    }
  }
  func selected(_ rect: CGRect, _ mode: ShotMode, display: AreaDisplay? = nil, local: CGRect? = nil)
  {
    let token = generation
    if mode == .area, let display, let local,
      let panel = overlays.first(where: { ($0.contentView as? SelectRegion)?.display == display }),
      let area = panel.contentView as? SelectRegion, let frame = area.frozen
    {
      let sx = CGFloat(frame.width) / display.size.width
      let sy = CGFloat(frame.height) / display.size.height
      let crop = CGRect(
        x: local.minX * sx, y: (display.size.height - local.maxY) * sy,
        width: local.width * sx, height: local.height * sy
      ).integral
      guard let image = frame.cropping(to: crop) else {
        stop()
        return
      }
      display.save(local)
      inline(image, panel, area, local)
      return
    }
    let livePanel = mode == .area ? overlays.first(where: { $0.frame.contains(rect) }) : nil
    hideSelections()
    let r = flip(rect)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
      guard token == self.generation else { return }
      if let display,
        !NSScreen.screens.contains(where: { AreaDisplay($0) == display && $0.frame.contains(rect) })
      {
        self.stop()
        return
      }
      self.capture(r, token) { im in
        if mode == .area, let display, let local { display.save(local) }
        if let panel = livePanel, let area = panel.contentView as? SelectRegion, let local {
          self.inline(im, panel, area, local)
          return
        }
        let doc = ShotDocument(im)
        if mode == .long { self.startScroll(doc, rect) } else { self.edit(doc) }
      }
    }
  }
  private func capture(_ rect: CGRect, _ token: Int, _ action: @escaping (CGImage) -> Void) {
    guard #available(macOS 15.2, *) else {
      stop()
      showProblem("需要 macOS 15.2 或更新版本")
      return
    }
    SCScreenshotManager.captureImage(in: rect) { image, error in
      DispatchQueue.main.async {
        guard token == self.generation else { return }
        guard let image else {
          if self.timer != nil {
            self.processing = false
            self.message = "采集已中断，保留已截部分"
            self.finishScroll()
          } else {
            self.stop()
            self.showProblem(error?.localizedDescription ?? "捕获失败")
          }
          return
        }
        action(image)
      }
    }
  }
  private func startScroll(_ d: ShotDocument, _ rect: CGRect) {
    doc = d
    scrollRect = flip(rect)
    started = Date()
    let screen = NSScreen.screens.first { $0.frame.intersects(rect) }?.visibleFrame ?? rect
    let panel = NSPanel(
      contentRect: CGRect(x: 0, y: 0, width: 354, height: 50),
      styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView], backing: .buffered,
      defer: false)
    let y = rect.minY - 58 >= screen.minY ? rect.minY - 58 : rect.maxY + 6
    guard y + 50 <= screen.maxY, rect.height >= 80, rect.width >= 80 else {
      stop()
      showProblem("请框选滚动内容，并在上方或下方预留 60 点给结束按钮。")
      return
    }
    panel.setFrameOrigin(
      CGPoint(x: min(screen.maxX - 354, max(screen.minX, rect.midX - 177)), y: y))
    panel.titleVisibility = .hidden
    panel.titlebarAppearsTransparent = true
    panel.isMovable = false
    panel.hidesOnDeactivate = false
    panel.level = .floating
    panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
    let text = NSTextField(labelWithString: "在选区内缓慢向下滚动")
    text.frame = CGRect(x: 10, y: 14, width: 208, height: 21)
    panel.contentView?.addSubview(text)
    label = text
    for (i, pair) in [("完成", #selector(finishScroll)), ("取消", #selector(cancelScroll))].enumerated()
    {
      let b = NSButton(title: pair.0, target: self, action: pair.1)
      b.frame = CGRect(x: 218 + i * 65, y: 10, width: 64, height: 30)
      panel.contentView?.addSubview(b)
    }
    floating = panel
    panel.orderFrontRegardless()
    let timer = Timer(timeInterval: 0.52, repeats: true) { [weak self] _ in self?.stepScroll() }
    self.timer = timer
    RunLoop.main.add(timer, forMode: .common)
  }
  @objc private func cancelScroll() { stop() }
  private func stepScroll() {
    guard resultView == nil, !processing, let d = doc else { return }
    if Date().timeIntervalSince(started) > 180 || pressured {
      finishScroll()
      return
    }
    let token = generation
    processing = true
    capture(scrollRect, token) { im in
      self.worker.async {
        let result = Result { try autoreleasepool { try d.append(im) } }
        DispatchQueue.main.async {
          guard token == self.generation else { return }
          self.processing = false
          switch result {
          case .success:
            self.label?.stringValue = "已拼接 " + String(d.count) + " 段 · " + String(d.height) + " px"
          case .failure(let e):
            self.message = e.localizedDescription
            self.finishScroll()
            return
          }
          if self.finishing { self.finishScroll() }
        }
      }
    }
  }
  @objc private func finishScroll() {
    if processing {
      finishing = true
      return
    }
    timer?.invalidate()
    timer = nil
    floating?.orderOut(nil)
    floating = nil
    if let doc { edit(doc) }
  }
  func edit(_ d: ShotDocument) {
    doc = d
    active = true
    let token = generation
    let budget = pressured ? 1_200_000 : 4_000_000
    worker.async {
      let preview = try? autoreleasepool { try d.composite([], limit: budget, thumbnail: true) }
      DispatchQueue.main.async {
        guard token == self.generation else { return }
        if let preview {
          self.openEditor(d, preview)
        } else {
          self.showProblem("无法创建预览，可直接保存原图。")
          self.save()
        }
      }
    }
  }
  private func inline(_ image: CGImage, _ panel: NSWindow, _ area: SelectRegion, _ region: CGRect) {
    for w in overlays where w !== panel { w.orderOut(nil) }
    overlays.removeAll()
    area.editing = true
    area.rect = region
    area.needsDisplay = true
    let d = ShotDocument(image)
    doc = d
    let view = CanvasView(image, d)
    if let (old, marks) = pendingMarks {
      let dx = (old.minX - region.minX) * CGFloat(d.width) / region.width
      let dy = (region.maxY - old.maxY) * CGFloat(d.height) / region.height
      view.marks = marks.map { mark in
        var next = mark
        next.points = mark.points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
        return next
      }
    }
    pendingMarks = nil
    view.frame = region
    canvas = view
    editor = panel
    area.addSubview(view)
    area.moving = true
    let width = min(area.bounds.width - 12, CGFloat(576))
    let x = max(6, min(region.midX - width / 2, area.bounds.width - width - 6))
    let y = region.minY > 86 ? region.minY - 48 : min(area.bounds.height - 46, region.maxY + 7)
    let host = NSVisualEffectView(frame: CGRect(x: x, y: max(6, y), width: width, height: 40))
    host.material = .popover
    host.state = .active
    host.wantsLayer = true
    host.layer?.cornerRadius = 10
    host.layer?.masksToBounds = true
    area.addSubview(host)
    let header = NSTextField(
      labelWithString: "  " + String(d.width) + " × " + String(d.height) + " px")
    let strip = NSView()
    strip.wantsLayer = true
    strip.layer?.backgroundColor = NSColor.systemBlue.cgColor
    strip.layer?.cornerRadius = 5
    let adjust = NSSlider(
      value: 0, minValue: 0, maxValue: 32, target: self, action: #selector(rounding(_:)))
    adjust.frame = CGRect(x: 140, y: 3, width: 88, height: 20)
    adjust.controlSize = .small
    adjust.toolTip = "调整导出图片圆角"
    let shadow = NSButton(checkboxWithTitle: "阴影", target: self, action: #selector(shadowing(_:)))
    shadow.contentTintColor = .white
    shadow.frame = CGRect(x: 235, y: 2, width: 62, height: 22)
    shadow.attributedTitle = NSAttributedString(
      string: "阴影", attributes: [.foregroundColor: NSColor.white])

    header.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    header.textColor = .white
    header.drawsBackground = true
    header.backgroundColor = .systemBlue
    let maxX = max(4, area.bounds.width - 305)
    strip.frame = CGRect(
      x: min(maxX, region.minX), y: min(area.bounds.height - 26, region.maxY + 5), width: 300,
      height: 26)
    if strip.frame.intersects(host.frame) { strip.frame.origin.y = max(2, host.frame.minY - 31) }
    header.frame = CGRect(x: 2, y: 4, width: 136, height: 18)
    header.lineBreakMode = .byTruncatingTail
    strip.addSubview(header)
    strip.addSubview(adjust)
    strip.addSubview(shadow)
    area.addSubview(strip)
    notice = header
    configureBar(host, inline: true)
    panel.makeKeyAndOrderFront(nil)
    panel.makeFirstResponder(area)
  }
  @objc private func rounding(_ slider: NSSlider) {
    guard !processing, let canvas, let doc else { return }
    doc.radius = slider.doubleValue
    canvas.wantsLayer = true
    canvas.layer?.masksToBounds = true
    canvas.layer?.cornerRadius = doc.radius * canvas.bounds.width / CGFloat(doc.width)
    notice?.stringValue = "  圆角 " + String(slider.integerValue) + " px"
  }
  @objc private func shadowing(_ button: NSButton) {
    guard !processing else {
      button.state = doc?.shadow == true ? .on : .off
      return
    }
    doc?.shadow = button.state == .on
    notice?.stringValue = button.state == .on ? "  导出带阴影" : "  已关闭阴影"
  }
  @objc private func cancelInline() { stop() }
  private func openEditor(_ d: ShotDocument, _ preview: CGImage) {
    let area = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1000, height: 700)
    let width = min(max(690, CGFloat(d.width) * 0.65), area.width - 30)
    let height = min(max(280, CGFloat(d.height) * 0.6 + 98), area.height - 72)
    let w = EditWindow(
      contentRect: CGRect(x: 0, y: 0, width: width, height: height),
      styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    w.title = "方寸   ·   " + String(d.width) + " × " + String(d.height) + " px"
    w.isReleasedWhenClosed = false
    w.delegate = self
    w.minSize = CGSize(width: 660, height: 270)
    let v = CanvasView(preview, d)
    let scroll = NSScrollView(frame: CGRect(x: 0, y: 34, width: width, height: height - 88))
    scroll.autoresizingMask = [.width, .height]
    scroll.hasVerticalScroller = true
    scroll.hasHorizontalScroller = true
    scroll.allowsMagnification = true
    scroll.maxMagnification = 6
    scroll.minMagnification = 0.1
    let scale = min(1, width / CGFloat(d.width))
    v.frame = CGRect(x: 0, y: 0, width: CGFloat(d.width) * scale, height: CGFloat(d.height) * scale)
    scroll.documentView = v
    w.contentView?.addSubview(scroll)
    v.scroll(.zero)
    let bar = NSView(frame: CGRect(x: 8, y: height - 46, width: width - 16, height: 40))
    bar.autoresizingMask = [.width, .minYMargin]
    w.contentView?.addSubview(bar)
    let info = NSTextField(labelWithString: message.isEmpty ? "选择工具标注" : message)
    info.frame = CGRect(x: 10, y: 7, width: width - 354, height: 20)
    info.autoresizingMask = [.width]
    w.contentView?.addSubview(info)
    notice = info
    canvas = v
    editor = w
    configureBar(bar, inline: false)
    w.center()
    NSApp.activate(ignoringOtherApps: true)
    w.makeKeyAndOrderFront(nil)
  }
  private weak var resultView: SelectionText?
  private weak var toolHost: NSView?, styleHost: NSView?
  private var pendingMarks: (CGRect, [Ink])?
  var busyDrawing: Bool { processing }
  func escape(_ window: NSWindow) -> Bool {
    guard window === editor else { return false }
    if resultView != nil {
      backToInk()
      return true
    }
    if window is SelectionWindow {
      if !reselect(false) { stop() }
      return true
    }
    return false
  }
  @discardableResult func reselect(_ retain: Bool) -> Bool {
    guard let panel = editor as? SelectionWindow, let area = panel.contentView as? SelectRegion
    else { return false }
    guard !processing else { return false }
    if area.frozen == nil {
      stop()
      begin(.area)
      return false
    }
    canvas?.finishText()
    pendingMarks = retain ? (area.rect, canvas?.marks ?? []) : nil
    for v in area.subviews { v.removeFromSuperview() }
    resultView = nil
    canvas = nil
    editor = nil
    doc = nil
    toolHost = nil
    styleHost = nil
    notice = nil
    area.resetSelection()
    overlays = [panel]
    panel.makeFirstResponder(area)
    return true
  }
  @objc private func redrawRegion() { reselect(false) }
  @objc private func moveRegion() {
    backToInk()
    if let area = editor?.contentView as? SelectRegion {
      area.moving = true
      refreshStyles()
    }
  }
  private var tools: [InkMode] { [.frame, .circle, .line, .arrow, .pen, .mask, .text, .step] }
  private final class HoverButton: NSButton {
    var hovered = false { didSet { needsDisplay = true } }
    var isActive = false { didSet { needsDisplay = true } }
    override func updateTrackingAreas() {
      super.updateTrackingAreas()
      for area in trackingAreas { removeTrackingArea(area) }
      addTrackingArea(
        NSTrackingArea(
          rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
          owner: self, userInfo: nil))
    }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func draw(_ dirtyRect: NSRect) {
      if isActive || hovered {
        let fill = isActive
          ? NSColor.controlAccentColor.withAlphaComponent(hovered ? 0.24 : 0.16)
          : NSColor.labelColor.withAlphaComponent(0.11)
        fill.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 3, dy: 3), xRadius: 7, yRadius: 7).fill()
      }
      super.draw(dirtyRect)
    }
  }
  private func iconButton(_ symbol: String, _ title: String, _ action: Selector) -> NSButton {
    let image =
      NSImage(systemSymbolName: symbol, accessibilityDescription: title) ?? NSImage(
        systemSymbolName: "circle", accessibilityDescription: title)!
    let b = HoverButton(image: image, target: self, action: action)
    b.isBordered = false
    b.imageScaling = .scaleProportionallyDown
    b.toolTip = title
    b.setAccessibilityLabel(title)
    b.tag = -1
    return b
  }
  private func configureBar(_ host: NSView, inline: Bool) {
    toolHost = host
    var buttons = [NSButton]()
    let icons = [
      "square", "circle", "line.diagonal", "arrow.up.right", "pencil", "checkerboard.rectangle",
      "textformat", "1.circle",
    ]
    for (i, mode) in tools.enumerated() {
      let b = iconButton(icons[i], mode.rawValue, #selector(pickTool(_:)))
      b.tag = i
      buttons.append(b)
    }
    if inline {
      buttons.append(
        iconButton("arrow.up.and.down.and.arrow.left.and.right", "移动选区", #selector(moveRegion)))
    }
    buttons.append(iconButton("pin.fill", "贴图", #selector(pin)))
    let undo = iconButton("arrow.uturn.backward", "撤销", #selector(undoMark))
    undo.keyEquivalent = "z"
    undo.keyEquivalentModifierMask = .command
    buttons.append(undo)
    buttons.append(iconButton("text.viewfinder", "原图选字 · OCR", #selector(ocr)))
    if inline { buttons.append(iconButton("crop", "重新框选", #selector(redrawRegion))) }
    buttons.append(iconButton("xmark", "取消截图", #selector(cancelInline)))
    buttons.append(iconButton("square.and.arrow.down", "保存图片", #selector(save)))
    let done = iconButton("checkmark", "复制并完成", #selector(copyImage))
    done.keyEquivalent = "\r"
    done.keyEquivalentModifierMask = []
    buttons.append(done)
    let slot = (host.bounds.width - 12) / CGFloat(buttons.count)
    for (i, b) in buttons.enumerated() {
      b.frame = CGRect(x: 6 + CGFloat(i) * slot, y: 4, width: slot, height: 32)
      host.addSubview(b)
    }
    refreshStyles()
  }
  @objc private func pickTool(_ sender: NSButton) {
    guard !processing, let canvas, tools.indices.contains(sender.tag) else { return }
    canvas.finishText()
    backToInk()
    (editor?.contentView as? SelectRegion)?.moving = false
    canvas.mode = tools[sender.tag]
    canvas.savePrefs()
    canvas.window?.invalidateCursorRects(for: canvas)
    refreshStyles()
  }
  private func refreshStyles() {
    styleHost?.removeFromSuperview()
    guard let host = toolHost, let parent = host.superview, let v = canvas else { return }
    let inline = parent is SelectRegion
    let moving = (parent as? SelectRegion)?.moving == true
    let reading = resultView != nil
    for b in host.subviews.compactMap({ $0 as? NSButton }) {
      let active =
        reading
        ? b.action == #selector(ocr)
        : moving
          ? b.action == #selector(moveRegion)
          : (tools.indices.contains(b.tag) && tools[b.tag] == v.mode)
      b.contentTintColor = active ? .controlAccentColor : .labelColor
      (b as? HoverButton)?.isActive = active
      if b.action == #selector(copyImage) { b.toolTip = reading ? "复制选中文字" : "复制并完成" }
    }
    if moving && !reading { return }
    let style = NSVisualEffectView()
    style.material = .popover
    style.state = .active
    style.wantsLayer = true
    style.layer?.cornerRadius = 8
    style.layer?.masksToBounds = true
    let stack = NSStackView()
    stack.spacing = 5
    func choose(_ labels: [String], _ selected: Int, _ tag: Int, _ hint: String) {
      let b = NSSegmentedControl(
        labels: labels, trackingMode: .selectOne, target: self, action: #selector(chooseStyle(_:)))
      b.selectedSegment = selected
      b.controlSize = .small
      b.tag = tag
      b.toolTip = hint
      stack.addArrangedSubview(b)
    }
    if reading {
      for (tag, name) in ["全选", "复制选中", "复制全部", "返回标注"].enumerated() {
        let b = NSButton(title: name, target: self, action: #selector(textAction(_:)))
        b.tag = tag
        b.controlSize = .small
        stack.addArrangedSubview(b)
      }
    } else if v.mode == .mask {
      choose(["遮挡", "马赛克", "模糊"], v.maskMode, 5, "敏感内容请选择不透明遮挡")
      if v.maskMode != 0 {
        choose(["小", "中", "大"], v.maskSize, 6, "像素块大小与模糊程度")
      } else {
        stack.addArrangedSubview(NSTextField(labelWithString: "不透明遮挡"))
      }
    } else {
      for (i, c) in Ink.palette.enumerated() {
        let b = iconButton(
          i == v.hue ? "checkmark.circle.fill" : "circle.fill", ["红", "橙", "蓝", "绿", "白", "黑"][i],
          #selector(color(_:)))
        b.tag = i
        b.contentTintColor = c
        stack.addArrangedSubview(b)
      }
      if v.mode == .text {
        choose(["小", "中", "大"], [18, 28, 42].firstIndex(of: v.fontSize) ?? 1, 2, "文字大小")
        choose(["常规", "加粗"], v.bold ? 1 : 0, 3, "字重")
      } else if v.mode != .step {
        choose(["细", "中", "粗"], [2, 4, 10].firstIndex(of: v.thickness) ?? 1, 0, "线条粗细")
        if v.mode == .arrow {
          choose(
            ArrowStyle.allCases.map { $0.rawValue },
            ArrowStyle.allCases.firstIndex(of: v.arrowStyle) ?? 1, 1, "箭头样式")
        }
        if [.frame, .circle].contains(v.mode) { choose(["描边", "填充"], v.solid ? 1 : 0, 4, "图形填充") }
      }
    }
    let width = min(parent.bounds.width - 8, stack.fittingSize.width + 18)
    let x =
      inline
      ? max(4, min(parent.bounds.width - width - 4, host.frame.midX - width / 2))
      : parent.bounds.width - width - 4
    let y =
      inline
      ? (host.frame.midY < v.frame.midY && host.frame.minY > 36
        ? host.frame.minY - 35 : min(parent.bounds.height - 33, host.frame.maxY + 4)) : 2
    style.frame = CGRect(x: x, y: y, width: width, height: 31)
    stack.frame = CGRect(x: 9, y: 3, width: width - 18, height: 25)
    style.addSubview(stack)
    parent.addSubview(style)
    styleHost = style
    if !inline { style.autoresizingMask = [.minXMargin, .maxYMargin] }
  }
  @objc private func color(_ b: NSButton) {
    canvas?.hue = b.tag
    canvas?.savePrefs()
    refreshStyles()
  }
  @objc private func chooseStyle(_ b: NSSegmentedControl) {
    let i = b.selectedSegment
    guard i >= 0 else { return }
    switch b.tag {
    case 0:
      canvas?.thickness = [2, 4, 10][i]
      if let c = canvas { c.window?.invalidateCursorRects(for: c) }
    case 1: canvas?.arrowStyle = ArrowStyle.allCases[i]
    case 2: canvas?.fontSize = [18, 28, 42][i]
    case 3: canvas?.bold = i == 1
    case 4: canvas?.solid = i == 1
    case 5:
      canvas?.maskMode = i
      if let c = canvas { c.window?.invalidateCursorRects(for: c) }
      refreshStyles()
    case 6: canvas?.maskSize = i
    default: break
    }
    canvas?.savePrefs()
  }
  private func showResult(_ lines: [OCRLine]) {
    guard let canvas, !lines.isEmpty else { return }
    let layer = SelectionText(lines, canvas.bounds, canvas.w, canvas.h)
    canvas.addSubview(layer)
    resultView = layer
    editor?.makeFirstResponder(layer)
    notice?.stringValue = "  拖动选字 · ⌘C"
    refreshStyles()
  }
  @objc private func textAction(_ b: NSButton) {
    guard let layer = resultView else { return }
    if b.tag == 3 {
      backToInk()
      return
    }
    if b.tag != 1 { layer.selectAll(nil) }
    if b.tag != 0 { layer.copyChoice(nil) }
    editor?.makeFirstResponder(layer)
  }
  private func backToInk() {
    resultView?.removeFromSuperview()
    resultView = nil
    if let d = doc {
      notice?.stringValue = "  " + String(d.width) + " × " + String(d.height) + " px"
    }
    editor?.makeFirstResponder(editor?.contentView)
    refreshStyles()
  }
  @objc private func undoMark() {
    canvas?.finishText()
    if !processing && resultView == nil && canvas?.marks.isEmpty == false {
      canvas?.marks.removeLast()
      canvas?.needsDisplay = true
    }
  }
  func windowWillClose(_ note: Notification) {
    guard let w = note.object as? NSWindow else { return }
    if w === editor { stop() } else { pins.removeAll { $0 === w } }
  }
  private func execute<T>(
    _ text: String, _ work: @escaping (ShotDocument, [Ink]) throws -> T,
    _ done: @escaping (T) -> Void
  ) {
    guard !processing, let d = doc else { return }
    let token = generation
    canvas?.finishText()
    let marks = canvas?.marks ?? []
    processing = true
    notice?.stringValue = text
    if !(editor is SelectionWindow) { canvas?.isHidden = true }
    worker.async {
      let result = Result { try autoreleasepool { try work(d, marks) } }
      DispatchQueue.main.async {
        guard token == self.generation else { return }
        self.processing = false
        self.canvas?.isHidden = false
        switch result {
        case .success(let value): done(value)
        case .failure(let e): self.notice?.stringValue = e.localizedDescription + " · 可选择保存"
        }
      }
    }
  }
  @objc private func save() {
    guard !processing else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.png]
    panel.nameFieldStringValue = "方寸-" + String(Int(Date().timeIntervalSince1970)) + ".png"
    let inlinePanel = editor as? SelectionWindow
    inlinePanel?.orderOut(nil)
    let response = panel.runModal()
    inlinePanel?.makeKeyAndOrderFront(nil)
    guard response == .OK, let url = panel.url else {
      if editor == nil { stop() }
      return
    }
    execute("正在分段保存…", { d, m in try d.save(url, m) }) { _ in self.stop() }
  }
  @objc private func copyImage() {
    if let layer = resultView {
      layer.copyChoice(nil)
      return
    }
    let limit = pressured ? 10_000_000 : 24_000_000
    execute(
      "正在复制…",
      { d, m -> Data in
        let im = try d.composite(m, limit: limit)
        guard let data = NSBitmapImageRep(cgImage: im).representation(using: .png, properties: [:])
        else { throw ShotError.failed }
        return data
      }
    ) { data in
      let p = NSPasteboard.general
      p.clearContents()
      if p.setData(data, forType: .png) {
        self.stop()
      } else {
        self.notice?.stringValue = "复制失败，可选择保存"
      }
    }
  }
  @objc private func ocr() {
    if resultView != nil {
      backToInk()
      return
    }
    execute("正在本机识别…", { d, m in try d.recognizeLines(m) }) { text in
      if text.isEmpty {
        self.notice?.stringValue = "未识别到文字"
        return
      }
      self.showResult(text)
    }
  }
  @objc private func pin() {
    guard pins.count < 4 else {
      notice?.stringValue = "请先关闭一张贴图"
      return
    }
    execute("正在生成贴图…", { d, m in try d.composite(m, limit: 1_800_000, thumbnail: true) }) { im in
      let ratio = min(1, 520.0 / Double(im.width), 620.0 / Double(im.height))
      let size = CGSize(width: Double(im.width) * ratio, height: Double(im.height) * ratio)
      let w = NSPanel(
        contentRect: CGRect(origin: .zero, size: size),
        styleMask: [.titled, .closable, .resizable, .nonactivatingPanel], backing: .buffered,
        defer: false)
      w.title = "方寸 · 贴图"
      w.level = .floating
      w.hidesOnDeactivate = false
      w.isReleasedWhenClosed = false
      w.isMovableByWindowBackground = true
      let view = NSImageView(frame: CGRect(origin: .zero, size: size))
      view.imageScaling = .scaleProportionallyUpOrDown
      view.image = NSImage(cgImage: im, size: size)
      w.contentView = view
      w.delegate = self
      w.center()
      w.orderFrontRegardless()
      self.pins.append(w)
      self.stop()
    }
  }
}

struct ScreenshotPanel: View {
  @ObservedObject var m: Model
  @ObservedObject var session = ShotSession.shared
  @AppStorage("shot.autoWindow") private var autoWindow = true
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Label("截图", systemImage: "viewfinder").font(.headline)
        Spacer()
        Button("设置快捷键") {
          m.select(3)
          m.setting = "快捷键"
        }.buttonStyle(.link).tint(fcTint)
      }
      HStack {
        ForEach(ShotMode.allCases, id: \.rawValue) { mode in
          Button {
            session.begin(mode)
          } label: {
            Text(mode.rawValue).frame(maxWidth: .infinity)
          }
        }
      }
      let keys = m.brightness.shades.keys
      if let issue = keys.errors[.area] {
        Text("区域截图 · " + issue).foregroundStyle(.orange).font(.caption)
      } else {
        Text("区域截图 · " + (keys.active[.area]?.label ?? "未设置快捷键"))
          .foregroundStyle(.secondary).font(.caption)
      }
      Toggle("自动识别窗口 · 单击选中，拖动框选", isOn: $autoWindow).toggleStyle(.switch).controlSize(.small)
      if session.needsPermission { Button("打开屏幕录制设置") { session.access() } }
      if !session.message.isEmpty { Text(session.message).foregroundStyle(.orange).font(.caption) }
    }.tile()
  }
}

#if PREVIEW
  extension ShotSession {
    func verifyEditor() {
      let url = URL(fileURLWithPath: "build/view15.png")
      let im = CGImageSourceCreateImageAtIndex(
        CGImageSourceCreateWithURL(url as CFURL, nil)!, 0, nil)!
      let d = ShotDocument(im)
      doc = d
      active = true
      pressured = true
      openEditor(d, try! d.composite([], limit: 1_200_000, thumbnail: true))
      canvas!.marks = [Ink(mode: .mask, points: [CGPoint(x: 12, y: 16), CGPoint(x: 160, y: 70)])]
      undoMark()
      precondition(canvas!.marks.isEmpty)
      canvas!.marks = [
        Ink(
          mode: .arrow,
          points: [
            CGPoint(x: im.width / 2, y: im.height / 2), CGPoint(x: im.width / 4, y: im.height / 3),
          ])
      ]
      canvas!.needsDisplay = true
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
        let v = self.editor!.contentView!
        let image = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: image)
        try! image.representation(using: .png, properties: [:])!.write(
          to: URL(fileURLWithPath: "build/editor29.png"))
        self.pin()
        self.verifyPin(20)
      }
    }
    private func verifyPin(_ n: Int) {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
        if self.pins.isEmpty && n > 0 {
          self.verifyPin(n - 1)
          return
        }
        precondition(self.pins.count == 1 && self.doc == nil)
        self.pins.first!.close()
        precondition(self.pins.isEmpty)
        print("Editor thumbnail, undo, annotate, pin, close PASS")
        NSApp.terminate(nil)
      }
    }
  }
#endif

#if PREVIEW
  extension ShotSession {
    @MainActor func verifyPopup(_ pop: NSPopover) async {
      guard CGPreflightScreenCaptureAccess() else {
        print("No screen access")
        NSApp.terminate(nil)
        return
      }
      try? await Task.sleep(nanoseconds: 400_000_000)
      let content = pop.contentViewController!.view
      let marker = NSBox(frame: CGRect(x: 90, y: 120, width: 96, height: 60))
      marker.boxType = .custom
      marker.fillColor = .magenta
      marker.borderWidth = 0
      content.superview!.addSubview(marker, positioned: .above, relativeTo: nil)
      content.window!.displayIfNeeded()
      let frame = content.window!.convertToScreen(marker.convert(marker.bounds, to: nil))
      let screen = content.window!.screen!
      try? await Task.sleep(nanoseconds: 250_000_000)
      print("shown", pop.isShown, marker.isHidden, screen.frame, frame)
      dismiss = {
        print("shown before dismissal", pop.isShown)
        pop.performClose(nil)
      }
      begin(.area, shortcut: true)
      for _ in 0..<50 where overlays.isEmpty { try? await Task.sleep(nanoseconds: 100_000_000) }
      precondition(!pop.isShown)
      let w = overlays.first { $0.screen == screen }!
      let area = w.contentView as! SelectRegion
      let rect = w.convertFromScreen(frame).insetBy(dx: 10, dy: 10).integral
      let id = area.display!
      let key = "shot.lastArea." + id.id
      let previous = UserDefaults.standard.object(forKey: key)
      print(
        "Window list", area.targets.count, "popover match",
        area.targets.contains(where: { $0.contains(rect) }))
      area.prepareWindows([w.convertToScreen(rect)])
      func click(_ kind: NSEvent.EventType) -> NSEvent {
        NSEvent.mouseEvent(
          with: kind, location: CGPoint(x: rect.midX, y: rect.midY), modifierFlags: [],
          timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
          pressure: 1)!
      }
      area.mouseMoved(with: click(.mouseMoved))
      precondition(area.rect == rect)
      area.mouseDown(with: click(.leftMouseDown))
      area.mouseUp(with: click(.leftMouseUp))
      UserDefaults.standard.set(previous, forKey: key)
      precondition(editor === w && canvas?.frame == rect)
      let bitmap = NSBitmapImageRep(cgImage: canvas!.base)
      let rgb = bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)!.usingColorSpace(
        .sRGB)!
      print("Popover marker", rgb.redComponent, rgb.greenComponent, rgb.blueComponent)
      fflush(stdout)
      guard
        min(rgb.redComponent, rgb.blueComponent) > 0.8
          && min(rgb.redComponent, rgb.blueComponent) - rgb.greenComponent > 0.50
      else {
        print("Failed marker", w.frame, rect, area.frozen?.width ?? -1, area.frozen?.height ?? -1)
        stop()
        exit(3)
      }
      stop()
      print("Self popover preserved after dismissal, inline position PASS")
      NSApp.terminate(nil)
    }
    // Selection and D are tested on controlled panels only.
    @MainActor func verifyReuse() async {
      guard CGPreflightScreenCaptureAccess() else {
        print("Screen access unavailable")
        NSApp.terminate(nil)
        return
      }
      let defaults = UserDefaults.standard
      let screens = NSScreen.screens
      var targets = [NSWindow]()
      defer {
        stop()
        for w in targets { w.orderOut(nil) }
      }
      func wait() async {
        for _ in 0..<50 where overlays.isEmpty { try? await Task.sleep(nanoseconds: 100_000_000) }
      }
      func editorReady() async {
        for _ in 0..<24 where editor == nil { try? await Task.sleep(nanoseconds: 100_000_000) }
        precondition(editor != nil && doc != nil)
      }
      func key(
        _ w: NSWindow, _ key: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = []
      ) {
        let e = NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
          windowNumber: w.windowNumber, context: nil, characters: key,
          charactersIgnoringModifiers: key, isARepeat: false, keyCode: code)!
        w.sendEvent(e)
      }
      var sizes = [String: [Int]]()
      for (index, s) in screens.enumerated() {
        let display = AreaDisplay(s)!
        let keyName = "shot.lastArea." + display.id
        defaults.removeObject(forKey: keyName)
        let before = s.frame
        let target = NSWindow(
          contentRect: CGRect(x: before.midX - 220, y: before.midY - 160, width: 440, height: 320),
          styleMask: .borderless, backing: .buffered, defer: false)
        // Render only the test swatch above any dimming surface without changing display settings.
        target.level = .screenSaver
        target.isReleasedWhenClosed = false
        target.isOpaque = true
        target.backgroundColor = .systemTeal
        target.orderFrontRegardless()
        targets.append(target)
        begin(.area)
        await wait()
        let w = overlays.first { $0.screen == s }!
        let view = w.contentView as! SelectRegion
        precondition(view.last == nil)
        let center = w.convertPoint(fromScreen: CGPoint(x: before.midX, y: before.midY))
        let rect = CGRect(
          x: center.x - 90, y: center.y - 55, width: 160 + CGFloat(index * 18), height: 100
        ).integral
        func mouse(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
          NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        view.mouseDown(with: mouse(.leftMouseDown, rect.origin))
        view.mouseUp(with: mouse(.leftMouseUp, CGPoint(x: rect.maxX, y: rect.maxY)))
        await editorReady()
        precondition(display.last() == rect && editor === w && canvas?.frame == rect)
        let v = canvas!
        let bm = NSBitmapImageRep(cgImage: v.base)
        let color = bm.colorAt(x: bm.pixelsWide / 2, y: bm.pixelsHigh / 2)!.usingColorSpace(.sRGB)!
        print("target pixel", color.redComponent, color.greenComponent, color.blueComponent)
        precondition(color.greenComponent > color.redComponent + 0.15 && color.blueComponent > 0.4)
        view.moving = false
        for tool in InkMode.allCases {
          v.mode = tool
          v.mouseDown(with: mouse(.leftMouseDown, center))
          if tool == .text {
            let entry = view.subviews.compactMap { $0 as? NSTextField }.first(where: {
              $0.isEditable
            })!
            entry.stringValue = "test"
            v.finishText()
          } else {
            v.mouseUp(with: mouse(.leftMouseUp, CGPoint(x: center.x + 22, y: center.y + 12)))
          }
          precondition(v.marks.last?.mode == tool)
        }
        undoMark()
        precondition(v.marks.count == InkMode.allCases.count - 1)
        showResult([OCRLine(text: "方寸 OCR 98765", box: CGRect(x: 0, y: 0, width: v.w, height: v.h))]
        )
        let layer = resultView!
        layer.anchor = (0, 3)
        layer.end = (0, 6)
        precondition(layer.selection == "OCR" && layer.superview === v)
        key(w, "a", 0, .command)
        precondition(layer.selection == "方寸 OCR 98765")
        backToInk()
        precondition(resultView == nil)
        print("OCR selection and command-A PASS")
        let toolbar = view.subviews.compactMap { $0 as? NSVisualEffectView }.first!
        precondition(view.bounds.contains(toolbar.frame))
        guard let host = toolHost else { preconditionFailure() }
        let buttons = host.subviews.compactMap { $0 as? NSButton }
        precondition(buttons.count == 16)
        pickTool(buttons[3])
        precondition(v.mode == .arrow)
        func styleCount() -> Int {
          styleHost?.subviews.compactMap { $0 as? NSStackView }.first?.arrangedSubviews.compactMap {
            $0 as? NSSegmentedControl
          }.count ?? 0
        }
        precondition(styleCount() == 2)
        if index == 0 {
          let box = host.frame.union(styleHost!.frame)
          let bitmap = view.bitmapImageRepForCachingDisplay(in: box)!
          view.cacheDisplay(in: box, to: bitmap)
          try! bitmap.representation(using: .png, properties: [:])!.write(
            to: URL(fileURLWithPath: "build/toolbar216.png"))
        }
        pickTool(buttons[4])
        precondition(v.mode == .pen && styleCount() == 1)
        pickTool(buttons[5])
        precondition(v.mode == .mask && styleCount() == 1)
        let edge = AreaDrag(rect, at: CGPoint(x: rect.minX, y: rect.midY))!.updated(
          CGPoint(x: rect.minX + 10, y: rect.midY + 25), in: view.bounds)
        precondition(edge.width == rect.width - 10 && edge.height == rect.height)
        precondition(view.hitTest(CGPoint(x: rect.minX + 1, y: rect.midY)) === view)
        print("16 icons, edge resize and tool-specific controls PASS")

        print("In-place drawing, inline text, undo, toolbar PASS", toolbar.frame)
        fflush(stdout)
        sizes[display.id] = [doc!.width, doc!.height]
        print("Selection", index, doc!.width, doc!.height)
        let changed = AreaDisplay(id: display.id, size: display.size, scale: display.scale + 1)
        precondition(changed.last() == nil)
        let bounds = CGRect(origin: .zero, size: before.size)
        let moved = AreaDrag(rect, at: center)!.updated(.zero, in: bounds)
        precondition(moved.origin == .zero && moved.size == rect.size)
        let resized = AreaDrag(rect, at: rect.origin)!.updated(
          CGPoint(x: rect.minX + 15, y: rect.minY + 13), in: bounds)
        precondition(resized.width == rect.width - 15 && resized.height == rect.height - 13)
        key(w, "\u{1B}", 53)
        precondition(editor == nil && active && !view.editing)
        view.mouseDown(with: mouse(.leftMouseDown, rect.origin))
        view.mouseUp(with: mouse(.leftMouseUp, CGPoint(x: rect.maxX, y: rect.maxY)))
        precondition(editor === w && canvas?.marks.isEmpty == true)
        key(w, "\u{1B}", 53)
        key(w, "\u{1B}", 53)
        precondition(editor == nil && !active)
        print("Reselect, second Escape PASS")
      }
      begin(.area)
      await wait()
      let w = overlays.first { $0.frame.contains(NSEvent.mouseLocation) }!
      let v = w.contentView as! SelectRegion
      let display = AreaDisplay(w.screen!)!
      precondition(v.last == display.last())
      key(w, "d", 2, .control)
      precondition(!overlays.isEmpty)
      key(w, "d", 2)
      await editorReady()
      precondition([doc!.width, doc!.height] == sizes[display.id])
      precondition(editor === w)
      print("D to inline PASS", doc!.width, doc!.height, "displays", sizes.count)
      stop()
      begin(.area)
      await wait()
      let a = overlays.first { $0.frame.contains(NSEvent.mouseLocation) }!
      key(a, "\u{1B}", 53)
      precondition(overlays.isEmpty && display.last() != nil)
      for s in screens { defaults.removeObject(forKey: "shot.lastArea." + AreaDisplay(s)!.id) }
      print("Scale change, move, resize, cancel, modifier isolation PASS")
      pressured = true
      begin(.area)
      await wait()
      precondition(overlays.compactMap { ($0.contentView as? SelectRegion)?.frozen }.count == 1)
      precondition(
        overlays.allSatisfy { ($0.contentView as? SelectRegion)?.targets.isEmpty == true })
      stop()
      pressured = false
      print("Pressure fallback: one screen, no window scan PASS")
      NSApp.terminate(nil)
    }
  }
#endif
