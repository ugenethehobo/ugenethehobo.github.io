import Foundation
import CoreLocation
import Observation
#if canImport(UserNotifications)
import UserNotifications
#endif

/// Saved aircraft and flights. Each is checked about once a minute anywhere in the world (from the map's data
/// when it's in view, otherwise one adsb.fi lookup), and take-offs and landings raise a notification.
@MainActor
@Observable
final class WatchStore {
    private(set) var items: [WatchItem] = []
    var notify = UserDefaults.standard.bool(forKey: "watchNotify") {
        didSet {
            UserDefaults.standard.set(notify, forKey: "watchNotify")
            if notify { Task { await requestPermission() } }
        }
    }

    private let feed: FeedStore
    private var loop: Task<Void, Never>?
    private var running = false

    init(feed: FeedStore) {
        self.feed = feed
        if let data = UserDefaults.standard.data(forKey: "watch"), let list = try? JSONDecoder().decode([WatchItem].self, from: data) {
            items = list
        } else if let old = UserDefaults.standard.dictionary(forKey: "saved") as? [String: String] {
            // Saved aircraft from earlier versions
            items = old.map { hex, label in
                var w = WatchItem.aircraft(hex: hex, reg: nil, type: nil, desc: nil, owner: nil)
                w.label = label
                return w
            }
            persist()
        }
    }

