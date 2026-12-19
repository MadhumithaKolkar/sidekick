import AVFoundation
import SwiftUI

private let ink = Color(red: 0.035, green: 0.054, blue: 0.086)
private let ice = Color(red: 0.41, green: 0.96, blue: 0.84)
private let lilac = Color(red: 0.77, green: 0.72, blue: 1)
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
  @FocusState var typing: Bool
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        Image(systemName: "waveform").font(.title2.bold()).foregroundStyle(ice)
        Text("Sidekick").font(.title2.bold()).tracking(-0.8)
        Spacer()
        Circle().fill(a.connected ? ice : .orange).frame(width: 7, height: 7)
        Text(a.simulate ? "Offline demo" : a.connected ? "Online" : "Offline")
        Text("₹0").monospacedDigit().padding(.horizontal, 10).padding(.vertical, 6).background(
          .white.opacity(0.09), in: Capsule())
      }.font(.caption.weight(.medium)).padding(.horizontal, 20).padding(.vertical, 14)
      Divider()
      ScrollViewReader { proxy in
        ScrollView {
          VStack(spacing: 20) {
            if a.turns.isEmpty && !a.busy { welcome }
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
      if let c = a.proposal {
        approval(c)
      } else if a.busy {
        HStack {
          ProgressView()
          Text(a.status)
        }.foregroundStyle(ice).padding()
      } else {
        composer
      }
    }.foregroundStyle(.white).background(
      RadialGradient(
        colors: [Color(red: 0.06, green: 0.17, blue: 0.21), ink], center: .topLeading,
        startRadius: 0, endRadius: 490
      ).ignoresSafeArea()
    ).preferredColorScheme(.dark)
  }
  func question(_ s: String) -> some View {
    Text(s).padding(.vertical, 12).padding(.horizontal, 16).background(
      .white.opacity(0.09), in: RoundedRectangle(cornerRadius: 19)
    ).overlay(RoundedRectangle(cornerRadius: 19).stroke(.white.opacity(0.08))).frame(
      maxWidth: .infinity, alignment: .trailing
    ).padding(.leading, 48).padding(.trailing, 18)
  }
  var welcome: some View {
    VStack(spacing: 12) {
      Signal(active: v.listening).frame(height: 165)
      Text(v.listening ? "I’m listening." : "No signal?\nStill here.").font(
        .system(size: 40, weight: .bold, design: .rounded)
      ).tracking(-1.4).multilineTextAlignment(.center)
      Label("On device by default", systemImage: "lock.fill").font(.subheadline).foregroundStyle(
        ice)
      VStack(spacing: 0) {
        suggestion("bookmark", "Remember a detail", "Remember that Priya works at Razorpay")
        Divider().padding(.leading, 48)
        suggestion("cloud.sun", "Check live weather", "What’s the weather in Delhi?")
        Divider().padding(.leading, 48)
        suggestion("location", "Try a check-in", "I landed safely")
      }.padding(.horizontal, 15).background(
        .white.opacity(0.055), in: RoundedRectangle(cornerRadius: 24)
      ).padding(.horizontal, 20).padding(.top, 14)
    }
  }
  func suggestion(_ icon: String, _ title: String, _ line: String) -> some View {
    Button {
      a.draft = line
    } label: {
      HStack(spacing: 14) {
        Image(systemName: icon).frame(width: 26).foregroundStyle(ice)
        Text(title)
        Spacer()
        Image(systemName: "arrow.up.left").foregroundStyle(.secondary)
      }.font(.subheadline.weight(.medium)).frame(height: 54).contentShape(Rectangle())
    }.buttonStyle(.plain)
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
        "I need current data for \(String(describing:city)). I’ll send only the city coordinates to Open-Meteo."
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
        colors: [Color(red: 0.16, green: 0.15, blue: 0.27), ink], startPoint: .topLeading,
        endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 26)
    ).overlay(RoundedRectangle(cornerRadius: 26).stroke(lilac.opacity(0.35))).padding(16)
  }
  var composer: some View {
    VStack(spacing: 8) {
      if v.listening && !a.turns.isEmpty { Signal(active: true).frame(height: 46) }
      HStack(spacing: 8) {
        Button {
          Task {
            v.stop()
            guard UIImagePickerController.isSourceTypeAvailable(.camera),
              await AVCaptureDevice.requestAccess(for: .video)
            else {
              a.error = "Camera unavailable. Check Settings or use a physical phone."
              return
            }
            camera = true
          }
        } label: {
          Image(systemName: "camera").frame(width: 44, height: 44)
        }.accessibilityLabel("Read a sign")
        TextField(v.listening ? "Listening…" : "Ask Sidekick", text: $a.draft, axis: .vertical)
          .focused($typing).lineLimit(1...4).autocorrectionDisabled().tint(ice)
        if !a.draft.isEmpty && !v.listening {
          Button {
            typing = false
            Task { await a.submit() }
          } label: {
            Image(systemName: "arrow.up").bold().foregroundStyle(ink).frame(width: 48, height: 48)
              .background(ice, in: Circle())
          }.accessibilityLabel("Send")
        } else {
          Button {
            typing = false
            Task {
              if v.listening {
                v.stop()
              } else {
                await v.start(a.locale, update: { a.draft = $0 }, fail: { a.error = $0 })
              }
            }
          } label: {
            Image(systemName: v.listening ? "stop.fill" : "mic.fill").font(.title3).foregroundStyle(
              ink
            ).frame(width: 48, height: 48).background(
              v.listening ? Color.orange : ice, in: Circle())
          }.accessibilityLabel(v.listening ? "Stop" : "Speak")
        }
      }.buttonStyle(.plain).padding(7).background(
        .white.opacity(0.08), in: RoundedRectangle(cornerRadius: 32)
      ).overlay(RoundedRectangle(cornerRadius: 32).stroke(.white.opacity(0.15)))
    }.padding(.horizontal, 16).padding(.vertical, 10)
  }
}
