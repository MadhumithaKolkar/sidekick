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
      v.stop(); v.hush(); a.wakeArmed = true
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
      if a.live {
        LiveBar(a:a,v:v).padding(.horizontal,20)
        if a.wakeArmed {
          Text("Local wake listening · continues while locked" + (a.book.autoPhoto == true ? " · Safety camera on" : " · Safety camera off")).font(.caption).foregroundStyle(Color.muted)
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
    }.sensoryFeedback(.selection, trigger: v.listening).animation(.snappy, value: v.listening)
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
              v.listening ? "Listening" : "On device",
              systemImage: v.listening ? "waveform" : "lock.fill"
            ).font(.studio(12)).padding(.horizontal, 11).padding(.vertical, 7).background(
              .black.opacity(0.09), in: Capsule())
            Spacer()
            Text(a.replyLanguage).font(.studio(13))
          }
          Frames(live: v.listening).frame(height: 126).frame(maxWidth: .infinity)
          HStack {
            VStack(alignment: .leading, spacing: 3) {
              Text(a.live ? (a.wakeArmed ? "Hey Sidekick…" : "Live conversation") : "Talk to Sidekick").font(.studio(26)).tracking(-0.8)
                .minimumScaleFactor(0.72).lineLimit(1)
              Text(a.wakeArmed ? "Say the wake phrase, then speak" : a.live ? "Pause to send · no taps needed" : "Talk hands-free, even offline").font(
                .studio(14, false))
            }
            Spacer()
            Image(systemName: a.live && !a.wakeArmed ? "stop.fill" : "waveform").font(.title2.bold())
              .foregroundStyle(Color.lime).frame(width: 53, height: 53).background(
                ink, in: Circle()
              ).symbolEffect(.variableColor, isActive: v.listening)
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
      if v.listening && !a.turns.isEmpty { Signal(active: true).frame(height: 46) }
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
        TextField(v.listening ? "Listening…" : "Ask Sidekick", text: $a.draft, axis: .vertical)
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
              v.listening ? Color.orange : ice, in: Circle())
          }.accessibilityLabel(a.live && !a.wakeArmed ? "End live" : "Speak")
        }
      }.buttonStyle(.plain).padding(7).background(
        .white.opacity(0.08), in: RoundedRectangle(cornerRadius: 32)
      ).overlay(RoundedRectangle(cornerRadius: 32).stroke(.white.opacity(0.15)))
    }.padding(.horizontal, 16).padding(.vertical, 10)
  }
}
