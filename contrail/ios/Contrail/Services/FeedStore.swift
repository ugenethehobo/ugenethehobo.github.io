import Foundation
import CoreLocation
import Observation

/// App state: live aircraft from every enabled source, selection, filters and map settings.
@MainActor
@Observable
final class FeedStore {
    enum Filter: String, CaseIterable, Identifiable {
        case all, airliners, privateGA, military, helicopters, gliders, emergencies
        var id: String { rawValue }
        var label: String {
            switch self {
            case .all: return "All aircraft"
            case .airliners: return "Airliners"
            case .privateGA: return "Private & GA"
            case .military: return "Military"
            case .helicopters: return "Helicopters"
            case .gliders: return "Gliders"
            case .emergencies: return "Emergencies"
            }
        }
        func keeps(_ a: Aircraft) -> Bool {
            switch self {
            case .all: return true
            case .airliners: return a.isAirliner
            case .privateGA: return !a.isAirliner && !a.military && !a.isHelicopter && !a.isGlider
            case .military: return a.military
            case .helicopters: return a.isHelicopter
            case .gliders: return a.isGlider
            case .emergencies: return a.isEmergency
            }
        }
    }

    // Live data
    private(set) var aircraft: [String: Aircraft] = [:]
    private(set) var trails: [String: [TrailPoint]] = [:]
    private(set) var status: [String: SourceStatus] = [:]
    private(set) var lastUpdate: Date?
    /// Bumped on every update so the map knows to redraw.
    private(set) var revision = 0

