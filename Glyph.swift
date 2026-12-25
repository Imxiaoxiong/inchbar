import AppKit

enum Glyph {
  static func draw(_ rect: NSRect, _ color: NSColor, style: Int = 0) {
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    let a = NSAffineTransform()
    a.translateX(by: rect.minX, yBy: rect.minY)
    a.scale(by: rect.width / 20)
    a.concat()
    color.set()
    if style == 2 {
      NSBezierPath(ovalIn: NSRect(x: 4, y: 4, width: 12, height: 12)).fill()
      return
    }
    if style == 1 {
      let arc = NSBezierPath()
      arc.appendArc(withCenter: NSPoint(x: 10, y: 10), radius: 7.6, startAngle: 77, endAngle: 374)
      arc.lineWidth = 2.4
      arc.lineCapStyle = .round
      arc.stroke()
    } else {
      let p = NSBezierPath()
      p.move(to: NSPoint(x: 10.6, y: 17.3))
      p.line(to: NSPoint(x: 6.4, y: 17.3))
      p.curve(
        to: NSPoint(x: 2.4, y: 13.3), controlPoint1: NSPoint(x: 3.9, y: 17.3),
        controlPoint2: NSPoint(x: 2.4, y: 15.8))
      p.line(to: NSPoint(x: 2.4, y: 6.7))
      p.curve(
        to: NSPoint(x: 6.4, y: 2.7), controlPoint1: NSPoint(x: 2.4, y: 4.2),
        controlPoint2: NSPoint(x: 3.9, y: 2.7))
      p.line(to: NSPoint(x: 13.6, y: 2.7))
      p.curve(
        to: NSPoint(x: 17.6, y: 6.7), controlPoint1: NSPoint(x: 16.1, y: 2.7),
        controlPoint2: NSPoint(x: 17.6, y: 4.2))
      p.line(to: NSPoint(x: 17.6, y: 10.0))
      p.lineWidth = 2.25
      p.lineCapStyle = .round
      p.stroke()
      NSBezierPath(
        roundedRect: NSRect(x: 6.6, y: 6.9, width: 6.2, height: 6.2), xRadius: 1.9, yRadius: 1.9
      ).fill()
    }
    NSBezierPath(ovalIn: NSRect(x: 13.7, y: 13.2, width: 5.3, height: 5.3)).fill()
  }
  enum Progress: Equatable {
    case off, unavailable, value(Double)
  }
  private static func ring(_ progress: Progress, color: NSColor, style: Int) {
    let center = NSPoint(x: 9.5, y: 9.5)
    let track = NSBezierPath(ovalIn: NSRect(x: 1.75, y: 1.75, width: 15.5, height: 15.5))
    track.lineWidth = 2.5
    if progress == .unavailable {
      track.setLineDash([3.1, 3.0], count: 2, phase: 0)
      color.withAlphaComponent(0.72).setStroke()
    } else {
      color.withAlphaComponent(0.27).setStroke()
    }
    track.stroke()
    color.set()
    if case let .value(value) = progress, value > 0 {
      if value >= 1 {
        track.stroke()
      } else {
        let arc = NSBezierPath()
        arc.appendArc(withCenter: center, radius: 7.75, startAngle: 90,
                      endAngle: 90 - value * 360, clockwise: true)
        arc.lineWidth = 2.5
        arc.stroke()
      }
    }
    // Keep the status visible even at 0%.
    if style == 0 {
      NSBezierPath(roundedRect: NSRect(x: 6.5, y: 6.5, width: 6, height: 6), xRadius: 1.6, yRadius: 1.6).fill()
    } else {
      let radius: CGFloat = style == 2 ? 4 : 2
      NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius,
                                 width: radius * 2, height: radius * 2)).fill()
    }
  }
  enum Style: Int {
    // Keep the stored defaults and previous explicit circle/dot choices compatible.
    case fangcun = 0, classicRing = 1, classicDot = 2, thin = 3, water = 4, gauge = 5, bars = 6, classic = 7
    static let choices: [Self] = [.thin, .water, .gauge, .fangcun, .bars]
    static let legacy: [Self] = [.classic, .classicRing, .classicDot]
    var title: String {
      switch self {
      case .thin: return "细圆环"
      case .water: return "水位"
      case .gauge: return "仪表"
      case .fangcun: return "方寸"
      case .bars: return "分格"
      case .classic: return "原版方寸"
      case .classicRing: return "原版圆环"
      case .classicDot: return "状态点"
      }
    }
  }

  private static func symbol(_ style: Style, _ progress: Progress, _ color: NSColor) {
    if Style.legacy.contains(style) {
      let original = style == .classic ? 0 : style.rawValue
      if progress == .off {
        draw(NSRect(x: 0, y: 0, width: 19, height: 19), color, style: original)
      } else {
        ring(progress, color: color, style: original)
      }
      return
    }
    let f: CGFloat
    if case .value(let fraction) = progress {
      f = min(1, max(0, fraction))
    } else {
      f = 0
    }
    let missing = progress == .unavailable
    let off = progress == .off
    let center = NSPoint(x: 9.5, y: 9.5)
    func dot(_ p: NSPoint, _ r: CGFloat) {
      color.setFill()
      NSBezierPath(ovalIn: NSRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)).fill()
    }
    func stroke(_ p: NSBezierPath, _ width: CGFloat, alpha: CGFloat = 1, dashed: Bool = false) {
      color.withAlphaComponent(alpha).setStroke()
      p.lineCapStyle = dashed ? .butt : .round
      p.lineWidth = width
      if dashed { p.setLineDash([3, 3], count: 2, phase: 0) }
      p.stroke()
    }
    func track(_ p: NSBezierPath, length: CGFloat, width: CGFloat) {
      stroke(p, width, alpha: missing ? 0.78 : off ? 1 : 0.32, dashed: missing)
      guard f > 0 else { return }
      if f < 1 { p.setLineDash([length * f, length], count: 2, phase: 0) }
      p.lineCapStyle = style == .thin && f > 0.94 ? .butt : .round
      color.setStroke()
      p.stroke()
    }
    switch style {
    case .thin:
      let p = NSBezierPath()
      p.appendArc(withCenter: center, radius: 7.5, startAngle: 90, endAngle: -270, clockwise: true)
      track(p, length: 15 * .pi, width: 2.55)
      if f == 0 && !missing && !off { dot(NSPoint(x: 9.5, y: 17), 1.05) }
    case .water:
      let rim = NSBezierPath(ovalIn: NSRect(x: 1.5, y: 1.5, width: 16, height: 16))
      stroke(rim, 1.65, dashed: missing)
      guard !missing else { return }
      let y = 1.5 + 16 * f
      let h = sqrt(max(0, 64 - pow(y - 9.5, 2)))
      let wave = NSBezierPath()
      wave.move(to: NSPoint(x: 9.5 - h, y: y))
      for (x, dy) in [(9.5 - h, h * 0.193), (9.5, -h * 0.193)] {
        wave.curve(to: NSPoint(x: x + h, y: y),
          controlPoint1: NSPoint(x: x + h / 3, y: y + dy),
          controlPoint2: NSPoint(x: x + 2 * h / 3, y: y + dy))
      }
      if f == 1 {
        color.setFill()
        rim.fill()
      } else if f > 0 {
        let angle = asin(2 * f - 1) * 180 / .pi
        wave.appendArc(withCenter: center, radius: 8, startAngle: angle,
                       endAngle: -180 - angle, clockwise: true)
        wave.close()
        color.setFill()
        wave.fill()
      } else if off {
        let line = NSBezierPath()
        line.move(to: NSPoint(x: 4.5, y: 9.5))
        line.curve(to: NSPoint(x: 14.5, y: 9.5), controlPoint1: NSPoint(x: 8, y: 14),
                   controlPoint2: NSPoint(x: 11, y: 5))
        stroke(line, 1.6)
      }
    case .gauge:
      let pivot = NSPoint(x: 9.5, y: 8.5)
      let p = NSBezierPath()
      p.appendArc(withCenter: pivot, radius: 7.5, startAngle: 219.6, endAngle: -39.6, clockwise: true)
      track(p, length: 15 * .pi * 0.72, width: 2.55)
      if !missing && !off {
        let angle = (219.6 - 259.2 * f) * .pi / 180
        let hand = NSBezierPath()
        hand.move(to: pivot)
        hand.line(to: NSPoint(x: pivot.x + 4.8 * cos(angle), y: pivot.y + 4.8 * sin(angle)))
        stroke(hand, 1.8)
      }
      dot(pivot, 1.6)
    case .fangcun:
      let p = NSBezierPath()
      p.move(to: NSPoint(x: 9.9, y: 17))
      p.line(to: NSPoint(x: 6, y: 17))
      p.appendArc(withCenter: NSPoint(x: 6, y: 13), radius: 4, startAngle: 90, endAngle: 180)
      p.line(to: NSPoint(x: 2, y: 6))
      p.appendArc(withCenter: NSPoint(x: 6, y: 6), radius: 4, startAngle: 180, endAngle: 270)
      p.line(to: NSPoint(x: 13, y: 2))
      p.appendArc(withCenter: NSPoint(x: 13, y: 6), radius: 4, startAngle: 270, endAngle: 360)
      p.line(to: NSPoint(x: 17, y: 10))
      track(p, length: 21.9 + 6 * .pi, width: 2.45)
      dot(NSPoint(x: 15.4, y: 15.35), 2.65)
    case .bars:
      for i in 0..<5 {
        let x = 1.95 + 3.78 * CGFloat(i)
        let fill = min(1, max(0, f * 5 - CGFloat(i)))
        let bar = NSBezierPath()
        bar.move(to: NSPoint(x: x, y: 4.2))
        bar.line(to: NSPoint(x: x, y: 14.8))
        stroke(bar, 2.65, alpha: missing ? 0.78 : off ? 1 : 0.31, dashed: missing)
        if fill > 0 {
          let part = NSBezierPath()
          part.move(to: NSPoint(x: x, y: 4.2))
          part.line(to: NSPoint(x: x, y: 4.2 + 10.6 * fill))
          stroke(part, 2.65)
        }
      }
      if f == 0 && !off && !missing { dot(NSPoint(x: 1.95, y: 4.2), 1.2) }
    default: break
    }
  }

  static func menu(_ color: NSColor, quiet: Bool = false, style: Int = 0, progress: Progress = .off) -> NSImage {
    let image = NSImage(size: NSSize(width: 19, height: 19), flipped: false) { _ in
      symbol(Style(rawValue: style) ?? .fangcun, progress, quiet ? .black : color)
      return true
    }
    image.isTemplate = quiet
    return image
  }
}
