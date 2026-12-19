import SwiftUI
import AVFoundation
import UserNotifications

enum VoiceCommand {
  static let greeting = "Hey, I’m listening. What’s up?"
  // Match only at the start. Strip the invocation before routing the whole turn.
  static func wake(_ text: String) -> String? {
    let prefix = #"(?i)^\s*(?:(?:hey|hi|hello|हे|हाय)[\s,!.।-]+)(?:side[\s-]*kick|साइड\s*किक)(?=$|[\s,.!?।:-])[\s,.!?।:-]*"#
    guard let range = text.range(of:prefix,options:.regularExpression) else { return nil }
    return String(text[range.upperBound...])
  }
  static func end(_ s:String) -> Bool {
    let words = SpeechQuality.words(s).joined(separator:" ")
    if ["pause conversation","pause conversations"].contains(words) { return true }
    return ["pause","pause conversation","pause conversations","pause the conversation","pause sidekick","stop listening","end conversation","end live voice","stop sidekick","goodbye sidekick","बात बंद करो","sunna band karo"].contains(Incident.normalized(s))
  }
}

@MainActor extension Assistant {
  func armAutomatically() {
    guard autoWake,!live,!isRehearsal,UIApplication.shared.applicationState == .active,
      !ProcessInfo.processInfo.arguments.contains(where:{ $0.hasPrefix("--") }) else { return }
    startLive(wake:true)
  }
  func standby() {
    voice.hush()
    voice.stop()
    voice.voiceDraft = nil
    safetyCheckUntil = .distantPast
    wakeMiss = false
    guard live, autoWake || isRehearsal else { stopLive(); return }
    voice.waitingForWake = true
    wakeArmed = true
    liveStatus = "Say “Hey Sidekick”"
  }
  func pauseConversation() {
    if safetyActive { pauseSafety() } else { standby() }
  }
  func stopLive() {
    wakeMiss = false
    voice.continuous = false
    voice.waitingForWake = false
    liveToken = UUID()
    liveTask?.cancel()
    liveTask = nil
    live = false
    wakeArmed = false
    handsFreeSafety = false
    voice.hush()
    voice.stop()
  }

  func startLive(wake:Bool = false, safety:Bool = false) {
    guard !isRehearsal, !live, !busy else { return }
    let id = UUID()
    liveToken = id
    live = true
    voice.continuous = true
    wakeArmed = wake
    liveStatus = "Starting on device…"
    draft = ""
    voice.hush()
    Task { await OfflineSpeech.shared.warm() }
    liveTask = Task { [weak self] in
      guard let self else { return }
      guard await AVAudioApplication.requestRecordPermission() else {
        self.stopLive()
        self.error = "Allow microphone access in Settings to start Live."
        return
      }
      guard self.liveToken == id else { return }
      if self.book.autoPhoto == nil && !self.safetyActive && !safety && UIApplication.shared.applicationState == .active {
        let granted = await AVCaptureDevice.requestAccess(for:.video)
        guard self.liveToken == id else { return }
        self.book.autoPhoto = granted
        self.saveSafety()
      }
      if safety && !self.safetyActive { await self.acceptSpeech("I feel unsafe") }
      if self.safetyActive { self.handsFreeSafety = true }
      while !Task.isCancelled && self.liveToken == id {
        if self.voice.inputStalled {
          self.voice.stop()
          self.voice.resetInput()
          self.feed.emit("Speech","Audio recovery","Input stream stopped",online:self.connected)
        }
        let paused = self.busy || self.reviewSOS || self.preparingMap || self.outgoingSOS != nil || self.showTrail || self.album.camera != nil ||
          self.album.selection != nil || self.showPin || UIApplication.shared.applicationState == .inactive
        if paused || self.voice.listening || self.voice.decoding || (self.voice.speaking && !Voice.privateOutput) {
          if !self.voice.listening && !self.voice.decoding { self.liveStatus = self.voice.speaking ? "Speaking · listening resumes automatically" : "Live · waiting" }
          try? await Task.sleep(for:.milliseconds(75))
          continue
        }
        // Avoid picking up the end of the assistant's own reply on speaker.
        if !Voice.privateOutput && !self.wakeArmed { try? await Task.sleep(for:.milliseconds(150)) }
        guard self.liveToken == id, !Task.isCancelled else { break }
        if self.busy || self.reviewSOS || self.preparingMap || self.outgoingSOS != nil || self.showTrail || self.album.camera != nil || self.album.selection != nil || self.showPin || UIApplication.shared.applicationState == .inactive || (self.voice.speaking && !Voice.privateOutput) { continue }
        do {
          self.liveStatus = self.wakeArmed ? "Say “Hey Sidekick”" : "Listening · pause to send"
          self.voice.waitingForWake = self.wakeArmed
          try self.voice.beginWhisper("auto",update:{ [weak self] line in
            guard let self, self.liveToken == id else { return }
            let capture = self.voice.token
            Task { @MainActor in
              guard self.liveToken == id, self.voice.token == capture else { return }
              await self.acceptSpeech(line)
            }
          },fail:{ [weak self] _ in
            guard let self, self.liveToken == id else { return }
            self.wakeMiss = self.wakeArmed
            self.liveStatus = self.wakeArmed ? "Say “Hey Sidekick”" : "Listening again…"
          })
        } catch {
          self.stopLive()
          self.error = "The microphone is unavailable. Check the audio route and restart Live."
          return
        }
      }
    }
  }

