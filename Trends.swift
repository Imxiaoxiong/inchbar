import Foundation

// Last observed load of each minute, embedded in the existing compressed minute record.
struct MinuteLoad: Codable {
  let cpu: Double?, ram: Double, rate: Double?
  // Legacy local minutes stored ticks as nanoseconds. Convert once, without rewriting the database.
  private let normalized = true
  init(cpu: Double?, ram: Double, rate: Double?) {
    self.cpu = cpu
    self.ram = ram
    self.rate = rate
  }
  init(from decoder: Decoder) throws {
    let data = try decoder.container(keyedBy: CodingKeys.self)
    let scale = try data.decodeIfPresent(Bool.self, forKey: .normalized) == true ? 1 : nanosecondsPerCPUTick
    cpu = try data.decodeIfPresent(Double.self, forKey: .cpu).map { $0 * scale }
    ram = try data.decode(Double.self, forKey: .ram)
    rate = try data.decodeIfPresent(Double.self, forKey: .rate)
  }
  static func snapshot(_ projects: [ProjectLoad]) -> [String: MinuteLoad] {
    var result = [String: MinuteLoad]()
    for project in projects where project.tracked {
      result[project.id] = MinuteLoad(cpu: project.cpu, ram: project.ram, rate: project.rate)
    }
    return result
  }
}
struct LoadTrend {
  var bins = Array(repeating: [MinuteLoad](), count: 24)
  let end: Int
  mutating func add(_ b: Bucket, _ project: String) {
    guard b.minute <= end, b.minute > end - 360, let load = b.activity?[project] else { return }
    bins[23 - (end - b.minute) / 15].append(load)
  }
  func series(_ key: KeyPath<MinuteLoad, Double?>) -> [Double?] {
    bins.map { rows in
      let known = rows.compactMap { $0[keyPath: key] }
      return known.isEmpty ? nil : known.reduce(0, +) / Double(known.count)
    }
  }
}
extension MinuteLoad { var memory: Double? { ram } }
extension Backend {
  func trend(_ id: String, minute: Int) throws -> LoadTrend {
    var trend = LoadTrend(end: minute)
    try store?.load(minute - 359, minute) { b in if b.minute != pending?.minute { trend.add(b, id) }
    }
    if let b = pending { trend.add(b, id) }
    return trend
  }
}
