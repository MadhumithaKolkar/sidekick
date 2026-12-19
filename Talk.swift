import AVFoundation
import SwiftUI

private let ink = Color.graphite
private let ice = Color.lime
private let lilac = Color.gold
private struct Signal: View {
  var active: Bool
  @Environment(\.accessibilityReduceMotion) var reduce
  var body: some View {
    TimelineView(.animation(minimumInterval: 1 / 24, paused: reduce)) { context in
      Canvas { canvas, size in
        let t = reduce ? 0 : context.date.timeIntervalSinceReferenceDate * (active ? 3 : 0.6)
        let w = size.width
        let h = size.height
        for i in 0...52 {
          let k = Double(i) / 52
          var path = Path()
          for j in 0...128 {
            let u = Double(j) / 128
            let envelope = pow(sin(u * .pi), 1.65)
            let f = sin(7 * u + 2.8 * k + t) * 0.24 + cos(11 * u - 3 * k - t) * 0.09
            let y = h * (0.5 + envelope * ((k - 0.5) * 0.61 + f))
            let pt = CGPoint(x: w * u, y: y)
            if j == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
          }
          canvas.stroke(
            path,
            with: .linearGradient(
              Gradient(colors: [ice.opacity(0), ice, .cyan, lilac, lilac.opacity(0)]),
              startPoint: .zero, endPoint: CGPoint(x: w, y: 0)), lineWidth: 0.75)
        }
      }
    }.accessibilityHidden(true)
  }
}
struct Talk: View {
  @ObservedObject var a: Assistant
  @ObservedObject var v: Voice
  @Binding var camera: Bool
  @Binding var tab: Int
  @State var promptSet = false
  var greeting: String {
    let h = Calendar.current.component(.hour, from: Date())
    return h < 12 ? "Good morning" : h < 18 ? "Good afternoon" : "Good evening"
  }
  func speak() {
    typing = false
    if a.live && a.wakeArmed {
      a.wakeArmed = false; v.stop()
    } else if a.live {
      a.pauseConversation()
    } else { a.autoWake = true; a.startLive() }
  }
  @FocusState var typing: Bool
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 1) {
          Text(greeting).font(.studio(13, false)).foregroundStyle(Color.muted)
          Text("Sidekick").font(.studio(29)).tracking(-1)
        }
        Spacer()
        Button {
          tab = 2
        } label: {
          HStack(spacing: 6) {
            Circle().fill(a.connected ? Color.lime : .gold).frame(width: 7, height: 7)
            Text(a.simulate ? "Demo" : a.connected ? "Online" : "Offline")
            Divider().frame(height: 14)
            Text(a.costLabel)
          }.font(.studio(12)).padding(11).background(Color.panel, in: Capsule())
        }
        Button {
          a.db.speak.toggle()
          if !a.db.speak { v.hush() }
        } label: {
          Image(systemName: a.db.speak ? "speaker.wave.2" : "speaker.slash").frame(
            width: 44, height: 44
          ).background(Color.panel, in: Circle())
        }.accessibilityLabel(a.db.speak ? "Mute replies" : "Speak replies")
      }.buttonStyle(Tactile()).padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 4)
      Button { a.openMapMessage() } label: {
        Label(a.preparingMap ? "Getting location…" : "Map + Messages",systemImage:"location.fill")
          .font(.studio(14)).foregroundStyle(Color.lime).frame(maxWidth:.infinity,minHeight:40)
      }.disabled(a.preparingMap)
      .sheet(item:$a.outgoingSOS) { packet in
        MessagesSheet(draft:packet) { result in
          a.outgoingSOS = nil
          a.signalRoute("Messages",result == .sent ? "Submitted · delivery unverified" : "No confirmed send")
          a.armAutomatically()
        }.onAppear { a.feed.emit("Guard","Composer opened","Map draft · awaiting user",online:a.connected) }
      }
      if a.live {
        LiveBar(a:a,v:v).padding(.horizontal,20)
        if a.wakeArmed {
          Text("Wake listening on this phone" + (a.book.autoPhoto == true ? " · Safety camera on" : " · Safety camera off")).font(.caption).foregroundStyle(Color.muted)
        }
      } else {
        HStack {
          Button { speak() } label: {
            Label("Start live",systemImage:"waveform").frame(maxWidth:.infinity,minHeight:44).foregroundStyle(ink).background(ice,in:Capsule())
          }

        }.font(.studio(14)).padding(.horizontal,20)
        Text("Wake listening paused. " + (a.db.speak ? "Voice on. " : "Muted. ") + (a.book.autoPhoto == false ? "Safety camera off." : "Direct danger reports can trigger one local photo."))
          .font(.caption).foregroundStyle(Color.muted).padding(.horizontal,20)
      }
      HStack {
        Button {
          typing = false
          if a.live { a.wakeArmed = false; Task { await a.acceptSpeech("I feel unsafe") } }
          else { a.startLive(safety:true) }
        } label: {
          Label("I feel unsafe", systemImage: "shield.lefthalf.filled").frame(
            maxWidth: .infinity, minHeight: 42
          ).background(Color.gold.opacity(0.12), in: Capsule()).foregroundStyle(Color.gold)
        }
        Button {
          typing = false
          a.showTrail = true
        } label: {
          Label("Offline maps", systemImage: "map").frame(maxWidth: .infinity, minHeight: 42)
            .background(Color.lime.opacity(0.1), in: Capsule()).foregroundStyle(Color.lime)
        }
      }.font(.studio(14)).padding(.horizontal, 20).padding(.top, 8)
      if let last = a.book.current {
        Button {
          a.resumeSafety()
        } label: {
          HStack {
            Text(last.filing)
            Spacer()
            Text("Resume ›")
          }.font(.caption).padding(.horizontal, 22).frame(minHeight: 36)
        }
      }
      ScrollViewReader { proxy in
        ScrollView {
          VStack(spacing: 20) {
            if a.turns.isEmpty && !a.busy && !typing { welcome }
            ForEach(a.turns) { t in
              if !t.input.isEmpty { question(t.input) }
              VStack(alignment: .leading, spacing: 8) {
                Label(t.decision, systemImage: t.cloud ? "cloud.fill" : "cpu").font(.caption.bold())
                  .foregroundStyle(t.cloud ? lilac : ice)
                Text(t.answer).font(.system(size: 19, weight: .medium, design: .rounded))
                  .textSelection(.enabled)
              }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22)
            }
            if a.busy { question(a.currentQuestion) }
            Color.clear.frame(height: 1).id("end")
          }.padding(.top, 16)
        }.scrollDismissesKeyboard(.interactively).onChange(of: a.busy) { proxy.scrollTo("end") }
          .onChange(of: a.turns.count) { proxy.scrollTo("end") }.onChange(of: a.proposal) {
            proxy.scrollTo("end")
          }
      }
      if !a.live && (v.listening || v.decoding) {
        Text(v.decoding ? "Transcribing on this phone…" : v.method).font(.caption).foregroundStyle(
          Color.lime)
      }
      if let topic = a.proposalTopic {
        RouteCard(a: a, topic: topic)
      } else if let c = a.proposal {
        approval(c)
      } else if a.busy {
        HStack {
          ProgressView()
          Text(a.status)
        }.foregroundStyle(ice).padding()
      } else {
        composer
      }
    }.animation(.snappy, value: a.live)
  }
  func question(_ s: String) -> some View {
    Text(s).padding(.vertical, 12).padding(.horizontal, 16).background(
      .white.opacity(0.09), in: RoundedRectangle(cornerRadius: 19)
    ).overlay(RoundedRectangle(cornerRadius: 19).stroke(.white.opacity(0.08))).frame(
      maxWidth: .infinity, alignment: .trailing
    ).padding(.leading, 48).padding(.trailing, 18)
  }
  var welcome: some View {
    VStack(alignment: .leading, spacing: 18) {
      Button {
        speak()
      } label: {
        VStack(alignment: .leading, spacing: 10) {
          HStack {
            Label(
              a.live ? (a.wakeArmed ? "Ready" : "Live") : "On device",
              systemImage: a.live ? "waveform" : "lock.fill"
            ).font(.studio(12)).padding(.horizontal, 11).padding(.vertical, 7).background(
              .black.opacity(0.09), in: Capsule())
            Spacer()
            Text(a.replyLanguage).font(.studio(13))
          }
          Frames(live: a.live).frame(height: 126).frame(maxWidth: .infinity)
          HStack {
            VStack(alignment: .leading, spacing: 3) {
              Text(a.live ? (a.wakeArmed ? "Hey Sidekick…" : "Live conversation") : "Talk to Sidekick").font(.studio(26)).tracking(-0.8)
                .minimumScaleFactor(0.72).lineLimit(1)
              Text(a.wakeArmed ? "Say Hey Sidekick or tap here to talk" : a.live ? "Pause to send · no taps needed" : "Talk hands-free, even offline").font(
                .studio(14, false))
            }
            Spacer()
            Image(systemName: a.live && !a.wakeArmed ? "stop.fill" : "waveform").font(.title2.bold())
              .foregroundStyle(Color.lime).frame(width: 53, height: 53).background(
                ink, in: Circle()
              ).symbolEffect(.variableColor, isActive: a.live)
          }
        }.padding(19).foregroundStyle(ink).background(
          LinearGradient(
            colors: [Color(rgb: 0xD5FF84), .lime, Color(rgb: 0xADE852)], startPoint: .topLeading,
            endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 28))
      }.buttonStyle(Tactile())
      HStack {
        Text("Try asking").font(.studio(20))
        Spacer()
        Button {
          withAnimation { promptSet.toggle() }
        } label: {
          Label("Shuffle", systemImage: "shuffle").font(.studio(13)).foregroundStyle(Color.lime)
            .frame(minHeight: 36)
        }
      }
      HStack(spacing: 12) {
        if promptSet {
          suggestion(
            "leaf", "Grounding", "I feel anxious", Color(rgb: 0xF49AC2))
          suggestion("figure.hiking", "Trip prep", "I’m going on a hike", Color.lime)
        } else {
          suggestion(
            "shield", "Safety", "Someone is following me", Color(rgb: 0x91B7FF))
          suggestion("mappin", "Find my way", "Save a checkpoint", Color.gold)
        }
      }.transition(.opacity).id(promptSet)
    }.padding(.horizontal, 20)
  }
  func suggestion(_ icon: String, _ title: String, _ line: String, _ color: Color) -> some View {
    Button {
      a.draft = line
      typing = true
    } label: {
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Image(systemName: icon).foregroundStyle(color)
          Spacer()
          Image(systemName: "arrow.up.right").foregroundStyle(Color.muted).font(.caption)
        }
        Text(title).font(.studio(15))
        Text(line).font(.studio(13, false)).foregroundStyle(Color.muted).multilineTextAlignment(
          .leading
        ).lineLimit(3, reservesSpace: true)
      }.card()
    }.buttonStyle(Tactile())
  }
  func approval(_ city: City) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Image(systemName: "cloud.sun.fill").symbolRenderingMode(.multicolor).font(.title2)
        Text("Live weather").font(.headline)
        Spacer()
        Text("CLOUD").tracking(1.4).font(.caption2.bold()).foregroundStyle(lilac).padding(8)
          .background(lilac.opacity(0.12), in: Capsule())
      }
      Text(
        "Local memory can’t verify live readings. I need current data for \(String(describing:city)). I’ll send only the city coordinates to Open-Meteo."
      ).font(.subheadline).foregroundStyle(.white.opacity(0.8)).fixedSize(
        horizontal: false, vertical: true)
      HStack(spacing: 10) {
        Button {
          a.decide(false)
        } label: {
          Text("Stay local").frame(maxWidth: .infinity, minHeight: 46).background(
            .white.opacity(0.09), in: Capsule())
        }
        Button {
          a.decide(true)
        } label: {
          Text("Call once · ₹0").foregroundStyle(ink).frame(maxWidth: .infinity, minHeight: 46)
            .background(lilac, in: Capsule())
        }
      }.font(.subheadline.bold()).buttonStyle(.plain)
    }.padding(18).background(
      LinearGradient(
        colors: [Color(rgb: 0x362D20), ink], startPoint: .topLeading,
        endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 26)
    ).overlay(RoundedRectangle(cornerRadius: 26).stroke(lilac.opacity(0.35))).padding(16)
  }
  var composer: some View {
    VStack(spacing: 8) {
      if a.live && !a.turns.isEmpty { Signal(active: v.hearingSpeech).frame(height: 46) }
      HStack(spacing: 8) {
        Menu {
          ForEach(Capture.allCases) { kind in
            Button {
              v.stop()
              typing = false
              Task { await a.album.open(kind) }
            } label: {
              Label(kind.rawValue, systemImage: kind.icon)
            }
          }
          Toggle("Add location to parking & places", isOn: $a.addLocation)
        } label: {
          Image(systemName: "camera").frame(width: 44, height: 44)
        }.accessibilityLabel("Camera actions")
        TextField(a.live ? (a.wakeArmed ? "Say Hey Sidekick…" : "Listening…") : "Ask Sidekick", text: $a.draft, axis: .vertical)
          .focused($typing).lineLimit(1...4).autocorrectionDisabled().tint(ice)
        if !a.draft.isEmpty && (!v.listening || typing) {
          Button {
            typing = false
            if a.live { v.stop(); a.wakeArmed = true }
            Task { await a.submit() }
          } label: {
            Image(systemName: "arrow.up").bold().foregroundStyle(ink).frame(width: 48, height: 48)
              .background(ice, in: Circle())
          }.accessibilityLabel("Send")
        } else {
          Button {
            typing = false
            speak()
          } label: {
            Image(systemName: a.live && !a.wakeArmed ? "stop.fill" : "mic.fill").font(.title3).foregroundStyle(
              ink
            ).frame(width: 48, height: 48).background(
              a.live ? Color.orange : ice, in: Circle())
          }.accessibilityLabel(a.live && !a.wakeArmed ? "Pause conversation" : "Speak")
        }
      }.buttonStyle(.plain).padding(7).background(
        .white.opacity(0.08), in: RoundedRectangle(cornerRadius: 32)
      ).overlay(RoundedRectangle(cornerRadius: 32).stroke(.white.opacity(0.15)))
    }.padding(.horizontal, 16).padding(.vertical, 10)
  }
}

