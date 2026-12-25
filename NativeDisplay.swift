import AppKit

enum NativeControl {
  static let lib = dlopen(
    "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
  static var ddc: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/m1ddc") }
  static func apple(_ screen: ScreenTarget, _ value: Double? = nil) -> Double? {
    typealias Get = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    typealias Set = @convention(c) (UInt32, Float) -> Int32
    guard screen.valid, screen.builtin, let lib,
      let getter = dlsym(lib, "DisplayServicesGetBrightness"),
      let setter = dlsym(lib, "DisplayServicesSetBrightness")
    else { return nil }
    var raw: Float = 0
    let get = unsafeBitCast(getter, to: Get.self)
    guard get(screen.number, &raw) == 0, (0...1).contains(raw) else { return nil }
    if let v = value {
      guard (0...1).contains(v), screen.valid,
        unsafeBitCast(setter, to: Set.self)(screen.number, Float(v)) == 0
      else { return nil }
      Thread.sleep(forTimeInterval: 0.25)
      guard screen.valid, get(screen.number, &raw) == 0, (0...1).contains(raw) else { return nil }
    }
    return Double(raw)
  }
  static func run(_ s: ScreenTarget, _ action: String, _ amount: Int? = nil) -> String? {
    guard !s.builtin, s.valid, UUID(uuidString: s.id) != nil else { return nil }
    let p = Process()
    let out = Pipe()
    p.executableURL = ddc
    p.arguments =
      ["--read-wait", "85", "display", "uuid=" + s.id, action, "luminance"]
      + (amount.map { [String($0)] } ?? [])
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    p.standardInput = FileHandle.nullDevice
    do { try p.run() } catch { return nil }
    let timeout = DispatchWorkItem { if p.isRunning { p.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + 4, execute: timeout)
    defer { timeout.cancel() }
    p.waitUntilExit()
    guard s.valid, p.terminationStatus == 0 else { return nil }
    return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }
  private static let cacheLock = NSLock()
  private static var maxCache = [String: Int]()
  static func resetCache() {
    cacheLock.lock()
    maxCache.removeAll()
    cacheLock.unlock()
  }
  private static func cachedMax(_ s: ScreenTarget) -> Int? {
    cacheLock.lock()
    let hit = maxCache[s.id]
    cacheLock.unlock()
    if let hit { return hit }
    for attempt in 0..<2 {
      if let maxText = run(s, "max"), let maximum = Int(maxText), (1...65535).contains(maximum) {
        cacheLock.lock()
        maxCache[s.id] = maximum
        cacheLock.unlock()
        return maximum
      }
      if attempt == 0 { Thread.sleep(forTimeInterval: 0.35) }
    }
    return nil
  }
  static func external(_ s: ScreenTarget, _ value: Double? = nil) -> Double? {
    guard let maximum = cachedMax(s) else { return nil }
    if let v = value {
      guard (0...1).contains(v), run(s, "set", Int((v * Double(maximum)).rounded())) != nil else {
        return nil
      }
      Thread.sleep(forTimeInterval: 0.28)
    }
    for attempt in 0..<2 {
      if let text = run(s, "get"), let number = Int(text), (0...maximum).contains(number) {
        return Double(number) / Double(maximum)
      }
      if attempt == 0 { Thread.sleep(forTimeInterval: 0.3) }
    }
    return nil
  }
  static func value(_ s: ScreenTarget, _ target: Double? = nil) -> Double? {
    s.builtin ? apple(s, target) : external(s, target)
  }
}
