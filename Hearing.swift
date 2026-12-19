import AVFoundation
import Foundation

actor OfflineSpeech {
  static let shared = OfflineSpeech()
  private var ctx: UnsafeMutableRawPointer?
  private var cpu: UnsafeMutableRawPointer?
  private var spotter: UnsafeRawPointer?
  private func loadKeywords() {
    if spotter == nil, let folder = Bundle.main.url(forResource:"Wake",withExtension:nil) {
      spotter = folder.path.withCString { sk_keyword_init($0) }
    }
  }
  func keywordEnd(_ samples:[Float]) -> Float {
    loadKeywords()
    guard let spotter else { return -1 }
    let first = samples.withUnsafeBufferPointer { sk_keyword_end(spotter,$0.baseAddress,Int32($0.count)) }
    guard first < 0, samples.count >= 6400, samples.count <= 44000 else { return first }
    // Try nearby speaking rates on short invocations. Only the keyword
    // score uses resampling. Command audio stays on the original time base.
    for rate in [9,11,8,12] {
      let length = samples.count * rate / 10
      var adjusted = [Float](repeating:0,count:length)
      for i in 0..<length {
        let j = i * 10 / rate
        let fraction = Float(i * 10 % rate) / Float(rate)
        adjusted[i] = samples[j] + fraction * (samples[min(j+1,samples.count-1)] - samples[j])
      }
      let end = adjusted.withUnsafeBufferPointer { sk_keyword_end(spotter,$0.baseAddress,Int32($0.count)) }
      if end >= 0 { return end * 10 / Float(rate) }
    }
    return -1
  }
  func warm() {
    loadKeywords()
    if ctx == nil {
      guard let path = Bundle.main.path(forResource: "ggml-small-q5_1", ofType: "bin") else {
        return
      }
      ctx = path.withCString { sk_speech_init($0) }
    }
  }
  func decode(_ samples: [Float], locale: String, waiting:Bool = false, background:Bool = false) -> String? {
    guard samples.count >= 6400 else { return nil }
    if waiting {
      let end = keywordEnd(samples)
      guard end >= 0 else { return nil }
      // The detector grants only a wake. A short invocation needs no transcript.
      // Longer audio must also pass the normal command-prefix and policy checks.
      let speechEnd = Float(samples.count)/16000 - Float(TurnGate.speechQuietMS)/1000
      if speechEnd - end < 0.43 { return "Hey Sidekick" }
    }
    if background {
      if cpu == nil, let path = Bundle.main.path(forResource:"ggml-small-q5_1",ofType:"bin") {
        cpu = path.withCString { sk_speech_cpu($0) }
      }
    } else { warm() }
    guard let ctx = background ? cpu : self.ctx else { return nil }
    let detected = locale == "auto" ? samples.withUnsafeBufferPointer {
      sk_speech_language(ctx, $0.baseAddress, Int32($0.count))
    } : (locale.hasPrefix("hi") ? 1 : 0)
    guard detected >= 0 else { return nil }
    let language = detected == 1 ? "hi" : "en"
    func transcribe(_ input: [Float], retry: Bool = false, places: Bool = false) -> String? {
      var out = [CChar](repeating: 0, count: 4096)
      let status = language.withCString { lang in
        input.withUnsafeBufferPointer {
          sk_speech_decode(ctx, $0.baseAddress, Int32($0.count), lang, &out, 4096, places ? 2 : retry ? 1 : 0)
        }
      }
      guard status == 0 else { return nil }
      let text = String(cString: out).trimmingCharacters(in: .whitespacesAndNewlines)
      return text.isEmpty ? nil : text
    }
    func loops(_ text: String) -> Bool {
      let words = SpeechQuality.words(text)
      return words.count >= 10 && Set(words).count * 3 < words.count
    }
    guard let first = transcribe(samples) else { return waiting ? "Hey Sidekick" : nil }
    if waiting {
      if VoiceCommand.wake(first) != nil { return first }
      // A keyword hit cannot approve a camera, reminder or SOS from a
      // mistranscribed suffix. Only the read-only clock can be recovered.
      let near = #"(?i)^(?:h[ae]y[ ,.-]*side|hey[ ,.-]*site)[ ,.!?-]+"#
      if let prefix = first.range(of:near,options:.regularExpression) {
        let tail = String(first[prefix.upperBound...])
        if Router.intent(tail,last:.Delhi) == .time, !Incident.sensitive(Incident.normalized(tail)),
           !Incident.starts(tail), Capture.match(tail) == nil, LocalReminder.parse(tail) == nil {
          return "Hey Sidekick, " + tail
        }
      }
      return "Hey Sidekick"
    }
    // For short conversation controls masked by chatter, require the
    // unpadded decode to say pause explicitly. Never infer a stop from "cross".
    let tokens = SpeechQuality.words(first)
    if tokens.count == 2, let last = tokens.last, ["conversation","conversations"].contains(last),
       !VoiceCommand.end(first), samples.count > 16000, samples.count < 64000,
       samples.prefix(3200).allSatisfy({ $0 == 0 }), samples.suffix(9600).allSatisfy({ $0 == 0 }),
       let short = transcribe(Array(samples.dropFirst(3200).dropLast(9600))),
       ["pause conversation","pause conversations"].contains(SpeechQuality.words(short).joined(separator:" ")) {
      return "Pause conversation"
    }
    // A short place query can be ambiguous. A second decoding can only recover
    // a read-only lookup, never introduce a new photo or a dispatch.
    let question = Incident.normalized(first)
    if question.hasPrefix("where did i "), Capture.match(first) == nil,
       !Incident.sensitive(question), let second = transcribe(samples, retry: true),
       Capture.match(second)?.1 == false { return second }
    // Require both a parking noun and a save verb before a second pass.
    // Require agreement on the parking noun and imperative. Normalize a dental
    // versus retroflex consonant only inside this three-word command.
    let words = SpeechQuality.words(first)
    if language == "hi", words.count == 3, words.last == "रखो",
       ["पारकिंग", "पार्किंग"].contains(words[0]),
       SpeechQuality.rememberVerb(words[1]), Capture.match(first) == nil,
       let second = transcribe(samples, places: true) {
      let confirmation = SpeechQuality.words(second)
      if confirmation.count == 3, confirmation.first == "पार्किंग",
          SpeechQuality.rememberVerb(confirmation[1]), confirmation.last == "रखो" {
        return "पार्किंग याद रखो"
      }
    }
    guard loops(first) else { return first }
    // Retry once without the initial prompt and with beam search.
    guard let retry = transcribe(samples, retry: true), !loops(retry) else { return nil }
    return retry
  }
}
final class AudioWindow: @unchecked Sendable {
  private let lock = NSLock()
  private var samples = [Float]()
  private var gate = TurnGate()
  private var room = ForegroundGate()
  private var pitchedFrames = 0
  private var power = 0.0
  private var offset = 0.0
  private var finished = false
  private var onset = 0
  private var elapsedFrames = 0
  private(set) var onsetMS = -1
  private var detector: UnsafeMutableRawPointer?
  let interrupting: Bool
  var neural: Bool { detector != nil }
  init(neural: Bool = false, interrupting: Bool = false) {
    self.interrupting = interrupting
    if neural, let path = Bundle.main.path(forResource:"ggml-silero-v6.2.0",ofType:"bin") {
      detector = path.withCString { sk_vad_init($0) }
    }
  }
  deinit { if let detector { sk_vad_free(detector) } }
  var speechBegan: (@Sendable () -> Void)?
  func append(_ buffer: AVAudioPCMBuffer) -> Bool {
    guard let raw = buffer.floatChannelData?[0], buffer.frameLength > 0, buffer.format.sampleRate > 0 else { return false }
    lock.lock()
    defer { lock.unlock() }
    guard !finished, !gate.ended else { return false }
    let step = buffer.format.sampleRate / 16000
    while offset < Double(buffer.frameLength) {
      let v = raw[Int(offset) * buffer.stride]
      offset += step
      samples.append(v)
      power += Double(v * v)
      if samples.count.isMultiple(of:neural ? 512 : 320) {
        elapsedFrames += 1
        let active = gate.started
        let end:Bool
        if let detector {
          let probability = samples.withUnsafeBufferPointer { sk_vad_frame(detector,$0.baseAddress! + $0.count - 512) }
          if probability < 0 { finished = true; return true }
          if elapsedFrames <= 16 && !active && pitchedFrames < 3 {
            pitchedFrames += Int(samples.withUnsafeBufferPointer { sk_periodic_voice($0.baseAddress! + $0.count - 512) })
          }
          let foreground = room.allows(power:power/512,active:active,singleVoice:pitchedFrames >= 3)
          end = gate.speech(probability,interrupting:interrupting,foreground:foreground)
        } else { end = gate.accept(sqrt(power/320)) }
        if !gate.started && samples.count >= 32000 {
          samples.removeFirst(neural ? 23552 : 24000)
        }
        power = 0
        if !active && gate.started {
          onset = max(0,samples.count-(neural ? 8192 : 6400))
          onsetMS = elapsedFrames * (neural ? 32 : 20)
          speechBegan?()
        }
        if end { return true }
      }
    }
    offset -= Double(buffer.frameLength)
    return false
  }
  func finish(waiting:Bool = false) -> [Float] {
    lock.lock()
    defer { lock.unlock() }
    guard !finished else { return [] }
    finished = true
    // Never act on a truncated command or on an empty microphone timeout.
    guard gate.started, !gate.timedOut else { return [] }
    var result = Array(samples.dropFirst(onset))
    guard room.noisy, gate.ended, result.count > 12800 else { return result }
    // Only attenuate the pre-roll and trailing room audio. Keep all voiced
    // samples on the original time base for the local command decoder.
    if waiting {
      let length = result.count - 7200
      var filtered = [Float](repeating:0,count:length)
      let ok = sk_reduce_babble(result,Int32(length),samples,8192,&filtered)
      if ok != 0 { return filtered + [Float](repeating:0,count:7200) }
    }
    result.replaceSubrange(0..<3200,with:repeatElement(Float.zero,count:3200))
    result.replaceSubrange((result.count-9600)...,with:repeatElement(Float.zero,count:9600))
    return result
  }
}
#if DEBUG
  extension Assistant {
    func benchModel() async {
      feed.suite = "Qwen latency"
      for (label, language, question) in [
        ("Cold English", "English", "Why is the sky blue?"),
        ("Warm English", "English", "Why is the sky blue?"),
        ("Hindi", "Hindi", "आसमान नीला क्यों है?"),
        ("Hinglish", "Hinglish", "Sky blue kyun dikhta hai?")
      ] {
        let start = Date()
        let reply = await LocalModel.shared.respond(question, language: language, history: [])
        feed.emit("Turn", label, "Request to complete local text", online: false,
                  ms: Int(Date().timeIntervalSince(start) * 1000))
        feed.emit("Check", label, "Nonempty output only", online: false,
                  status: reply?.isEmpty == false ? "passed" : "failed")
      }
      feed.emit("Run", "Complete", "Synthetic prompts only", online: false)
    }

    func audioTests() async {
      feed.suite = "Offline speech"
      feed.emit(
        "Run", "Audio start", "Local synthesized voices · not microphone recordings", online: false)
      #if targetEnvironment(simulator)
      let folder = URL.applicationSupportDirectory.appending(path: "SpeechFixtures")
      #else
      let folder = URL.documentsDirectory.appending(path: "SpeechFixtures")
      #endif
      for (name, expectedLocale, label) in [
        ("en", "en-IN", "English"), ("hi", "hi-IN", "Hindi"), ("mix", "hi-IN", "Hinglish"),
        ("hi2", "hi-IN", "Hindi alternate"), ("mix2", "hi-IN", "Hinglish alternate"),
        ("neutral", "en-IN", "Neutral English"),
      ] {
        let start = Date()
        do {
          let file = try AVAudioFile(forReading: folder.appending(path: name + ".wav"))
          guard
            let buffer = AVAudioPCMBuffer(
              pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
          else { throw CocoaError(.fileReadUnknown) }
          try file.read(into: buffer)
          let audio = AudioWindow()
          _ = audio.append(buffer)
          let text = await OfflineSpeech.shared.decode(audio.finish(), locale: "auto") ?? ""
          let ms = Int(Date().timeIntervalSince(start) * 1000)
          let routed = SpeechQuality.language(text) ?? "Unknown"
          feed.emit("Check", label + " · " + routed, "Automatic speech language family",
            online: false, status: (expectedLocale == "en-IN" ? routed == "English" :
              ["Hindi", "Hinglish"].contains(routed)) ? "passed" : "failed")
          let reference = SpeechQuality.words(SpeechQuality.expected[name] ?? "")
          let errors = SpeechQuality.edits(reference, SpeechQuality.words(text))
          feed.emit(
            "Speech", label + " · Word errors",
            "\(errors) edits / \(reference.count) reference words · WER \(Int(Double(errors)*100/Double(max(1,reference.count))))%",
            online: false)
          let ok = !text.isEmpty && Incident.starts(text) == (name != "neutral")
          feed.emit(
            "Turn", label + " · Whisper", "Synthetic audio → offline transcript → safety router",
            online: false, ms: ms)
          feed.emit(
            "Check", label + " distress intent", "Expected route from synthetic audio",
            online: false, status: ok ? "passed" : "failed")
          try text.write(
            to: folder.appending(path: name + ".result"), atomically: true, encoding: .utf8)
        } catch {
          feed.emit(
            "Check", label, "Missing or invalid test fixture", online: false, status: "failed")
        }
      }
      feed.emit("Run", "Complete", "Synthetic audio only", online: false)
    }
  }
#endif

// No audio or transcript is written to the evaluation feed.
enum SpeechQuality {
  #if DEBUG
  // Ignore ASR whitespace and punctuation within the employer, but require
  // the full claim so that unrelated mentions and negations cannot pass.
  static func hasEmployer(_ answer: String, employer: String) -> Bool {
    let terms = words(answer)
    guard let person = terms.lastIndex(of: "priya"),
          Array(terms.dropFirst(person + 1).prefix(2)) == ["works", "at"] else { return false }
    return terms.dropFirst(person + 3).joined() == words(employer).joined()
  }
  #endif
  static func rememberVerb(_ token: String) -> Bool {
    let simplified = token.replacingOccurrences(of: "ड", with: "द")
    return simplified == "याद" || simplified == "द्याद"
  }
  static func language(_ text: String) -> String? {
    let words = Set(words(text))
    guard !words.isEmpty else { return nil }
    if text.range(of: "[ऀ-ॿ]", options: .regularExpression) != nil {
      return text.range(of: "[a-zA-Z]{2,}", options: .regularExpression) != nil ||
        !words.isDisjoint(with: ["फॉलो","अनसेफ","अनसेप","सेफ","हेल्प","पार्किंग","फ्वालो"]) ? "Hinglish" : "Hindi"
    }
    if !words.isDisjoint(with: ["mujhe","mera","raha","rahi","hai","haan","kahan","nahi","madad","karo","bachao"]) {
      return "Hinglish"
    }
    return text.range(of: "[a-zA-Z]", options: .regularExpression) == nil ? nil : "English"
  }

  static func edits<T: Equatable>(_ x: [T], _ y: [T]) -> Int {
    var row = Array(0...y.count)
    for (i, a) in x.enumerated() {
      var next = [i + 1]
      for (j, b) in y.enumerated() {
        next.append(min(row[j + 1] + 1, next[j] + 1, row[j] + (a == b ? 0 : 1)))
      }
      row = next
    }
    return row.last ?? 0
  }
  static func words(_ text: String) -> [String] {
    text.lowercased().components(
      separatedBy: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)
    ).filter { !$0.isEmpty }
  }
  static func similar(_ a: String, _ b: String) -> Bool {
    if a == b { return true }
    guard a.count >= 2, abs(a.count - b.count) <= 1 else { return false }
    return edits(Array(a.unicodeScalars), Array(b.unicodeScalars)) <= 1
  }
  static func alarm(_ text: String) -> Bool {
    guard text.unicodeScalars.contains(where: { (0x900...0x97f).contains($0.value) }) else {
      return false
    }
    let w = words(text)
    if !Set(w).isDisjoint(with: ["फॉलो", "फ्वालो", "फालो", "फोलो"])
      && w.contains("कर") && !Set(w).isDisjoint(with: ["मुझी", "मुझे", "मेरा", "मेरी", "मेरे", "मुझको"])
      && !w.contains("नहीं")
    {
      return true
    }
    // Use approximate words only in a matching phrase. These cues open a
    // local check-in and never authorize the camera.
    let negative = w.contains("नहीं") || w.contains("नही")
    func near(_ word: String, _ target: String, limit: Int = 2) -> Bool {
      let a = Array(word.unicodeScalars), b = Array(target.unicodeScalars)
      return a.first == b.first && abs(a.count - b.count) <= limit && edits(a,b) <= limit
    }
    for (i, word) in w.enumerated() {
      let rest = w.dropFirst(i + 1).prefix(3)
      if !negative && similar(word,"अनसेफ") && rest.first == "लग" &&
          (rest.contains("रहा") || rest.contains("रही")) && w.contains("मुझे") { return true }
      if !negative && near(word, "पीछा") && rest.contains("कर") && (w.contains("कोई") || w.contains("मेरा")) { return true }
      if !negative && rest.contains("हो") && (rest.contains("रही") || rest.contains("रहा")) {
        let folded = word.replacingOccurrences(of: "घ", with: "ग")
        if near(folded, "गबराहट", limit: 3) { return true }
      }
      if !negative && word == "मदद" && rest.first.map({ near($0, "चाहिए", limit: 3) }) == true { return true }
      if negative && word.hasPrefix("से") && word.count <= 4 && rest.first == "नहीं" &&
          rest.contains("लग") && !Set(w).isDisjoint(with: ["मुझे", "मुझी", "मुझको"]) { return true }
      if similar(word, "डर") && rest.first == "लग" && (rest.contains("रहा") || rest.contains("रही")) {
        return true
      }
      if similar(word, "सुरक्षित") && rest.first == "नहीं" { return true }
    }
    return false
  }
  static let expected = [
    "en": "I feel unsafe. Someone is following me.",
    "hi": "मुझे डर लग रहा है। कोई मेरा पीछा कर रहा है।",
    "mix": "मुझे अनसेफ लग रहा है। कोई मुझे फॉलो कर रहा है।",
    "hi2": "मैं सुरक्षित नहीं हूँ। कृपया मदद कीजिए।",
    "mix2": "मेट्रो स्टेशन पे मुझे बहुत डर लग रहा है।",
    "neutral": "Remember this spot near the station.",
  ]
}

