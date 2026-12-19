import Foundation
import CoreLocation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Network calls to every source. iOS has no cross-site limits, so the app talks to each network directly.
enum FeedClient {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 6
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

    /// Origin and destination from the adsb.lol route database.
    static func route(callsign: String, near c: CLLocationCoordinate2D) async -> Route? {
        guard let url = URL(string: "https://api.adsb.lol/api/0/routeset") else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["planes": [["callsign": callsign, "lat": c.latitude, "lng": c.longitude]]])
        guard let (data, _) = try? await session.data(for: req),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let hit = arr.first, let airports = hit["_airports"] as? [[String: Any]], airports.count >= 2 else { return nil }
        func airport(_ a: [String: Any]) -> Route.Airport {
            let code = (a["iata"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (a["icao"] as? String) ?? "?"
            var coord: CLLocationCoordinate2D?
            if let lat = (a["lat"] as? NSNumber)?.doubleValue, let lon = (a["lon"] as? NSNumber)?.doubleValue { coord = .init(latitude: lat, longitude: lon) }
            return .init(code: code, city: a["location"] as? String, coordinate: coord)
        }
        return Route(origin: airport(airports[0]), destination: airport(airports[airports.count - 1]))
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
