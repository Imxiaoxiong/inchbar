import AppKit
import ImageIO
import UniformTypeIdentifiers
import Vision

enum ShotError: LocalizedError {
  case failed, denied, large, overlap, cancelled
  var errorDescription: String? {
    switch self {
    case .failed: return "图像处理失败，请检查磁盘空间或缩小选区"
    case .denied: return "屏幕录制权限未生效"
    case .large: return "图像过大，请先保存已有内容"
    case .overlap: return "未找到可靠重叠，已保留上次拼接结果"
    case .cancelled: return "已取消"
    }
  }
}
func shotContext(_ width: Int, _ height: Int) -> CGContext? {
  guard width > 0, height > 0, width <= 32768, height <= 300000, width * height <= 40_000_000 else {
    return nil
  }
  return CGContext(
    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
}
enum InkMode: String, CaseIterable {
  case pen = "画笔"
  case arrow = "箭头"
  case frame = "矩形"
  case circle = "椭圆"
  case line = "直线"
  case step = "序号"
  case mask = "打码"
  case text = "文字"
}
enum ArrowStyle: String, CaseIterable {
  case open = "空心"
  case filled = "实心"
  case both = "双向"
  case dashed = "虚线"
}
struct Ink {
  var mode: InkMode, points: [CGPoint], text = "", thickness: CGFloat = 4, style: ArrowStyle = .filled
  var hue: Int = 0, fontSize: CGFloat = 28, solid = false, bold = true
  var texture: CGImage?, smooth = false
  mutating func obscure(_ source: CGImage, _ width: Int, _ height: Int, block: Int, blur: Bool) {
    guard mode == .mask, let a = points.first, let b = points.last else { return }
    let r = CGRect(
      x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y)
    ).integral.intersection(CGRect(x: 0, y: 0, width: width, height: height)).integral
    guard r.width > 1, r.height > 1,
      let cut = source.cropping(
        to: r.applying(
          CGAffineTransform(
            scaleX: CGFloat(source.width) / CGFloat(width),
            y: CGFloat(source.height) / CGFloat(height))
        ).integral),
      let g = shotContext(max(1, Int(r.width) / block), max(1, Int(r.height) / block))
    else { return }
    g.interpolationQuality = .high
    g.draw(cut, in: CGRect(x: 0, y: 0, width: g.width, height: g.height))
    texture = g.makeImage()
    smooth = blur
  }
  static let palette: [NSColor] = [
    .systemRed, .systemOrange, .systemBlue, .systemGreen, .white, .black,
  ]
  var color: NSColor { Self.palette[hue] }
  // Top-left origin, in native pixels. Masks are opaque and rendered last.
  func paint(_ g: CGContext) {
    guard let a = points.first, let b = points.last else { return }
    let box = CGRect(
      x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    g.saveGState()
    defer { g.restoreGState() }
    g.setLineCap(.round)
    g.setLineJoin(.round)
    g.setStrokeColor(color.cgColor)
    g.setLineWidth(thickness)
    switch mode {
    case .mask:
      g.setFillColor(CGColor(gray: 0, alpha: 1))
      g.fill(box.integral)
      if let texture {
        g.translateBy(x: box.integral.minX, y: box.integral.maxY)
        g.scaleBy(x: 1, y: -1)
        g.interpolationQuality = smooth ? .high : .none
        g.draw(texture, in: CGRect(origin: .zero, size: box.integral.size))
      }
    case .line:
      g.addLines(between: [a, b])
      g.strokePath()
    case .circle, .frame:
      g.setFillColor(color.cgColor)
      if mode == .frame {
        if solid { g.fill(box) } else { g.stroke(box) }
      } else if solid {
        g.fillEllipse(in: box)
      } else {
        g.strokeEllipse(in: box)
      }
    case .step:
      g.setFillColor(color.cgColor)
      g.fillEllipse(in: CGRect(x: a.x - 17, y: a.y - 17, width: 34, height: 34))
      let label = CTLineCreateWithAttributedString(
        NSAttributedString(
          string: text,
          attributes: [
            .font: NSFont.boldSystemFont(ofSize: 16),
            .foregroundColor: hue == 4 ? NSColor.black : NSColor.white,
          ]))
      g.translateBy(
        x: a.x - CGFloat(CTLineGetTypographicBounds(label, nil, nil, nil)) / 2, y: a.y + 6)
      g.scaleBy(x: 1, y: -1)
      g.textMatrix = .identity
      CTLineDraw(label, g)
    case .pen:
      g.addLines(between: b == a ? [a, CGPoint(x: a.x + 1, y: a.y)] : points)
      g.strokePath()
    case .arrow:
      let dist = hypot(b.x - a.x, b.y - a.y)
      guard dist > 1 else { break }
      let t = atan2(b.y - a.y, b.x - a.x)
      let ux = cos(t), uy = sin(t)
      let nx = -uy, ny = ux
      if style == .filled {
        // Style 01: Tapered swept-back filled arrow with rounded tail, wings, and tip.
        let headLen = min(dist * 0.48, 22 + thickness * 4.2)
        let notchLen = headLen * 0.70
        let wingHW = headLen * 0.48
        let neckHW = max(2.8, thickness * 0.92)
        let tailHW = max(1.1, thickness * 0.30)
        let wingR = max(1.0, headLen * 0.08)
        let tipR = max(0.7, headLen * 0.045)

        let tail = CGPoint(x: a.x + tailHW * ux, y: a.y + tailHW * uy)
        let tip = b
        let neck = CGPoint(x: b.x - notchLen * ux, y: b.y - notchLen * uy)
        let wingBase = CGPoint(x: b.x - headLen * ux, y: b.y - headLen * uy)

        let pTailL = CGPoint(x: tail.x + tailHW * nx, y: tail.y + tailHW * ny)
        let pTailR = CGPoint(x: tail.x - tailHW * nx, y: tail.y - tailHW * ny)
        let pNeckL = CGPoint(x: neck.x + neckHW * nx, y: neck.y + neckHW * ny)
        let pNeckR = CGPoint(x: neck.x - neckHW * nx, y: neck.y - neckHW * ny)
        let pWingL = CGPoint(x: wingBase.x + wingHW * nx, y: wingBase.y + wingHW * ny)
        let pWingR = CGPoint(x: wingBase.x - wingHW * nx, y: wingBase.y - wingHW * ny)

        let path = CGMutablePath()
        let tailAngle = atan2(uy, ux)
        path.move(to: pTailL)
        path.addLine(to: pNeckL)
        path.addArc(tangent1End: pWingL, tangent2End: tip, radius: wingR)
        path.addArc(tangent1End: tip, tangent2End: pWingR, radius: tipR)
        path.addArc(tangent1End: pWingR, tangent2End: pNeckR, radius: wingR)
        path.addLine(to: pNeckR)
        path.addLine(to: pTailR)
        path.addArc(
          center: tail, radius: tailHW,
          startAngle: tailAngle - .pi / 2, endAngle: tailAngle + .pi / 2, clockwise: true)
        path.closeSubpath()

        g.addPath(path)
        g.setFillColor(color.cgColor)
        g.fillPath()
      } else {
        let length = min(dist * 0.45, 12 + thickness * 2.2)
        let trimStart = style == .both ? length * 0.15 : 0
        let shaftA = CGPoint(x: a.x + trimStart * ux, y: a.y + trimStart * uy)
        let shaftB = CGPoint(x: b.x - length * 0.15 * ux, y: b.y - length * 0.15 * uy)
        if style == .dashed { g.setLineDash(phase: 0, lengths: [thickness * 2.5, thickness * 1.6]) }
        if dist > trimStart + length * 0.15 {
          g.addLines(between: [shaftA, shaftB])
          g.strokePath()
        }
        g.setLineDash(phase: 0, lengths: [])
        func head(_ tip: CGPoint, _ angle: CGFloat) {
          let halfAngle: CGFloat = 0.46
          let ends: [CGPoint] = [-halfAngle, halfAngle].map { offset in
            CGPoint(x: tip.x - length * cos(angle + offset), y: tip.y - length * sin(angle + offset))
          }
          g.addLines(between: [ends[0], tip, ends[1]])
          g.strokePath()
        }
        head(b, t)
        if style == .both { head(a, t + .pi) }
      }
    case .text:
      g.translateBy(x: a.x, y: a.y + fontSize)
      g.scaleBy(x: 1, y: -1)
      g.textMatrix = .identity
      let string = NSAttributedString(
        string: text,
        attributes: [
          .font: bold
            ? NSFont.boldSystemFont(ofSize: fontSize) : NSFont.systemFont(ofSize: fontSize),
          .foregroundColor: color,
        ])
      CTLineDraw(CTLineCreateWithAttributedString(string), g)
    }
  }
}
struct RowSample {
  let width = 64
  let height: Int
  var pixels: [UInt8]
  init(_ image: CGImage) throws {
    height = image.height
    guard
      let g = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0), let p = g.data
    else { throw ShotError.failed }
    g.interpolationQuality = .medium
    g.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    pixels = Array(
      UnsafeBufferPointer(start: p.assumingMemoryBound(to: UInt8.self), count: width * height))
  }
  func movement(to next: Self) throws -> (dy: Int, footer: Int) {
    let h = height
    guard h == next.height, h >= 80 else { throw ShotError.overlap }
    func difference(_ i: Int, _ j: Int) -> Int {
      var value = 0
      for x in stride(from: 2, to: width - 2, by: 2) {
        value += abs(Int(pixels[i * width + x]) - Int(next.pixels[j * width + x]))
      }
      return value
    }
    var start = 0
    var end = h
    while start < h && difference(start, start) < 40 { start += 1 }
    if start == h { return (0, 0) }
    while end > start && difference(end - 1, end - 1) < 40 { end -= 1 }
    // Ignore fixed chrome at both ends. Require texture and a unique best offset.
    start = min(h / 5, start)
    end = max(h * 4 / 5, end)
    let span = end - start
    let step = max(1, span / 90)
    var best = Double.infinity
    var dy = 0
    var options = [(Int, Double)]()
    for shift in 1...max(1, span * 3 / 4) {
      var sum = 0
      var count = 0
      var signal = 0
      for y in stride(from: start, to: end - shift, by: step) {
        if difference(y, y) > 60 || difference(y + shift, y + shift) > 60 {
          sum += min(1500, difference(y + shift, y))
          count += 1
          if difference(y + shift, y) < 80 { signal += 1 }
        }
      }
      guard count >= 6, signal * 2 >= count else { continue }
      let score = Double(sum) / Double(count)
      options.append((shift, score))
      if score < best {
        best = score
        dy = shift
      }
    }
    guard dy > 0, best < 125, !options.contains(where: { abs($0.0 - dy) > 3 && $0.1 < best + 12 })
    else { throw ShotError.overlap }
    return (dy, h - end)
  }
}
final class ShotDocument {
  private struct Part {
    let url: URL
    let height: Int
  }
  private var parts = [Part]()
  var radius: CGFloat = 0, shadow = false
  private var tail: CGImage
  private var sample: RowSample?
  let width: Int
  private(set) var height: Int
  private var directory: URL?
  var count: Int { parts.count + 1 }
  private let temporaryDirectory: URL
  init(_ image: CGImage, temporaryDirectory: URL = FileManager.default.temporaryDirectory) {
    self.temporaryDirectory = temporaryDirectory
    tail = image
    width = image.width
    height = image.height
  }
  deinit {
    for p in parts { try? FileManager.default.removeItem(at: p.url) }
    if let directory { _ = rmdir(directory.path) }
  }
  func append(_ image: CGImage) throws {
    guard image.width == width, image.height == tail.height else { throw ShotError.overlap }
    let next = try RowSample(image)
    let last = try sample ?? RowSample(tail)
    let move = try last.movement(to: next)
    guard move.dy > 0 else { return }
    guard count < 200, height + move.dy <= 180000, width * (height + move.dy) <= 220_000_000 else {
      throw ShotError.large
    }
    let boundary = tail.height - move.footer - move.dy
    guard boundary > 0 else { throw ShotError.overlap }
    // Retain the old leading strip and the new frame. Replace the fixed header
    // in later frames with the correctly aligned content from the previous frame.
    guard let ctx = shotContext(width, tail.height) else { throw ShotError.failed }
    let h = tail.height
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: h))
    ctx.saveGState()
    ctx.clip(to: CGRect(x: 0, y: h - boundary, width: width, height: boundary))
    ctx.draw(tail, in: CGRect(x: 0, y: move.dy, width: width, height: h))
    ctx.restoreGState()
    guard let merged = ctx.makeImage(),
      let piece = tail.cropping(to: CGRect(x: 0, y: 0, width: width, height: move.dy))
    else { throw ShotError.failed }
    if directory == nil {
      let url = temporaryDirectory.appendingPathComponent(
        "fangcun-" + UUID().uuidString)
      try FileManager.default.createDirectory(
        at: url, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
      directory = url
    }
    let file = directory!.appendingPathComponent(String(count) + ".png")
    guard
      let out = CGImageDestinationCreateWithURL(
        file as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { throw ShotError.failed }
    CGImageDestinationAddImage(out, piece, nil)
    guard CGImageDestinationFinalize(out) else {
      try? FileManager.default.removeItem(at: file)
      throw ShotError.failed
    }
    parts.append(Part(url: file, height: move.dy))
    height += move.dy
    tail = merged
    sample = next
  }
  func slices(_ apply: (CGImage, Int) throws -> Void) throws {
    var y = 0
    for p in parts {
      try autoreleasepool {
        guard let s = CGImageSourceCreateWithURL(p.url as CFURL, nil),
          let im = CGImageSourceCreateImageAtIndex(s, 0, nil), im.width == width,
          im.height == p.height
        else { throw ShotError.failed }
        try apply(im, y)
      }
      y += p.height
    }
    try apply(tail, y)
  }
  func composite(_ marks: [Ink], limit: Int = 16_000_000, thumbnail: Bool = false) throws -> CGImage
  {
    if !thumbnail && width * height > limit { throw ShotError.large }
    if (shadow || radius > 0) && parts.isEmpty {
      let margin = shadow ? 24 : 0
      let fullWidth = width + 2 * margin
      let fullHeight = height + 2 * margin
      if !thumbnail && fullWidth * fullHeight > limit { throw ShotError.large }
      let ratio = thumbnail ? min(1, sqrt(Double(limit) / Double(fullWidth * fullHeight))) : 1
      let w = max(1, Int(Double(fullWidth) * ratio))
      let h = max(1, Int(Double(fullHeight) * ratio))
      guard let ctx = shotContext(w, h) else { throw ShotError.large }
      ctx.scaleBy(x: CGFloat(w) / CGFloat(fullWidth), y: CGFloat(h) / CGFloat(fullHeight))
      ctx.translateBy(x: CGFloat(margin), y: CGFloat(margin))
      let rect = CGRect(x: 0, y: 0, width: width, height: height)
      let r = min(radius, rect.width / 2, rect.height / 2)
      let path = CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
      if shadow {
        ctx.saveGState()
        ctx.setShadow(
          offset: CGSize(width: 0, height: -3), blur: 15, color: CGColor(gray: 0, alpha: 0.48))
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()
      }
      ctx.addPath(path)
      ctx.clip()
      ctx.draw(tail, in: rect)
      paint(ctx, marks, 0, height)
      guard let output = ctx.makeImage() else { throw ShotError.failed }
      return output
    }
    if parts.isEmpty && marks.isEmpty && !thumbnail { return tail }
    let scale =
      thumbnail ? min(1, sqrt(Double(limit) / Double(width * height)), 12000.0 / Double(height)) : 1
    let w = max(1, Int(Double(width) * scale))
    let h = max(1, Int(Double(height) * scale))
    guard let g = shotContext(w, h) else { throw ShotError.large }
    g.scaleBy(x: Double(w) / Double(width), y: Double(h) / Double(height))
    try slices { im, y in
      g.draw(im, in: CGRect(x: 0, y: height - y - im.height, width: width, height: im.height))
    }
    paint(g, marks, 0, height)
    guard let im = g.makeImage() else { throw ShotError.failed }
    return im
  }
  private func paint(_ g: CGContext, _ marks: [Ink], _ y: Int, _ h: Int) {
    g.translateBy(x: 0, y: CGFloat(h + y))
    g.scaleBy(x: 1, y: -1)
    for m in marks where m.mode != .mask { m.paint(g) }
    for m in marks where m.mode == .mask { m.paint(g) }
  }
  func save(_ target: URL, _ marks: [Ink]) throws {
    let fm = FileManager.default
    let temp = target.deletingLastPathComponent().appendingPathComponent(
      ".fangcun-" + UUID().uuidString)
    defer { try? fm.removeItem(at: temp) }
    if (shadow || radius > 0) && parts.isEmpty {
      let image = try composite(marks, limit: 40_000_000)
      guard
        let destination = CGImageDestinationCreateWithURL(
          temp as CFURL, UTType.png.identifier as CFString, 1, nil)
      else { throw ShotError.failed }
      CGImageDestinationAddImage(destination, image, nil)
      guard CGImageDestinationFinalize(destination), rename(temp.path, target.path) == 0 else {
        throw ShotError.failed
      }
      return
    }
    guard let out = fc_png_open(temp.path, Int32(width), Int32(height)) else {
      throw ShotError.failed
    }
    do {
      try slices { image, y in
        for off in stride(from: 0, to: image.height, by: 256) {
          try autoreleasepool {
            let h = min(256, image.height - off)
            guard let g = shotContext(width, h), let pixels = g.data,
              let part = image.cropping(to: CGRect(x: 0, y: off, width: width, height: h))
            else { throw ShotError.failed }
            g.setFillColor(CGColor(gray: 1, alpha: 1))
            g.fill(CGRect(x: 0, y: 0, width: width, height: h))
            g.draw(part, in: CGRect(x: 0, y: 0, width: width, height: h))
            paint(g, marks, y + off, h)
            guard fc_png_rows(out, pixels.assumingMemoryBound(to: UInt8.self), Int32(h)) == 1 else {
              throw ShotError.failed
            }
          }
        }
      }
    } catch {
      _ = fc_png_finish(out)
      throw error
    }
    guard fc_png_finish(out) == 1, rename(temp.path, target.path) == 0 else {
      throw ShotError.failed
    }
  }
  func recognize(_ marks: [Ink]) throws -> String {
    try recognizeLines(marks).map(\.text).joined(separator: "\n")
  }
  func recognizeLines(_ marks: [Ink]) throws -> [OCRLine] {
    let redacted = marks.map { mark in
      var next = mark
      next.texture = nil
      return next
    }
    var lines = [OCRLine]()
    try slices { image, y in
      try autoreleasepool {
        guard let g = shotContext(image.width, image.height) else { throw ShotError.failed }
        g.draw(image, in: CGRect(x: 0, y: 0, width: width, height: image.height))
        paint(g, redacted, y, image.height)
        guard let masked = g.makeImage() else { throw ShotError.failed }
        guard
          let png = NSBitmapImageRep(cgImage: masked).representation(using: .png, properties: [:])
        else { throw ShotError.failed }
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = Bundle.main.executableURL
        process.arguments = ["--local-ocr"]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let timer = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 35, execute: timer)
        defer { timer.cancel() }
        do {
          try input.fileHandleForWriting.write(contentsOf: png)
          try input.fileHandleForWriting.close()
        } catch {
          if process.isRunning { process.terminate() }
          throw ShotError.failed
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw ShotError.failed }
        let batch = try JSONDecoder().decode([OCRLine].self, from: data)
        for var line in batch {
          line.box.origin.y += CGFloat(y)
          lines.append(line)
        }
        if lines.count > 20000 { throw ShotError.large }
      }
    }
    return lines
  }
}

