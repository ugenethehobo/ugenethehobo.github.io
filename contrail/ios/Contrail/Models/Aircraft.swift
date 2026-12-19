import Foundation
import CoreLocation

/// One aircraft, normalised from any source. Same fields as the relay's JSON (relay/lib/normalize.js).
struct Aircraft: Identifiable, Equatable, Codable {
    var id: String { hex }
    let hex: String
    var flight: String?
    var reg: String?
    var type: String?
    var desc: String?
    var owner: String?
    var lat: Double
    var lon: Double
    var alt: Double?          // feet; 0 on the ground
    var ground: Bool
    var gs: Double?           // knots
    var track: Double?        // degrees
    var vrate: Double?        // feet per minute
    var squawk: String?
    var emergency: String?
    var category: String?
    var military: Bool
    var kind: String?         // adsb_icao, mlat, tisb_icao, flarm ...
    var ts: Double            // ms since 1970 of the position
    var src: [String]

    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
    var title: String { flight ?? reg ?? displayHex }
    var displayHex: String { hex.hasPrefix("ogn-") ? "FLARM" : hex.uppercased() }

    var isEmergency: Bool { emergency != nil || ["7500", "7600", "7700"].contains(squawk ?? "") }
    var isAirliner: Bool {
        guard let f = flight, f.range(of: #"^[A-Z]{3}\d"#, options: .regularExpression) != nil else { return false }
        return !military && !["A1", "A7", "B1", "B4"].contains(category ?? "")
    }
    var isHelicopter: Bool { category == "A7" || PlaneShape.isHeliType(type) }
    var isGlider: Bool { kind == "flarm" || category == "B1" }

    /// Where it should be now, extrapolated from the last report, at most 30 s ahead.
    func predicted(at now: Date = .now) -> CLLocationCoordinate2D {
        guard !ground, let gs, let track, gs >= 30 else { return coordinate }
        let dt = max(0, min(30, now.timeIntervalSince1970 - ts / 1000))
        return Geo.project(coordinate, distanceNm: gs * dt / 3600, bearing: track)
    }
}

struct TrailPoint: Equatable {
    var coordinate: CLLocationCoordinate2D
    var alt: Double
    var time: Date
    static func == (a: TrailPoint, b: TrailPoint) -> Bool { a.time == b.time }
}

struct SourceStatus: Equatable {
    var ok: Bool
    var count: Int
    var ms: Int
    var error: String?
}

enum Geo {
    static let earthNm = 3440.065

    static func distanceNm(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let dLat = (b.latitude - a.latitude) * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(a.latitude * .pi / 180) * cos(b.latitude * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthNm * asin(min(1, sqrt(h)))
    }

    static func project(_ p: CLLocationCoordinate2D, distanceNm: Double, bearing: Double) -> CLLocationCoordinate2D {
        let d = distanceNm / earthNm
        let b = bearing * .pi / 180
        let p1 = p.latitude * .pi / 180
        let l1 = p.longitude * .pi / 180
        let p2 = asin(sin(p1) * cos(d) + cos(p1) * sin(d) * cos(b))
        let l2 = l1 + atan2(sin(b) * sin(d) * cos(p1), cos(d) - sin(p1) * sin(p2))
        var lon = l2 * 180 / .pi
        lon = (lon + 540).truncatingRemainder(dividingBy: 360) - 180
        return .init(latitude: p2 * 180 / .pi, longitude: lon)
    }
}

enum Format {
    private static let n0: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f
    }()
    static func number(_ v: Double) -> String { n0.string(from: NSNumber(value: v)) ?? "\(Int(v))" }
    static func alt(_ a: Aircraft) -> String { a.ground ? "Ground" : a.alt.map { "\(number($0)) ft" } ?? "—" }
    static func gs(_ a: Aircraft) -> String { a.gs.map { "\(number($0)) kt" } ?? "—" }
    static func vrate(_ a: Aircraft) -> String {
        guard let v = a.vrate else { return "—" }
        let r = (v / 50).rounded() * 50
        return (r > 0 ? "+" : "") + number(r)
    }
    static func track(_ a: Aircraft) -> String {
        guard let t = a.track else { return "—" }
        return String(format: "%03d°", Int(t.rounded()) % 360)
    }
    static func age(_ ms: Double) -> String {
        if ms < 1000 { return "just now" }
        if ms < 60000 { return String(format: ms < 10000 ? "%.1f s ago" : "%.0f s ago", ms / 1000) }
        return "\(Int(ms / 60000)) min ago"
    }
    static func kind(_ k: String?) -> String {
        switch k {
        case "mlat": return "MLAT"
        case "tisb_icao", "tisb_trackfile": return "TIS-B"
        case "adsr_icao": return "ADS-R"
        case "mode_s": return "Mode S"
        case "flarm": return "FLARM"
        default: return "ADS-B"
        }
    }
    static let emergencyText: [String: String] = [
        "general": "7700 · Emergency", "unlawful": "7500 · Hijack", "nordo": "7600 · Radio failure",
        "minfuel": "Minimum fuel", "lifeguard": "Medical", "downed": "Downed aircraft",
    ]

    static let airlines: [String: String] = [
        "AAL": "American", "DAL": "Delta", "UAL": "United", "SWA": "Southwest", "ASA": "Alaska", "JBU": "JetBlue",
        "NKS": "Spirit", "FFT": "Frontier", "HAL": "Hawaiian", "SKW": "SkyWest", "RPA": "Republic", "ENY": "Envoy",
        "EDV": "Endeavor", "JIA": "PSA", "AAY": "Allegiant", "FDX": "FedEx", "UPS": "UPS", "ACA": "Air Canada",
        "WJA": "WestJet", "AMX": "Aeroméxico", "BAW": "British Airways", "VIR": "Virgin Atlantic", "EZY": "easyJet",
        "RYR": "Ryanair", "DLH": "Lufthansa", "AFR": "Air France", "KLM": "KLM", "IBE": "Iberia", "SWR": "Swiss",
        "THY": "Turkish", "UAE": "Emirates", "QTR": "Qatar", "ETD": "Etihad", "SIA": "Singapore", "CPA": "Cathay Pacific",
        "JAL": "Japan Airlines", "ANA": "ANA", "KAL": "Korean Air", "QFA": "Qantas", "ANZ": "Air New Zealand",
        "EVA": "EVA Air", "AIC": "Air India", "LAN": "LATAM", "AVA": "Avianca", "CMP": "Copa", "WZZ": "Wizz Air",
        "EIN": "Aer Lingus", "ICE": "Icelandair", "SAS": "SAS", "FIN": "Finnair", "TAP": "TAP Air Portugal",
    ]
    static func airline(_ flight: String?) -> String? {
        guard let f = flight, f.count >= 4 else { return nil }
        let code = String(f.prefix(3))
        guard code.allSatisfy({ $0.isLetter }), f.dropFirst(3).first?.isNumber == true else { return nil }
        return airlines[code]
    }
}
