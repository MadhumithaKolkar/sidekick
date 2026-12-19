import SwiftUI
import AVFoundation

struct Library: View {
  @ObservedObject var a: Assistant
  @Binding var tab: Int
  @State private var query = ""
  @State private var editing: Note?
  @State private var filter = 0
  @State private var clear = false
  @State private var forget = false
  var cloud: Int { a.db.logs.filter { $0.isCloud }.count }
  var matching: [Note] {
    a.db.notes.reversed().filter {
      query.isEmpty || $0.text.localizedCaseInsensitiveContains(query)
    }
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        Text(["", "Memory", "Activity", "Settings"][tab]).font(.studio(32)).tracking(-1)
        if tab == 1 { memory } else if tab == 2 { activity } else { settings }
      }.padding(20)
    }.scrollDismissesKeyboard(.interactively).scrollIndicators(.hidden).buttonStyle(Tactile())
      .sheet(item: $editing) { item in
        NoteEditor(note: item, a: a).presentationDetents([.medium, .large])
      }
      .alert("Forget your sample PIN?", isPresented: $forget) {
        Button("Forget", role: .destructive) { a.db.pin = nil }
        Button("Cancel", role: .cancel) {}
      }
      .alert("Clear this conversation and log?", isPresented: $clear) {
        Button("Clear", role: .destructive) {
          a.turns = []
          a.chatHistory = []
          a.db.logs = []
          a.city = .Bengaluru
          a.lastNote = nil
          tab = 0
        }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text("Saved notes and check-ins will stay on this phone.")
      }
  }
  var memory: some View {
    Group {
      ReminderShelf(a:a)
      HStack {
        Image(systemName: "lock.shield.fill").font(.title)
        VStack(alignment: .leading) {
          Text("On this phone").font(.studio(18))
          Text("\(a.db.notes.count) notes · \(a.db.remember ? "Saving on":"Saving off")").font(
            .studio(13, false))
        }
        Spacer()
        Button {
          tab = 3
        } label: {
          Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44).background(
            .black.opacity(0.09), in: Circle())
        }.accessibilityLabel("Manage memory")
      }.foregroundStyle(Color.graphite).card(.lime)
      HStack {
        Image(systemName: "magnifyingglass")
        TextField("Search notes", text: $query)
        if !query.isEmpty {
          Button {
            query = ""
          } label: {
            Image(systemName: "xmark.circle.fill")
          }
        }
      }.card()
      HStack {
        Text("Saved notes").eyebrow()
        Spacer()
        Button {
          editing = Note(text: "")
        } label: {
          Label("Add", systemImage: "plus").foregroundStyle(Color.lime)
        }.disabled(!a.db.remember)
      }
      if matching.isEmpty {
        VStack(alignment: .leading, spacing: 10) {
          Image(systemName: "bookmark").font(.title2).foregroundStyle(Color.lime)
          Text(query.isEmpty ? "Nothing saved yet" : "No matches").font(.studio(20))
          Text(
            query.isEmpty
              ? "Try saying “Remember that Priya works at Razorpay.”"
              : "Search for a different word."
          ).foregroundStyle(Color.muted)
        }.card()
      }
      ForEach(matching) { n in
        Button {
          editing = n
        } label: {
          HStack {
            Text(n.text).multilineTextAlignment(.leading)
            Spacer()
            Image(systemName: "pencil").foregroundStyle(Color.lime)
          }.card()
        }
      }
      PhotoShelf(album: a.album)
      if a.db.pin != nil { Button("Show saved PIN ••••") { a.showPin = true }; Button("Forget sample PIN") { forget = true }.foregroundStyle(.red) }
    }
  }
  var activity: some View {
    Group {
      HStack {
        metric("Local", String(a.db.logs.count - cloud), .lime)
        metric("Cloud", String(cloud), .gold)
        metric("Est. cost", a.costLabel, .paper)
      }
      QualityCard()
      Text("Routing history").eyebrow()
      Picker("Filter", selection: $filter) {
        Text("All").tag(0)
        Text("Local").tag(1)
        Text("Cloud").tag(2)
      }.pickerStyle(.segmented)
      let logs = a.db.logs.reversed().filter {
        filter == 0 || $0.isCloud == (filter == 2)
      }
      if logs.isEmpty { Text("No matching turns yet.").foregroundStyle(Color.muted).card() }
      ForEach(logs) { l in
        let remote = l.isCloud
        HStack {
          Image(systemName: remote ? "cloud" : "cpu").foregroundStyle(remote ? Color.gold : .lime)
          VStack(alignment: .leading) {
            Text(l.route).font(.studio(15))
            Text(l.date, style: .time).font(.caption).foregroundStyle(Color.muted)
          }
          Spacer()
          Text(l.route.contains("OCR") ? "—" : "\(l.ms) ms").font(.caption.monospacedDigit())
        }.card()
      }
      Text("Demo outbox").eyebrow()
      if a.db.tickets.isEmpty {
        Text("No check-ins yet. Nobody is contacted in demo mode.").foregroundStyle(Color.muted)
          .card()
      }
      ForEach(a.db.tickets.reversed()) { t in
        HStack {
          VStack(alignment: .leading) {
            Text(t.kind)
            Text(
              "#\(t.id.uuidString.prefix(6)) · \(t.done==nil ? "Queued":"Simulated") · \(t.date.formatted())"
            ).font(.caption).foregroundStyle(Color.muted)
          }
          Spacer()
          Button {
            a.db.tickets.removeAll { $0.id == t.id }
          } label: {
            Image(systemName: "trash").frame(width: 44, height: 44)
          }.accessibilityLabel("Remove check-in")
        }.card()
      }
      Link("Weather by Open-Meteo ↗", destination: URL(string: "https://open-meteo.com/")!)
        .foregroundStyle(Color.lime)
    }
  }
  func metric(_ name: String, _ n: String, _ color: Color) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(name).eyebrow()
      Text(n).font(.studio(26)).foregroundStyle(color).minimumScaleFactor(0.6).lineLimit(1)
    }.card()
  }
  var settings: some View {
    Group {
      Text("Voice & language").eyebrow()
      VStack(spacing: 16) {
        Toggle("Listen for Hey Sidekick",isOn:$a.autoWake).onChange(of:a.autoWake) {
          if a.autoWake { a.armAutomatically() } else { a.stopLive() }
        }
        Text("Starts when Sidekick opens. Audio is processed locally, including during an active background audio session. Pause returns to wake listening. Use Mic off to stop the microphone.").font(.caption).foregroundStyle(Color.muted)
        Picker("Fallback language", selection: $a.db.language) {
          ForEach(["English", "Hindi", "Hinglish"], id: \.self) { Text($0) }
        }.pickerStyle(.segmented)
        Text("Automatic speech language · The selection above is for typing and unclear speech.").font(.caption).foregroundStyle(Color.muted)
        Toggle("Hands-free safety photo", isOn: Binding(
          get: { a.book.autoPhoto == true },
          set: { enabled in
            if !enabled {
              a.book.autoPhoto = false
              a.saveSafety()
            } else {
              Task {
                guard await AVCaptureDevice.requestAccess(for: .video) else {
                  a.error = "Allow camera access in Settings before enabling hands-free photos."
                  return
                }
                a.book.autoPhoto = true
                a.saveSafety()
              }
            }
          }))
        Text("In Live, “I feel unsafe” or reporting pursuit starts one capture. Sidekick opens the rear camera and takes one photo after 2 seconds. The shutter may be audible. Photos stay here until you choose to share.")
          .font(.caption).foregroundStyle(Color.muted)
        Toggle("Safety voice on AirPods or wired headphones", isOn: Binding(
          get: { a.book.headphoneReplies != false },
          set: { a.book.headphoneReplies = $0; a.saveSafety() }))
        Toggle("Allow safety voice on speaker", isOn: $a.book.speak).onChange(of: a.book.speak) {
          a.saveSafety()
        }
        Text("Off by default for discretion. Turn on if speaking aloud is safe.").font(.caption)
          .foregroundStyle(Color.muted)
        Toggle("Speak replies", isOn: $a.db.speak)
        Divider()
        Toggle("Warm acknowledgments", isOn: $a.db.warm)
        Text(
          "Whisper detects English and Hindi on your phone each turn. Mixed language cues help select Hinglish replies."
        ).font(.footnote).foregroundStyle(Color.muted)
      }.card()
      Text("Automatic SOS").eyebrow()
      VStack(alignment:.leading,spacing:12) {
        Toggle("Send via Sidekick SOS",isOn:Binding(get:{a.book.shortcutEnabled == true},set:{
          a.book.shortcutEnabled = $0
          if !$0 { AlertHandoff().clear() }
          a.saveSafety()
        }))
        Text("Once configured, an urgent incident or SOS request starts your Shortcut once. Keep your iPhone unlocked. Check Messages for delivery.").font(.footnote)
        DisclosureGroup("One-time iPhone setup") {
          Text("Create a shortcut named Sidekick SOS. Add these actions in order.").padding(.top,8)
          Text("1. Get pending Sidekick SOS")
          Text("2. Send Message to your trusted number using the previous result. Turn off Show When Run.")
          Text("3. Finish Sidekick SOS")
          Text("Allow any iOS prompts. Enable the switch above after setup. Test with your own number first.")
          Button("Open Shortcuts") { UIApplication.shared.open(URL(string:"shortcuts://")!) }.foregroundStyle(Color.lime)
        }.font(.footnote)
        Toggle("Include last saved coordinates",isOn:Binding(get:{a.book.sharePoint == true},set:{a.book.sharePoint = $0; a.saveSafety()}))
        Text("Fixed alert text only. Photos require separate review. Delivery needs an available messaging service.").font(.caption).foregroundStyle(Color.muted)
      }.card()
      Text("Privacy").eyebrow()
      VStack(alignment: .leading, spacing: 12) {
        Toggle("Gemini planning", isOn: $a.plannerEnabled).disabled(Assistant.plannerURL == nil)
        Text(
          "Optional relay. Compare offline travel options using a fixed topic, never your words. Confirm each request."
        ).font(.footnote).foregroundStyle(Color.muted)
        Divider()
        Toggle("Automatic live weather", isOn: $a.automaticWeather)
        Text(
          "Skip the prompt for preset city coordinates only. No transcripts or photos are sent. Resets at launch."
        ).font(.footnote).foregroundStyle(Color.muted)
        Divider()
        Toggle("Location for parking & places", isOn: $a.addLocation)
        Divider()
        Toggle("Save new notes", isOn: $a.db.remember)
        Text("Use sample PINs only. Anyone with this unlocked app can read saved notes and PINs.")
          .font(.footnote).foregroundStyle(Color.muted)
      }.card()
      Text("Rehearsal").eyebrow()
      VStack(alignment: .leading, spacing: 14) {
        Toggle("Simulate offline", isOn: $a.simulate).onChange(of: a.simulate) {
          if a.simulate { a.decide(false) }
          a.reconcile()
        }
        Divider()
        HStack {
          Text("Demo contact")
          TextField("Name", text: $a.db.contact).multilineTextAlignment(.trailing)
        }
        Text(
          "Reconnect with Sidekick open to complete simulated check-ins. No SMS or emergency service is connected."
        ).font(.footnote).foregroundStyle(Color.muted)
      }.card()
      Button("Clear chat and activity log") { clear = true }.disabled(a.busy).foregroundStyle(.red)
        .padding(.vertical, 8)
    }
  }
}
private struct NoteEditor: View {
  @State var note: Note
  @ObservedObject var a: Assistant
  @Environment(\.dismiss) var dismiss
  @State private var removing = false
  var body: some View {
    NavigationStack {
      VStack {
        TextEditor(text: $note.text).scrollContentBackground(.hidden).card()
        if a.db.notes.contains(where: { $0.id == note.id }) {
          Button("Delete note", role: .destructive) { removing = true }.padding()
        }
      }.padding().navigationTitle("Note").navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
          ToolbarItem(placement: .confirmationAction) {
            Button("Save") {
              if let i = a.db.notes.firstIndex(where: { $0.id == note.id }) {
                a.db.notes[i] = note
              } else {
                a.db.notes.append(note)
              }
              dismiss()
            }.disabled(note.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }
        }.alert("Delete this note?", isPresented: $removing) {
          Button("Delete", role: .destructive) {
            a.db.notes.removeAll { $0.id == note.id }
            dismiss()
          }
          Button("Cancel", role: .cancel) {}
        }
    }
  }
}

