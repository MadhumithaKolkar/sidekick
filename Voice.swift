import AVFoundation
import Speech
import SwiftUI
import Vision

@MainActor class Voice: ObservableObject {
  static var privateOutput: Bool {
    let ports = AVAudioSession.sharedInstance().currentRoute.outputs
    return !ports.isEmpty && ports.allSatisfy {
      $0.portType == .headphones || ($0.portName.lowercased().contains("airpods") &&
        [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE].contains($0.portType))
    }
  }
  @Published var listening = false
  @Published var decoding = false
  @Published var method = ""
  var window: AudioWindow?
  var finishCapture: (() -> Void)?
  var voiceDraft: String?
  var onRecognition: ((String, Int) -> Void)?
  func finish() { if let finishCapture { finishCapture() } else { stop() } }
  func beginWhisper(
    _ locale: String, update: @escaping (String) -> Void, fail: @escaping (String) -> Void
  ) throws {
    let session = AVAudioSession.sharedInstance()
    try session.setCategory(.playAndRecord, mode: .default, options: .defaultToSpeaker)
    try session.setActive(true)
    let node = engine.inputNode
    let format = node.outputFormat(forBus: 0)
    guard format.channelCount > 0, format.sampleRate > 0 else {
      throw CocoaError(.featureUnsupported)
    }
    let audio = AudioWindow()
    window = audio
    let id = token
    method = "Whisper · on device"
    finishCapture = { [weak self] in
      guard let self, self.token == id, self.listening else { return }
      let data = audio.finish()
      self.stop()
      let current = self.token
      self.decoding = true
      Task {
        let start = Date()
        let result = await OfflineSpeech.shared.decode(data, locale: locale)
        guard self.token == current else { return }
        self.decoding = false
        self.onRecognition?("Whisper", Int(Date().timeIntervalSince(start) * 1000))
        guard let result else {
          fail("No clear speech detected. Try again or type.")
          return
        }
        self.voiceDraft = result
        update(result)
      }
    }
    node.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
      if audio.append(buffer) {
        DispatchQueue.main.async { if self?.token == id { self?.finish() } }
      }
    }
    listening = true
    try engine.start()
  }
  let engine = AVAudioEngine(), speaker = AVSpeechSynthesizer()
  var task: SFSpeechRecognitionTask?, request: SFSpeechAudioBufferRecognitionRequest?
  var token = UUID()
  func stop() {
    token = UUID()
    window = nil
    finishCapture = nil
    decoding = false
    if listening {
      engine.stop()
      engine.inputNode.removeTap(onBus: 0)
    }
    request?.endAudio()
    task?.cancel()
    listening = false
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }
  func start(_ locale: String, update: @escaping (String) -> Void, fail: @escaping (String) -> Void)
    async
  {
    speaker.stopSpeaking(at: .immediate)
    guard !listening, !decoding else { return }
    voiceDraft = nil
    guard await AVAudioApplication.requestRecordPermission() else {
      fail("Allow microphone access in Settings or type.")
      return
    }
    if locale == "auto" {
      do { try beginWhisper(locale, update: update, fail: fail) }
      catch { stop(); fail(error.localizedDescription) }
      return
    }
    let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale))
    let forceWhisper = UserDefaults.standard.bool(forKey: "useWhisper")
    if !forceWhisper, !locale.hasPrefix("hi"), let rec = recognizer,
      rec.supportsOnDeviceRecognition, rec.isAvailable,
      await withCheckedContinuation({ c in
        SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
      }) == .authorized
    {
      method = "Apple speech · on device"
      do {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: .defaultToSpeaker)
        try session.setActive(true)
        let node = engine.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
          throw CocoaError(.featureUnsupported)
        }
        let r = SFSpeechAudioBufferRecognitionRequest()
        request = r
        r.requiresOnDeviceRecognition = true
        r.shouldReportPartialResults = true
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in r.append(buffer)
        }
        listening = true
        try engine.start()
        let id = token
        task = rec.recognitionTask(with: r) { result, error in
          DispatchQueue.main.async {
            guard self.token == id else { return }
            if let result {
              self.voiceDraft = result.bestTranscription.formattedString
              update(result.bestTranscription.formattedString)
            }
            if error != nil || result?.isFinal == true {
              self.stop()
              if error != nil { fail("Speech stopped. Check your draft or type below.") }
            }
          }
        }
      } catch {
        stop()
        fail(error.localizedDescription)
      }
    } else {
      do { try beginWhisper(locale, update: update, fail: fail) } catch {
        stop()
        fail(error.localizedDescription)
      }
    }
  }
  func say(_ text: String, _ locale: String) {
    speaker.stopSpeaking(at: .immediate)
    let line = AVSpeechUtterance(string: text)
    line.voice = AVSpeechSynthesisVoice(language: locale)
    speaker.speak(line)
  }
}
struct Camera: UIViewControllerRepresentable {
  let result: (String) -> Void
  func makeCoordinator() -> Delegate { Delegate(result) }
  func makeUIViewController(context: Context) -> UIImagePickerController {
    let picker = UIImagePickerController()
    picker.sourceType = .camera
    picker.delegate = context.coordinator
    return picker
  }
  func updateUIViewController(_ u: UIImagePickerController, context: Context) {}
  class Delegate: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    let finish: (String) -> Void
    init(_ done: @escaping (String) -> Void) { finish = done }
    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
      picker.dismiss(animated: true)
    }
    func imagePickerController(
      _ picker: UIImagePickerController,
      didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
      picker.dismiss(animated: true)
      guard let img = info[.originalImage] as? UIImage,
        let data = img.jpegData(compressionQuality: 0.9)
      else {
        finish("")
        return
      }
      DispatchQueue.global().async {
        let read = VNRecognizeTextRequest()
        read.automaticallyDetectsLanguage = true
        try? VNImageRequestHandler(data: data).perform([read])
        let lines =
          read.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
          ?? ""
        DispatchQueue.main.async { self.finish(lines) }
      }
    }
  }
}