// Run Vision in a short-lived worker. Only flattened, locally redacted pixels
// are sent via stdin. The parent never loads recognition models.
func runLocalOCR() -> Never {
  do {
    var data = Data()
    while let chunk = try FileHandle.standardInput.read(upToCount: 65536), !chunk.isEmpty {
      data.append(chunk)
      guard data.count <= 160 * 1024 * 1024 else { exit(64) }
    }
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      CGImageSourceGetType(source) as String? == UTType.png.identifier,
      let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
      let w = props[kCGImagePropertyPixelWidth as String] as? Int,
      let h = props[kCGImagePropertyPixelHeight as String] as? Int,
      w > 0, h > 0, w <= 32768, h <= 40_000_000 / w,
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { exit(64) }
    let r = VNRecognizeTextRequest()
    r.recognitionLanguages = ["zh-Hans", "en-US"]
    r.recognitionLevel = .accurate
    try VNImageRequestHandler(cgImage: image).perform([r])
    let lines = (r.results ?? []).compactMap { observation -> OCRLine? in
      guard let t = observation.topCandidates(1).first, !t.string.isEmpty else { return nil }
      let b = observation.boundingBox
      let rect = CGRect(
        x: b.minX * CGFloat(w), y: (1 - b.maxY) * CGFloat(h), width: b.width * CGFloat(w),
        height: b.height * CGFloat(h))
      return OCRLine(text: t.string, box: rect)
    }
    try FileHandle.standardOutput.write(contentsOf: JSONEncoder().encode(lines))
    exit(0)
  } catch { exit(1) }
}

// Coordinates refer to the flattened (redacted) image, in top-left pixels.
struct OCRLine: Codable {
  let text: String
  var box: CGRect
  let stops: [CGFloat]
  init(text: String, box: CGRect) {
    self.text = text
    self.box = box
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 20)]))
    var offsets = [CGFloat(0)]
    var i = 0
    for c in text {
      i += String(c).utf16.count
      offsets.append(CTLineGetOffsetForStringIndex(line, i, nil))
    }
    let length = offsets.last ?? 0
    stops =
      length > 0 && zip(offsets, offsets.dropFirst()).allSatisfy { $0 <= $1 }
      ? offsets.map { $0 / length }
      : offsets.indices.map { CGFloat($0) / CGFloat(max(1, offsets.count - 1)) }
  }
  func offset(_ x: CGFloat) -> Int {
    let p = (x - box.minX) / max(1, box.width)
    return (1..<stops.count).first { (stops[$0 - 1] + stops[$0]) / 2 > p }.map { $0 - 1 } ?? stops
      .count - 1
  }
}
