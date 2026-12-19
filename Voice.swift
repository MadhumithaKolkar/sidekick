import AVFoundation
import Speech
import SwiftUI
import Vision

@MainActor class Voice: ObservableObject {
  @Published var listening = false
  let engine = AVAudioEngine(), speaker = AVSpeechSynthesizer()
  var task: SFSpeechRecognitionTask?, request: SFSpeechAudioBufferRecognitionRequest?
  var token = UUID()
  func stop() {
    token = UUID()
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
    guard await AVAudioApplication.requestRecordPermission(),
      await withCheckedContinuation({ c in
        SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
      }) == .authorized
    else {
      fail("Allow microphone and speech access in Settings, or type below.")
      return
    }
    guard let rec = SFSpeechRecognizer(locale: Locale(identifier: locale)),
      rec.supportsOnDeviceRecognition
    else {
      fail(
        "Offline speech isn’t available for this language on this device. Try English or type below."
      )
      return
    }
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
      node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in r.append(buffer) }
      listening = true
      try engine.start()
      let id = token
      task = rec.recognitionTask(with: r) { result, error in
        DispatchQueue.main.async {
          guard self.token == id else { return }
          if let result { update(result.bestTranscription.formattedString) }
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
