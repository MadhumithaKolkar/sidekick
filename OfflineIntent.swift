import Foundation

struct OfflineIntent: Decodable {
  let labels: [String]
  let weights: [String:[Int]]
  static let shared = load("IntentModel")
  static let router = load("RouteModel")
  private static func load(_ name: String) -> Self? {
    guard let url = Bundle.main.url(forResource:name, withExtension:"json"),
          let data = try? Data(contentsOf:url) else { return nil }
    return try? JSONDecoder().decode(Self.self, from:data)
  }
  struct Result {
    let label: String
    let margin: Double
    var concern: Bool { label == "threat" || label == "distress" }
  }

  // Binary word and character features must match Dashboard/train_intent.py.
  func predict(_ input: String) -> Result {
    let unknown = Result(label:"uncertain",margin:0)
    guard labels.count >= 2, input.utf8.count <= 2048 else { return unknown }
    let text = input.lowercased().precomposedStringWithCanonicalMapping
    let valid = CharacterSet.alphanumerics.union(.nonBaseCharacters)
    var features = Set<String>()
    for word in text.unicodeScalars.split(whereSeparator:{ !valid.contains($0) }) {
      features.insert("=" + String(word))
      let padded = Array(("^" + String(word) + "$").unicodeScalars)
      for n in 3...4 where padded.count >= n {
        for i in 0...(padded.count-n) {
          features.insert(String(String.UnicodeScalarView(padded[i..<(i+n)])))
        }
      }
    }
    var scores = Array(repeating:0,count:labels.count)
    var hits = 0
    for key in features {
      guard let row = weights[key], row.count == labels.count else { continue }
      hits += 1
      for i in scores.indices { scores[i] += row[i] }
    }
    guard hits >= 5, hits*3 >= features.count else { return unknown }
    let order = scores.indices.sorted { scores[$0] > scores[$1] }
    let best = order[0]
    let scale = 10000 * sqrt(Double(hits))
    let margin = Double(scores[best] - scores[order[1]]) / scale
    return Result(label:Double(scores[best])/scale >= 0.30 && margin >= 0.09 ? labels[best] : "uncertain",margin:margin)
  }
}
