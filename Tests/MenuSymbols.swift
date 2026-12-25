import AppKit

// swiftc Sources/Glyph.swift Tests/MenuSymbols.swift -o build/symbols && build/symbols
@main enum MenuSymbols {
  static func main() throws {
    let styles = Glyph.Style.choices
    let samples: [Glyph.Progress] = [.value(0.65), .value(0.15), .value(0.05), .value(0), .value(1), .unavailable, .off]
    let labels = ["65%", "15%", "5%", "0%", "100%", "无读数", "已关闭"]
    let canvas = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1140, pixelsHigh: 880,
      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0)!
    canvas.size = NSSize(width: 570, height: 440)
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: canvas)
    NSColor.white.setFill()
    NSRect(origin: .zero, size: canvas.size).fill()
    var images = Set<Data>()
    func label(_ text: String, _ x: CGFloat, _ y: CGFloat) {
      let value = NSAttributedString(string: text, attributes: [.foregroundColor: NSColor.darkGray,
        .font: NSFont.systemFont(ofSize: 13, weight: .medium)])
      value.draw(at: NSPoint(x: x - value.size().width / 2, y: y - value.size().height / 2))
    }
    for (index, style) in styles.enumerated() {
      let x = CGFloat(124 + 97 * index)
      label(style.title, x, 411)
      var previous = -1.0
      for progress in [0.0, 0.05, 0.15, 0.65, 1.0] {
        let image = Glyph.menu(.black, style: style.rawValue, progress: .value(progress))
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 38, pixelsHigh: 38,
          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
          colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = image.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(at: .zero, from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        var amount = 0.0
        for yy in 0..<38 {
          for xx in 0..<38 { amount += bitmap.colorAt(x: xx, y: yy)!.alphaComponent }
        }
        print(style.title, progress, Int(amount))
        fflush(stdout)
        precondition(amount > previous && amount > 1)
        previous = amount
      }
      for (row, sample) in samples.enumerated() {
        let y = CGFloat(362 - 53 * row)
        if index == 0 { label(labels[row], 43, y) }
        let color: NSColor = row == 0 ? NSColor(calibratedRed: 0.02, green: 0.7, blue: 0.6, alpha: 1)
          : row == 1 ? .systemOrange : row == 2 || row == 3 ? .systemRed : .darkGray
        let im = Glyph.menu(color, style: style.rawValue, progress: sample)
        let quiet = Glyph.menu(.systemRed, quiet: true, style: style.rawValue, progress: sample)
        precondition(im.size == NSSize(width: 19, height: 19) && quiet.isTemplate && !im.isTemplate)
        precondition(images.insert(im.tiffRepresentation!).inserted)
        im.draw(in: NSRect(x: x - 31, y: y - 19, width: 38, height: 38))
        quiet.draw(in: NSRect(x: x + 15, y: y - 9.5, width: 19, height: 19))
      }
    }
    NSGraphicsContext.current = nil
    try canvas.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "build/menu-symbols.png"))
    print("Five shapes, increasing fill, 35 renders and template mode PASS")
  }
}
