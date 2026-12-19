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
  var interrupted: (() -> Void)?
  var window: AudioWindow?
  weak var clipDelegate: AVAudioPlayerDelegate?
  private var clip: AVAudioPlayer?
  private var listenLimit: Task<Void, Never>?
  static let phrases: [String:[String]] = {
    guard let url = Bundle.main.url(forResource:"lines",withExtension:"json",subdirectory:"Prompts"),
          let bytes = try? Data(contentsOf:url),
          let lines = try? JSONDecoder().decode([String:[String]].self,from:bytes) else { return [:] }
    return lines
  }()
  static func phrase(_ key: String, _ language: String) -> String {
    let index = language == "English" ? 0 : language == "Hindi" ? 1 : 2
    guard let all = phrases[key], all.indices.contains(index) else { return "I'm here." }
    return all[index]
  }
  static func audioURL(_ text: String) -> URL? {
    for (key, values) in phrases {
      if let i = values.firstIndex(of:text) {
        return Bundle.main.url(forResource:key+String(i),withExtension:"m4a",subdirectory:"Prompts")
      }
    }
    return nil
  }
  static func bestVoice(_ locale: String) -> AVSpeechSynthesisVoice? {
    let candidates = AVSpeechSynthesisVoice.speechVoices().filter {
      $0.language.hasPrefix(String(locale.prefix(2))) && $0.gender == .female
    }
    func score(_ voice: AVSpeechSynthesisVoice) -> Int {
      Int(voice.quality.rawValue)*10 + (voice.language == locale ? 3 : 0)
    }
    return candidates.max { score($0) < score($1) } ?? AVSpeechSynthesisVoice(language:locale)
  }
  func hush() {
    clip?.stop()
    clip = nil
    speaker.stopSpeaking(at:.immediate)
  }
  var speaking: Bool { clip?.isPlaying == true || speaker.isSpeaking }
  func followUp(update: @escaping (String) -> Void, fail: @escaping (String) -> Void) {
    guard !listening, !decoding, Self.privateOutput, AVAudioApplication.shared.recordPermission == .granted else { return }
    voiceDraft = nil
    do {
      try beginWhisper("auto",update:update,fail:fail)
      let id = token
      listenLimit = Task { [weak self] in
        do { try await Task.sleep(for:.seconds(15)) } catch { return }
        if self?.token == id { self?.stop() }
      }
    } catch { stop() }
  }
  var finishCapture: (() -> Void)?
  private let stream = MicrophoneStream()
  private var installed = false
  var inputStalled:Bool { installed && listening && (!engine.isRunning || stream.stalled) }
  func resetInput() {
    stream.select(nil)
    if installed {
      engine.stop()
      engine.inputNode.removeTap(onBus:0)
      installed = false
    }
  }
  @Published var hearingSpeech = false
  var continuous = false
  var waitingForWake = false
  var voiceDraft: String?
  var onRecognition: ((String, Int) -> Void)?
  func finish() { if let finishCapture { finishCapture() } else { stop() } }
  func beginWhisper(
    _ locale: String, update: @escaping (String) -> Void, fail: @escaping (String) -> Void
  ) throws {
    if installed && !engine.isRunning { resetInput() }
    if !installed {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playAndRecord, mode:.default, options:[.allowBluetoothHFP,.allowBluetoothA2DP,.defaultToSpeaker])
      try session.setActive(true)
      let node = engine.inputNode
      let format = node.outputFormat(forBus:0)
      guard format.channelCount > 0, format.sampleRate > 0 else { throw CocoaError(.featureUnsupported) }
      node.installTap(onBus:0,bufferSize:1024,format:format) { [weak self, stream] buffer,_ in
        stream.push(buffer) { [weak self] source in
          DispatchQueue.main.async {
            guard let self, self.window === source else { return }
            self.finish()
          }
        }
      }
      installed = true
      do { try engine.start() } catch { resetInput(); throw error }
    }
    let audio = AudioWindow(neural:true,interrupting:speaking)
    let waiting = waitingForWake
    bindSpeechStart(audio)
    let id = token
    method = "Listening · pause to send"
    finishCapture = { [weak self] in
      guard let self, self.token == id, self.listening else { return }
      let data = audio.finish(waiting:waiting)
      self.stop()
      let current = self.token
      self.decoding = true
      Task {
        let start = Date()
        let result = await OfflineSpeech.shared.decode(data,locale:locale,waiting:waiting,background:UIApplication.shared.applicationState == .background)
        guard self.token == current else { return }
        self.decoding = false
        if result != nil { self.onRecognition?(waiting ? "Wake pipeline" : "Whisper", Int(Date().timeIntervalSince(start) * 1000)) }
        guard let result else {
          fail("No clear speech detected. Try again or type.")
          return
        }
        self.voiceDraft = result
        update(result)
      }
    }
    listening = true
    stream.select(audio)
  }
  func bindSpeechStart(_ audio: AudioWindow) {
    window = audio
    let current = token
    audio.speechBegan = { [weak self] in
      Task { @MainActor in
        guard let self, self.token == current, self.listening else { return }
        self.hearingSpeech = true
        guard self.speaking else { return }
        self.hush()
        self.interrupted?()
        self.method = "Listening · interrupted"
      }
    }
  }
  #if DEBUG
  func silentClip(_ audio: AudioWindow) -> Bool {
    guard let url = Self.audioURL(Self.phrase("danger","English")),
      let player = try? AVAudioPlayer(contentsOf:url) else { return false }
    player.volume = 0
    clip = player
    bindSpeechStart(audio)
    listening = true
    return player.play()
  }
  #endif
  let engine = AVAudioEngine(), speaker = AVSpeechSynthesizer()
  var task: SFSpeechRecognitionTask?, request: SFSpeechAudioBufferRecognitionRequest?
  var token = UUID()
  func stop() {
    token = UUID()
    listenLimit?.cancel()
    window = nil
    finishCapture = nil
    decoding = false
    hearingSpeech = false
    stream.select(nil)
    if installed {
      if !continuous { resetInput() }
    } else if listening {
      engine.stop()
      engine.inputNode.removeTap(onBus: 0)
    }
    request?.endAudio()
    task?.cancel()
    listening = false
    if !continuous && !speaking { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
  }
  func start(_ locale: String, update: @escaping (String) -> Void, fail: @escaping (String) -> Void)
    async
  {
    hush()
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
        try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothHFP, .allowBluetoothA2DP, .defaultToSpeaker])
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
    hush()
    if !listening && !installed {
      let session = AVAudioSession.sharedInstance()
      try? session.setCategory(.playAndRecord,mode:.default,options:[.allowBluetoothHFP,.allowBluetoothA2DP,.defaultToSpeaker])
      try? session.setActive(true)
    }
    if let url = Self.audioURL(text), let player = try? AVAudioPlayer(contentsOf:url) {
      player.delegate = clipDelegate
      if player.play() { clip = player; return }
    }
    let line = AVSpeechUtterance(string: text)
    line.volume = 1
    line.rate = 0.53
    line.pitchMultiplier = 1.02
    line.voice = Self.bestVoice(locale)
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
