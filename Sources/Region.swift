import AppKit

// A selection is stored in display-local points. No pixels, window names or file paths.
struct AreaDisplay: Equatable {
  let id: String
  let size: CGSize
  let scale: CGFloat
  init(id: String, size: CGSize, scale: CGFloat) {
    self.id = id
    self.size = size
    self.scale = scale
  }
  init?(_ screen: NSScreen) {
    guard
      let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32,
      let id = ScreenTarget.uuid(number)
    else { return nil }
    self.init(id: id, size: screen.frame.size, scale: screen.backingScaleFactor)
  }
  private var key: String { "shot.lastArea." + id }
  private func valid(_ r: CGRect) -> Bool {
    [r.minX, r.minY, r.width, r.height].allSatisfy { $0.isFinite } && r.width > 6 && r.height > 6
      && CGRect(origin: .zero, size: size).contains(r)
  }
  func save(_ rect: CGRect, defaults: UserDefaults = .standard) {
    guard valid(rect) else { return }
    let stored = [size.width, size.height, scale, rect.minX, rect.minY, rect.width, rect.height].map
    { Double($0) }
    if stored != defaults.array(forKey: key) as? [Double] { defaults.set(stored, forKey: key) }
  }
  func last(_ defaults: UserDefaults = .standard) -> CGRect? {
    guard let n = defaults.array(forKey: key) as? [Double], n.count == 7, n[0] == size.width,
      n[1] == size.height, n[2] == scale
    else { return nil }
    let rect = CGRect(x: n[3], y: n[4], width: n[5], height: n[6])
    return valid(rect) ? rect : nil
  }
}

struct AreaDrag {
  let start: CGPoint
  let old: CGRect
  let anchor: CGPoint?
  var sideX = false, sideY = false
  static func corners(_ r: CGRect) -> [CGPoint] {
    [
      CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.minY),
      CGPoint(x: r.maxX, y: r.maxY),
    ]
  }
  enum HitKind {
    case cornerNWSE, cornerNESW, edgeX, edgeY, move
  }
  static func hitKind(_ r: CGRect, at p: CGPoint, flipped: Bool = false) -> HitKind? {
    guard let drag = AreaDrag(r, at: p) else { return nil }
    guard drag.anchor != nil else { return .move }
    if drag.sideX { return .edgeX }
    if drag.sideY { return .edgeY }
    let left = p.x < r.midX
    let top = flipped ? (p.y < r.midY) : (p.y > r.midY)
    return (left == top) ? .cornerNWSE : .cornerNESW
  }
  init?(_ r: CGRect, at p: CGPoint) {
    start = p
    old = r
    if let c = Self.corners(r).first(where: { abs(p.x - $0.x) < 7 && abs(p.y - $0.y) < 7 }) {
      anchor = CGPoint(x: 2 * r.midX - c.x, y: 2 * r.midY - c.y)
    } else if r.insetBy(dx: -5, dy: -5).contains(p), min(abs(p.x - r.minX), abs(p.x - r.maxX)) < 5 {
      sideX = true
      anchor = CGPoint(x: p.x < r.midX ? r.maxX : r.minX, y: r.minY)
    } else if r.insetBy(dx: -5, dy: -5).contains(p), min(abs(p.y - r.minY), abs(p.y - r.maxY)) < 5 {
      sideY = true
      anchor = CGPoint(x: r.minX, y: p.y < r.midY ? r.maxY : r.minY)
    } else if r.contains(p) {
      anchor = nil
    } else {
      return nil
    }
  }
  func updated(_ p: CGPoint, in bounds: CGRect) -> CGRect {
    if let a = anchor {
      let x = sideY ? old.maxX : min(bounds.maxX, max(0, p.x.rounded()))
      let y = sideX ? old.maxY : min(bounds.maxY, max(0, p.y.rounded()))
      guard abs(x - a.x) > 6 && abs(y - a.y) > 6 else { return old }
      return CGRect(x: min(x, a.x), y: min(y, a.y), width: abs(x - a.x), height: abs(y - a.y))
    }
    let x = min(bounds.width - old.width, max(0, (old.minX + p.x - start.x).rounded()))
    let y = min(bounds.height - old.height, max(0, (old.minY + p.y - start.y).rounded()))
    return CGRect(origin: CGPoint(x: x, y: y), size: old.size)
  }
}