private struct QualityCard: View {
  @State private var saved = LocalQuality()
  @State private var demo = false
  @State private var unavailable = false
  private var report: LocalQuality { demo ? .demo : saved }
  var body: some View {
    VStack(alignment:.leading,spacing:12) {
      Label("Offline quality review",systemImage:"chart.bar.xaxis").font(.studio(18))
      Picker("Data",selection:$demo) {
        Text("Live turns").tag(false)
        Text("Synthetic demo").tag(true)
      }.pickerStyle(.segmented)
      if demo { Text("Synthetic example · never saved").foregroundStyle(Color.gold) }
      if unavailable && !demo { Text("Couldn’t read the saved report.") }
      else {
        if let w = report.latest {
          Text("Last 5 turns").eyebrow()
          Text("\(w.failures) failed  ·  \(w.slow)/\(w.timed) slow local  ·  \(w.cloud) cloud").font(.studio(14))
          if report.previous == nil { Text("Collecting the next five turns for comparison.") }
          if report.findings.isEmpty { Text("No repeated issues flagged.") }
          ForEach(report.findings,id:\.self) { issue in
            Text(issue).foregroundStyle(Color.gold).font(.footnote)
          }
        }
        if !demo {
          ProgressView(value:Double(saved.collecting.turns),total:5).tint(Color.lime)
          Text("\(saved.collecting.turns)/5 turns toward the next report")
        }
      }
      Text("Reviewed locally every five turns. Slow means at least 1.5 seconds of local processing. Only counts are saved in this report. Team sharing is off.").foregroundStyle(Color.muted).font(.caption)
    }.card().task {
      do { saved = try await QualityStore.shared.read() }
      catch { unavailable = true }
    }
  }
}