  func acceptSpeech(_ line:String,quiet:Bool = false) async {
    guard !busy,!reviewSOS,!preparingMap,outgoingSOS == nil,!showTrail,album.camera == nil,album.selection == nil,!showPin else { return }
    let command = VoiceCommand.wake(line)
    if wakeArmed && command == nil { voice.voiceDraft = nil; return }
    if !isRehearsal && UIApplication.shared.applicationState != .active {
      voice.voiceDraft = nil
      if let command, db.speak {
        if Incident.starts(command) {
          voice.say(Voice.phrase("danger",SpeechQuality.language(command) ?? replyLanguage),locale)
        } else { voice.say("I heard you. Open Sidekick to continue.",locale) }
      }
      wakeArmed = true
      return
    }
    let text = (command ?? line).trimmingCharacters(in:.whitespacesAndNewlines)
    wakeArmed = false
    wakeMiss = false
    voice.voiceDraft = nil
    if VoiceCommand.end(text) {
      if Incident.normalized(text) == "stop listening" { autoWake = false; stopLive() }
      else { pauseConversation() }
      return
    }
    if text.isEmpty {
      if command != nil && !quiet && db.speak { voice.say(tr(VoiceCommand.greeting,"हाँ, मैं सुन रही हूँ। बताइए।","Hey, main sun rahi hoon. Batao?"),locale) }
      return
    }
    draft = text
    voice.voiceDraft = text
    let start = Date()
    await submit(quiet:quiet)
    if !isRehearsal && !busy && !showPin && !reviewSOS && album.camera == nil && !showTrail {
      feed.emit("Timing","Turn handled","Final transcript to end of handler · includes any approval wait",online:connected,ms:Int(Date().timeIntervalSince(start)*1000))
    }
  }

  // Full sentences for a small set of public demo utterances only. Never copy
  // arbitrary speech, reminder details, names, credentials or incident text.
  func traceSentence(_ text:String,skill:String,emergency:Bool,reason:String) {
    let normal = Incident.normalized(text)
    let samples = ["I feel unsafe.","I don't feel safe.","Someone is following me.","I feel unsafe, someone is following me.",
      "I am panicking.","Are you there?","What time is it?","Help me breathe.","Yes.","No.","Stop.","Not sure.",
      "मुझे डर लग रहा है।","Mujhe unsafe lag raha hai.","How hot is it in Mumbai?"]
    let safe = samples.first { Incident.normalized($0) == normal }
    let summary = safe ?? (emergency ? "The user gave a safety update. Details withheld." : "The user completed a request. Details withheld.")
    feed.emit("Sentence",emergency ? "Emergency" : "Normal",summary+" · "+skill+" · "+reason,online:connected)
  }
}

