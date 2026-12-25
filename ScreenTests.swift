import AppKit
import ScreenCaptureKit

// Use an opaque test window. Only its specific window ID is sent to ScreenCaptureKit.
private final class TestSurface: NSView {
  var offset = 0
  override var isFlipped: Bool { true }
  override func draw(_ dirtyRect: NSRect) {
    NSColor.white.setFill()
    bounds.fill()
    for y in 0..<300 {
      let row = (y < 20 || y >= 280) ? y + 3021 : y + offset
      var seed = UInt64(row + 1)
      for x in 0..<16 {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1
        let f = CGFloat(UInt8(truncatingIfNeeded: seed >> 23)) / 255
        NSColor(srgbRed: 0.12, green: f, blue: 0.55, alpha: 1).setFill()
        CGRect(x: x * 25, y: y, width: 25, height: 1).fill()
      }
    }
  }
}
@MainActor
func verifyScreenFrames() async {
  guard CGPreflightScreenCaptureAccess() else {
    print("SC preflight unavailable")
    NSApp.terminate(nil)
    return
  }
  do {
    for s in NSScreen.screens {
      let area = s.visibleFrame
      let w = NSWindow(
        contentRect: CGRect(x: area.midX - 200, y: area.midY - 150, width: 400, height: 300),
        styleMask: .borderless, backing: .buffered, defer: false)
      defer { w.orderOut(nil) }
      let v = TestSurface(frame: CGRect(x: 0, y: 0, width: 400, height: 300))
      w.contentView = v
      w.isOpaque = true
      w.isReleasedWhenClosed = false
      w.hasShadow = false
      w.orderFrontRegardless()
      print("Test pattern", w.windowNumber, w.isVisible, s.backingScaleFactor, w.frame)
      fflush(stdout)
      var doc: ShotDocument?
      var originalHeight = 0
      for n in 0...3 {
        v.offset = n * 60
        v.needsDisplay = true
        w.display()
        try await Task.sleep(nanoseconds: 280_000_000)
        let im = try await ShotSession.windowImage(UInt32(w.windowNumber))
        print("Frame", im.width, im.height)
        if let doc {
          try doc.append(im)
        } else {
          originalHeight = im.height
          doc = ShotDocument(im)
        }
        print("Stitched", doc!.count, doc!.height)
        fflush(stdout)
      }
      guard let doc, doc.count == 4, doc.height == originalHeight + Int(180 * s.backingScaleFactor)
      else {
        throw ShotError.failed
      }
      print(
        "SC window + controlled scroll PASS", s.backingScaleFactor, doc.width, doc.height, doc.count
      )
    }
  } catch { print("SC test incomplete", error) }
  NSApp.terminate(nil)
}
