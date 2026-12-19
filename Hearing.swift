import AVFoundation
import Foundation

actor OfflineSpeech {
  static let shared = OfflineSpeech()
  private var ctx: UnsafeMutableRawPointer?
  func decode(_ samples: [Float], locale: String) -> String? {
    guard samples.count >= 6400 else { return nil }
    if ctx == nil {
      guard let path = Bundle.main.path(forResource: "ggml-small-q5_1", ofType: "bin") else {
        return nil
      }
      ctx = path.withCString { sk_speech_init($0) }
    }
    guard let ctx else { return nil }
    let detected = locale == "auto" ? samples.withUnsafeBufferPointer {
      sk_speech_language(ctx, $0.baseAddress, Int32($0.count))
    } : (locale.hasPrefix("hi") ? 1 : 0)
    guard detected >= 0 else { return nil }
    let language = detected == 1 ? "hi" : "en"
    func transcribe(_ input: [Float], retry: Bool = false) -> String? {
      var out = [CChar](repeating: 0, count: 4096)
      let status = language.withCString { lang in
        input.withUnsafeBufferPointer {
          sk_speech_decode(ctx, $0.baseAddress, Int32($0.count), lang, &out, 4096, retry ? 1 : 0)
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
    guard let first = transcribe(samples) else { return nil }
    guard loops(first) else { return first }
    // Retry once without the initial prompt and with beam search.
    guard let retry = transcribe(samples, retry: true), !loops(retry) else { return nil }
    return retry
  }
}
final class AudioWindow: @unchecked Sendable {
  private let lock = NSLock()
  private var samples = [Float]()
  private var lastSound = 0
  private var didEnd = false
  func append(_ buffer: AVAudioPCMBuffer) -> Bool {
    guard let raw = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return false }
    lock.lock()
    defer { lock.unlock() }
    if didEnd { return false }
    let step = buffer.format.sampleRate / 16000
    var x = 0.0
    var power = 0.0
    while x < Double(buffer.frameLength) {
      let v = raw[Int(x)]
      samples.append(v)
      power += Double(v * v)
      x += step
    }
    if power / max(1, x / step) > 0.0001 { lastSound = samples.count }
    didEnd = samples.count >= 25 * 16000 || (lastSound > 4800 && samples.count - lastSound > 19200)
    return didEnd
  }
  func finish() -> [Float] {
    lock.lock()
    defer { lock.unlock() }
    didEnd = true
    return lastSound > 0 ? samples : []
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
  static func language(_ text: String) -> String? {
    let words = Set(words(text))
    guard !words.isEmpty else { return nil }
    if text.range(of: "[ऀ-ॿ]", options: .regularExpression) != nil {
      return text.range(of: "[a-zA-Z]{2,}", options: .regularExpression) != nil ||
        !words.isDisjoint(with: ["फॉलो","अनसेफ","सेफ","हेल्प","पार्किंग","फ्वालो"]) ? "Hinglish" : "Hindi"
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
    for (i, word) in w.enumerated() {
      let rest = w.dropFirst(i + 1).prefix(3)
      if similar(word, "पीछा") && rest.contains("कर") { return true }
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
