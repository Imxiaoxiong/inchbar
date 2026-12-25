import Foundation

enum ServiceTests {
  static func run() throws {
    let suite = "io.github.imxiaoxiong.inchbar.services." + UUID().uuidString
    let d = UserDefaults(suiteName: suite)!
    defer { d.removePersistentDomain(forName: suite) }
    func wait(_ ready: () -> Bool) {
      let deadline = Date().addingTimeInterval(5)
      while !ready() && Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
      }
      precondition(ready())
    }
    let success = Reading(
      date: Date(), source: "fixture", pools: [LimitPool(title: "每周", remaining: 81, reset: nil)],
      credits: nil)
    do {
      d.set(["codex","antigravity"], forKey: "providers")
      let q = Quotas(defaults: d)
      let key = "codex/每周"
      var value = success
      for percent in [0.0, 1, 24.5, 100] {
        value.pools[0].remaining = percent
        q.apply("codex", .success(value))
        precondition(q.ring(key)?.fraction == percent / 100)
      }
      let original = Personal()
      var chosen = original
      chosen.ringPool = "antigravity/Claude/GPT 每周"
      chosen.save(d)
      precondition(Personal.load(d).ringPool == chosen.ringPool)
      precondition(q.ring(chosen.ringPool!)?.fraction == nil && q.ring("") == nil)
      value.pools[0].reset = .distantPast
      q.apply("codex", .success(value))
      precondition(q.ring(key)?.fraction == nil)
      q.apply("codex", .failure(QuotaFailure("offline")))
      q.acknowledgeStale("codex")
      let restart = Quotas(defaults: d)
      precondition(restart.stale("codex") && restart.staleDecision("codex") != nil)
      precondition(restart.staleDecision("antigravity") == nil)
      value.date = Date().addingTimeInterval(-960)
      restart.apply("codex", .success(value))
      precondition(restart.staleDecision("codex") != nil)
      restart.acknowledgeStale("codex", seconds: -1)
      restart.expire()
      precondition(restart.staleDecision("codex") == nil)
      restart.acknowledgeStale("codex")
      restart.apply("codex", .success(success))
      restart.apply("codex", .failure(QuotaFailure("offline")))
      precondition(restart.staleDecision("codex") == nil && restart.ring(key)?.fraction == nil)
      restart.acknowledgeStale("codex")
      restart.disable("codex")
      precondition(restart.staleDecision("codex") == nil && restart.ring(key)?.fraction == nil)
      d.removePersistentDomain(forName: suite)
      print("Stale acknowledgement, restart, snooze, rearm, quota ring boundaries and preferences PASS")
    }
    let supported = ServiceDirectory.supported
    precondition(!supported.isEmpty && !supported.contains("both") && !supported.contains("all"))
    precondition(
      ServiceDirectory.matches("doubao", "豆包") && ServiceDirectory.matches("openai", "ChatGPT")
        && ServiceDirectory.matches("zai", "GLM") && !ServiceDirectory.matches("codex", "GLM"))
    let invalid = ["all", "both", "", "../../x", "a b", "--help", "hello"]
    d.set(["codex", "codex"] + invalid, forKey: "providers")
    let q = Quotas(
      defaults: d,
      query: { id, req in
        if id == "claude" { throw ServiceStatus.classify("401 TOKEN_SECRET") }
        return success
      })
    precondition(q.order == ["codex"])
    for id in invalid {
      q.enable(id)
      q.check(id)
    }
    precondition(q.working.isEmpty)
    q.check("claude")
    wait { q.working.isEmpty }
    precondition(
      q.status("claude").condition == .auth && !q.status("claude").detail.contains("SECRET")
        && q.order == ["codex"])
    q.check("kimi")
    wait { q.working.isEmpty }
    precondition(
      q.status("kimi").condition == .available && d.data(forKey: "quota.kimi") == nil
        && q.current["kimi"] == nil && q.next["kimi"] == nil)
    q.enable("kimi")
    q.enable("kimi")
    q.refresh("kimi")
    wait { q.working.isEmpty }
    precondition(q.order == ["codex", "kimi"] && q.current["kimi"]?.lowest?.remaining == 81)
    let history = d.data(forKey: "quota.kimi")
    q.disable("kimi")
    q.due()
    wait { q.working.isEmpty }
    precondition(
      !q.order.contains("kimi") && q.next["kimi"] == nil && d.data(forKey: "quota.kimi") == history)
    q.merge(
      Bridge.Pref(enabledProviders: ["doubao", "kimi", "doubao", "all"], usageBarsShowUsed: true))
    let restart = Quotas(defaults: d, query: { _, _ in success })
    precondition(
      restart.used && restart.disabled == ["kimi"] && restart.order == ["doubao", "codex"])
    restart.enable("kimi")
    precondition(restart.points["kimi"]?.count == 1)
    wait { restart.working.isEmpty }
    precondition(restart.order.last == "kimi" && restart.disabled.isEmpty)
    for id in restart.order { restart.disable(id) }
    let before = Quotas(defaults: d)
    precondition(before.order.isEmpty && before.disabled.count == 3)
    let started = DispatchSemaphore(value: 0)
    let go = DispatchSemaphore(value: 0)
    let late = DispatchSemaphore(value: 0)
    let race = Quotas(
      defaults: d,
      query: { _, r in
        started.signal()
        _ = go.wait(timeout: .now() + 2)
        if r.cancelled {
          late.signal()
          throw QuotaFailure("late")
        }
        return success
      })
    race.enable("codex")
    precondition(started.wait(timeout: .now() + 2) == .success)
    race.disable("codex")
    race.enable("codex")
    go.signal()
    go.signal()
    precondition(late.wait(timeout: .now() + 2) == .success)
    wait { race.working.isEmpty }
    precondition(race.errors["codex"] == nil && race.status("codex").condition == .available)
    for (raw, expected) in [
      ("429", QuotaCondition.limited), ("timed out", .timeout), ("401", .auth),
      ("unsupported", .unsupported), ("forbidden", .unsupported), ("other", .failed),
    ] {
      precondition(ServiceStatus.classify(raw).condition == expected)
    }
    for raw in [#"{"status":401}"#, #"{"code":"invalid_api_key"}"#, #"{"message":"not signed in"}"#] {
      let sample = #"[{"provider":"claude","error":"# + raw + "}]"
      do {
        _ = try Bridge.parse(Data(sample.utf8), "claude")
        preconditionFailure("unexpected success")
      } catch let error as QuotaFailure { precondition(error.condition == .auth) }
    }
    var old = success
    old.date = Date.distantPast
    precondition(ServiceStatus.reading(old).condition == .stale)
    let credits = try Bridge.parse(
      Data(#"[{"provider":"openai","credits":{"balanceReadSucceeded":true,"remaining":0}}]"#.utf8),
      "openai")
    precondition(credits.credits == 0 && credits.pools.isEmpty)
    print(
      "Service management PASS", supported.count,
      "IDs, search, inactive probes, enable/disable, import, restore, late completion, errors, history, balance"
    )
  }
}