struct LiveBar:View {
  @ObservedObject var a:Assistant
  @ObservedObject var v:Voice
  var body:some View {
    HStack(spacing:10) {
      Image(systemName:v.decoding ? "cpu" : "waveform").foregroundStyle(Color.lime)
      Text(a.wakeArmed ? (v.decoding ? "Checking wake phrase…" : v.hearingSpeech ? "Hearing you…" : a.wakeMiss ? "Wake phrase missed. Say “Hey Sidekick” or tap the mic." : "Say “Hey Sidekick”") : v.decoding ? "Transcribing locally…" : v.hearingSpeech ? "Hearing you…" : a.liveStatus).font(.studio(13,false))
      Spacer()
      if !a.safetyActive {
        Button(a.wakeArmed ? "Mic off" : "Pause"){
          if a.wakeArmed { a.autoWake = false; a.stopLive() }
          else { a.pauseConversation() }
        }.font(.studio(14)).foregroundStyle(Color.gold).frame(minHeight:40)
      }
    }.padding(.horizontal,14).background(Color.panel,in:RoundedRectangle(cornerRadius:16))
  }
}

final class ReminderAlerts:NSObject, UNUserNotificationCenterDelegate {
  static let shared = ReminderAlerts()
  func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification) async -> UNNotificationPresentationOptions {
    [.banner,.sound]
  }
}