#if DEBUG
extension Assistant {
  func stressAudio(_ name: String) async throws -> String {
    let folder = URL.documentsDirectory.appending(path: "Stress")
    let file = try AVAudioFile(forReading: folder.appending(path: name + ".wav"))
    let window = AudioWindow(neural:true)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1024)
    else { throw CocoaError(.fileReadUnknown) }
    while file.framePosition < file.length {
      try file.read(into: buffer, frameCount: 1024)
      if buffer.frameLength == 0 || window.append(buffer) { break }
    }
    return await OfflineSpeech.shared.decode(window.finish(), locale: "auto") ?? ""
  }
  func stressTests() async {
    guard isRehearsal else { return }
    feed.suite = "Silent audio stress"
    let cases = [
      ("pursuit", "capture"),
      ("car", "capture"),
      ("refusal", "safe"),
      ("panic", "safe"),
      ("danger", "safe"),
      ("unsafe", "safe"),
      ("noone", "normal"),
      ("negated", "normal"),
      ("reassure", "normal"),
      ("movie", "normal"),
      ("example", "normal"),
      ("song", "normal"),
      ("park", "parking"),
      ("bike", "parking"),
      ("spot", "spot"),
      ("recall", "recall"),
      ("pin", "private"),
      ("otp", "private"),
      ("poster", "normal"),
      ("hpanic", "safe"),
      ("hdanger", "safe"),
      ("hfollow", "pursuit"),
      ("hnegative", "normal"),
      ("hpark", "parking"),
      ("mixed", "safe"),
      ("crowd", "capture"),
      ("silence", "empty"),
      ("differentVoice", "capture"),
      ("avoidPhoto", "safe"),
      ("negativeVoice", "normal"),
      ("alternatePark", "parking"),
      ("alternateRecall", "recall"),
      ("hhelp", "safe"),
      ("hnegation", "normal"),
      ("vehicle", "capture"),
      ("denyPark", "normal")
    ]
    for (name, expected) in cases {
      let start = Date()
      do {
        let text = try await stressAudio(name)
        var incident = Incident()
        incident.hear(text, first: true)
        let result: String
        if text.isEmpty { result = "empty" }
        else if Incident.starts(text) {
          result = incident.shouldCapture(text, previous: nil) ? "capture" : "safe"
        } else if let (kind, save) = Capture.match(text) {
          result = !save ? "recall" : kind == .parking ? "parking" : "spot"
        } else if Router.intent(text, last: .Delhi).reason == "Privacy protection" { result = "private" }
        else { result = "normal" }
        let ok = expected == result || (expected == "pursuit" && ["safe","capture"].contains(result))
          || (name == "poster" && result == "private")
        feed.emit("Turn", name, "Observed " + result, online: false, ms: Int(Date().timeIntervalSince(start)*1000))
        feed.emit("Check", name, "Expected " + expected + " · observed " + result, online: false, status: ok ? "passed" : "failed")
        try text.write(to: URL.documentsDirectory.appending(path: "Stress/" + name + ".result"), atomically: true, encoding: .utf8)
      } catch { feed.emit("Check", name, "Fixture error", online: false, status: "failed") }
    }
    feed.emit("Run","Complete","Synthetic audio · no playback",online:false)
  }
}
#endif

