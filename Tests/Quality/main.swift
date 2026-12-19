import Foundation
var q = LocalQuality()
for _ in 0..<4 { q.record(failed:false,remote:false,ms:1499) }
precondition(q.latest == nil && q.collecting.turns == 4)
q.record(failed:false,remote:false,ms:0)
precondition(q.latest?.timed == 4 && q.latest?.slow == 0 && q.findings.isEmpty)
let bytes = try JSONEncoder().encode(q)
var resumed = try JSONDecoder().decode(LocalQuality.self, from:bytes)
for n in 0..<5 { resumed.record(failed:n<2,remote:n<2,ms:1500) }
precondition(resumed.previous?.timed == 4 && resumed.latest?.slow == 3)
precondition(resumed.findings.count == 5 && LocalQuality.demo.findings.count == 5)
for _ in 0..<5 { resumed.record(failed:false,remote:false,ms:100) }
precondition(resumed.previous?.failures == 2 && resumed.findings.isEmpty)
print("PASS windows, persistence, thresholds, regressions, recovery and demo")
