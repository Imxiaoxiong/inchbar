import Foundation

@main enum MissingCLI {
  static func main() {
    let suite = "io.github.imxiaoxiong.inchbar.test." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(["codex"], forKey: "providers")
    let quotas = Quotas(defaults: defaults) { _, _ in
      preconditionFailure("An empty catalog must not launch a query")
    }
    quotas.start()
    quotas.load()
    quotas.enable("codex")
    quotas.check("codex")
    quotas.save()
    precondition(quotas.order.isEmpty && quotas.working.isEmpty && quotas.timer == nil)
    precondition(quotas.info.contains("未安装 CodexBarCLI"))
    precondition(defaults.stringArray(forKey: "providers") == ["codex"])
    print("Missing CLI fallback and saved provider preservation PASS")
  }
}
