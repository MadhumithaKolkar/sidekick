import Foundation

// Only counts and duration buckets survive the turn. No event IDs, dates or text.
struct LocalQuality: Codable, Sendable {
  struct Window: Codable, Sendable {
    var turns = 0, failures = 0, slow = 0, timed = 0, cloud = 0
  }
  var previous: Window?
  var latest: Window?
  var collecting = Window()
  mutating func record(failed: Bool, remote: Bool, ms: Int?) {
    collecting.turns += 1
    if failed { collecting.failures += 1 }
    if remote { collecting.cloud += 1 }
    if !remote, let ms, ms > 0 {
      collecting.timed += 1
      if ms >= 1500 { collecting.slow += 1 }
    }
    if collecting.turns == 5 {
      previous = latest
      latest = collecting
      collecting = Window()
    }
  }
  var findings: [String] {
    guard let w = latest else { return [] }
    var issues = [String]()
    if w.failures >= 2 { issues.append("Repeated turn failures. Replay the offline safety and routing tests.") }
    if w.slow >= 2 { issues.append("Repeated slow local turns. Check model warm-up and playback timing.") }
    if let b = previous {
      if w.failures >= b.failures + 2 { issues.append("Failures increased by \(w.failures - b.failures) in five turns.") }
      if w.cloud >= b.cloud + 2 { issues.append("More cloud turns. Review whether fresh data was needed.") }
      if w.timed >= 3 && b.timed >= 3 && Double(w.slow)/Double(w.timed) - Double(b.slow)/Double(b.timed) >= 0.4 {
        issues.append("The share of slow local turns rose by at least 40 percentage points.")
      }
    }
    return issues
  }
  static var demo: Self {
    var q = Self()
    for i in 0..<10 { q.record(failed:i >= 8, remote:i >= 8, ms:i >= 6 ? 1800 : 300) }
    return q
  }
}

actor QualityStore {
  static let shared = QualityStore()
  private let folder = URL.applicationSupportDirectory.appending(path:"SidekickQuality")
  private var file: URL { folder.appending(path:"summary.json") }
  func read() throws -> LocalQuality {
    guard FileManager.default.fileExists(atPath:file.path) else { return LocalQuality() }
    return try JSONDecoder().decode(LocalQuality.self,from:Data(contentsOf:file))
  }
  func add(failed: Bool, remote: Bool, ms: Int?) throws {
    var q = try read()
    q.record(failed:failed,remote:remote,ms:ms)
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    var url = folder
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try url.setResourceValues(values)
    try JSONEncoder().encode(q).write(to:file,options:[.atomic,.completeFileProtection])
  }
}
