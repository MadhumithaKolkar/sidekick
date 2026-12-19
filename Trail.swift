import CoreLocation
import SwiftUI

struct Area: Codable, Identifiable {
  struct Point: Codable {
    var lat: Double
    var lon: Double
  }
  struct Element: Codable {
    let lat: Double?, lon: Double?, tags: [String: String]?, geometry: [Point]?
  }
  struct Payload: Decodable {
    let elements: [Element]
    let remark: String?
  }
  let lat: Double, lon: Double
  var id: String {
    String(format: "%.3f, %.3f", locale: Locale(identifier: "en_US_POSIX"), lat, lon)
  }
  var date = Date()
  var elements = [Element]()
  var paths: Int { elements.filter { $0.geometry != nil }.count }
  var amenities: [Element] {
    elements.filter { $0.tags?["amenity"] != nil && $0.lat != nil && $0.lon != nil }
  }
  init(_ lat: Double, _ lon: Double) {
    self.lat = (lat * 200).rounded() / 200
    self.lon = (lon * 200).rounded() / 200
  }
  func contains(_ p: CLLocation) -> Bool {
    abs(p.coordinate.latitude - lat) <= 0.006 && abs(p.coordinate.longitude - lon) <= 0.006
  }
  func request() throws -> URLRequest {
    guard abs(lat) < 89.99, abs(lon) < 179.99 else { throw URLError(.badURL) }
    let box = [lat - 0.006, lon - 0.006, lat + 0.006, lon + 0.006].map {
      String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), $0)
    }.joined(separator: ",")
    let query =
      "[out:json][timeout:14];(way[\"highway\"](\(box));node[\"amenity\"~\"^(hospital|clinic|police|drinking_water|shelter)$\"](\(box)););out geom 2000;"
    var url = URLComponents(string: "https://overpass.openstreetmap.fr/api/interpreter")!
    url.queryItems = [URLQueryItem(name: "data", value: query)]
    guard let address = url.url else { throw URLError(.badURL) }
    var r = URLRequest(
      url: address, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
    r.setValue("Sidekick-Hackathon/1.0", forHTTPHeaderField: "User-Agent")
    return r
  }
  func fetch() async throws -> Area {
    let cfg = URLSessionConfiguration.ephemeral
    cfg.httpCookieStorage = nil
    cfg.urlCredentialStorage = nil
    cfg.urlCache = nil
    let session = URLSession(configuration: cfg)
    defer { session.invalidateAndCancel() }
    let (data, r) = try await session.data(for: request(), delegate: WeatherService.NoRedirect())
    guard (r as? HTTPURLResponse)?.statusCode == 200, data.count < 12_000_000 else {
      throw URLError(.badServerResponse)
    }
    let payload = try JSONDecoder().decode(Payload.self, from: data)
    guard payload.remark == nil, payload.elements.count < 2000,
      payload.elements.contains(where: { ($0.geometry?.count ?? 0) > 1 })
    else { throw URLError(.cannotParseResponse) }
    var result = self
    result.date = Date()
    result.elements = payload.elements
    return result
  }
}
@MainActor extension Assistant {
  var safetyURL: URL {
    file.deletingLastPathComponent().appending(path: "safety-" + file.lastPathComponent)
  }
  var mapFolder: URL {
    file.deletingLastPathComponent().appending(path: "areas-" + file.lastPathComponent)
  }
  func loadSafety() {
    do {
      if FileManager.default.fileExists(atPath: safetyURL.path) {
        book = try JSONDecoder().decode(SafetyBook.self, from: Data(contentsOf: safetyURL))
      }
      try FileManager.default.createDirectory(at: mapFolder, withIntermediateDirectories: true)
      var d = mapFolder
      var v = URLResourceValues()
      v.isExcludedFromBackup = true
      try d.setResourceValues(v)
      for f in try FileManager.default.contentsOfDirectory(
        at: mapFolder, includingPropertiesForKeys: nil) where f.pathExtension == "json"
      {
        if let area = try? JSONDecoder().decode(Area.self, from: Data(contentsOf: f)) {
          areas.append(area)
        }
      }
      areas.sort { $0.date > $1.date }
    } catch {
      safetyWritable = false
      self.error =
        "Couldn’t open the saved safety data. New answers may only last until the app closes."
    }
  }
  func saveSafety() {
    do {
      guard safetyWritable else { throw CocoaError(.fileWriteNoPermission) }
      try JSONEncoder().encode(book).write(
        to: safetyURL, options: [.atomic, .completeFileProtection])
      var f = safetyURL
      var v = URLResourceValues()
      v.isExcludedFromBackup = true
      try f.setResourceValues(v)
      safetySaved = true
    } catch {
      safetySaved = false
      self.error = "This report is in memory only. Local save failed."
    }
  }
  func saveArea(_ area: Area) throws {
    try JSONEncoder().encode(area).write(
      to: mapFolder.appending(path: area.id + ".json"), options: [.atomic, .completeFileProtection])
    areas.removeAll { $0.id == area.id }
    areas.insert(area, at: 0)
  }
  func deleteArea(_ area: Area) {
    do {
      try FileManager.default.removeItem(at: mapFolder.appending(path: area.id + ".json"))
      areas.removeAll { $0.id == area.id }
    } catch { self.error = "Couldn’t delete this area." }
  }
  func download(_ region: Area, automatic: Bool = false) {
    guard !fetching else { return }
    if automatic && !book.autoMaps { return }
    if let existing = areas.first(where: { $0.id == region.id }), automatic {
      areaID = existing.id
      signalRoute("On device", "Saved map covers this area")
      mapStatus = "On device · Saved area available"
      feed.emit(
        "Route", "Map cache hit", "Existing map covers this grid · no request", online: connected)
      retryArea = nil
      return
    }
    guard connected else {
      feed.emit("Route", "Map deferred", "No signal · Keep waypoints on device", online: false)
      retryArea = automatic ? region : nil
      mapStatus =
        automatic
        ? "Offline · Will retry on reconnect" : "Offline · Use saved areas or try again later"
      return
    }
    retryArea = nil
    signalRoute("Cloud · Map", automatic ? "No saved paths here · rounded area only" : "Requested map · rounded area only")
    fetching = true
    mapStatus =
      automatic
      ? "Cloud · No saved map covers this grid. Fetching paths." : "Cloud · Requested map download"
    feed.emit(
      "Route", "Offline map",
      automatic ? "No cached area · User opted in" : "Explicit map download", online: connected)
    mapJob = Task {
      defer { fetching = false }
      try? await Task.sleep(for: .milliseconds(350))
      guard !Task.isCancelled && connected else {
        if automatic && book.autoMaps { retryArea = region }
        mapStatus = "Download paused"
        return
      }
      let start = Date()
      var route = "OpenStreetMap · Area"
      do {
        let area = try await region.fetch()
        try Task.checkCancellation()
        try saveArea(area)
        areaID = area.id
        signalRoute("On device", "Map saved for offline use")
        mapStatus = "Map saved · \(area.paths) roads and paths"
      } catch {
        route += " · failed"
        if !Task.isCancelled {
          mapStatus = "Map unavailable · Saved points still work"
          if automatic && book.autoMaps { retryArea = region }
        }
      }
      let log = Log(route: route, ms: Int(Date().timeIntervalSince(start) * 1000))
      feed.emit(
        "Map", "Offline area", "Rounded area only", online: connected, remote: true, ms: log.ms,
        status: route.contains("failed") ? "failed" : "observed")
      db.logs.append(log)
      traces[log.id] = TurnTrace(
        reason: "Offline map", classifyMs: 0,
        policy: "Rounded area bounds only · No conversation, report or photo")
      persist()
    }
  }
  func mark(_ incident: UUID?, downloadMap: Bool) {
    guard !album.waiting else { return }
    mapStatus = "Checking location on this phone…"
    album.locate { [weak self] point in
      guard let self else { return }
      guard let point else {
        mapStatus = "No location fix. You can describe a landmark instead."
        return
      }
      let checkpoint = Checkpoint(point)
      if let incident {
        guard var item = book.current, item.id == incident, !item.paused else { return }
        item.points.append(checkpoint)
        book.update(item)
      } else {
        book.trail.append(checkpoint)
      }
      saveSafety()
      mapStatus = "Point saved · ±\(Int(point.horizontalAccuracy)) m"
      if downloadMap && book.autoMaps {
        let area = Area(checkpoint.latitude, checkpoint.longitude)
        if area.contains(point) { download(area, automatic: true) }
      }
    }
  }
}
struct Sketch: View {
  let area: Area
  let fix: CLLocation?
  let pins: [Checkpoint]
  @State private var zoom = 1.0
  @State private var offset = CGSize.zero
  @GestureState private var drag = CGSize.zero
  var body: some View {
    Canvas { ctx, size in
      let lonScale = cos(area.lat * .pi / 180)
      let unit = min(size.width, size.height) * zoom / 0.012
      func xy(_ lat: Double, _ lon: Double) -> CGPoint {
        CGPoint(
          x: size.width / 2 + (lon - area.lon) * unit * lonScale + offset.width + drag.width,
          y: size.height / 2 - (lat - area.lat) * unit + offset.height + drag.height)
      }
      let origin = xy(area.lat + 0.006, area.lon - 0.006)
      let frame = CGRect(
        origin: origin, size: CGSize(width: unit * 0.012 * lonScale, height: unit * 0.012))
      ctx.fill(Path(frame), with: .color(Color(rgb: 0x20262C)))
      ctx.clip(to: Path(frame))
      for e in area.elements {
        guard let g = e.geometry else { continue }
        var p = Path()
        p.addLines(g.map { xy($0.lat, $0.lon) })
        let road = e.tags?["highway"] ?? ""
        let walk = ["footway", "path", "steps", "track", "pedestrian"].contains(road)
        ctx.stroke(
          p, with: .color(walk ? Color(rgb: 0x94BF93) : Color(rgb: 0x7D8998)),
          lineWidth: walk ? 1 : 2)
      }
      for e in area.amenities.prefix(25) {
        guard let lat = e.lat, let lon = e.lon, let type = e.tags?["amenity"] else { continue }
        let p = xy(lat, lon)
        ctx.draw(
          Text(type.replacingOccurrences(of: "_", with: " ")).font(.caption2.bold())
            .foregroundColor(.gold), at: p)
      }
      for (i, pin) in pins.enumerated() {
        let p = xy(pin.latitude, pin.longitude)
        ctx.fill(
          Path(ellipseIn: CGRect(x: p.x - 10, y: p.y - 10, width: 20, height: 20)),
          with: .color(.lime))
        ctx.draw(Text("\(i+1)").font(.caption2.bold()).foregroundColor(.black), at: p)
      }
      if let fix, area.contains(fix) {
        let p = xy(fix.coordinate.latitude, fix.coordinate.longitude)
        ctx.fill(
          Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)),
          with: .color(.cyan))
      }
    }.frame(height: 320).background(Color.graphite).clipShape(RoundedRectangle(cornerRadius: 20))
      .gesture(
        DragGesture().updating($drag) { value, state, _ in state = value.translation }.onEnded {
          offset.width += $0.translation.width
          offset.height += $0.translation.height
        }
      )
      .overlay(alignment: .topLeading) {
        Text("↑ N").font(.caption.bold()).padding(8).background(.black.opacity(0.7), in: Capsule())
          .padding(8)
      }
      .overlay(alignment: .bottomTrailing) {
        HStack {
          Button("−") { zoom = max(1, zoom / 2) }
          Button("Reset") {
            zoom = 1
            offset = .zero
          }
          Button("+") { zoom = min(8, zoom * 2) }
        }.buttonStyle(.borderedProminent).tint(.raised).padding(6)
      }
  }
}
struct TrailView: View {
  @ObservedObject var a: Assistant
  @ObservedObject var album: Album
  @Environment(\.dismiss) var dismiss
  @State var lat = ""
  @State var lon = ""
  @State var selected: Area?
  @State var erase = false
  var incident: Bool
  var pins: [Checkpoint] { incident ? a.book.current?.points ?? [] : a.book.trail }
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          if !a.mapStatus.isEmpty {
            Text(a.mapStatus).font(.subheadline).foregroundStyle(Color.lime)
          }
          if a.fetching { ProgressView() }
          if !a.areas.isEmpty {
            Picker(
              "Area", selection: Binding(get: { a.areaID ?? a.areas[0].id }, set: { a.areaID = $0 })
            ) { ForEach(a.areas) { area in Text(area.id).tag(area.id) } }
            if let area = a.areas.first(where: { $0.id == a.areaID }) ?? a.areas.first {
              Sketch(area: area, fix: album.fix, pins: pins).id(area.id)
              Text(
                "Saved \(area.date.formatted()) · Approx. 1.3 km north to south. Paths may be incomplete. No turn-by-turn guidance."
              ).font(.caption)
              if let fix = album.fix {
                Text(
                  area.contains(fix)
                    ? "Blue dot · Last fix \(fix.timestamp.formatted()) ±\(Int(fix.horizontalAccuracy)) m"
                    : "Last fix outside this map"
                ).font(.caption).foregroundStyle(Color.cyan)
              }
              Link(
                "© OpenStreetMap contributors · ODbL",
                destination: URL(string: "https://www.openstreetmap.org/copyright")!
              ).font(.caption)
              Button("Delete saved map", role: .destructive) { selected = area }
            }
          }
          Button {
            a.mark(incident ? a.book.current?.id : nil, downloadMap: false)
          } label: {
            Label("Save a point offline", systemImage: "mappin.and.ellipse").card()
          }.disabled(album.waiting)
          Button("Refresh my position") {
            album.locate { point in if point == nil { a.mapStatus = "No fresh location available." }
            }
          }.disabled(album.waiting)
          if !pins.isEmpty {
            Text("Return points · newest first").eyebrow()
            ForEach(Array(pins.enumerated().reversed()), id: \.element.id) { i, p in
              VStack(alignment: .leading) {
                Text("#\(i+1) · \(p.date.formatted())")
                Text(p.coordinates).font(.caption.monospacedDigit())
                if let fix = album.fix {
                  Text("\(p.distance(fix)) m from last fix in a straight line").font(.caption)
                }
              }.card()
            }
            if !incident { Button("Clear trip points", role: .destructive) { erase = true } }
          }
          Text("Prepare an area").font(.studio(21))
          Text(
            "Download roads, paths and selected landmarks. OpenStreetMap France receives rounded area bounds and your IP. Network required once."
          ).font(.footnote)
          Button("Use a location fix") {
            album.locate { p in
              if let p {
                lat = String(p.coordinate.latitude)
                lon = String(p.coordinate.longitude)
              } else {
                a.mapStatus = "No location fix."
              }
            }
          }.disabled(album.waiting)
          HStack {
            TextField("Latitude", text: $lat)
            TextField("Longitude", text: $lon)
          }.textFieldStyle(.roundedBorder)
          if let latitude = Double(lat), let longitude = Double(lon), abs(latitude) < 89.99,
            abs(longitude) < 179.99
          {
            let area = Area(latitude, longitude)
            Button("Download around " + area.id) { a.download(area) }.buttonStyle(.bordered)
              .disabled(a.fetching)
          }
          Toggle("Auto-save nearby map in safety mode", isOn: $a.book.autoMaps).onChange(
            of: a.book.autoMaps
          ) {
            a.saveSafety()
            if !a.book.autoMaps {
              a.mapJob?.cancel()
              a.retryArea = nil
            } else if incident {
              a.mark(a.book.current?.id, downloadMap: true)
            }
          }
          Text(
            "With this enabled, starting a safety conversation requests your location and sends the rounded map area when online. Incident answers stay local."
          ).font(.caption).foregroundStyle(Color.muted)
        }.padding(20)
      }.overlay(alignment: .top) { RouteBadge(a:a) }.navigationTitle("Offline maps").navigationBarTitleDisplayMode(.inline).toolbar {
        Button("Done") { dismiss() }
      }
      .alert(
        "Delete this saved area?",
        isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })
      ) {
        Button("Delete", role: .destructive) { if let selected { a.deleteArea(selected) } }
        Button("Cancel", role: .cancel) {}
      }
      .alert("Clear all trip points?", isPresented: $erase) {
        Button("Clear", role: .destructive) {
          a.book.trail = []
          a.saveSafety()
        }
        Button("Cancel", role: .cancel) {}
      }
    }
  }
}
