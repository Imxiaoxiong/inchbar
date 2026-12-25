import AppKit

@main enum Icon {
  static func main() throws {
    for n in [16, 32, 128, 256, 512] {
      for scale in [1, 2] {
        let px = n * scale
        let rep = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
          samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
          bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)!
        let f = CGFloat(px)
        let path = NSBezierPath(
          roundedRect: NSRect(x: f * 0.07, y: f * 0.07, width: f * 0.86, height: f * 0.86),
          xRadius: f * 0.2, yRadius: f * 0.2)
        NSGradient(
          starting: NSColor(calibratedRed: 0.035, green: 0.12, blue: 0.22, alpha: 1),
          ending: NSColor(calibratedRed: 0.015, green: 0.55, blue: 0.52, alpha: 1))!.draw(
            in: path, angle: 70)
        Glyph.draw(
          NSRect(x: f * 0.17, y: f * 0.17, width: f * 0.66, height: f * 0.66),
          NSColor(calibratedRed: 0.86, green: 1, blue: 0.97, alpha: 1))
        NSColor(calibratedRed: 1, green: 0.77, blue: 0.32, alpha: 1).setFill()
        NSBezierPath(
          ovalIn: NSRect(x: f * 0.622, y: f * 0.6055, width: f * 0.175, height: f * 0.175)
        ).fill()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(n)x\(n)" + (scale == 2 ? "@2x" : "") + ".png"
        try rep.representation(using: .png, properties: [:])!.write(
          to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(name))
      }
    }
  }
}
