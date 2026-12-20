import Foundation

/// Every live source the app reads directly. Mirrors relay/lib/sources.js.
struct FeedSource: Identifiable, Hashable {
    enum Kind: Hashable { case readsb, opensky, ogn, receiver }
    let id: String
    let name: String
    let about: String
    let kind: Kind

    /// URL for readsb-format networks (max radius 250 nm).
    func url(lat: Double, lon: Double, dist: Int) -> URL? {
        let la = String(format: "%.3f", lat), lo = String(format: "%.3f", lon)
        switch id {
        case "adsblol": return URL(string: "https://api.adsb.lol/v2/point/\(la)/\(lo)/\(dist)")
        case "adsbfi": return URL(string: "https://opendata.adsb.fi/api/v3/lat/\(la)/lon/\(lo)/dist/\(dist)")
        case "airplaneslive": return URL(string: "https://api.airplanes.live/v2/point/\(la)/\(lo)/\(dist)")
        case "adsbone": return URL(string: "https://api.adsb.one/v2/point/\(la)/\(lo)/\(dist)")
        default: return nil
        }
    }

    static let all: [FeedSource] = [
        .init(id: "adsblol", name: "adsb.lol", about: "Community ADS-B + MLAT, open data", kind: .readsb),
        .init(id: "adsbfi", name: "adsb.fi", about: "Community ADS-B + MLAT", kind: .readsb),
        .init(id: "airplaneslive", name: "airplanes.live", about: "Community ADS-B + MLAT", kind: .readsb),
        .init(id: "adsbone", name: "ADSB One", about: "Community ADS-B + MLAT", kind: .readsb),
        .init(id: "opensky", name: "OpenSky Network", about: "Research network, rate-limited", kind: .opensky),
        .init(id: "ogn", name: "Open Glider Network", about: "FLARM gliders and light aircraft", kind: .ogn),
        .init(id: "receiver", name: "Your receiver", about: "tar1090 / readsb on your Wi-Fi", kind: .receiver),
    ]

    static let maxDistanceNm = 250
}