    // Selection and settings
    var selectedHex: String? { didSet { if selectedHex != oldValue { following = false; revision += 1 } } }
    var following = false
    var filter: Filter = Filter(rawValue: UserDefaults.standard.string(forKey: "filter") ?? "") ?? .all {
        didSet { UserDefaults.standard.set(filter.rawValue, forKey: "filter"); revision += 1 }
    }
    var basemap: Basemap = Basemap(rawValue: UserDefaults.standard.string(forKey: "basemap") ?? "") ?? .dark {
        didSet { UserDefaults.standard.set(basemap.rawValue, forKey: "basemap") }
    }
    var weather = UserDefaults.standard.bool(forKey: "weather") {
        didSet { UserDefaults.standard.set(weather, forKey: "weather") }
    }
    var allTrails = UserDefaults.standard.bool(forKey: "allTrails") {
        didSet { UserDefaults.standard.set(allTrails, forKey: "allTrails"); revision += 1 }
    }
    var enabled: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "sources") ?? FeedSource.all.filter { $0.kind != .receiver }.map(\.id)) {
        didSet { UserDefaults.standard.set(Array(enabled), forKey: "sources"); Task { await poll() } }
    }
    var receiverURL = UserDefaults.standard.string(forKey: "receiverURL") ?? "" {
        didSet { UserDefaults.standard.set(receiverURL, forKey: "receiverURL") }
    }
    var saved: [String: String] = (UserDefaults.standard.dictionary(forKey: "saved") as? [String: String]) ?? [:] {
        didSet { UserDefaults.standard.set(saved, forKey: "saved") }
    }

    // Map viewport, set by the map view
    var center = CLLocationCoordinate2D(latitude: UserDefaults.standard.object(forKey: "lat") as? Double ?? 40.7,
                                        longitude: UserDefaults.standard.object(forKey: "lon") as? Double ?? -73.9)
    var zoom = UserDefaults.standard.object(forKey: "zoom") as? Double ?? 7
    var radiusNm: Double = 120
    /// Set to move the map (search result, saved aircraft, locate).
    var flyTo: CLLocationCoordinate2D?

    // Routes and photos, cached
    private(set) var routes: [String: Route?] = [:]
    private(set) var photos: [String: Photo?] = [:]

    private var loop: Task<Void, Never>?
    private var polling = false
    /// Aircraft whose real track has been asked for this session.
    private var traced: Set<String> = []
    private var tracesPausedUntil = Date.distantPast
    private let staleSeconds: Double = 75

    var selected: Aircraft? { selectedHex.flatMap { aircraft[$0] } }
    var visibleCount: Int { aircraft.values.filter(filter.keeps).count }
    var okSourceCount: Int { status.values.filter(\.ok).count }

    func start() {
        guard loop == nil else { return }
        startTiles()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.poll()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    func setViewport(center: CLLocationCoordinate2D, zoom: Double, radiusNm: Double) {
        let moved = Geo.distanceNm(center, self.center) > self.radiusNm * 0.3 || abs(radiusNm - self.radiusNm) > self.radiusNm * 0.4
        self.center = center
        self.zoom = zoom
        self.radiusNm = radiusNm
        UserDefaults.standard.set(center.latitude, forKey: "lat")
        UserDefaults.standard.set(center.longitude, forKey: "lon")
        UserDefaults.standard.set(zoom, forKey: "zoom")
        if moved { Task { await poll() } }
    }

    // MARK: Polling

    func poll() async {
        guard !polling else { return }
        polling = true
        defer { polling = false }
        let dist = Int(min(Double(FeedSource.maxDistanceNm), max(5, radiusNm)).rounded(.up))
        let lat = center.latitude, lon = center.longitude
        let sources = FeedSource.all.filter { enabled.contains($0.id) }
        let receiver = receiverURL
        // A network that keeps failing is skipped for a while, so it never slows every refresh.
        let now = Date()
        var newStatus = status.filter { key, _ in sources.contains { $0.id == key } }
        // adsb.lol meters keyless use (500 calls a day per address) and mostly repeats adsb.fi: ask it every 30 s.
        let fiOK = enabled.contains("adsbfi") && status["adsbfi"]?.ok != false
        let lolDue = now.timeIntervalSince(lastLolPoll) > 30 || !fiOK
        let active = sources.filter { s in
            if let until = pausedUntil[s.id], until > now { return false }
            if s.id == "adsblol" && !lolDue { return false }
            if s.id == "adsbfi" && wide { return false } // the tile loop asks adsb.fi instead
            return true
        }
        if active.contains(where: { $0.id == "adsblol" }) { lastLolPoll = now }
        await withTaskGroup(of: (String, [Aircraft], SourceStatus).self) { group in
            for s in active {
                group.addTask { await FeedClient.fetch(s, lat: lat, lon: lon, dist: dist, receiverURL: receiver) }
            }
            // Draw each network's aircraft as soon as it answers instead of waiting for the slowest one.
            for await (id, list, st) in group {
                newStatus[id] = st
                if st.ok {
                    pausedUntil[id] = nil
                } else {
                    pausedUntil[id] = Date().addingTimeInterval(Self.pauseSeconds(for: st.error ?? ""))
                }
                status = newStatus
                ingest(list)
            }
        }
    }

    private var pausedUntil: [String: Date] = [:]
    private var lastLolPoll = Date.distantPast

    // MARK: Wide views

    /// True when the view is wider than one 250 nm query. adsb.fi then fills the view in with a grid of
    /// overlapping 250 nm tiles, one request every 1.25 s (it allows about one a second), nearest first.
    var wide: Bool { radiusNm > Double(FeedSource.maxDistanceNm) && enabled.contains("adsbfi") }
    private var tileAge: [String: Date] = [:]
    private var tileLoop: Task<Void, Never>?
    private var tileSweep: TimeInterval = 0

    struct Tile: Equatable { var key: String; var lat: Double; var lon: Double; var dist: Double }

    /// Tile centres covering a circle of `radiusNm` around `center`, nearest first, at most `limit`.
    nonisolated static func tiles(center: CLLocationCoordinate2D, radiusNm: Double, limit: Int = 60) -> [Tile] {
        let deg = 5.5
        let dLat = radiusNm / 60
        let s = max(-84, center.latitude - dLat), n = min(84, center.latitude + dLat)
        let dLon = min(180, radiusNm / (60 * max(0.12, cos(center.latitude * .pi / 180))))
        let w = center.longitude - dLon, e = center.longitude + dLon
        var out: [Tile] = []
        var r = Int(floor(s / deg))
        while Double(r) * deg < n {
            let lat = (Double(r) + 0.5) * deg
            let step = deg / max(0.12, cos(lat * .pi / 180))
            var k = Int(floor(w / step))
            while Double(k) * step < e {
                var lon = (Double(k) + 0.5) * step
                lon = (lon + 540).truncatingRemainder(dividingBy: 360) - 180
                let c = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                out.append(Tile(key: "\(r):\(k)", lat: lat, lon: lon, dist: Geo.distanceNm(center, c)))
                k += 1
            }
            r += 1
        }
        return Array(out.sorted { $0.dist < $1.dist }.prefix(limit))
    }

    private func startTiles() {
        guard tileLoop == nil else { return }
        tileLoop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let started = Date()
                var wait: TimeInterval = 1.25
                if self.wide, let fi = FeedSource.all.first(where: { $0.id == "adsbfi" }) {
                    let tiles = Self.tiles(center: self.center, radiusNm: self.radiusNm)
                    self.tileSweep = Double(tiles.count) * 1.25
                    // Never-fetched tiles first (nearest first), then the one refreshed longest ago.
                    if let next = tiles.min(by: { (self.tileAge[$0.key] ?? .distantPast) < (self.tileAge[$1.key] ?? .distantPast) }) {
                        let (_, list, st) = await FeedClient.fetch(fi, lat: next.lat, lon: next.lon, dist: FeedSource.maxDistanceNm, receiverURL: "")
                        if st.ok { self.tileAge[next.key] = .now } else { wait = 5 }
                        self.status["adsbfi"] = st
                        self.ingest(list)
                    }
                } else {
                    wait = 1
                }
                try? await Task.sleep(for: .seconds(max(0.1, wait - Date().timeIntervalSince(started))))
            }
        }
    }

    static func pauseSeconds(for error: String) -> TimeInterval {
        if error.contains("401") || error.contains("403") { return 600 }
        if error.contains("429") { return 60 }
        if error.localizedCaseInsensitiveContains("timed out") || error.localizedCaseInsensitiveContains("timeout") { return 180 }
        return 20
    }

    private func ingest(_ list: [Aircraft]) {
        let now = Date()
        for a in list {
            if let prev = aircraft[a.hex], a.ts < prev.ts { continue }
            aircraft[a.hex] = a
            var t = trails[a.hex] ?? []
            if let last = t.last, abs(last.coordinate.latitude - a.lat) + abs(last.coordinate.longitude - a.lon) < 0.002 {
                // not moved enough to add a point
            } else {
                t.append(TrailPoint(coordinate: a.coordinate, alt: a.alt ?? 0, time: now))
                if t.count > 3000 { t.removeFirst(t.count - 3000) }
            }
            trails[a.hex] = t
        }
        let nowMs = now.timeIntervalSince1970 * 1000
        for (hex, a) in aircraft {
            // In a wide view each tile is refreshed once a sweep, so keep its aircraft until the next pass.
            let limit = hex == selectedHex ? 300.0 : wide ? max(staleSeconds, tileSweep + 30) : staleSeconds
            if nowMs - a.ts > limit * 1000 {
                aircraft[hex] = nil
                trails[hex] = nil
            }
        }
        lastUpdate = now
        revision += 1
    }

    /// Put a search result on the map even if it is outside the polled area.
    func add(_ a: Aircraft) {
        if aircraft[a.hex] == nil {
            aircraft[a.hex] = a
            trails[a.hex] = [TrailPoint(coordinate: a.coordinate, alt: a.alt ?? 0, time: .now)]
        }
        revision += 1
    }

    func select(_ hex: String?, fly: Bool = false) {
        selectedHex = hex
        guard let hex, let a = aircraft[hex] else { return }
        if fly { flyTo = a.coordinate }
        Task { await loadDetails(for: a) }
    }

    // MARK: Search

    func localMatches(_ text: String) -> [Aircraft] {
        let s = text.trimmingCharacters(in: .whitespaces).uppercased()
        guard s.count >= 2 else { return [] }
        let plain = s.replacingOccurrences(of: "-", with: "")
        return Array(aircraft.values.filter {
            ($0.flight ?? "").uppercased().hasPrefix(s)
                || ($0.reg ?? "").uppercased().replacingOccurrences(of: "-", with: "").hasPrefix(plain)
                || $0.hex.uppercased().hasPrefix(s)
        }.prefix(8))
    }

    func searchWorldwide(_ text: String) async -> [Aircraft] {
        await FeedClient.find(text)
    }

    // MARK: Details

    func toggleSaved(_ a: Aircraft) {
        if saved[a.hex] != nil { saved[a.hex] = nil } else { saved[a.hex] = a.title }
    }

    func loadDetails(for a: Aircraft) async {
        if let flight = a.flight, routes[flight] == nil {
            routes[flight] = .some(nil)
            routes[flight] = await FeedClient.route(callsign: flight, near: a.coordinate)
        }
        if !traced.contains(a.hex), a.hex.count == 6, !a.hex.hasPrefix("~"), Date.now >= tracesPausedUntil {
            traced.insert(a.hex)
            do {
                let pts = try await FeedClient.trace(hex: a.hex)
                if !pts.isEmpty {
                    let end = pts.last!.time
                    trails[a.hex] = pts + (trails[a.hex] ?? []).filter { $0.time > end }
                    revision += 1
                }
            } catch {
                // Quota used up or the relay is unreachable: allow another try in a minute.
                if (error as? URLError)?.userInfo[NSLocalizedDescriptionKey] as? String == "HTTP 429" {
                    tracesPausedUntil = .now.addingTimeInterval(600)
                }
                let hex = a.hex
                Task { try? await Task.sleep(for: .seconds(60)); traced.remove(hex) }
            }
        }
        if photos[a.hex] == nil, a.hex.count == 6 {
            photos[a.hex] = .some(nil)
            photos[a.hex] = await FeedClient.photo(hex: a.hex)
        }
    }

    func route(for a: Aircraft) -> Route? { a.flight.flatMap { routes[$0] ?? nil } }
    func photo(for a: Aircraft) -> Photo? { photos[a.hex] ?? nil }
    func routeIsLoading(for a: Aircraft) -> Bool { a.flight.map { routes[$0] == nil } ?? false }
}

struct Route: Equatable {
    struct Airport: Equatable {
        var code: String
        var city: String?
        var coordinate: CLLocationCoordinate2D?
        static func == (a: Airport, b: Airport) -> Bool { a.code == b.code }
    }
    var origin: Airport
    var destination: Airport
}

struct Photo: Equatable {
    var url: URL
    var link: URL?
    var photographer: String?
}
