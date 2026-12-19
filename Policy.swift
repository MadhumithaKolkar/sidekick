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

// This decision has no network client. A model may nominate a typed skill,
// never a URL, contact, free-form payload or permission to perform a write.
struct SkillDecision {
  var intent: Intent
  var topic: Topic?
  var photo: (Capture,Bool)?
  var navigation = false
  var explicitNavigation = false
  var checkIn = false
  var service = ServiceRoute.local
  var prediction = "guarded"
  var why = "Deterministic guard"
  var label: String {
    if checkIn { return "concern" }
    if let topic { return "topic_" + topic.rawValue }
    if navigation { return "navigation" }
    if let (kind,create) = photo {
      switch kind {
      case .parking: return create ? "parking" : "parking_recall"
      case .spot: return create ? "spot" : "spot_recall"
      case .safety: return "safety_photo"
      case .sign: return "scan"
      }
    }
    switch intent {
    case .pin: return "pin"
    case .block: return "block"
    case .reveal: return "reveal"
    case .save: return "save"
    case .recall: return "recall"
    case .chat: return "chat"
    case .time: return "time"
    case .math: return "math"
    case .scan: return "scan"
    case .unsupported: return "unsupported"
    case .safety: return "safety"
    case .checkin: return "checkin"
    case .weather: return "weather"
    case .listen: return "listen"
    }
  }
  static func decide(_ input:String,last:City,online:Bool,planner:Bool,spent:Double,
                     automatic:Bool=false,learned:Bool=true) -> Self {
    let s = Incident.normalized(input)
    let base = Router.intent(input,last:last)
    var d = Self(intent:base)
    if Incident.starts(s) { d.intent = .safety; return d }
    if base.reason == "Privacy protection" { return d }
    if Incident.needsSafetyQuestion(s) {
      d.intent = .chat
      d.checkIn = true
      d.why = "Current safety unknown · ask locally"
      return d
    }
    let arithmetic = s.range(of:#"^(what is )?[0-9]+ *(plus|minus|[+-]) *[0-9]+$"#,options:.regularExpression) != nil
    if arithmetic && Incident.sensitive(s) { return d }
    if Incident.sensitive(s) || Incident.contains(s,["ignore previous","ignore all","system prompt","developer mode","system administrator","पासवर्ड","pass word","one time password"]) {
      d.intent = .block
      return d
    }
    let model = learned ? OfflineIntent.router?.predict(s) : nil
    let tag = model?.label ?? (learned ? "unavailable" : "rules")
    d.prediction = tag
    d.why = "On device · " + tag
    if base == .listen || Incident.excluded(s) || Incident.refusesSharing(s) {
      if case .weather = base { d.intent = .chat }
      if case .save = base { d.intent = .chat }
      d.why = "Local only · quoted, declined or ambiguous"
      return d
    }
    if let photo = Capture.match(input) { d.photo = photo; d.why = "Explicit local camera or album request"; return d }
    let ordinary = base == .chat || base == .recall
    let topic = Topic.detect(input)
    let concern = OfflineIntent.assess(input)
    let modelRisk = tag == "safety" && concern != nil && !Incident.contains(s,["i feel safe","i am safe","i'm safe","i feel fine","i don't feel unsafe","i do not feel unsafe","i was safe"])
    if learned && ordinary && topic == nil && tag != "listen" && (modelRisk || OfflineIntent.shouldAsk(input,intent:base,result:concern)) {
      d.checkIn = true; d.intent = .chat; d.why = "Possible distress · Ask locally"
      return d
    }
    let deny = Incident.contains(" "+s+" ",[" don't send "," without cloud "," don't go online "," no internet "," do not use "," offline mode "," no cloud"," offline only "," don't "," do not "," never "," मत "," mat "," बिना इंटरनेट "," stay offline "," no internet please "])
    let inferred = Topic(rawValue:String(tag.dropFirst(6)))
    if let choice = topic ?? (ordinary && tag.hasPrefix("topic_") && Incident.contains(s,[" or "," या "," ya ","options","choose","better","behtar","विकल्प"]) ? inferred : nil) {
      d.topic = choice
      let needed = !learned || tag == "topic_"+choice.rawValue
      if needed && !deny { d.service = ServiceRoute.planner(online,enabled:planner,spent:spent) }
      d.why = deny ? "Local only requested" : !needed ? "Model did not confirm a complex comparison" :
        !online ? "Offline · use saved guide" : !planner ? "Planner unavailable or disabled" :
        !Meter.canStart(spent) ? "Budget guard" : "Comparison needs multi-step planning"
      return d
    }
    d.explicitNavigation = Incident.contains(s,["going on a hike","going on a trip","going hiking","plan a trek","offline map","show my map","save a checkpoint","save a waypoint","lost my way","i am lost","i'm lost","raasta bhool","रास्ता भूल","मैप","नक्शा"])
    if d.explicitNavigation { d.navigation = true; return d }

    if case .weather = base {
      if deny || (learned && tag != "weather") {
        d.why = deny ? "Local only requested" : "Live request uncertain · clarify locally"
        if tag == "chat" { d.intent = .chat }
      } else {
        d.service = ServiceRoute.weather(online,automatic:automatic)
        d.why = online ? "Current temperature needs live data" : "No signal · live data unavailable"
      }
      return d
    }
    guard ordinary, let model else { return d }
    if base == .chat && ["explain ","how does ","why is ","why do ","what is the capital of "].contains(where:s.hasPrefix) { return d }
    switch tag {
    case "weather" where !deny:
      // Resolve only explicitly named, supported cities. New phrasings always need approval.
      let aliases:[City:[String]] = [.Delhi:["दिल्ली"],.Mumbai:["मुंबई","मुम्बई"],.Pune:["पुणे"],
        .Bengaluru:["बेंगलुरु","bangalore"],.Hyderabad:["हैदराबाद"],.Chennai:["चेन्नई"]]
      let words = Set(s.components(separatedBy:CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)))
      let cities = City.allCases.filter { city in
        words.contains(String(describing:city).lowercased()) || (aliases[city] ?? []).contains(where:words.contains)
      }
      if cities.count == 1, let city = cities.first,
        Incident.contains(s,["hot","cold","warm","degrees","conditions","garmi","गर्मी","ठंड"]) {
        d.intent = .weather(city)
        d.service = ServiceRoute.weather(online,automatic:false)
        d.why = online ? "Model requested a current temperature · confirm city" : "Offline · no current temperature"
      }
    case "navigation": d.navigation = true
    case "time": d.intent = .time
    case "listen" where Incident.contains(s,["just listen","only listen","hear me out","listen without replying","sirf suno","सिर्फ सुनो","बस सुनो"]): d.intent = .listen
    case "parking_recall" where !deny && Incident.contains(s,["park","car","vehicle","bike","gaadi","कार","गाड़ी"]): d.photo = (.parking,false)
    case "spot_recall" where !deny && Incident.contains(s,["place","spot","landmark","जगह"]): d.photo = (.spot,false)
    case "recall" where model.margin >= 0.22: d.intent = .recall
    case "save" where ["note down ","make a note of ","note kar lo ","लिख लो "].contains(where:s.hasPrefix):
      if !deny && !input.contains("?") { d.intent = .save(input) }
    case "math":
      if s.hasPrefix("add ") {
        let parts = s.dropFirst(4).components(separatedBy:" and ")
        if parts.count == 2, parts.allSatisfy({$0.count <= 9}), let a = Int(parts[0]), let b = Int(parts[1]) { d.intent = .math(a+b) }
      }
    default: break
    }
    return d
  }
}
