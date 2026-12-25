import AppKit

@main struct ShotsCheck {
  static func main() throws {
    if CommandLine.arguments.contains("--local-ocr") { runLocalOCR() }
    let w = 840
    let h = 600
    func frame(_ offset: Int, header: Bool = true) throws -> CGImage {
      let g = shotContext(w, h)!
      let ptr = g.data!.assumingMemoryBound(to: UInt8.self)
      for y in 0..<h {
        let line = (header && (y < 40 || y >= 565)) ? y + 12345 : y + offset
        var seed = UInt64(line + 1)
        for x in 0..<w {
          if x % 18 == 0 { seed = seed &* 6_364_136_223_846_793_005 &+ 1 }
          let k = (y * w + x) * 4
          ptr[k] = UInt8(truncatingIfNeeded: seed >> 29)
          ptr[k + 1] = UInt8(truncatingIfNeeded: seed >> 20)
          ptr[k + 2] = 120
          ptr[k + 3] = 255
        }
      }
      return g.makeImage()!
    }
    do {
      let g = shotContext(256, 128)!
      let base = ShotDocument(g.makeImage()!)
      let path = [CGPoint(x: 24, y: 24), CGPoint(x: 214, y: 88)]
      var samples = Set<Data>()
      for style in ArrowStyle.allCases {
        let marked = try base.composite([Ink(mode: .arrow, points: path, style: style)])
        samples.insert(marked.dataProvider!.data! as Data)
      }
      precondition(samples.count == 4)
      for width: CGFloat in [2, 5, 10] {
        let marked = try base.composite([Ink(mode: .pen, points: path, thickness: width)])
        samples.insert(marked.dataProvider!.data! as Data)
      }
      precondition(samples.count == 7)
      print("Three stroke weights / four arrow variants rendered distinctly PASS")
    }
    let first = try frame(0)
    let shot = ShotDocument(first, temporaryDirectory: URL(fileURLWithPath: "build", isDirectory: true))
    try shot.append(first)
    precondition(shot.count == 1)
    for i in 1...6 { try autoreleasepool { try shot.append(frame(i * 132)) } }
    precondition(shot.height == h + 6 * 132)
    let before = try shot.composite([])
    let a = before.dataProvider!.data! as Data
    let b = try frame(0).dataProvider!.data! as Data
    let c = try frame(6 * 132).dataProvider!.data! as Data
    precondition(
      a.prefix(w * 4 * 50) == b.prefix(w * 4 * 50) && a.suffix(w * 4 * 50) == c.suffix(w * 4 * 50))
    let ink = [Ink(mode: .mask, points: [CGPoint(x: 22, y: 24), CGPoint(x: 235, y: 899)])]
    let out = URL(fileURLWithPath: "build/verified-long.png")
    try shot.save(out, ink)
    let src = CGImageSourceCreateWithURL(out as CFURL, nil)!
    let image = CGImageSourceCreateImageAtIndex(src, 0, nil)!
    precondition(image.width == w && image.height == shot.height)
    let g = shotContext(w, shot.height)!
    g.draw(image, in: CGRect(x: 0, y: 0, width: w, height: shot.height))
    let p = g.data!.assumingMemoryBound(to: UInt8.self)
    for y in [34, 150, 256, 535, 822] {
      let k = (y * w + 42) * 4
      precondition(p[k] == 0 && p[k + 1] == 0 && p[k + 2] == 0 && p[k + 3] == 255)
    }
    for y in stride(from: 1, to: shot.height, by: 12) {
      let k = (y * w + 400) * 4
      precondition(abs(Int(p[k]) - Int(a[k])) < 3)
    }
    print("Stitch, static header & footer, PNG strips, opaque mask PASS", shot.width, shot.height)
    do {
      try shot.append(frame(4500))
      preconditionFailure()
    } catch ShotError.overlap {}
    precondition(shot.height == 1392)
    if CommandLine.arguments.contains("--ocr") {
      let ctx = shotContext(1000, 260)!
      ctx.setFillColor(CGColor(gray: 1, alpha: 1))
      ctx.fill(CGRect(x: 0, y: 0, width: 1000, height: 260))
      let txt = NSAttributedString(
        string: "方寸截图  HELLO  98765",
        attributes: [.font: NSFont.boldSystemFont(ofSize: 64), .foregroundColor: NSColor.black])
      ctx.textPosition = CGPoint(x: 40, y: 116)
      CTLineDraw(CTLineCreateWithAttributedString(txt), ctx)
      let source = ShotDocument(ctx.makeImage()!)
      let located = try source.recognizeLines([])
      precondition(
        located.allSatisfy {
          $0.box.width > 0 && $0.box.maxY <= 260 && $0.stops.count == $0.text.count + 1
        })
      let plain = located.map(\.text).joined(separator: " ")
      var blurred = Ink(mode: .mask, points: [.zero, CGPoint(x: 1000, y: 260)])
      blurred.obscure(ctx.makeImage()!, 1000, 260, block: 24, blur: true)
      let protected = try source.recognize([blurred])
      precondition(blurred.texture != nil && protected.isEmpty)
      source.radius = 24
      source.shadow = true
      let output = try source.composite([])
      precondition(output.width == 1048 && output.height == 308)
      print("OCR line boxes, texture redaction, rounded shadow PASS")
      let hidden = try source.recognize([
        Ink(mode: .mask, points: [.zero, CGPoint(x: 1000, y: 260)])
      ])
      print("OCR", plain, "masked empty", hidden.isEmpty)
      precondition(plain.contains("98765") && hidden.isEmpty)
    }
    func footprint() -> Int {
      var info = task_vm_info_data_t()
      var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / 4)
      _ = withUnsafeMutablePointer(to: &info) { p in
        p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
          task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
      }
      return Int(info.phys_footprint) / 1_048_576
    }
    let base = footprint()
    var peak = base
    for _ in 0..<30 {
      try autoreleasepool {
        let ctx = shotContext(3840, 2160)!
        ctx.setFillColor(CGColor(gray: 0.5, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 3840, height: 2160))
        let doc = ShotDocument(ctx.makeImage()!)
        _ = try doc.composite([], limit: 2_000_000, thumbnail: true)
        peak = max(peak, footprint())
      }
    }
    print("30 synthetic 4K iterations MiB base/observed/after", base, peak, footprint())
    precondition(footprint() - base < 70)
  }
}
