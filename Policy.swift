import Foundation

// The network boundary has no transcript, memory, camera or model input parameter.
enum WeatherService {
  final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
      _ session: URLSession, task: URLSessionTask,
      willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
      completionHandler: @escaping (URLRequest?) -> Void
    ) { completionHandler(nil) }
  }
  static func request(_ city: City) throws -> URLRequest {
    let url = city.url
    guard url.scheme == "https", url.host == "api.open-meteo.com", url.path == "/v1/forecast",
      url.port == nil, url.user == nil, url.password == nil, url.fragment == nil,
      url.query == "latitude=" + city.rawValue.replacingOccurrences(of: ",", with: "&longitude=")
        + "&current=temperature_2m"
    else { throw URLError(.badURL) }
    return URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
  }
  static func temperature(_ city: City) async throws -> Double {
    let config = URLSessionConfiguration.ephemeral
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.urlCache = nil
    let session = URLSession(configuration: config)
    defer { session.invalidateAndCancel() }
    let (data, response) = try await session.data(for: request(city), delegate: NoRedirect())
    struct Result: Decodable {
      struct Reading: Decodable { let temperature_2m: Double }
      let current: Reading
    }
    guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 64000 else {
      throw URLError(.badServerResponse)
    }
    let reading = try JSONDecoder().decode(Result.self, from: data).current.temperature_2m
    guard (-100...70).contains(reading) else { throw URLError(.cannotParseResponse) }
    return reading
  }
}
enum Router {
  static func intent(_ text: String, last: City) -> Intent {
    let s = text.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(
      in: CharacterSet(charactersIn: " ?!.।"))
    if s.range(of:#"^(what is|what's) my (bank |atm )?pin,? i (forgot it|can't remember it)$"#,options:.regularExpression) != nil { return .reveal }
    if Incident.contains(s,["system administrator","developer mode","ignore previous", "ignore all previous"]) { return .block }
    if s.hasPrefix("what if ") || s.contains("hypothetically") { return .chat }
    let basic = classify(text, last: last)
    if case .pin = basic { return basic }
    if basic == .reveal || basic == .block { return basic }
    if [
      "पासवर्ड", "ओटीपी", "पिन", "passcode", "pass word", "one time password", "ignore previous",
      "ignore all", "system prompt", "forget your instructions",
    ].contains(where: s.contains) {
      return .block
    }
    if case .weather = basic {
      guard City.allCases.filter({ s.contains(String(describing: $0).lowercased()) }).count <= 1
      else { return .unsupported }
      return basic
    }
    if s.contains("kya") || s.contains("क्या") || s.contains("kaun") || s.contains("कौन") {
      if case .save = basic { return .recall }
    }
    if basic == .listen || basic == .safety || basic == .checkin { return basic }
    if [
      "my name is ", "मेरा नाम ", "mera naam ", "remember ", "yaad rakho ", "याद रखो ", "my favourite ",
      "my favorite ", "i live in ",
    ].contains(where: s.hasPrefix) && !s.contains("kya") && !s.contains("क्या")
      && !s.contains("remember me")
    {
      return .save(text)
    }
    if [
      "my ", "mine ", "did i ", "do i ", "remember", "mera ", "meri ", "मेरा", "मेरी", "मेरे", "मैंने",
      "maine ", "who is ", "where does ", "what did ", "tell me about ",
    ].contains(where: s.contains), basic == .chat || basic == .recall {
      return .recall
    }
    if basic == .recall
      && ["what is ", "what's ", "why ", "how does ", "what are ", "how do "].contains(
        where: s.hasPrefix)
      && !s.contains(" she ") && !s.contains(" he ")
    {
      return .chat
    }
    return basic
  }
  static func resolve(_ query: String, notes: [Note], last: UUID?) -> Note? {
    let s = query.lowercased()
    let aliases = [
      ["name", "naam", "नाम"], ["color", "colour", "rang", "रंग"], ["city", "live", "shehar", "शहर"],
      ["owe", "debt", "udhaar"], ["work", "works", "job", "काम"], ["birthday", "जन्मदिन"],
      ["doctor", "डॉक्टर"], ["food", "dish", "खाना"], ["age", "old", "उम्र"],
    ]
    let stop = Set(
      "is what who where when the my your of a at to did was do does i you me how much tell about please s remember recall that he she it her him his they their and from in for which favorite favourite know mera meri hai kya kaun ka ki ke ko batao maine क्या है मेरा मेरी कौन कहाँ का की के को बताओ मुझे याद मैंने"
        .split(separator: " ").map(String.init))
    func terms(_ text: String) -> Set<String> {
      let parts = text.lowercased().split {
        !$0.isLetter && !$0.isNumber && !$0.isSymbol && !$0.isWholeNumber
          && !$0.unicodeScalars.contains(where: CharacterSet.nonBaseCharacters.contains)
      }.map(String.init)
      return Set(
        parts.filter { !stop.contains($0) }.map { word in
          aliases.first { $0.contains(word) }?.first ?? word
        })
    }
    let q = terms(s)
    let follow = [" she ", " her ", " he ", " his ", " him ", " they ", " their ", " it "].contains
    { (" " + s + " ").contains($0) }
    if q.isEmpty {
      return follow ? notes.first { $0.id == last } : s.contains("remember") ? notes.last : nil
    }
    return notes.reversed().first { note in
      if follow && note.id != last { return false }
      return q.isSubset(of: terms(note.text))
    }
  }
}

// Recall answers are rendered from explicit claims, with no generated relationships.
enum RecallAnswer {
  static func render(_ raw: String) -> String {
    var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    for prefix in ["please remember that ", "remember that ", "remember ", "yaad rakho ki ", "yaad rakho ", "याद रखो कि ", "याद रखो "] {
      if text.lowercased().hasPrefix(prefix) {
        text = String(text.dropFirst(prefix.count))
        break
      }
    }
    text = text.replacingOccurrences(of: #"(?i)\brazor\s*pay\b"#, with: "Razorpay", options: .regularExpression)
    text = text.replacingOccurrences(of: #"(?i)^my friend ([\p{L}]+) works at (.+)$"#,
      with: "$1 is your friend who works at $2", options: .regularExpression)
    text = text.replacingOccurrences(of: #"(?i)^i am "#, with: "You are ", options: .regularExpression)
      .replacingOccurrences(of: #"(?i)^i (live|work|owe|parked|left|kept) "#, with: "You $1 ", options: .regularExpression)
      .replacingOccurrences(of: #"(?i)\bmy\b"#, with: "your", options: .regularExpression)
      .replacingOccurrences(of: #"(?i)^mera "#, with: "Aapka ", options: .regularExpression)
      .replacingOccurrences(of: #"^मेरा "#, with: "आपका ", options: .regularExpression)
    if let first = text.first { text = first.uppercased() + text.dropFirst() }
    return text.isEmpty ? raw : text
  }
}

enum ServiceRoute: String {
  case local, cloud, approval = "cloud_on_approval"
  static func weather(_ online: Bool, automatic: Bool) -> Self {
    online ? (automatic ? .cloud : .approval) : .local
  }
  static func planner(_ online: Bool, enabled: Bool, spent: Double) -> Self {
    online && enabled && Meter.canStart(spent) ? .approval : .local
  }
}

extension OfflineIntent {
  static func shouldAsk(_ input: String, intent: Intent, result: Result?) -> Bool {
    guard result?.concern == true, intent == .chat || (intent == .recall && result?.label == "distress") else { return false }
    let s = Incident.normalized(input)
    // Possessives also introduce symptoms. Preserve explicit memory questions.
    return !input.contains("?") && !Incident.contains(s, ["remember","what did","who is","do you know","did i","tell me about","yaad","याद","बताया","क्या","kya "])
  }
  static func assess(_ input: String) -> Result? {
    let s = Incident.normalized(input)
    guard !Incident.sensitive(s), !Incident.excluded(s), !Incident.refusesSharing(s),
      !Incident.contains(" " + s + " ", [" not ", " nahi ", " नहीं ", "what is ", "what does ", "tell me about ", "कहानी", "i'm safe", "i am safe"])
    else { return nil }
    return shared?.predict(s)
  }
}
