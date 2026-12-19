import AVFoundation
import CoreLocation
import SwiftUI

enum Capture: String, Codable, Identifiable, CaseIterable {
  case sign = "Read a sign"
  case parking = "Parking"
  case spot = "Saved place"
  case safety = "Safety photo"
  var id: String { rawValue }
  var icon: String {
    switch self {
    case .sign: return "text.viewfinder"
    case .parking: return "car.fill"
    case .spot: return "mappin.and.ellipse"
    case .safety: return "lock.shield"
    }
  }
  static func match(_ input: String) -> (Capture, Bool)? {
    let s = input.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " ?!.।"))
    guard !Incident.sensitive(s) else { return nil }
    if Incident.contains(" "+s+" ",[" don't "," don’t "," do not "," never "," मत "," mat "," without "," cancel "]) { return nil }
    let words = s.replacingOccurrences(of:#"[\s,]+"#,with:" ",options:.regularExpression)
    if words.range(of:#"^(?:(?:please|can you|could you|would you) )*(?:(?:remember|save|note|mark)(?: that)? )?(?:(?:my|the|our) (?:car|bike|vehicle|scooter|motorcycle) (?:is |was )?parked (?:right )?here|i(?: have|'ve)? parked (?:my |the )?(?:car|bike|vehicle|scooter) here|where (?:my|the) (?:car|bike|vehicle) is parked|meri (?:car|gaadi) yahan park hai)(?: please| yaad rakho)?$"#,options:.regularExpression) != nil {
      return (.parking,true)
    }
    if words.range(of:#"^(?:where (?:is|was) (?:my|the) (?:car|bike|vehicle) parked|where did i (?:park|leave) (?:the|my) (?:car|bike|vehicle)|show (?:my |the )?(?:parking spot|parking photo))$"#,options:.regularExpression) != nil { return (.parking,false) }
    if ["take a photo","take a picture","take a photo of this place","capture this place","save this landmark","remember this landmark","take a photo here","photo lo","फोटो लो"].contains(words) { return (.spot,true) }
    for (kind, phrases) in [(Capture.parking, ["remember that i parked here", "remember i parked here",
      "remember where i parked", "i parked here", "save my parking", "remember my parking",
      "gaadi yahan park ki hai", "मैंने यहाँ गाड़ी पार्क की है"]),
      (.spot, ["remember this spot", "remember this place", "save this place"])] {
      if phrases.contains(where: { s == $0 || s.hasPrefix($0 + " ") || s.hasPrefix($0 + ",") }) {
        return (kind, true)
      }
    }
    switch s {
    case "remember where i parked", "save my parking", "remember my parking", "save parking",
      "parking yaad rakho", "पार्किंग याद रखो":
      return (.parking, true)
    case "where did i park", "where is my car", "where is my bike", "meri gaadi kahan hai",
      "मेरी गाड़ी कहाँ है":
      return (.parking, false)
    case "remember this spot", "save this place", "remember this place", "yeh jagah yaad rakho",
      "यह जगह याद रखो":
      return (.spot, true)
    case "show my last place", "show my saved place", "where was that spot": return (.spot, false)
    case "take a safety photo", "save a safety photo", "safety photo lo", "सेफ्टी फोटो लो":
      return (.safety, true)
    case "read this sign", "read this poster": return (.sign, true)
    default: return nil
    }
  }
}
struct PhotoRecord: Identifiable, Codable {
  var id = UUID(), date = Date()
  let kind: Capture
  let latitude: Double?, longitude: Double?, accuracy: Double?
  var caption: String? = nil
  var point: CLLocation? {
    guard let latitude, let longitude else { return nil }
    return CLLocation(latitude: latitude, longitude: longitude)
  }
}
@MainActor final class Album: NSObject, ObservableObject, CLLocationManagerDelegate {
  @Published var records: [PhotoRecord] = []
  @Published var selection: PhotoRecord?
  var timed = false
  var caption: String?
  var incidentID: UUID?
  private var opening = false
  @Published var camera: Capture?
  @Published var message = ""
  @Published var fix: CLLocation?
  @Published var waiting = false
  private var manager: CLLocationManager?
  private var callback: ((CLLocation?) -> Void)?
  private var requestID = UUID()
  let folder: URL
  init(folder: URL = URL.applicationSupportDirectory.appending(path: "Snapshots")) {
    self.folder = folder
    super.init()
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      var url = folder
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try url.setResourceValues(values)
      let files = try FileManager.default.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: nil)
      for file in files where file.pathExtension == "json" {
        if let rec = try? JSONDecoder().decode(PhotoRecord.self, from: Data(contentsOf: file)) {
          records.append(rec)
        } else {
          message = "A saved photo couldn’t be loaded."
        }
      }
      records.sort { $0.date > $1.date }
    } catch { message = error.localizedDescription }
  }
  func open(_ kind: Capture, timed: Bool = false, caption: String? = nil, incident: UUID? = nil) async {
    guard !opening, camera == nil else { return }
    opening = true
    defer { opening = false }
    guard UIImagePickerController.isSourceTypeAvailable(.camera),
      !timed || UIImagePickerController.isCameraDeviceAvailable(.rear),
      await AVCaptureDevice.requestAccess(for: .video)
    else {
      message = "Camera unavailable. Use a physical iPhone and allow camera access in Settings."
      return
    }
    guard UIApplication.shared.applicationState == .active else { return }
    self.timed = timed
    self.caption = caption
    incidentID = incident
    camera = kind
  }
  func file(_ item: PhotoRecord, _ ext: String) -> URL {
    folder.appending(path: item.id.uuidString + "." + ext)
  }
  func save(_ data: Data, kind: Capture, location: CLLocation?, caption: String? = nil) throws -> PhotoRecord {
    let rec = PhotoRecord(
      kind: kind, latitude: location?.coordinate.latitude,
      longitude: location?.coordinate.longitude, accuracy: location?.horizontalAccuracy, caption: caption)
    try data.write(to: file(rec, "jpg"), options: [.atomic, .completeFileProtection])
    do {
      try JSONEncoder().encode(rec).write(
        to: file(rec, "json"), options: [.atomic, .completeFileProtection])
    } catch {
      try? FileManager.default.removeItem(at: file(rec, "jpg"))
      throw error
    }
    records.insert(rec, at: 0)
    return rec
  }
  func remove(_ item: PhotoRecord) {
    do {
      for ext in ["jpg", "json"] {
        let url = file(item, ext)
        if FileManager.default.fileExists(atPath: url.path) {
          try FileManager.default.removeItem(at: url)
        }
      }
      records.removeAll { $0.id == item.id }
      selection = nil
    } catch { message = error.localizedDescription }
  }
  func locate(_ finish: @escaping (CLLocation?) -> Void) {
    guard !waiting else {
      finish(nil)
      return
    }
    fix = nil
    waiting = true
    callback = finish
    let id = UUID()
    requestID = id
    let m = CLLocationManager()
    manager = m
    m.delegate = self
    m.desiredAccuracy = kCLLocationAccuracyBest
    if m.authorizationStatus == .notDetermined {
      m.requestWhenInUseAuthorization()
    } else {
      check(m)
    }
    Task {
      try? await Task.sleep(for: .seconds(12))
      if requestID == id && waiting { complete(nil) }
    }
  }
  func check(_ m: CLLocationManager) {
    guard m === manager, waiting else { return }
    switch m.authorizationStatus {
    case .authorizedWhenInUse, .authorizedAlways: m.requestLocation()
    case .notDetermined: break
    default: complete(nil)
    }
  }
  func complete(_ loc: CLLocation?) {
    waiting = false
    fix = loc
    manager?.delegate = nil
    manager = nil
    let cb = callback
    callback = nil
    cb?(loc)
  }
  nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    Task { @MainActor in self.check(manager) }
  }
  nonisolated func locationManager(
    _ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]
  ) {
    Task { @MainActor in
      guard self.manager === manager else { return }
      self.complete(
        locations.last(where: {
          $0.horizontalAccuracy >= 0 && abs($0.timestamp.timeIntervalSinceNow) < 60
        }))
    }
  }
  nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    Task { @MainActor in if self.manager === manager { self.complete(nil) } }
  }
}
struct PhotoCamera: UIViewControllerRepresentable {
  var timed = false
  let result: (Data?) -> Void
  func makeCoordinator() -> Delegate { Delegate(result) }
  func makeUIViewController(context: Context) -> UIImagePickerController {
    let p = UIImagePickerController()
    p.sourceType = .camera
    p.delegate = context.coordinator
    if timed {
      p.cameraDevice = .rear
      if UIImagePickerController.isFlashAvailable(for: .rear) { p.cameraFlashMode = .off }
      p.showsCameraControls = false
      let delegate = context.coordinator
      delegate.timer = Task { @MainActor [weak p, weak delegate] in
        do {
          try await Task.sleep(for: .seconds(2))
          guard let p, p.view.window != nil, UIApplication.shared.applicationState == .active else {
            delegate?.finish(nil)
            return
          }
          p.takePicture()
          try await Task.sleep(for: .seconds(7))
          delegate?.finish(nil)
        } catch {}
      }
    }
    return p
  }
  func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}
  static func dismantleUIViewController(_ picker: UIImagePickerController, coordinator: Delegate) {
    coordinator.timer?.cancel()
    coordinator.callback = nil
    picker.delegate = nil
  }
  final class Delegate: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    var timer: Task<Void, Never>?
    var callback: ((Data?) -> Void)?
    init(_ cb: @escaping (Data?) -> Void) { callback = cb }
    func finish(_ data: Data?) {
      timer?.cancel()
      let done = callback
      callback = nil
      done?(data)
    }
    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
      picker.dismiss(animated: true)
    }
    func imagePickerController(
      _ picker: UIImagePickerController,
      didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
      guard let image = info[.originalImage] as? UIImage else {
        finish(nil)
        return
      }
      let scale = min(1, 1920 / max(image.size.width, image.size.height))
      let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      let data = UIGraphicsImageRenderer(size: size, format: format).jpegData(
        withCompressionQuality: 0.85
      ) { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
      finish(data)
    }
  }
}
struct PhotoShelf: View {
  @ObservedObject var album: Album
  @State private var safety = false
  var body: some View {
    HStack {
      Text("Photo memories").eyebrow()
      Spacer()
      Button {
        safety.toggle()
      } label: {
        Label(safety ? "Places" : "Safety", systemImage: safety ? "mappin" : "shield").font(
          .studio(13)
        ).foregroundStyle(Color.lime).frame(minHeight: 42)
      }
    }
    let list = album.records.filter { ($0.kind == .safety) == safety }
    if list.isEmpty {
      Text(
        safety
          ? "Safety photos stay here. No automatic sharing."
          : "Use the camera to save parking or a place to revisit."
      ).font(.studio(14, false)).foregroundStyle(Color.muted).card()
    }
    ForEach(list) { item in
      Button {
        album.fix = nil
        album.selection = item
      } label: {
        HStack {
          Image(systemName: item.kind.icon).foregroundStyle(Color.lime)
          VStack(alignment: .leading) {
            Text(item.kind.rawValue)
            Text(item.date.formatted()).font(.caption).foregroundStyle(Color.muted)
          }
          Spacer()
          Image(systemName: "chevron.right")
        }.card()
      }
    }
  }
}
struct PhotoDetail: View {
  @ObservedObject var album: Album
  let item: PhotoRecord
  @State var deleting = false
  @State var failed = false
  @State var image: UIImage?
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          Text(item.date.formatted()).foregroundStyle(Color.muted)
          if let caption = item.caption { Text(caption).font(.headline) }
          if let image {
            Image(uiImage: image).resizable().scaledToFit().clipShape(
              RoundedRectangle(cornerRadius: 18))
          } else {
            Text("Photo unavailable")
          }
          if let point = item.point {
            Text(
              String(
                format: "%.5f, %.5f  ± %.0f m", point.coordinate.latitude,
                point.coordinate.longitude, item.accuracy ?? 0)
            ).font(.callout.monospacedDigit()).textSelection(.enabled)
            Button {
              album.locate { failed = $0 == nil }
            } label: {
              Label(album.waiting ? "Locating…" : "Check distance", systemImage: "location").card()
            }.disabled(album.waiting)
            if let fix = album.fix {
              Text(
                "About \(Int(point.distance(from:fix))) m away in a straight line. Current accuracy ±\(Int(fix.horizontalAccuracy)) m."
              )
            }
            if failed { Text("No current location. Check location permissions or try outside.") }
          } else {
            Text("Photo only · No location saved")
          }
          Button("Delete photo", role: .destructive) { deleting = true }
        }.padding()
      }.navigationTitle(item.kind.rawValue).navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Done") { album.selection = nil } }
        .onAppear { image = UIImage(contentsOfFile: album.file(item, "jpg").path) }
        .alert("Delete this photo and its location?", isPresented: $deleting) {
          Button("Delete", role: .destructive) { album.remove(item) }
          Button("Cancel", role: .cancel) {}
        }
    }
  }
}
struct PhotoPresenter: ViewModifier {
  @ObservedObject var a: Assistant
  @ObservedObject var album: Album
  func body(content: Content) -> some View {
    content.fullScreenCover(item: $album.camera) { kind in
      if kind == .sign {
        Camera {
          album.camera = nil
          a.scan($0)
        }.ignoresSafeArea()
      } else {
        PhotoCamera(timed: album.timed) { data in
          guard album.camera == kind else { return }
          a.storePhoto(data, kind: kind)
        }.ignoresSafeArea()
          .overlay(alignment: .bottom) {
            if album.timed {
              VStack(spacing: 14) {
                Label(kind.rawValue + " · Auto capture", systemImage: "camera.fill")
                  .font(.headline)
                Text("One photo in 2 seconds · Saved on this phone").font(.caption)
                Button("Cancel") {
                  album.camera = nil
                  a.feed.emit("Camera", "Cancelled", "No photo saved", online: a.connected)
                }.buttonStyle(.borderedProminent).tint(Color.lime).foregroundStyle(Color.graphite)
              }.padding(22).frame(maxWidth: .infinity).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24)).padding()
            }
          }
          .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            if album.timed { album.camera = nil }
          }
      }
    }.sheet(item: $album.selection) { item in PhotoDetail(album: album, item: item) }
      .onChange(of: album.message) {
        if !album.message.isEmpty {
          a.error = album.message
          album.message = ""
        }
      }
      .overlay(alignment: .top) {
        if album.waiting && album.selection == nil {
          Text("Adding location…").font(.caption).padding(10).background(
            .ultraThinMaterial, in: Capsule())
        }
      }
  }
}