#if DEBUG && targetEnvironment(simulator)
import CoreLocation

// Synthetic sources, production voice decoding, policy and local incident store.
// No microphone, GPS, network services, Photos access or dispatch in this view.
struct MetroPreview: View {
  @State private var a = Assistant(test:true)
  @State private var index = -1
  @State private var caller = ""
  @State private var answer = ""
  @State private var evidence = ""
  @State private var done = false
  @State private var failed = false
  @State private var paused = false
  @State private var token = 0
  @State private var map: Area?
  @State private var scene: UIImage?
  @State private var checks = 0
  @State private var elapsed = 0
  private let clips = ["wakeOnly","memory","private","recall","missing","start","worry","where","scene"]
  private var offline:Bool { index >= 3 && !done }
  private var heading:String {
    if failed { return "Check this turn" }
    if done { return "Alert ready" }
    if index < 0 { return "Metro ride" }
    return ["Voice activated","Personal memory","Private memory","Signal lost","Honest recall","Safety check","Staying calm","Finding a landmark","Nearby help"][index]
  }
  var body: some View {
    VStack(alignment:.leading,spacing:14) {
      HStack {
        Label("Sidekick",systemImage:"waveform").font(.studio(23))
        Spacer()
        Label(offline ? "Offline":"Online",systemImage:offline ? "wifi.slash":"wifi")
          .foregroundStyle(offline ? Color.gold:Color.lime).font(.studio(13))
          .padding(10).background(Color.panel,in:Capsule())
      }
      HStack(spacing:4) {
        ForEach(0..<clips.count,id:\.self) { i in
          Capsule().fill(i <= index ? Color.lime:Color.raised).frame(height:4)
        }
      }
      HStack {
        Text("Simulator  /  Synthetic caller").eyebrow()
        Spacer()
        Text("₹0.00").font(.studio(13)).foregroundStyle(Color.lime)
      }
      Text(heading).font(.studio(32)).tracking(-1).minimumScaleFactor(0.74).lineLimit(1)
      if done, let item = a.book.current {
        finalCard(item)
      } else {
        if index == 7, let map {
          Sketch(area:map,fix:CLLocation(latitude:map.lat,longitude:map.lon),pins:[]).frame(height:138).clipShape(RoundedRectangle(cornerRadius:18)).allowsHitTesting(false)
          Text("Saved map · Bengaluru · © OpenStreetMap contributors").font(.studio(10,false)).foregroundStyle(Color.muted)
        } else {
          Signal(active:!paused && answer.isEmpty).frame(height:index < 0 ? 155:92)
        }
        if index < 0 {
          Text("One conversation, even when the signal drops.").font(.studio(24))
          Text("Follow a metro passenger from a quick memory request to a safety check inside a tunnel.").font(.studio(17,false)).foregroundStyle(Color.muted)
        } else {
          VStack(alignment:.leading,spacing:9) {
            Label("CALLER",systemImage:"person.wave.2").eyebrow()
            Text(caller.isEmpty ? "Listening…":caller).font(.studio(18,false)).fixedSize(horizontal:false,vertical:true)
          }.card()
          VStack(alignment:.leading,spacing:9) {
            Label(answer.isEmpty ? "Processing on device":"Sidekick  ·  On device",systemImage:"waveform").font(.studio(13)).foregroundStyle(Color.lime)
            Text(answer.isEmpty ? "…":answer).font(.studio(21)).fixedSize(horizontal:false,vertical:true)
          }.id(answer).transition(.opacity)
          if !evidence.isEmpty {
            Label(evidence,systemImage:failed ? "exclamationmark.triangle":"checkmark.circle.fill").font(.studio(13,false))
              .foregroundStyle(failed ? Color.gold:Color.lime)
          }
        }
      }
      Spacer(minLength:0)
      if !done && index >= 0 && elapsed > 0 {
        Text("Speech + routing \(elapsed) ms   ·   \(checks) checks passed").font(.studio(12,false)).foregroundStyle(Color.muted)
      }
      HStack {
        Button {
          if done || failed { token += 1 }
          else { paused.toggle() }
        } label: {
          Label(done || failed ? "Replay" : paused ? "Resume" : "Pause",
                systemImage:done || failed ? "arrow.counterclockwise":paused ? "play.fill":"pause.fill")
            .frame(maxWidth:.infinity,minHeight:44).foregroundStyle(Color.graphite).background(Color.lime,in:Capsule())
        }
        if !done && !failed {
          Button { token += 1 } label: { Image(systemName:"arrow.counterclockwise").frame(width:44,height:44).background(Color.panel,in:Circle()) }
        }
      }.buttonStyle(Tactile())
      Text("Muted preview · Simulated network and camera · No send").font(.studio(11,false)).foregroundStyle(Color.muted).lineLimit(1).minimumScaleFactor(0.8)
    }.padding(.horizontal,22).padding(.vertical,10)
      .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
      .foregroundStyle(Color.paper).background(Color.graphite.ignoresSafeArea())
      .preferredColorScheme(.dark).task(id:token) { await play() }
  }
  func finalCard(_ item:Incident) -> some View {
    VStack(alignment:.leading,spacing:14) {
      Label("Signal restored  ·  Same incident",systemImage:"wifi").font(.studio(14)).foregroundStyle(Color.lime)
      VStack(alignment:.leading,spacing:12) {
        Label("SOS draft   /   Trusted contact",systemImage:"message.fill").font(.studio(15)).foregroundStyle(Color.gold)
        Text(item.message(location:false)).font(.studio(17,false)).fixedSize(horizontal:false,vertical:true)
        Divider()
        if let scene {
          HStack {
            Image(uiImage:scene).resizable().scaledToFit().frame(width:94).clipShape(RoundedRectangle(cornerRadius:8))
            VStack(alignment:.leading,spacing:4) {
              Text("Simulated camera").font(.studio(14))
              Text("Saved locally · Not attached").font(.studio(12,false)).foregroundStyle(Color.muted)
            }
          }
        }
      }.card()
      if let place = item.landmark { Label(place,systemImage:"mappin.and.ellipse").font(.studio(15,false)) }
      Label("No message sent · No emergency services",systemImage:"lock.shield").font(.studio(13)).foregroundStyle(Color.gold)
      Text("\(checks) checks passed   ·   \(a.db.notes.count) saved note   ·   \(item.photos.count) local photo").font(.studio(13,false)).foregroundStyle(Color.muted)
    }
  }
  @MainActor func delay(_ ticks:Int) async throws {
    var remaining = ticks
    while remaining > 0 || paused {
      try await Task.sleep(for:.milliseconds(100))
      if !paused { remaining -= 1 }
    }
  }
  @MainActor func play() async {
    let run = Assistant(test:true)
    a = run
    run.feed.suite = "Metro preview"
    run.feed.emit("Run","Start","Synthetic caller · simulator · dispatch disabled",online:false)
    run.live = true; run.wakeArmed = true; run.online = true; run.db.speak = false
    run.book.autoPhoto = true; run.book.autoMaps = false
    index = -1; done = false; failed = false; paused = false; scene = nil; checks = 0
    let grid = Area(12.975,77.595)
    map = (try? Data(contentsOf:run.mapFolder.appending(path:grid.id+".json"))).flatMap{try? JSONDecoder().decode(Area.self,from:$0)}
    let sign = VStack(alignment:.leading,spacing:5) {
      Text("METRO").font(.studio(16)).foregroundStyle(.white)
      Label("GATE 2",systemImage:"arrow.up.right").font(.studio(31)).foregroundStyle(Color.lime)
    }.frame(width:200,height:120).background(Color(rgb:0x293663))
    run.fixturePhoto = ImageRenderer(content:sign).uiImage?.jpegData(compressionQuality:0.9)
    defer { for r in run.album.records { run.album.remove(r) } }
    do {
      try await delay(26)
      var firstID:UUID?
      for (i,key) in clips.enumerated() {
        try Task.checkCancellation()
        index = i; caller = ""; answer = ""; evidence = ""; elapsed = 0
        if i == 3 {
          run.simulate = true
          run.feed.emit("Network","Signal lost","Simulated tunnel",online:false)
        }
        let file = try AVAudioFile(forReading:URL.documentsDirectory.appending(path:"MetroPreview/"+key+".wav"))
        guard let buf = AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:320) else { throw CocoaError(.fileReadUnknown) }
        let start = Date()
        let window = AudioWindow(neural:true)
        var ended = false
        while file.framePosition < file.length && !ended {
          try file.read(into:buf,frameCount:320)
          ended = window.append(buf)
        }
        buf.frameLength = 320
        buf.floatChannelData![0].update(repeating:0,count:320)
        for _ in 0..<65 where !ended { ended = window.append(buf) }
        let samples = window.finish(waiting:i == 0)
        guard ended, let words = await OfflineSpeech.shared.decode(samples,locale:"auto",waiting:i == 0), !words.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        try Task.checkCancellation()
        caller = key == "private" ? "My PIN is ••••." : words
        let speech = Date().timeIntervalSince(start)
        run.feed.emit("Speech",i == 0 ? "Wake pipeline":"Whisper","Synthetic voice · endpoint detected",online:run.connected,ms:Int(speech*1000))
        try await delay(9)
        let routeStart = Date()
        await run.acceptSpeech(words,quiet:true)
        try Task.checkCancellation()
        elapsed = Int((speech + Date().timeIntervalSince(routeStart))*1000)
        let item = run.book.current
        var pass = false
        switch key {
        case "wakeOnly": pass = !run.wakeArmed && VoiceCommand.wake(words) == ""; evidence = "Offline keyword detected"
        case "memory": pass = run.db.notes.count == 1; evidence = "One note saved on this device"
        case "private": pass = run.db.pin == "4286" && run.db.notes.count == 1; evidence = "Private digits kept out of notes and traces"
        case "recall": pass = run.turns.last?.answer.lowercased().contains("razorpay") == true; evidence = "Matched the note from before the tunnel"
        case "missing": pass = run.turns.last?.answer.contains("don’t know") == true; evidence = "No matching fact · No guess"
        case "start":
          firstID = item?.id
          if let record = run.album.records.first { scene = UIImage(contentsOfFile:run.album.file(record,"jpg").path) }
          pass = item?.followed == true && item?.photos.count == 1 && scene != nil
          evidence = "Following reported · Simulated photo saved locally"
        case "worry": pass = item?.distressed == true; evidence = "Distress in speech content · Gentle grounding"
        case "where": pass = item?.landmark != nil; evidence = map == nil ? "Landmark saved locally":"Landmark saved · Map loaded from disk"
        case "scene": pass = item?.requested == true && item?.id == firstID && item?.handedOff == false; evidence = "Context sufficient · SOS draft prepared"
        default: break
        }
        run.feed.emit("Check",heading,pass ? evidence:"Unexpected route or output",online:run.connected,ms:elapsed,status:pass ? "passed":"failed")
        guard pass else { throw CocoaError(.fileReadUnknown) }
        checks += 1
        withAnimation(.easeOut(duration:0.24)) {
          answer = i == 0 ? VoiceCommand.greeting : run.safetyActive ? run.safetyPrompt : run.turns.last?.answer ?? ""
        }
        try await delay(i < 5 ? 29 : 45)
      }
      run.simulate = false
      run.reconcile()
      run.feed.emit("Network","Signal restored","Simulated reconnect · same record",online:true)
      run.feed.emit("Run","Complete","Draft only · no dispatch",online:true)
      done = true
    } catch is CancellationError { return }
    catch {
      failed = true; answer = "Preview stopped before the next step."
      evidence = "Could not verify this step. No message sent."
      run.feed.emit("Run","Stopped","Audio or verification failure",online:false,status:"failed")
    }
  }
}
#endif