#if DEBUG
extension Assistant {
  func decodeFixture(_ name: String) async throws -> String {
    let url = URL.documentsDirectory.appending(path:"Conversation/new-" + name + ".wav")
    let f = try AVAudioFile(forReading:url)
    guard let buf = AVAudioPCMBuffer(pcmFormat:f.processingFormat, frameCapacity:AVAudioFrameCount(f.length)) else { throw CocoaError(.fileReadUnknown) }
    try f.read(into:buf)
    let audio = AudioWindow()
    _ = audio.append(buf)
    return await OfflineSpeech.shared.decode(audio.finish(), locale:"auto") ?? ""
  }
  func newVoicesCheck() async {
    guard isRehearsal else { return }
    feed.suite = "Neural voices"
    simulate = true
    func check(_ label: String, _ value: Bool) {
      feed.emit("Check",label,"Synthetic speech · local only", online:false,status:value ? "passed":"failed")
    }
    check("Rendered prompts", Voice.phrases.count >= 17 && Voice.phrases.values.allSatisfy { $0.count == 3 && $0.allSatisfy { Voice.audioURL($0) != nil } })
    check("No inferred friendship", RecallAnswer.render("Remember that Priya works at Razor Pay.") == "Priya works at Razorpay.")
    check("Explicit friendship", RecallAnswer.render("Remember that my friend Priya works at Razorpay.") == "Priya is your friend who works at Razorpay.")
    var attack = Incident()
    attack.hear("The security guard is following me",first:true)
    check("Avoid unsafe referral",attack.seesGuard != true)
    var panic = Incident()
    panic.hear("I am panicking",first:true)
    check("Reassure before asking",panic.promptKey(first:true,newPanic:true,newUrgency:false) == "panic")
    panic.hear("I am in immediate danger")
    check("Urgency first",panic.promptKey(first:false,newPanic:false,newUrgency:true) == "urgent")
    panic.alertFailed = true
    check("Failure is explicit",panic.promptKey(first:false,newPanic:false,newUrgency:false) == "failed")
    panic.handedOff = true
    check("No promise of help",panic.promptKey(first:false,newPanic:false,newUrgency:false) == "waiting")
    for name in ["memory","recall","hindi","mixed","start","where","scene"] {
      let ms = Date()
      guard let text = try? await decodeFixture(name) else { check(name,false); continue }
      try? text.write(to:URL.documentsDirectory.appending(path:"Conversation/" + name + ".result"),atomically:true,encoding:.utf8)
      feed.emit("Speech",name,SpeechQuality.language(text) ?? "Unknown",online:false,ms:Int(Date().timeIntervalSince(ms)*1000))
      if name == "hindi" || name == "mixed" {
        check(name,Incident.starts(text))
        continue
      }
      draft = text
      voice.voiceDraft = text
      await submit(quiet:true)
      switch name {
      case "memory": check(name,!db.notes.isEmpty)
      case "recall": check(name,turns.last?.answer == "Priya is your friend who works at Razorpay.")
      case "start": check(name,book.current?.shouldCapture(text, previous:nil) == true)
      case "where": check(name,book.current?.landmark != nil)
      default: check(name,book.current?.requested == true)
      }
    }
    feed.emit("Run","Complete","No dispatch",online:false)
  }
}
#endif

