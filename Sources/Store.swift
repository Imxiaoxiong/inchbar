import Foundation

struct DBError: Error { let message: String }
final class Store {
  private var db: OpaquePointer?
  init(_ file: String) throws {
    guard sqlite3_open(file, &db) == SQLITE_OK else { throw error }
    try exec(
      """
      PRAGMA journal_mode=DELETE;
      PRAGMA max_page_count=65536;
      CREATE TABLE IF NOT EXISTS minutes(m INTEGER PRIMARY KEY, value BLOB NOT NULL, disk REAL);
      CREATE TABLE IF NOT EXISTS events(id INTEGER PRIMARY KEY, value BLOB NOT NULL);
      """)
  }
  deinit { sqlite3_close(db) }
  var error: DBError { DBError(message: String(cString: sqlite3_errmsg(db))) }
  func exec(_ sql: String) throws {
    if sqlite3_exec(db, sql, nil, nil, nil) != SQLITE_OK { throw error }
  }
  func put<V: Encodable>(_ sql: String, _ value: V) throws {
    let data = try (JSONEncoder().encode(value) as NSData).compressed(using: .lzfse)
    var st: OpaquePointer?
    defer { sqlite3_finalize(st) }
    guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { throw error }
    try withExtendedLifetime(data) {
      guard sqlite3_bind_blob(st, 1, data.bytes, Int32(data.length), nil) == SQLITE_OK,
        sqlite3_step(st) == SQLITE_DONE
      else { throw error }
    }
  }
  func scan<V: Decodable>(_ sql: String, _ type: V.Type, _ work: (V) -> Void) throws {
    var st: OpaquePointer?
    defer { sqlite3_finalize(st) }
    guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { throw error }
    let decoder = JSONDecoder()
    while true {
      let r = sqlite3_step(st)
      if r == SQLITE_DONE { return }
      guard r == SQLITE_ROW, let bytes = sqlite3_column_blob(st, 0) else { throw error }
      try autoreleasepool {
        let data = NSData(
          bytesNoCopy: UnsafeMutableRawPointer(mutating: bytes),
          length: Int(sqlite3_column_bytes(st, 0)), freeWhenDone: false)
        work(try decoder.decode(type, from: data.decompressed(using: .lzfse) as Data))
      }
    }
  }
  func save(_ b: Bucket?, _ events: [Alert]) throws {
    try exec("BEGIN IMMEDIATE")
    do {
      if let b {
        let value = b.disk.map { String($0) } ?? "NULL"
        try exec("DELETE FROM minutes WHERE m<=\(b.minute-43200)")
        try exec(
          "DELETE FROM minutes WHERE m IN (SELECT m FROM minutes ORDER BY m LIMIT 720) AND (SELECT page_count FROM pragma_page_count)-(SELECT freelist_count FROM pragma_freelist_count)>64000"
        )
        try put("REPLACE INTO minutes VALUES(\(b.minute),?,\(value))", b)
      }
      for a in events { try put("INSERT INTO events(value) VALUES(?)", a) }
      if !events.isEmpty {
        try exec(
          "DELETE FROM events WHERE id NOT IN (SELECT id FROM events ORDER BY id DESC LIMIT 500)")
      }
      try exec("COMMIT")
    } catch {
      try? exec("ROLLBACK")
      throw error
    }
  }
  func recent() throws -> [Alert] {
    var a = [Alert]()
    try scan("SELECT value FROM events ORDER BY id DESC", Alert.self) { a.append($0) }
    return a
  }
  func load(_ start: Int, _ end: Int, _ work: (Bucket) -> Void) throws {
    try scan(
      "SELECT value FROM minutes WHERE m BETWEEN \(start) AND \(end) ORDER BY m", Bucket.self, work)
  }
  func totals(_ start: Int) throws -> [Int: Double] {
    var st: OpaquePointer?
    var result = [Int: Double]()
    defer { sqlite3_finalize(st) }
    guard
      sqlite3_prepare_v2(
        db, "SELECT m,disk FROM minutes WHERE m>=\(start) AND disk IS NOT NULL", -1, &st, nil)
        == SQLITE_OK
    else { throw error }
    while sqlite3_step(st) == SQLITE_ROW {
      result[Int(sqlite3_column_int64(st, 0))] = sqlite3_column_double(st, 1)
    }
    return result
  }
}
func clues(_ w: Writer) -> [String] {
  guard startTime(w.pid) == w.started else { return [] }
  let p = Process()
  let pipe = Pipe()
  p.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
  p.arguments = ["-nP", "-b", "-a", "-p", String(w.pid), "-Ffn"]
  p.standardOutput = pipe
  p.standardError = FileHandle.nullDevice
  do { try p.run() } catch { return [] }
  DispatchQueue.global().asyncAfter(deadline: .now() + 3) { if p.isRunning { p.terminate() } }
  let data = pipe.fileHandleForReading.readDataToEndOfFile()
  p.waitUntilExit()
  guard startTime(w.pid) == w.started else { return [] }
  var open = false
  var paths = [String]()
  for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
    if line.first == "f" { open = line.dropFirst().first?.isNumber == true }
    if open && line.hasPrefix("n/") && !line.hasPrefix("n/dev/") {
      paths.append(String(line.dropFirst().prefix(512)))
    }
  }
  return Array(
    Set(paths).sorted { a, b in
      func score(_ p: String) -> Int { p.hasSuffix("-wal") || p.hasSuffix(".log") ? 0 : 1 }
      return (score(a), a) < (score(b), b)
    }.prefix(8))
}
