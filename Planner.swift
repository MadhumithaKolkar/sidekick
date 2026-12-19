import SwiftUI

enum Topic: String, Codable {
  case trip, battery, transport
  static func detect(_ text: String) -> Topic? {
    let s = Incident.normalized(text)
    if Incident.sensitive(s) || Incident.starts(s) || Router.intent(s, last: .Delhi) == .block {
      return nil
    }
    guard
      Incident.contains(
        s,
        [
          "compare", "tradeoff", "trade-off", "weigh", "backup plan", "pros and cons", "versus",
          "तुलना", "tulna", "फायदे", "फर्क", "better option",
        ])
    else { return nil }
    if Incident.contains(s, ["battery", "charging", "बैटरी"]) { return .battery }
    if Incident.contains(s, ["metro", "transfer", "bus", "मेट्रो"]) { return .transport }
    if Incident.contains(
      s, ["hike", "hiking", "trek", "trip", "navigation", "offline map", "यात्रा", "ट्रेक"])
    {
      return .trip
    }
    return nil
  }
  var description: String {
    switch self {
    case .trip: return "Compare offline navigation options for a day hike"
    case .battery: return "Compare conserving battery and saving checkpoints"
    case .transport: return "Compare transfer plans without mobile data"
    }
  }
  var local: String {
    switch self {
    case .trip:
      return
        "Save the area and a starting point before leaving. Carry a separate map as a backup. Saved points show straight-line distances only."
    case .battery:
      return
        "Save points at important turns. Manual fixes use less continuous power, but leave gaps. Keep a backup map."
    case .transport:
      return
        "Save your transfer station and exit details in a note, and check station signs before changing lines."
    }
  }
}
struct PlanRequest: Codable {
  let topic: Topic
  let language: String
}
struct PlanResult: Codable { let input: Int, output: Int, text: String }
enum Meter {
  // Paid standard text rate in USD per million. Fixed planning assumption ₹100 / USD.
  static let reserve = 5.0
  static func paise(_ input: Int, _ output: Int) -> Double {
    (Double(input) * 0.25 + Double(output) * 1.50) * 100 * 100 / 1_000_000
  }
  static func canStart(_ spent: Double) -> Bool { spent + reserve < 100 }
  static func amount(_ n: Double) -> String { n == 0 ? "₹0" : String(format: "₹%.3f", n / 100) }
}
extension Log {
  var isCloud: Bool { route.hasPrefix("Open") || route.hasPrefix("Gemini") }
}
@MainActor extension Assistant {
  var spend: Double { db.logs.reduce(0) { $0 + (charges[$1.id.uuidString] ?? 0) } }
  var costLabel: String { Meter.amount(spend) }
  func plan(_ topic: Topic, _ question: String) async {
    currentQuestion = question
    status = "Comparing options · Checking local coverage"
    let language = ["English", "Hinglish", "Hindi"].contains(replyLanguage) ? replyLanguage : "English"
    let allowed = ServiceRoute.planner(connected, enabled:plannerEnabled, spent:spend) == .approval
    let why = "Multi-step comparison · Local notes cannot compare these options"
    feed.emit(
      "Route", "Compare options",
      allowed
        ? why
        : !connected
          ? "No signal · Offline guide"
          : !plannerEnabled ? "Cloud planner disabled" : "Budget guard", online: connected)
    var approved = false
    if allowed {
      approved = await withCheckedContinuation { continuation in
        plannerReply = continuation
        proposalTopic = topic
      }
    }
    let start = Date()
    var result = topic.local
    var decision = connected ? "Local planning guide" : "Offline guide"
    var route = "Local · Guide"
    var charge = 0.0
    var failed = false
    var cloud = false
    if approved && connected && Meter.canStart(spend), let url = Self.plannerURL {
      signalRoute("Cloud · Gemini", "Approved comparison · fixed topic only")
      status = "Calling Gemini · Comparing trade-offs"
      feed.emit(
        "Policy", "Cloud approved", "Fixed topic + language only · Budget reserved", online: true)
      await Task.yield()
      var request = URLRequest(url: url, timeoutInterval: 10)
      request.httpMethod = "POST"
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.httpBody = try? JSONEncoder().encode(PlanRequest(topic: topic, language: language))
      let session = URLSession(configuration: .ephemeral)
      defer { session.invalidateAndCancel() }
      cloud = true
      do {
        let (data, response) = try await session.data(
          for: request, delegate: WeatherService.NoRedirect())
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
          throw URLError(.badServerResponse)
        }
        let answer = try JSONDecoder().decode(PlanResult.self, from: data)
        guard (1...512).contains(answer.input), (0...192).contains(answer.output),
          !answer.text.isEmpty
        else { throw URLError(.cannotParseResponse) }
        charge = Meter.paise(answer.input, answer.output)
        result = answer.text
        decision = "Multi-step comparison · Gemini"
        route = "Gemini · \(answer.input) in / \(answer.output) out · \(Meter.amount(charge))"
      } catch {
        failed = true
        charge = Meter.reserve
        decision = "Cloud unavailable · Local guide · 5p reserved"
        route = "Gemini · Failed · 5p reserve, usage unknown"
      }
    }
    let l = Log(route: route, ms: Int(Date().timeIntervalSince(start) * 1000))
    if charge > 0 {
      charges[l.id.uuidString] = charge
      UserDefaults.standard.set(charges, forKey: "plannerCosts")
    }
    db.logs.append(l)
    traces[l.id] = TurnTrace(
      reason: decision, classifyMs: 0,
      policy: cloud ? "Fixed planning category only. " + route : "No external call")
    persist()
    feed.emit(
      "Turn", "Compare options", decision + (cloud ? " · " + route : ""), online: connected,
      remote: cloud, ms: l.ms, status: failed ? "failed" : "observed", cost: charge)
    turns.append(Turn(input: question, answer: result, decision: decision, cloud: cloud))
    if db.speak { voice.say(result, locale) }
  }
  static var plannerURL: URL? {
    #if targetEnvironment(simulator)
      return URL(string: "http://127.0.0.1:8766/plan")
    #else
      guard let value = Bundle.main.object(forInfoDictionaryKey: "SidekickPlannerURL") as? String,
        let url = URL(string: value), url.scheme == "https"
      else { return nil }
      return url
    #endif
  }
  func approvePlan(_ value: Bool) {
    let callback = plannerReply
    plannerReply = nil
    proposalTopic = nil
    callback?.resume(returning: value)
  }
}
struct RouteCard: View {
  @ObservedObject var a: Assistant
  var topic: Topic
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Label("Cloud suggested · Compare options", systemImage: "cloud").foregroundStyle(Color.gold)
        .font(.studio(16))
      Text(
        "Local guidance covers the basics. Gemini can compare trade-offs. Only this topic and your language leave the phone."
      ).font(.footnote)
      Text(topic.description).font(.studio(14))
      HStack {
        Button("Use local guide") { a.approvePlan(false) }
        Spacer()
        Button("Call once · ≤5p") { a.approvePlan(true) }.buttonStyle(.borderedProminent).tint(
          .lime
        ).foregroundStyle(Color.graphite)
      }
    }.card().padding(14)
  }
}
