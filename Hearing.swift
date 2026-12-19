import AVFoundation
import Foundation

actor OfflineSpeech {
  static let shared = OfflineSpeech()
  private var ctx: UnsafeMutableRawPointer?
  func decode(_ samples: [Float], locale: String) -> String? {
    guard samples.count >= 6400 else { return nil }
    if ctx == nil {
      guard let path = Bundle.main.path(forResource: "ggml-base", ofType: "bin") else { return nil }
      ctx = path.withCString { sk_speech_init($0) }
    }
    guard let ctx else { return nil }
    var out = [CChar](repeating: 0, count: 4096)
    let language = locale.hasPrefix("hi") ? "hi" : "en"
    let status = language.withCString { lang in
      samples.withUnsafeBufferPointer {
        sk_speech_decode(ctx, $0.baseAddress, Int32($0.count), lang, &out, 4096)
      }
    }
    guard status == 0 else { return nil }
    let text = String(cString: out).trimmingCharacters(in: .whitespacesAndNewlines)
    return text.isEmpty ? nil : text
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
#if DEBUG && targetEnvironment(simulator)
  extension Assistant {
    func audioTests() async {
      feed.suite = "Offline speech"
      feed.emit(
        "Run", "Audio start", "Local synthesized voices · not microphone recordings", online: false)
      let folder = URL.applicationSupportDirectory.appending(path: "SpeechFixtures")
      for (name, locale, label) in [
        ("en", "en-IN", "English"), ("hi", "hi-IN", "Hindi"), ("mix", "hi-IN", "Hinglish"),("hi2","hi-IN","Hindi alternate"),("mix2","hi-IN","Hinglish alternate"),("neutral","en-IN","Neutral English"),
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
          let text = await OfflineSpeech.shared.decode(audio.finish(), locale: locale) ?? ""
          let ms = Int(Date().timeIntervalSince(start) * 1000)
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
