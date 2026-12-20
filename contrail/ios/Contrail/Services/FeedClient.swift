import Foundation
import CoreLocation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Network calls to every source. iOS has no cross-site limits, so the app talks to each network directly.
enum FeedClient {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 4
        c.httpAdditionalHeaders = ["User-Agent": "Contrail-iOS/0.1"]
        return URLSession(configuration: c)
    }()

    private static func get(_ url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"])
        }
        return data
    }

    /// Contrail's relay on Vercel. Only used for flight history, which adsb.lol doesn't serve to apps directly.
    static let relayURL = "https://contrail-relay.vercel.app"

    /// The aircraft's real track for its current flight, oldest first. Empty when none is stored.
    static func trace(hex: String) async throws -> [TrailPoint] {
        guard let url = URL(string: "\(relayURL)/api/trace?hex=\(hex)") else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"])
        }
        return Parsers.trace(data)
    }

    /// Every aircraft worldwide currently squawking `code`, from adsb.fi's open data API.
    static func squawk(_ code: String) async throws -> [Aircraft] {
        await FiPacer.shared.turn()
        guard let url = URL(string: "https://opendata.adsb.fi/api/v2/sqk/\(code)") else { throw URLError(.badURL) }
        return try Parsers.readsb(try await get(url), source: "adsbfi")
    }

    static func fetch(_ s: FeedSource, lat: Double, lon: Double, dist: Int, receiverURL: String) async -> (String, [Aircraft], SourceStatus) {
        let t0 = Date()
        do {
            let list: [Aircraft]
            switch s.kind {
            case .readsb:
                guard let url = s.url(lat: lat, lon: lon, dist: dist) else { throw URLError(.badURL) }
                list = try Parsers.readsb(try await get(url), source: s.id)
            case .opensky:
                let b = bbox(lat: lat, lon: lon, dist: Double(dist))
                let q = String(format: "lamin=%.3f&lomin=%.3f&lamax=%.3f&lomax=%.3f&extended=1", b.latMin, b.lonMin, b.latMax, b.lonMax)
                list = try Parsers.opensky(try await get(URL(string: "https://opensky-network.org/api/states/all?\(q)")!), source: s.id)
            case .ogn:
                let b = bbox(lat: lat, lon: lon, dist: Double(dist))
                let q = String(format: "a=0&b=%.4f&c=%.4f&d=%.4f&e=%.4f", b.latMax, b.latMin, b.lonMax, b.lonMin)
                list = Parsers.ogn(try await get(URL(string: "https://live.glidernet.org/lxml.php?\(q)")!), source: s.id)
            case .receiver:
                var base = receiverURL.trimmingCharacters(in: .whitespaces)
                while base.hasSuffix("/") { base.removeLast() }
                if !base.isEmpty, !base.contains("://") { base = "http://" + base }
                guard !base.isEmpty, let url = URL(string: base + "/data/aircraft.json") else {
                    throw URLError(.badURL, userInfo: [NSLocalizedDescriptionKey: "Add the receiver's address"])
                }
                list = try Parsers.readsb(try await get(url), source: s.id)
            }
            return (s.id, list, SourceStatus(ok: true, count: list.count, ms: ms(since: t0)))
        } catch {
            return (s.id, [], SourceStatus(ok: false, count: 0, ms: ms(since: t0), error: error.localizedDescription))
        }
    }

    /// Find live aircraft anywhere by hex, callsign or registration (adsb.lol).
    static func find(_ text: String) async -> [Aircraft] {
        let s = text.uppercased().filter { !$0.isWhitespace }
        guard s.count >= 2 else { return [] }
        var paths: [String] = []
        if s.range(of: "^[0-9A-F]{6}$", options: .regularExpression) != nil { paths.append("hex/\(s.lowercased())") }
        if s.range(of: "^[A-Z0-9]{2,8}$", options: .regularExpression) != nil { paths.append("callsign/\(s)") }
        if s.range(of: "^[A-Z0-9-]{2,10}$", options: .regularExpression) != nil { paths.append("reg/\(s)") }
        var lists: [[Aircraft]] = []
        for p in paths {
            if let url = URL(string: "https://api.adsb.lol/v2/\(p)"), let data = try? await get(url), let list = try? Parsers.readsb(data, source: "adsblol") {
                lists.append(list)
            }
        }
        return Parsers.merge(lists)
    }

    /// Origin and destination from the adsbdb.com route database.
    /// Status and body, without treating 404 as an error (adsbdb answers 404 for "unknown").
    private static func fetchStatus(_ url: URL) async throws -> (Data, Int) {
        let (data, response) = try await session.data(from: url)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    struct LookupError: Error { var status: Int }

    /// adsbdb's aircraft registry, by hex or registration. Nil when the aircraft is unknown; throws when unreachable.
    static func aircraftInfo(_ q: String) async throws -> AircraftInfo? {
        guard let url = URL(string: "https://api.adsbdb.com/v0/aircraft/\(q.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? q)") else { return nil }
        let (data, status) = try await fetchStatus(url)
        if status == 404 { return nil }
        guard status == 200 else { throw LookupError(status: status) }
        return Parsers.adsbdbAircraft(data)
    }

    /// adsbdb's route database, by IATA (UA123) or ICAO (UAL123) flight number. Nil when unknown.
    static func flightInfo(_ q: String) async throws -> FlightInfo? {
        guard let url = URL(string: "https://api.adsbdb.com/v0/callsign/\(q)") else { return nil }
        let (data, status) = try await fetchStatus(url)
        if status == 404 { return nil }
        guard status == 200 else { throw LookupError(status: status) }
        return Parsers.adsbdbFlight(data)
    }

    enum LiveKind: String { case hex, callsign, registration }

    /// The aircraft's live position anywhere in the world from adsb.fi, or an empty list. Waits its adsb.fi turn.
    static func live(_ kind: LiveKind, _ value: String) async throws -> [Aircraft] {
        await FiPacer.shared.turn()
        let v = kind == .hex ? value.lowercased() : value.uppercased()
        guard let url = URL(string: "https://opendata.adsb.fi/api/v2/\(kind.rawValue)/\(v)") else { return [] }
        let (data, status) = try await fetchStatus(url)
        if status == 404 { return [] }
        if status == 429 { await FiPacer.shared.backOff(10) }
        guard status == 200 else { throw LookupError(status: status) }
        let list = try Parsers.readsb(data, source: "adsbfi")
        switch kind {
        case .hex: return list.filter { $0.hex == v }
        case .callsign: return list.filter { $0.flight?.uppercased() == v }
        case .registration: return list.filter { $0.reg?.uppercased().replacingOccurrences(of: "-", with: "") == v.replacingOccurrences(of: "-", with: "") }
        }
    }

    static func route(callsign: String, near c: CLLocationCoordinate2D) async -> Route? {
        // adsbdb.com route database (adsb.lol's route service stopped answering in late 2026).
        let cs = callsign.trimmingCharacters(in: .whitespaces).uppercased()
        guard !cs.isEmpty, let url = URL(string: "https://api.adsbdb.com/v0/callsign/\(cs)"),
              let data = try? await get(url) else { return nil }
        return Parsers.adsbdbRoute(data)
    }

    /// One photo from Planespotters.net, with the photographer's credit.
    static func photo(hex: String) async -> Photo? {
        guard let url = URL(string: "https://api.planespotters.net/pub/photos/hex/\(hex)"),
              let data = try? await get(url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let p = (obj["photos"] as? [[String: Any]])?.first else { return nil }
        let thumb = (p["thumbnail_large"] as? [String: Any]) ?? (p["thumbnail"] as? [String: Any])
        guard let src = thumb?["src"] as? String, let photoURL = URL(string: src) else { return nil }
        return Photo(url: photoURL, link: (p["link"] as? String).flatMap(URL.init(string:)), photographer: p["photographer"] as? String)
    }

    static func bbox(lat: Double, lon: Double, dist: Double) -> (latMin: Double, latMax: Double, lonMin: Double, lonMax: Double) {
        let dLat = dist / 60
        let dLon = dist / (60 * max(0.05, cos(lat * .pi / 180)))
        return (max(-90, lat - dLat), min(90, lat + dLat), max(-180, lon - dLon), min(180, lon + dLon))
    }

    private static func ms(since t0: Date) -> Int { Int(Date().timeIntervalSince(t0) * 1000) }
}