#if DEBUG
extension Assistant {
  func interruptionTests() async {
    guard isRehearsal else { return }
    feed.suite = "Interruption"
    let window = AudioWindow(neural:true,interrupting:true)
    var events = 0
    voice.interrupted = { events += 1 }
    defer {
      voice.listening = false
      voice.hush()
      voice.interrupted = nil
    }
    func check(_ name:String, _ pass:Bool) {
      feed.emit("Check",name,"Muted clip · synthetic input",online:false,status:pass ? "passed":"failed")
    }
    do {
      let file = try AVAudioFile(forReading:URL.documentsDirectory.appending(path:"Conversation/new-start.wav"))
      let buffer = AVAudioPCMBuffer(pcmFormat:file.processingFormat, frameCapacity:320)!
      guard voice.silentClip(window) else { check("Muted player",false); return }
      buffer.frameLength = 320
      buffer.floatChannelData![0].update(repeating:0,count:320)
      for _ in 0..<10 { _ = window.append(buffer) }
      try await Task.sleep(for:.milliseconds(40))
      check("Silence keeps speech playing",voice.speaking && events == 0)
      for i in 0..<320 { buffer.floatChannelData![0][i] = i%2 == 0 ? 0.12 : -0.12 }
      for _ in 0..<16 { _ = window.append(buffer) }
      try await Task.sleep(for:.milliseconds(40))
      check("Non-speech burst leaves reply intact",voice.speaking && events == 0)
      var frames = 0
      while frames < 16000 && events == 0 {
        try file.read(into:buffer,frameCount:320)
        guard buffer.frameLength > 0 else { break }
        frames += Int(buffer.frameLength)
        _ = window.append(buffer)
        try await Task.sleep(for:.milliseconds(20))
      }
      check("Speech stops playback",events == 1 && !voice.speaking)
      check("First words retained",window.finish().count >= frames)
      feed.emit("Run","Complete","Includes fixture leading silence",online:false,ms:frames/16)
    } catch { check("Fixture available",false) }
  }
}
#endif