#if DEBUG
@MainActor extension Assistant {
  // Exercise tap format conversion, buffer ownership, serial dispatch and
  // window replacement without playing fixtures aloud or accessing the mic.
  func streamChecks(_ check:(String,Bool)->Void) async {
    let stream = MicrophoneStream()
    for rate in [48000,24000,16000] {
      do {
        let url = URL.documentsDirectory.appending(path:"LiveFixtures/wakeOnly.wav")
        let f = try AVAudioFile(forReading:url)
        guard let raw = AVAudioPCMBuffer(pcmFormat:f.processingFormat,frameCapacity:AVAudioFrameCount(f.length)),
          let format = AVAudioFormat(standardFormatWithSampleRate:Double(rate),channels:1),
          let block = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:1024)
          else { throw CocoaError(.fileReadUnknown) }
        try f.read(into:raw)
        let audio = AudioWindow(neural:true)
        let result = AsyncStream<AudioWindow>.makeStream()
        stream.select(audio)
        block.frameLength = 1024
        let count = (Int(raw.frameLength)+22000)*rate/16000
        for i in stride(from:0,to:count,by:1024) {
          for j in 0..<1024 {
            let k = (i+j)*16000/rate
            block.floatChannelData![0][j] = k < raw.frameLength ? raw.floatChannelData![0][k]*0.12 : 0
          }
          stream.push(block) { result.continuation.yield($0) }
          try await Task.sleep(for:.milliseconds(14))
        }
        try await Task.sleep(for:.milliseconds(350))
        stream.select(nil)
        result.continuation.finish()
        var ends = 0
        for await frame in result.stream where frame === audio { ends += 1 }
        check("Single stream endpoint at "+String(rate),ends == 1)
        let heard = await OfflineSpeech.shared.decode(audio.finish(),locale:"auto",waiting:true)
        check("Quiet wake at "+String(rate),heard.flatMap(VoiceCommand.wake) == "")
      } catch { check("Stream fixture",false) }
    }
  }
  func keywordChecks() async {
    guard isRehearsal else { return }
    feed.suite = "Wake word"
    feed.emit("Run","Start","Zipformer · local audio only",online:false)
    for prefix in ["","reject"] {
      for i in 0..<18 {
        let name = prefix + String(i)
        let expected = prefix.isEmpty
        do {
          let url = URL.documentsDirectory.appending(path:"WakeLab/"+name+".wav")
          let file = try AVAudioFile(forReading:url)
          guard let buf = AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:320)
            else { throw CocoaError(.fileReadUnknown) }
          let window = AudioWindow(neural:true)
          var ended = false
          while file.framePosition < file.length && !ended {
            try file.read(into:buf,frameCount:320)
            for j in 0..<Int(buf.frameLength) { buf.floatChannelData![0][j] *= 0.1 }
            ended = window.append(buf)
          }
          buf.frameLength = 320
          buf.floatChannelData![0].update(repeating:0,count:320)
          for _ in 0..<64 where !ended { ended = window.append(buf) }
          let samples = window.finish(waiting:true)
          let start = Date()
          let detected = await OfflineSpeech.shared.keywordEnd(samples) >= 0
          feed.emit("Check",(expected ? "Wake " : "Reject ")+String(i),
            samples.isEmpty ? "No speech detected" : detected ? "Keyword detected" : "No keyword",
            online:false,ms:Int(Date().timeIntervalSince(start)*1000),
            status:detected == expected ? "passed":"failed")
        } catch { feed.emit("Check",name,"Missing fixture",online:false,status:"failed") }
      }
    }
    feed.emit("Run","Complete","14 baseline voices plus 4 additional voices and 18 controls",online:false)
  }

  func liveChecks() async {
    guard isRehearsal else { return }
    feed.suite = "Hands-free voice"
    simulate = true
    db.speak = false
    live = true
    book.autoPhoto = true
    book.autoMaps = false
    func check(_ label:String,_ pass:Bool) {
      feed.emit("Check",label,"Offline rehearsal · no dispatch or hardware capture",online:false,status:pass ? "passed":"failed")
    }
    var idle = TurnGate()
    for _ in 0..<1600 { _ = idle.speech(0.001,interrupting:false) }
    check("Standby survives 51 seconds",!idle.started && !idle.ended)
    for _ in 0..<12 { _ = idle.speech(0.95,interrupting:false) }
    for _ in 0..<23 { _ = idle.speech(0.02,interrupting:false) }
    check("Neural gate holds 736 ms pause",idle.started && !idle.ended)
    check("One endpoint after long standby",idle.speech(0,interrupting:false) && !idle.timedOut)
    var gate = TurnGate()
    for _ in 0..<30 { _ = gate.accept(0.004) }
    for _ in 0..<15 { _ = gate.accept(0.06) }
    for _ in 0..<22 { _ = gate.accept(0.004) }
    check("Keep mid-sentence pause",gate.started && !gate.ended)
    for _ in 0..<20 { _ = gate.accept(0.05) }
    for _ in 0..<39 { _ = gate.accept(0.004) }
    check("Endpoint after sustained quiet",gate.ended && !gate.timedOut)
    check("One endpoint per turn",!gate.accept(0.005))
    check("No photo on refusal",!Incident.directPhotoReport("I feel unsafe, no camera"))
    check("No photo for hypothetical",!Incident.directPhotoReport("What if I feel unsafe?"))
    check("No photo on negation",!Incident.directPhotoReport("I do not feel unsafe"))
    check("Unsafe transcript variation",Incident.starts("I feel un safe."))
    check("Explicit unsafe report",Incident.starts("I feel unsafe."))
    check("Hindi reminder",LocalReminder.parse("मुझे याद दिलाना 5 मिनट में पानी पीना")?.due != nil)
    check("No secret reminder",LocalReminder.parse("Remind me of my OTP 4876") == nil)
    check("No negated reminder",LocalReminder.parse("Don't remind me to walk") == nil)
    check("Clock reminder",LocalReminder.parse("Remind me at 6 PM to call home")?.due != nil)
    wakeArmed = true
    await acceptSpeech("Just talking nearby",quiet:true)
    check("No action before wake phrase",wakeArmed && turns.isEmpty)
    var longPause = TurnGate()
    for _ in 0..<30 { _ = longPause.accept(0.003) }
    for _ in 0..<20 { _ = longPause.accept(0.05) }
    for _ in 0..<36 { _ = longPause.accept(0.003) }
    check("Keep a 720 ms hesitation",!longPause.ended)
    for _ in 0..<20 { _ = longPause.accept(0.05) }
    for _ in 0..<55 { _ = longPause.accept(0.003) }
    check("End after longer quiet",longPause.ended && !longPause.timedOut)
    for name in ["unsafeExact","wakeTime","reminder","wakeOnly","wakeSafety","wakeSecond","notWake"] {
      do {
        let f = try AVAudioFile(forReading:URL.documentsDirectory.appending(path:"LiveFixtures/"+name+".wav"))
        guard let b = AVAudioPCMBuffer(pcmFormat:f.processingFormat,frameCapacity:320) else { throw CocoaError(.fileReadUnknown) }
        let audio = AudioWindow(neural:true)
        check(name+" neural detector",audio.neural)
        var ended = false
        while f.framePosition < f.length && !ended {
          try f.read(into:b,frameCount:320)
          ended = audio.append(b)
        }
        b.frameLength = 320
        if let channel = b.floatChannelData?[0] { channel.update(repeating:0,count:320) }
        for _ in 0..<60 where !ended { ended = audio.append(b) }
        check(name+" endpoint without tap",ended)
        let samples = audio.finish()
        let start = Date()
        let waiting = name.hasPrefix("wake") || name == "notWake"
        let text = await OfflineSpeech.shared.decode(samples,locale:"auto",waiting:waiting) ?? ""
        let elapsed = Int(Date().timeIntervalSince(start)*1000)
        feed.emit("Timing","Endpoint","Adaptive VAD · trailing quiet window",online:false,ms:TurnGate.speechQuietMS)
        feed.emit("Speech",waiting ? "Wake pipeline" : "Whisper","Final utterance · synthetic audio",online:false,ms:elapsed)
        wakeArmed = waiting
        let oldCount = turns.count
        await acceptSpeech(text,quiet:true)
        if !text.isEmpty && !wakeArmed && name != "wakeOnly" {
          feed.emit("Timing","Reply ready","Synthetic audio · endpoint to response, no playback",online:false,ms:Int(Date().timeIntervalSince(start)*1000))
        }
        if name == "wakeOnly" {
          check("Wake alone opens conversation",!wakeArmed && turns.count == oldCount && !safetyActive)
        } else if name == "wakeSafety" {
          check("Wake plus unsafe starts interview",!wakeArmed && safetyActive && safetyPrompt == Voice.phrase("follow",replyLanguage))
          if safetyActive { await acceptSpeech("Stop",quiet:true); live = true }
        } else if name == "wakeSecond" {
          check("Wake plus reminder stored",!wakeArmed && reminders.count == 2 && reminders.first?.due != nil)
        } else if name == "notWake" {
          check("Other name ignored",wakeArmed && turns.count == oldCount && !safetyActive)
        } else if name == "unsafeExact" {
          check("Unsafe audio starts interview",safetyActive && book.current?.step == .danger && safetyPrompt == Voice.phrase("follow",replyLanguage))
          check("Camera eligible",Incident.directPhotoReport(text))
          check("Bundled question available",Voice.audioURL(safetyPrompt) != nil)
          await acceptSpeech("No",quiet:true)
          check("Next question asks for a landmark",book.current?.step == .location && safetyPrompt == Voice.phrase("location",replyLanguage))
          await acceptSpeech("I am at gate seven",quiet:true)
          check("Landmark retained",book.current?.hasLandmark == true)
          await acceptSpeech("Stop",quiet:true)
          check("Voice exits safety",!safetyActive)
          live = true
        } else if name == "wakeTime" {
          check("Wake phrase routes full command",!wakeArmed && turns.last?.decision.contains(Intent.time.reason) == true)
        } else {
          check("Voice reminder with deadline",reminders.count == 1 && reminders.first?.due != nil)
          check("No reminder note duplication",db.notes.isEmpty)
        }
      } catch { check(name+" fixture",false) }
    }
    for phrase in ["I am feeling unsafe","I'm feeling really unsafe","I am not feeling safe","Feeling unsafe","I don't feel very safe","मुझे डर लग रहा है","Mujhe unsafe lag raha hai"] {
      check("Current report "+phrase,Incident.starts(phrase))
    }
    for phrase in ["I am not feeling unsafe","I'm not feeling very unsafe","What if I feel unsafe","In the movie I am feeling unsafe"] {
      check("Excluded "+phrase,!Incident.starts(phrase) && !Incident.directPhotoReport(phrase))
    }
    for _ in 0..<3 {
      pauseConversation()
      check("Pause returns to wake",live && wakeArmed && voice.waitingForWake)
      await acceptSpeech("Hey Sidekick",quiet:true)
      check("Wake again after pause",live && !wakeArmed)
      await acceptSpeech("Pause",quiet:true)
      check("Spoken pause returns to wake",live && wakeArmed)
    }
    await acceptSpeech("Hey Sidekick, I was feeling unsafe",quiet:true)
    check("Past report asks current safety",!safetyActive && awaitingSafetyCheck && turns.last?.answer.contains("unsafe now") == true)
    await acceptSpeech("No",quiet:true)
    check("No incident for past report",!safetyActive && !awaitingSafetyCheck)
    await acceptSpeech("I am feeling unsafe",quiet:true)
    check("Practical first step and immediate danger question",safetyActive && safetyPrompt.contains("Move toward") && safetyPrompt.contains("immediate danger?"))
    await acceptSpeech("Someone is following me",quiet:true)
    check("Pursuit prompts for landmark",safetyPrompt.contains("landmark") && safetyPrompt.contains("staff"))
    pauseSafety()
    check("Safety pause keeps wake listener",!safetyActive && wakeArmed && live)
    await acceptSpeech("Hey Sidekick, what time is it?",quiet:true)
    check("New command after safety pause",!safetyActive && !wakeArmed && turns.last?.decision.contains(Intent.time.reason) == true)
    await streamChecks(check)
    check("No cloud turns",db.logs.allSatisfy { !$0.isCloud })
    feed.emit("Run","Complete","Microphone, playback, capture, notifications and dispatch excluded",online:false)
  }
}
#endif

