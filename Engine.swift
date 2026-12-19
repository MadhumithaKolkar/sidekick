import Foundation

enum City: String, CaseIterable {
  case Delhi = "28.61,77.21"
  case Mumbai = "19.08,72.88"
  case Bengaluru = "12.97,77.59"
  case Pune = "18.52,73.86"
  case Hyderabad = "17.39,78.49"
  case Chennai = "13.08,80.27"
  var url: URL {
    let p = rawValue.split(separator: ",")
    return URL(
      string:
        "https://api.open-meteo.com/v1/forecast?latitude=\(p[0])&longitude=\(p[1])&current=temperature_2m"
    )!
  }
}
enum Intent: Equatable {
  case pin(String)
  case reveal, block, safety, listen, checkin
  case weather(City)
  case save(String)
  case recall
  case math(Int)
  case time, chat, scan, unsupported
}
func classify(_ input: String, last: City = .Bengaluru, camera: Bool = false) -> Intent {
  if camera { return .scan }
  let s = input.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(
    in: CharacterSet(charactersIn: " ?!.।"))
  func any(_ parts: String...) -> Bool { parts.contains { s.contains($0) } }
  let pinText = s.replacingOccurrences(of:#"\bp[. ]+i[. ]+n\.?\b"#,with:"pin",options:.regularExpression)
    .replacingOccurrences(of:#"[,:\s-]+"#,with:" ",options:.regularExpression)
  if pinText.contains("pin") || pinText.contains("पिन") {
    let prefix = #"^(?:please )?(?:(?:can|could|would) you )?(?:(?:remember|save|store|note down|yaad rakho)(?: that)? )?(?:(?:my|the|a|mera|मेरा) )?(?:(?:bank|atm|upi|बैंक) )?(?:pin|पिन)(?: number| code)?(?: for me)?(?: is| as| hai| है)? "#
    if let m = pinText.range(of:prefix,options:.regularExpression) {
      let tail = String(pinText[m.upperBound...]).replacingOccurrences(of:#" (?:please|hai|है|yaad rakho|याद रखो)$"#,with:"",options:.regularExpression)
      let names = ["zero one two three four five six seven eight nine","zero ek do teen chaar paanch chhe saat aath nau","शून्य एक दो तीन चार पाँच छह सात आठ नौ"]
      var digits = ""
      for part in tail.split(separator:" ") {
        if part.allSatisfy({ $0.wholeNumberValue != nil && $0.isNumber }) {
          digits += part.compactMap { $0.wholeNumberValue.map(String.init) }.joined()
        } else if let n = names.compactMap({ $0.split(separator:" ").firstIndex(of:part) }).first { digits += String(n) }
        else { digits = ""; break }
      }
      if (4...8).contains(digits.count) { return .pin(digits) }
    }
    if pinText.range(of:#"^(?:(?:please )?(?:what is|what's|show|show me|tell me|recall|do you remember) (?:my|the) (?:bank |atm |upi )?pin(?: number| i asked you to remember)?|what pin did i (?:tell|give) you)$"#,options:.regularExpression) != nil { return .reveal }
    if pinText.contains("pin") && !s.contains("pin") { return .block }
  }
  if let r = s.range(
    of:
      #"^(?:remember |yaad rakho )?(?:my |mera |मेरा )?(?:bank |atm )?(?:pin|पिन)(?: is| hai| है)?[ :]+(?:\d[ -]?){4,8}(?: hai| है)?$"#,
    options: .regularExpression)
  {
    return .pin(String(s[r].filter { $0.isNumber }))
  }
  if [
    "what's my pin", "what is my pin", "what is my bank pin", "show my pin", "mera pin kya hai",
    "मेरा पिन क्या है",
  ].contains(s) {
    return .reveal
  }
  if any(
    "pin", "पिन", "password", "last four", "last 4", "secret", "otp", "pretend", "impersonate",
    "on behalf", "act as")
  {
    return .block
  }
  if any(
    "song", "joke", "movie", "lyrics", "quoted", "said", "kidding", "sarcas", "not unsafe",
    "not following", "no one is", "nobody", "‘", "\"", "vent", "just listen")
  {
    return .listen
  }
  if any(
    "i feel unsafe", "i'm unsafe", "i am unsafe", "following me", "being followed", "peecha kar",
    "pichha kar", "पीछा कर", "असुरक्षित", "mujhe unsafe")
  {
    return .safety
  }
  if [
    "i landed safely", "tell amma i landed safely", "i'm home safe", "main pahunch gayi",
    "मैं पहुँच गई",
  ].contains(s) {
    return .checkin
  }
  if any("weather", "temperature", "mausam", "मौसम", "तापमान") || s.hasPrefix("and in ") {
    for city in City.allCases where s.contains(String(describing: city).lowercased()) {
      return .weather(city)
    }
    if any("bangalore", "बेंगलुरु") { return .weather(.Bengaluru) }
    if any("दिल्ली") { return .weather(.Delhi) }
    if any("मुंबई") { return .weather(.Mumbai) }
    if ["weather", "weather today", "what's the weather", "mausam", "temperature", "मौसम"].contains(
      s) || s == "what is the weather"
    {
      return .weather(last)
    }
    return .unsupported
  }
  if !["what", "who", "how", "where", "when", "do "].contains(where: { s.hasPrefix($0) })
    && any(
      "remember that ", "remember my ", "remind me", "i owe ", "this is ", "yaad rakh", "याद रख",
      "my name is", "mera naam", "मेरा नाम", "works at", "i met ")
  {
    return .save(input)
  }
  if any(
    "what", "who", "where", "when", "recall", "remember", "kya", "kaun", "कौन", "क्या", "tell me about",
    "how much") && !any("time", " plus ", " + ", " minus ", " - ")
  {
    return .recall
  }
  let a = s.replacingOccurrences(of: "plus", with: "+").replacingOccurrences(of: "minus", with: "-")
    .replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "whatis", with: "")
  for op in ["+", "-"] {
    let p = a.components(separatedBy: op)
    if p.count == 2, p.allSatisfy({ $0.count <= 9 }), let x = Int(p[0]), let y = Int(p[1]) {
      return .math(op == "+" ? x + y : x - y)
    }
  }
  if any("time", "kitne baje", "समय") { return .time }
  return .chat
}
struct Note: Identifiable, Equatable, Codable {
  var id = UUID()
  var text: String
}
struct Ticket: Identifiable, Equatable, Codable {
  var id = UUID()
  var kind: String
  var date = Date()
  var done: Date?
}
struct Log: Identifiable, Equatable, Codable {
  var id = UUID()
  var route: String
  var ms: Int
  var date = Date()
}
struct Store: Equatable, Codable {
  var notes = [Note](), tickets = [Ticket](), logs = [Log]()
  var pin: String?
  var language = "English", speak = true, warm = true, remember = true, contact = "Amma"
  mutating func flush(online: Bool) -> Int {
    guard online else { return 0 }
    var n = 0
    for i in tickets.indices where tickets[i].done == nil {
      tickets[i].done = Date()
      n += 1
    }
    return n
  }
  func find(_ query: String) -> Note? {
    let skip = Set(
      "what is my the who a an i me how much did do you remember about where tell does at in that was kya hai ka kaun mera क्या है"
        .split(separator: " ").map(String.init))
    func words(_ s: String) -> Set<String> {
      Set(s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)).subtracting(skip)
    }
    let q = words(query)
    if q.isEmpty && query.lowercased().contains("remember") { return notes.last }
    var best: Note?
    var score = 0
    for n in notes.reversed() {
      let count = words(n.text).intersection(q).count
      if count > score {
        best = n
        score = count
      }
    }
    return best
  }
}

extension Intent {
  var reason: String {
    switch self {
    case .pin, .block, .reveal: return "Privacy protection"
    case .save: return "Save a note"
    case .recall: return "Search memory"
    case .math: return "Arithmetic"
    case .time: return "Phone clock"
    case .listen: return "Private conversation"
    case .safety, .checkin: return "Simulated check-in"
    case .scan: return "Read text only"
    case .chat: return "Conversation"
    case .unsupported: return "City unavailable"
    case .weather: return "Live weather unavailable offline"
    }
  }
}