    var flyingCount: Int { items.filter { $0.st.phase == .air }.count }

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            while !Task.isCancelled {
                await self?.checkAll()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    func isSaved(_ a: Aircraft) -> Bool { items.contains { $0.matches(a) } }
    func contains(_ w: WatchItem) -> Bool { items.contains { $0.id == w.id } }

    /// What saving this aircraft could mean: the airframe and, if it has one, its flight number.
    func candidates(for a: Aircraft) -> [WatchItem] {
        var out = [WatchItem.aircraft(hex: a.hex, reg: a.reg, type: a.type, desc: a.desc, owner: a.owner)]
        if let f = a.flight, f.range(of: "^[A-Z0-9]{2,8}$", options: .regularExpression) != nil {
            out.append(.flight(f, info: feed.route(for: a).map { FlightInfo(icao: f, route: $0) }))
        }
        return out.filter { !contains($0) }
    }

    func add(_ w: WatchItem) {
        guard !contains(w) else { return }
        items.insert(w, at: 0)
        persist()
        Task { await check(w.id); persist() }
    }

    func remove(_ id: String) {
        items.removeAll { $0.id == id }
        persist()
    }

    func toggleAlerts(_ id: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].alerts.toggle()
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) { UserDefaults.standard.set(data, forKey: "watch") }
    }

    // MARK: Checking what was typed

    struct Validation { var candidates: [WatchItem]; var error: String? }

    /// Check the text against the aircraft registry, the route database and live tracking.
    func validate(_ text: String) async -> Validation {
        let s = WatchLogic.clean(text)
        guard s.count >= 2 else { return .init(candidates: [], error: "Type a registration (N29981), flight number (UA123) or hex code (A31A73).") }
        let kinds = WatchLogic.kinds(for: s)
        guard !kinds.isEmpty else { return .init(candidates: [], error: "\"\(s)\" doesn't look like a registration, flight number or hex code.") }
        var out: [WatchItem] = []
        var failures = 0
        for kind in kinds {
            do {
                switch kind {
                case .flight:
                    if let info = try await FeedClient.flightInfo(s) { out.append(.flight(s, info: info)) }
                    else if !((try? await FeedClient.live(.callsign, s)) ?? []).isEmpty { out.append(.flight(s, info: nil)) }
                case .reg, .hex:
                    let q = kind == .hex ? s.lowercased() : s
                    if let info = try await FeedClient.aircraftInfo(q) {
                        out.append(.aircraft(hex: info.hex, reg: info.reg, type: info.type, desc: info.desc, owner: info.owner))
                    } else if let a = ((try? await FeedClient.live(kind == .hex ? .hex : .registration, q)) ?? []).first {
                        out.append(.aircraft(hex: a.hex, reg: a.reg, type: a.type, desc: a.desc, owner: a.owner))
                    }
                }
            } catch {
                failures += 1
            }
        }
        var seen = Set<String>()
        let unique = out.filter { seen.insert($0.id).inserted }
        if !unique.isEmpty { return .init(candidates: unique, error: nil) }
        if failures == kinds.count { return .init(candidates: [], error: "Couldn't reach the aircraft database. Try again in a moment.") }
        let what = kinds.map { ["flight": "flight number", "reg": "registration", "hex": "hex code"][$0.rawValue]! }.joined(separator: " or ")
        return .init(candidates: [], error: "No aircraft or flight matches \(s). It isn't a known \(what), and it isn't being tracked right now.")
    }

    // MARK: Watching

    func checkAll() async {
        guard !running, !items.isEmpty else { return }
        running = true
        defer { running = false }
        for id in items.map(\.id) {
            if await check(id) == false { break } // adsb.fi is busy: try the rest next round
        }
        persist()
    }

    /// Returns false when adsb.fi asked us to slow down.
    @discardableResult
    private func check(_ id: String) async -> Bool {
        guard let w = items.first(where: { $0.id == id }) else { return true }
        let now = Date()
        var a = feed.aircraft.values.first { w.matches($0) }
        if let x = a, now.timeIntervalSince1970 * 1000 - x.ts > 30_000 { a = nil }
        if a == nil {
            do {
                let list = try await w.kind == .aircraft ? FeedClient.live(.hex, w.hex ?? "") : FeedClient.live(.callsign, w.callsign ?? "")
                a = list.first { w.matches($0) }
                if let a { feed.add(a) } // show it on the map too
            } catch let e as FeedClient.LookupError {
                return e.status != 429
            } catch {
                return true // network trouble: leave its state alone
            }
        }
        guard let i = items.firstIndex(where: { $0.id == id }) else { return true }
        let (st, event) = WatchLogic.observe(items[i].st, a, now: now)
        items[i].st = st
        if let event, items[i].alerts { alert(items[i], event, a) }
        return true
    }

    private func near(_ p: WatchItem.GeoPoint?, _ code: String?, _ st: WatchState) -> String? {
        guard let p, let code, let lat = st.lat, let lon = st.lon else { return nil }
        let d = Geo.distanceNm(CLLocationCoordinate2D(latitude: lat, longitude: lon), CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon))
        return d < 20 ? code : nil
    }

    private func alert(_ w: WatchItem, _ e: WatchEvent, _ a: Aircraft?) {
        let title: String
        var body: [String] = []
        switch e.kind {
        case .takeoff:
            let from = near(w.origin, w.originCode, w.st)
            title = e.probable ? "\(w.label) is airborne" : "\(w.label) took off\(from.map { " from \($0)" } ?? "")"
            if w.kind == .aircraft, let f = a?.flight { body.append("As \(f)") }
            if let r = w.route { body.append(r) }
            if let alt = a?.alt { body.append("climbing through \(Int(alt).formatted()) ft") }
        case .landed:
            let at = near(w.dest, w.destCode, w.st)
            title = e.probable ? "\(w.label) has probably landed\(at.map { " at \($0)" } ?? "")" : "\(w.label) landed\(at.map { " at \($0)" } ?? "")"
            if e.probable { body.append("Tracking stopped at \(w.st.alt.map { "\(Int($0).formatted()) ft" } ?? "low altitude") while descending") }
            else { body += [w.route, "On the ground now"].compactMap { $0 } }
        }
        guard notify else { return }
        #if canImport(UserNotifications)
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body.joined(separator: " · ")
        c.sound = .default
        if let hex = w.st.hex { c.userInfo = ["hex": hex] }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "watch-\(w.id)-\(e.kind)", content: c, trigger: nil))
        #endif
    }

    private func requestPermission() async {
        #if canImport(UserNotifications)
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        #endif
    }

    static func ago(_ date: Date?) -> String {
        guard let date else { return "" }
        let m = Int(Date().timeIntervalSince(date) / 60)
        if m < 1 { return "just now" }
        if m < 60 { return "\(m) min ago" }
        let h = Int((Double(m) / 60).rounded())
        return h < 48 ? "\(h) h ago" : "\(h / 24) days ago"
    }

    static func status(_ w: WatchItem) -> String {
        let st = w.st
        let late = st.seen.map { Date().timeIntervalSince($0) > 90 ? " · \(ago($0))" : "" } ?? ""
        switch st.phase {
        case .air:
            let alt = st.alt.map { "\(Int($0).formatted()) ft" } ?? "altitude unknown"
            return "Flying · \(alt)\(w.kind == .aircraft ? st.flight.map { " · \($0)" } ?? "" : "")\(late)"
        case .ground: return "On the ground\(late)"
        case .offline: return st.seen.map { "Not tracked · last seen \(ago($0))" } ?? "Not flying right now"
        case .unknown: return "Checking…"
        }
    }
}