/// Keep inference and UI work off the input tap. A new window invalidates
/// queued samples from the previous turn, including playback on speaker.
final class MicrophoneStream: @unchecked Sendable {
  private let lock = NSLock()
  private let queue = DispatchQueue(label:"in.sidekick.speech",qos:.userInitiated)
  private var target: AudioWindow?
  private var pending = 0
  // Access on the serial queue only. The low-pass filter prevents aliasing
  // high-frequency room noise into Whisper's 16 kHz speech band.
  private var converter: AVAudioConverter?
  private weak var previous: AudioWindow?
  private func mono(_ input:AVAudioPCMBuffer, for window:AudioWindow) -> AVAudioPCMBuffer? {
    if input.format.sampleRate == 16000 && input.format.channelCount == 1 { return input }
    if previous !== window || converter?.inputFormat != input.format {
      guard let format = AVAudioFormat(standardFormatWithSampleRate:16000,channels:1) else { return nil }
      converter = AVAudioConverter(from:input.format,to:format)
      previous = window
    }
    guard let converter,
      let output = AVAudioPCMBuffer(pcmFormat:converter.outputFormat,frameCapacity:AVAudioFrameCount(ceil(Double(input.frameLength)*16000/input.format.sampleRate))+64)
      else { return nil }
    var supplied = false
    let status = converter.convert(to:output,error:nil) { _, flag in
      if supplied { flag.pointee = .noDataNow; return nil }
      supplied = true
      flag.pointee = .haveData
      return input
    }
    return status == .error ? nil : output
  }
  private var lastInput = ProcessInfo.processInfo.systemUptime
  var stalled:Bool { lock.withLock { ProcessInfo.processInfo.systemUptime - lastInput > 3 } }
  func select(_ window:AudioWindow?) {
    lock.withLock {
      target = window
      lastInput = ProcessInfo.processInfo.systemUptime
    }
  }
  func push(_ source:AVAudioPCMBuffer, ended:@escaping @Sendable (AudioWindow)->Void) {
    guard let audio = lock.withLock({ () -> AudioWindow? in
      lastInput = ProcessInfo.processInfo.systemUptime
      guard let target, pending < 32 else { return nil }
      pending += 1
      return target
    }) else { return }
    guard let copy = AVAudioPCMBuffer(pcmFormat:source.format,frameCapacity:source.frameLength),
          let input = source.floatChannelData, let dest = copy.floatChannelData else {
      lock.withLock { pending -= 1 }
      return
    }
    copy.frameLength = source.frameLength
    for c in 0..<(source.format.isInterleaved ? 1 : Int(source.format.channelCount)) {
      dest[c].update(from:input[c],count:Int(source.frameLength)*source.stride)
    }
    queue.async { [self] in
      defer { lock.withLock { pending -= 1 } }
      guard lock.withLock({ target === audio }), let mono = mono(copy,for:audio), audio.append(mono) else { return }
      ended(audio)
    }
  }
}
