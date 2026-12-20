import Foundation
import CoreLocation

/// Decoders for each source's JSON, producing `Aircraft`. Mirrors relay/lib/normalize.js.
enum Parsers {
    private static let ftPerM = 3.28084
    private static let ktPerMs = 1.943844
    private static let fpmPerMs = 196.850394

    // MARK: readsb / tar1090 v2 format

    struct ReadsbResponse: Decodable {
        let now: Double?
        let ac: [ReadsbAircraft]?
        let aircraft: [ReadsbAircraft]?
    }

    enum AltValue: Decodable {
        case ground
        case feet(Double)
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let d = try? c.decode(Double.self) { self = .feet(d) } else { self = .ground }
        }
    }

    struct ReadsbAircraft: Decodable {
        let hex: String
        let flight: String?
        let r: String?
        let t: String?
        let desc: String?
        let ownOp: String?
        let alt_baro: AltValue?
        let alt_geom: Double?
        let gs: Double?
        let track: Double?
        let true_heading: Double?
        let baro_rate: Double?
        let geom_rate: Double?
        let squawk: String?
        let emergency: String?
        let category: String?
        let dbFlags: Int?
        let lat: Double?
        let lon: Double?
        let seen_pos: Double?
        let seen: Double?
        let type: String?
    }

    static func readsb(_ data: Data, source: String) throws -> [Aircraft] {
        let r = try JSONDecoder().decode(ReadsbResponse.self, from: data)
        var now = r.now ?? Date().timeIntervalSince1970 * 1000
        if now < 1e11 { now *= 1000 } // tar1090 on a local receiver reports seconds
        return (r.ac ?? r.aircraft ?? []).compactMap { a in
            guard let lat = a.lat, let lon = a.lon else { return nil }
            var ground = false
            var alt: Double? = a.alt_geom
            switch a.alt_baro {
            case .ground: ground = true; alt = 0
            case .feet(let f): alt = f
            case nil: break
            }
            let flight = a.flight?.trimmingCharacters(in: .whitespaces)
            return Aircraft(
                hex: a.hex.lowercased(), flight: flight?.isEmpty == false ? flight : nil, reg: a.r, type: a.t,
                desc: a.desc, owner: a.ownOp, lat: lat, lon: lon, alt: alt, ground: ground, gs: a.gs,
                track: a.track ?? a.true_heading, vrate: a.baro_rate ?? a.geom_rate, squawk: a.squawk,
                emergency: (a.emergency == nil || a.emergency == "none") ? nil : a.emergency,
                category: a.category, military: ((a.dbFlags ?? 0) & 1) == 1, kind: a.type,
                ts: now - (a.seen_pos ?? a.seen ?? 0) * 1000, src: [source])
        }
    }

    // MARK: OpenSky /states/all

    static func opensky(_ data: Data, source: String) throws -> [Aircraft] {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let states = obj["states"] as? [[Any]] else { return [] }
        let cats: [Int: String] = [2: "A1", 3: "A2", 4: "A3", 5: "A4", 6: "A5", 7: "A6", 8: "A7", 9: "B1", 10: "B2", 12: "B4", 16: "C1", 17: "C2"]
        return states.compactMap { s in
            func d(_ i: Int) -> Double? { i < s.count ? (s[i] as? NSNumber)?.doubleValue : nil }
            func str(_ i: Int) -> String? { i < s.count ? s[i] as? String : nil }
            guard let hex = str(0), let lon = d(5), let lat = d(6) else { return nil }
            let ground = (s.count > 8 ? (s[8] as? Bool) : nil) ?? false
            let flight = str(1)?.trimmingCharacters(in: .whitespaces)
            let squawk = str(14)
            let posSrc = Int(d(16) ?? 0)
            return Aircraft(
                hex: hex.lowercased(), flight: flight?.isEmpty == false ? flight : nil, reg: nil, type: nil, desc: nil, owner: nil,
                lat: lat, lon: lon, alt: ground ? 0 : (d(7) ?? d(13)).map { ($0 * ftPerM).rounded() }, ground: ground,
                gs: d(9).map { ($0 * ktPerMs).rounded() }, track: d(10), vrate: d(11).map { ($0 * fpmPerMs).rounded() },
                squawk: squawk, emergency: emergency(squawk), category: cats[Int(d(17) ?? 0)], military: false,
                kind: posSrc == 2 ? "mlat" : posSrc == 3 ? "flarm" : "adsb_icao",
                ts: (d(3) ?? d(4) ?? Date().timeIntervalSince1970) * 1000, src: [source])
        }
    }

    // MARK: Open Glider Network lxml.php

    static func ogn(_ data: Data, source: String) -> [Aircraft] {
        guard let xml = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return [] }
        let now = Date().timeIntervalSince1970 * 1000
        let regex = try! NSRegularExpression(pattern: #"<m\s+a="([^"]+)""#)
        let ns = xml as NSString
        return regex.matches(in: xml, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            let f = ns.substring(with: m.range(at: 1)).components(separatedBy: ",")
            guard f.count > 9, let lat = Double(f[0]), let lon = Double(f[1]) else { return nil }
            let id = (f.count > 12 ? f[12] : f[3]).trimmingCharacters(in: .whitespaces)
            guard !id.isEmpty else { return nil }
            let kmh = Double(f[8])
            return Aircraft(
                hex: "ogn-" + id.lowercased(), flight: f[2].isEmpty ? nil : f[2], reg: f[3].isEmpty ? nil : f[3], type: nil,
                desc: "Glider / light aircraft (FLARM)", owner: nil, lat: lat, lon: lon,
                alt: Double(f[4]).map { ($0 * ftPerM).rounded() }, ground: (kmh ?? 0) < 10,
                gs: kmh.map { ($0 * 0.539957).rounded() }, track: Double(f[7]), vrate: Double(f[9]).map { ($0 * fpmPerMs).rounded() },
                squawk: nil, emergency: nil, category: "B1", military: false, kind: "flarm",
                ts: now - (Double(f[6]) ?? 0) * 1000, src: [source])
        }
    }

    static func emergency(_ squawk: String?) -> String? {
        switch squawk {
        case "7500": return "unlawful"
        case "7600": return "nordo"
        case "7700": return "general"
        default: return nil
        }
    }

    // MARK: Merge

    /// One record per hex; the newest position wins and gaps are filled from the others.
    static func merge(_ lists: [[Aircraft]]) -> [Aircraft] {
        var byHex: [String: Aircraft] = [:]
        for list in lists {
            for a in list {
                guard var prev = byHex[a.hex] else { byHex[a.hex] = a; continue }
                var newer = a.ts > prev.ts ? a : prev
                let older = a.ts > prev.ts ? prev : a
                newer.src = Array(Set(newer.src + older.src)).sorted()
                newer.flight = newer.flight ?? older.flight
                newer.reg = newer.reg ?? older.reg
                newer.type = newer.type ?? older.type
                newer.desc = newer.desc ?? older.desc
                newer.owner = newer.owner ?? older.owner
                newer.category = newer.category ?? older.category
                newer.squawk = newer.squawk ?? older.squawk
                newer.emergency = newer.emergency ?? older.emergency
                newer.gs = newer.gs ?? older.gs
                newer.track = newer.track ?? older.track
                newer.vrate = newer.vrate ?? older.vrate
                newer.alt = newer.alt ?? older.alt
                newer.military = newer.military || older.military
                prev = newer
                byHex[a.hex] = prev
            }
        }
        return Array(byHex.values)
    }

    /// adsbdb.com /v0/callsign response: { response: { flightroute: { origin: {...}, destination: {...} } } }
    /// The relay's /api/trace reply: points of [lon, lat, alt (0 on the ground, or null), ms since 1970].
    static func trace(_ data: Data) -> [TrailPoint] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let pts = obj["points"] as? [[Any]] else { return [] }
        var last: Double = 0
        return pts.compactMap { p in
            guard p.count >= 4, let lon = p[0] as? Double, let lat = p[1] as? Double, let ms = (p[3] as? NSNumber)?.doubleValue
            else { return nil }
            if let a = (p[2] as? NSNumber)?.doubleValue { last = a }
            return TrailPoint(coordinate: .init(latitude: lat, longitude: lon), alt: last, time: Date(timeIntervalSince1970: ms / 1000))
        }
    }

    /// adsbdb's aircraft registry entry. Nil for "unknown aircraft".
    static func adsbdbAircraft(_ data: Data) -> AircraftInfo? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let resp = obj["response"] as? [String: Any], let a = resp["aircraft"] as? [String: Any],
              let hex = a["mode_s"] as? String, !hex.isEmpty else { return nil }
        let desc = [a["manufacturer"] as? String, a["type"] as? String].compactMap { $0 }.joined(separator: " ")
        return AircraftInfo(hex: hex.lowercased(), reg: a["registration"] as? String, type: a["icao_type"] as? String,
                            desc: desc.isEmpty ? nil : desc, owner: a["registered_owner"] as? String)
    }

    /// adsbdb's flight entry: the ICAO callsign, airline and route. Nil for "unknown callsign".
    static func adsbdbFlight(_ data: Data) -> FlightInfo? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let resp = obj["response"] as? [String: Any], let fr = resp["flightroute"] as? [String: Any] else { return nil }
        let icao = (fr["callsign_icao"] as? String) ?? (fr["callsign"] as? String) ?? ""
        guard !icao.isEmpty else { return nil }
        return FlightInfo(icao: icao, iata: fr["callsign_iata"] as? String,
                          airline: (fr["airline"] as? [String: Any])?["name"] as? String, route: adsbdbRoute(data))
    }

    static func adsbdbRoute(_ data: Data) -> Route? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let resp = obj["response"] as? [String: Any],
              let fr = resp["flightroute"] as? [String: Any],
              let o = fr["origin"] as? [String: Any], let d = fr["destination"] as? [String: Any] else { return nil }
        func airport(_ a: [String: Any]) -> Route.Airport {
            let code = (a["iata_code"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (a["icao_code"] as? String) ?? "?"
            var coord: CLLocationCoordinate2D?
            if let lat = (a["latitude"] as? NSNumber)?.doubleValue, let lon = (a["longitude"] as? NSNumber)?.doubleValue {
                coord = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            }
            return Route.Airport(code: code, city: a["municipality"] as? String, coordinate: coord)
        }
        return Route(origin: airport(o), destination: airport(d))
    }
}
