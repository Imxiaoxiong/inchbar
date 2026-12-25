import AppKit

let pid = pid_t(CommandLine.arguments[1])!
func attr(_ e: AXUIElement, _ key: String) -> CFTypeRef? {
  var obj: CFTypeRef?
  AXUIElementCopyAttributeValue(e, key as CFString, &obj)
  return obj
}
func children(_ e: AXUIElement, _ key: String = "AXChildren") -> [AXUIElement] {
  attr(e, key) as? [AXUIElement] ?? []
}
func desc(_ e: AXUIElement) -> String {
  ["AXTitle", "AXDescription", "AXHelp"].compactMap { attr(e, $0) as? String }.joined(
    separator: " ")
}
func visit(_ e: AXUIElement, _ depth: Int = 0) -> [AXUIElement] {
  if depth > 16 { return [] }
  return [e] + children(e).flatMap { visit($0, depth + 1) }
}
let app = AXUIElementCreateApplication(pid)
func elements() -> [AXUIElement] {
  var list = children(app, "AXWindows").flatMap { visit($0) }
  if let bar = attr(app, "AXExtrasMenuBar") { list += visit(bar as! AXUIElement) }
  return list
}
guard
  NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
    == (ProcessInfo.processInfo.environment["INCHBAR_BUNDLE_ID"] ?? "io.github.imxiaoxiong.inchbar") + ".preview"
else { exit(44) }
func text(_ x: AXUIElement) -> String { desc(x) + (attr(x, "AXValue") as? String ?? "") }
func waitFor(_ needle: String, _ timeout: Double = 3) -> Bool {
  let stop = Date().addingTimeInterval(timeout)
  repeat {
    if elements().contains(where: { text($0).contains(needle) }) { return true }
    Thread.sleep(forTimeInterval: 0.15)
  } while Date() < stop
  return false
}
func press(_ name: String) {
  guard
    let e = elements().first(where: {
      ["AXButton", "AXRadioButton", "AXLink"].contains(attr($0, "AXRole") as? String ?? "")
        && desc($0).contains(name)
    })
  else {
    print(
      "Missing", name,
      elements().filter { attr($0, "AXRole") as? String == "AXButton" }.prefix(16).map {
        String(desc($0).prefix(22))
      })
    exit(2)
  }
  let rc = AXUIElementPerformAction(e, "AXPress" as CFString)
  print(name, rc.rawValue)
  fflush(stdout)
  Thread.sleep(forTimeInterval: 0.75)
}
if !waitFor("管理服务", 4), let bar = attr(app, "AXExtrasMenuBar"),
  let item = children(bar as! AXUIElement).first
{
  print("open", AXUIElementPerformAction(item, "AXPress" as CFString).rawValue)
  Thread.sleep(forTimeInterval: 0.8)
  if !waitFor("管理服务", 1) { press("额度") }
}
guard waitFor("管理服务", 4) else {
  print("missing manager", AXIsProcessTrusted(), elements().count)
  exit(1)
}
Thread.sleep(forTimeInterval: 0.75)
press("管理服务")
let adding = CommandLine.arguments.contains("--service-add")
guard waitFor(adding ? "停用 Gemini" : "停用 Codex") else { exit(3) }
press("可添加")
guard let search = elements().first(where: { attr($0, "AXRole") as? String == "AXTextField" })
else {
  print("Missing search")
  exit(4)
}
func term(_ value: String) {
  guard let field = elements().first(where: { attr($0, "AXRole") as? String == "AXTextField" })
  else { exit(40) }
  _ = AXUIElementSetAttributeValue(field, "AXFocused" as CFString, kCFBooleanTrue)
  Thread.sleep(forTimeInterval: 0.2)
  print(
    "search", value,
    AXUIElementSetAttributeValue(field, "AXValue" as CFString, value as CFString).rawValue)
  Thread.sleep(forTimeInterval: 0.5)
  fflush(stdout)
}
term("GLM")
guard waitFor("停用 智谱") else { exit(5) }
term("no-result-test")
guard waitFor("没有匹配的服务") else { exit(6) }
term("codex")
if adding {
  guard waitFor("添加 Codex") else { exit(12) }
  press("测试 Codex")
  guard waitFor("已读取", 33), waitFor("尚未添加"), waitFor("5 项启用") else { exit(13) }
  Thread.sleep(forTimeInterval: 1)
  press("添加 Codex")
  guard waitFor("停用 Codex"), waitFor("6 项启用"), waitFor("下次刷新", 33), waitFor("已读取") else { exit(14) }
  Thread.sleep(forTimeInterval: 1)
  print("Inactive test, manual add, enabled refresh PASS")
  exit(0)
}
press("停用 Codex")
guard waitFor("恢复 Codex") else { exit(7) }
press("恢复 Codex")
guard waitFor("停用 Codex") else { exit(8) }
let success = waitFor("可用", 32)
print("Live read", success)
guard success else { exit(15) }
Thread.sleep(forTimeInterval: 1)
press("清空搜索")
press("已启用")
press("返回")
guard waitFor("管理服务") else { exit(9) }
press("设置")
press("管理服务")
guard waitFor("已停用") else { exit(10) }
press("返回")
guard waitFor("额度与服务") else { exit(11) }
print("Quota and settings navigation, search, disable and restore PASS")
