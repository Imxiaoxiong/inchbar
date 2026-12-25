import AppKit

// This layer draws highlights only. It never paints text back into image output.
final class SelectionText: NSView {
  let lines: [OCRLine]
  let width: CGFloat, height: CGFloat
  var anchor = (0, 0), end = (0, 0)
  override var acceptsFirstResponder: Bool { true }
  override var isFlipped: Bool { true }
  init(_ lines: [OCRLine], _ frame: CGRect, _ width: Int, _ height: Int) {
    self.lines = lines
    self.width = CGFloat(width)
    self.height = CGFloat(height)
    super.init(frame: frame)
    autoresizingMask = [.width, .height]
    setAccessibilityLabel("图中文字，拖动选取，双击选词")
  }
  required init?(coder: NSCoder) { nil }
  func viewBox(_ b: CGRect) -> CGRect {
    b.applying(CGAffineTransform(scaleX: bounds.width / width, y: bounds.height / height))
  }
  override func resetCursorRects() {
    for l in lines { addCursorRect(viewBox(l.box), cursor: .iBeam) }
  }
  func location(_ p: CGPoint) -> (Int, Int) {
    let q = CGPoint(x: p.x * width / bounds.width, y: p.y * height / bounds.height)
    var best = CGFloat.infinity
    var index = 0
    for (i, line) in lines.enumerated() {
      let b = line.box
      let distance = hypot(
        max(0, b.minX - q.x, q.x - b.maxX), max(0, b.minY - q.y, q.y - b.maxY) * 2)
      if distance < best {
        best = distance
        index = i
      }
      if best == 0 { break }
    }
    return (index, lines[index].offset(q.x))
  }
  func span(_ i: Int) -> Range<Int>? {
    let a = anchor < end ? anchor : end
    let b = anchor < end ? end : anchor
    guard i >= a.0, i <= b.0 else { return nil }
    let left = i == a.0 ? a.1 : 0
    let right = i == b.0 ? b.1 : lines[i].stops.count - 1
    return left < right ? left..<right : nil
  }
  var selection: String {
    lines.indices.compactMap { i -> String? in
      guard let range = span(i) else { return nil }
      return String(lines[i].text.dropFirst(range.lowerBound).prefix(range.count))
    }.joined(separator: "\n")
  }
  override func draw(_ dirty: CGRect) {
    for (i, l) in lines.enumerated() {
      var r = viewBox(l.box)
      guard r.intersects(dirty) else { continue }
      NSColor.systemBlue.withAlphaComponent(0.5).setFill()
      CGRect(x: r.minX, y: r.maxY, width: r.width, height: 1).fill()
      if let span = span(i) {
        r.origin.x += r.width * l.stops[span.lowerBound]
        r.size.width *= l.stops[span.upperBound] - l.stops[span.lowerBound]
        NSColor.selectedTextBackgroundColor.withAlphaComponent(0.6).setFill()
        r.fill()
      }
    }
  }
  override func mouseDown(with e: NSEvent) {
    window?.makeFirstResponder(self)
    let p = convert(e.locationInWindow, from: nil)
    anchor = location(p)
    end = anchor
    if e.clickCount >= 2 {
      let i = anchor.0
      let s = lines[i].text
      let point = s.index(s.startIndex, offsetBy: min(s.count - 1, anchor.1))
      var match = point..<s.index(after: point)
      s.enumerateSubstrings(in: s.startIndex..<s.endIndex, options: [.byWords, .localized]) {
        _, r, _, stop in
        if r.contains(point) {
          match = r
          stop = true
        }
      }
      anchor = (i, s.distance(from: s.startIndex, to: match.lowerBound))
      end = (i, anchor.1 + s[match].count)
    }
    needsDisplay = true
  }
  override func mouseDragged(with e: NSEvent) {
    end = location(convert(e.locationInWindow, from: nil))
    needsDisplay = true
  }
  override func selectAll(_ sender: Any?) {
    anchor = (0, 0)
    end = (lines.count - 1, lines.last!.text.count)
    needsDisplay = true
  }
  @objc func copyChoice(_ sender: Any?) {
    let text = selection
    guard !text.isEmpty else {
      NSSound.beep()
      return
    }
    let board = NSPasteboard.general
    board.clearContents()
    board.setString(text, forType: .string)
  }
}