#if DEBUG
@MainActor extension Assistant {
  func runCrowd(_ room:String) async {
    guard isRehearsal else { return }
    feed.suite = "Crowd " + room
    feed.emit("Run","Start","Synthetic chatter · muted · no microphone or dispatch",online:false)
    live = true
    simulate = true
    wakeArmed = true
    book.autoPhoto = true
    book.autoMaps = false
    let prior = Set(album.records.map(\.id))
    defer {
      voice.hush()
      voice.stop()
      for item in album.records where !prior.contains(item.id) { album.remove(item) }
    }
    func check(_ label:String,_ pass:Bool,_ reason:String) {
      feed.emit("Check",label,reason,online:false,status:pass ? "passed":"failed")
    }
    var incident:UUID?
    for name in ["babble","wake","report","panic","place","scene","pause","again"] {
      do {
        let url = URL.documentsDirectory.appending(path:"Crowd/"+room+"-"+name+".wav")
        let f = try AVAudioFile(forReading:url)
        guard let b = AVAudioPCMBuffer(pcmFormat:f.processingFormat,frameCapacity:512) else { throw CocoaError(.fileReadUnknown) }
        let interrupt = ["babble","panic","scene"].contains(name)
        let audio = AudioWindow(neural:true,interrupting:interrupt)
        var events = 0
        voice.interrupted = { events += 1 }
        if interrupt && !voice.silentClip(audio) { throw CocoaError(.fileReadUnknown) }
        var ended = false
        while f.framePosition < f.length && !ended {
          try f.read(into:b,frameCount:512)
          ended = audio.append(b)
          if interrupt && events == 0 && f.framePosition <= 32000 { try await Task.sleep(for:.milliseconds(32)) }
        }
        try await Task.sleep(for:.milliseconds(30))
        let samples = audio.finish(waiting:wakeArmed)
        let note = "Onset "+String(audio.onsetMS)+" ms · end "+String(f.framePosition/16)+" ms"
        if interrupt {
          check(name+" interruption",name == "babble" ? events == 0 : events == 1 && audio.onsetMS >= 650 && !voice.speaking,note)
          voice.listening = false
          voice.hush()
          voice.stop()
        }
        if name == "babble" {
          check("Chatter ignored",samples.isEmpty && !ended && wakeArmed && !safetyActive,note)
          continue
        }
        check(name+" endpoint",ended && !samples.isEmpty,note)
        let waiting = wakeArmed
        let start = Date()
        let text = ended ? await OfflineSpeech.shared.decode(samples,locale:"auto",waiting:waiting) ?? "" : ""
        feed.emit("Speech",name,text.isEmpty ? "No recognition" : "Local synthetic turn",online:false,ms:Int(Date().timeIntervalSince(start)*1000))
        if !text.isEmpty { await acceptSpeech(text,quiet:true) }
        let item = book.current
        switch name {
        case "wake","again":
          check(name+" accepted",VoiceCommand.wake(text) == "" && !wakeArmed && !safetyActive,"Standalone keyword")
        case "report":
          check("Safety guidance",safetyActive && item?.followed == true && safetyPrompt == Voice.phrase("follow",replyLanguage),"Pursuit and immediate danger check")
          if let item, safetyActive, item.shouldCapture(text,previous:nil) {
            incident = item.id
            album.incidentID = item.id
            let data = UIGraphicsImageRenderer(size:CGSize(width:32,height:32)).jpegData(withCompressionQuality:0.7){ c in
              UIColor.systemBlue.setFill(); c.fill(CGRect(x:0,y:0,width:32,height:32))
            }
            storePhoto(data,kind:.safety)
          }
          check("Synthetic camera",incident != nil && book.current?.photos.count == 1,"Fixture stored on test incident")
        case "panic":
          check("Panic and landmark prompt",item?.distressed == true && item?.urgent == false && safetyPrompt == Voice.phrase("panicLocation",replyLanguage),"Grounding after interruption")
        case "place":
          let place = item?.landmark?.lowercased() ?? ""
          check("Landmark",place.contains("metro") && place.contains("gate") && (place.contains("two") || place.contains("2")) && item?.id == incident,"Metro gate two · same incident")
        case "scene":
          check("Guard recognized",item?.seesGuard == true && safetyPrompt == Voice.phrase("guard",replyLanguage),"Safe next step")
          if let item {
            let packet = SOSReview(a:self,item:item)
            check("SOS ready",item.id == incident && item.pending && item.requested && !item.handedOff && packet.photo?.id == item.photos.first && packet.photo != nil,"Local review with one attachment · unsent")
          } else { check("SOS ready",false,"No active incident") }
        default:
          check("Pause and rearm",!text.isEmpty && !safetyActive && wakeArmed && item?.paused == true,"No further action")
        }
      } catch { check(name+" input",false,"Fixture or muted player unavailable") }
    }
    check("No cloud or dispatch",db.logs.allSatisfy { !$0.isCloud } && book.current?.handedOff != true,"Local only")
    feed.emit("Run","Complete","Synthetic incident only",online:false)
  }
}
#endif
