import Foundation
import CoreLocation

/// A saved aircraft (followed by its hex code) or flight (followed by its ICAO callsign).
struct WatchItem: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case aircraft, flight }
    var id: String
    var kind: Kind
    var hex: String?
    var callsign: String?
    var iata: String?
    var reg: String?
    var type: String?
    var desc: String?
    var owner: String?
    var airline: String?
    var route: String?
    var originCode: String?
    var destCode: String?
    var origin: GeoPoint?
    var dest: GeoPoint?
    var label: String
    var alerts = true
    var added = Date()
    var st = WatchState()

    struct GeoPoint: Codable, Equatable { var lat: Double; var lon: Double }

    static func aircraft(hex: String, reg: String?, type: String?, desc: String?, owner: String?) -> WatchItem {
        let h = hex.lowercased()
        return WatchItem(id: "hex:\(h)", kind: .aircraft, hex: h, reg: reg, type: type, desc: desc, owner: owner,
                         label: reg ?? h.uppercased())
    }

    static func flight(_ callsign: String, info: FlightInfo?) -> WatchItem {
        let icao = info?.icao ?? callsign.uppercased()
        var w = WatchItem(id: "flight:\(icao)", kind: .flight, callsign: icao, iata: info?.iata, airline: info?.airline, label: icao)
        if let r = info?.route {
            w.route = "\(r.origin.code) → \(r.destination.code)"
            w.originCode = r.origin.code
            w.destCode = r.destination.code
            w.origin = r.origin.coordinate.map { GeoPoint(lat: $0.latitude, lon: $0.longitude) }
            w.dest = r.destination.coordinate.map { GeoPoint(lat: $0.latitude, lon: $0.longitude) }
        }
        return w
    }

    var subtitle: String {
        switch kind {
        case .flight: return ["Flight", iata != callsign ? iata : nil, airline, route].compactMap { $0 }.joined(separator: " · ")
        case .aircraft: return [desc ?? type, owner, reg != nil ? hex?.uppercased() : nil].compactMap { $0 }.joined(separator: " · ")
        }
    }

    func matches(_ a: Aircraft) -> Bool {
        switch kind {
        case .aircraft: return a.hex == hex
        case .flight: return a.flight?.uppercased() == callsign
        }
    }
}

struct WatchState: Codable, Equatable {
    enum Phase: String, Codable { case unknown, ground, air, offline }
    var phase: Phase = .unknown
    var alt: Double?
    var vrate: Double?
    var lat: Double?
    var lon: Double?
    var seen: Date?
    var hex: String?
    var flight: String?
}

struct WatchEvent: Equatable {
    enum Kind { case takeoff, landed }
    var kind: Kind
    var probable: Bool
}

struct FlightInfo: Equatable {
    var icao: String
    var iata: String?
    var airline: String?
    var route: Route?
}

struct AircraftInfo: Equatable {
    var hex: String, reg: String?, type: String?, desc: String?, owner: String?
}

/// Take-off and landing detection and input checks. Mirrors js/watch.js.
enum WatchLogic {
    /// Signal lost for this long counts as no longer tracked.
    static let lostAfter: TimeInterval = 5 * 60

    enum InputKind: String { case flight, reg, hex }

    static func clean(_ text: String) -> String { text.uppercased().filter { !$0.isWhitespace } }

    /// What the text could be. One input can fit several (ABC123 is a valid hex and a valid flight).
    static func kinds(for text: String) -> [InputKind] {
        let s = clean(text)
        func m(_ p: String) -> Bool { s.range(of: p, options: .regularExpression) != nil }
        var out: [InputKind] = []
        if m(#"^([A-Z]{3}\d{1,4}[A-Z]{0,2}|[A-Z0-9]{2}\d{1,4}[A-Z]?)$"#) { out.append(.flight) }
        if (m(#"^[A-Z0-9]{1,3}-?[A-Z0-9]{1,6}$"#) && m(#"\d"#)) || m(#"^[A-Z]{1,2}-[A-Z0-9]{2,5}$"#) || m(#"^[A-Z]{1,2}-?[A-Z]{3,4}$"#) {
            out.append(.reg)
        }
        if m(#"^[0-9A-F]{6}$"#) { out.append(.hex) }
        return out
    }

    /// Update a saved item's state with the latest observation (nil when it isn't being tracked).
    /// The first observation only sets a baseline, so saving something mid-flight doesn't alert.
    static func observe(_ prev: WatchState, _ a: Aircraft?, now: Date = .now) -> (WatchState, WatchEvent?) {
        if let a {
            let air = !a.ground && !((a.alt ?? 1) <= 0)
            let next = WatchState(phase: air ? .air : .ground, alt: a.ground ? 0 : a.alt, vrate: a.vrate,
                                  lat: a.lat, lon: a.lon, seen: now, hex: a.hex, flight: a.flight)
            var event: WatchEvent?
            if prev.phase == .ground && air { event = .init(kind: .takeoff, probable: false) }
            else if prev.phase == .air && !air { event = .init(kind: .landed, probable: false) }
            // Often there's no coverage on the ground: first seen low and climbing means it just took off.
            else if prev.phase == .offline && air && (a.alt ?? 99999) < 5000 && (a.vrate ?? 0) > 300 { event = .init(kind: .takeoff, probable: true) }
            return (next, event)
        }
        switch prev.phase {
        case .unknown: return (WatchState(phase: .offline), nil)
        case .offline: return (prev, nil)
        default:
            if now.timeIntervalSince(prev.seen ?? .distantPast) < lostAfter { return (prev, nil) } // brief gap: wait
            var next = prev
            next.phase = .offline
            // Lost low and descending: most likely landed somewhere without ground coverage.
            let alt = prev.alt ?? 99999
            let landed = prev.phase == .air && (alt < 3000 || (alt < 6000 && (prev.vrate ?? 0) < -300))
            return (next, landed ? .init(kind: .landed, probable: true) : nil)
        }
    }
}
