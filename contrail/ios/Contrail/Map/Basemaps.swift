import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Base maps. Same tiles as the web app (js/basemaps.js).
enum Basemap: String, CaseIterable, Identifiable {
    case dark, streets, light, satellite, vfr, ifrLow, ifrHigh
    var id: String { rawValue }

    var name: String {
        switch self {
        case .dark: return "Dark"
        case .streets: return "Streets"
        case .light: return "Light"
        case .satellite: return "Satellite"
        case .vfr: return "VFR Sectional"
        case .ifrLow: return "IFR Low"
        case .ifrHigh: return "IFR High"
        }
    }

    var isAviation: Bool { [.vfr, .ifrLow, .ifrHigh].contains(self) }
    /// Light maps get a dark outline on aircraft so they stay readable.
    var isLight: Bool { [.streets, .light, .vfr, .ifrLow, .ifrHigh].contains(self) }

    /// Swatch colours for the picker.
    var swatch: (UInt32, UInt32) {
        switch self {
        case .dark: return (0x1B2A4D, 0x070C18)
        case .streets: return (0xF3EFE6, 0xB9D3E8)
        case .light: return (0xFFFFFF, 0xD9DEE6)
        case .satellite: return (0x3D5A3A, 0x1B2B3E)
        case .vfr: return (0xE9DFB8, 0x9CC3A4)
        case .ifrLow: return (0xF4F4F0, 0x7FA7C9)
        case .ifrHigh: return (0xF4F4F0, 0xC98FB4)
        }
    }

    private struct RasterLayer {
        var tiles: String
        var maxzoom: Int
        var minzoom: Int = 0
        var attribution: String? = nil
    }

    private static let cartoDark = RasterLayer(tiles: "https://basemaps.cartocdn.com/dark_all/{z}/{x}/{y}.png", maxzoom: 19,
                                               attribution: "© OpenStreetMap contributors © CARTO")
    private static func faa(_ layer: String, maxzoom: Int, minzoom: Int = 0, credit: Bool = true) -> RasterLayer {
        RasterLayer(tiles: "https://tiles.arcgis.com/tiles/ssFJjBXIUyZDrSYZ/arcgis/rest/services/\(layer)/MapServer/tile/{z}/{y}/{x}",
                    maxzoom: maxzoom, minzoom: minzoom, attribution: credit ? "Charts: FAA. Not for navigation." : nil)
    }

    private var raster: [RasterLayer] {
        switch self {
        case .satellite:
            return [
                .init(tiles: "https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}", maxzoom: 19,
                      attribution: "Imagery © Esri, Maxar, Earthstar Geographics"),
                .init(tiles: "https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}", maxzoom: 19),
            ]
        case .vfr: return [Self.cartoDark, Self.faa("VFR_Sectional", maxzoom: 12), Self.faa("VFR_Terminal", maxzoom: 13, minzoom: 10, credit: false)]
        case .ifrLow: return [Self.cartoDark, Self.faa("IFR_AreaLow", maxzoom: 12)]
        case .ifrHigh: return [Self.cartoDark, Self.faa("IFR_High", maxzoom: 10)]
        default: return []
        }
    }

    /// A remote style for vector maps, or a small style file written for raster stacks.
    var styleURL: URL {
        switch self {
        case .dark: return URL(string: "https://basemaps.cartocdn.com/gl/dark-matter-gl-style/style.json")!
        case .streets: return URL(string: "https://tiles.openfreemap.org/styles/liberty")!
        case .light: return URL(string: "https://basemaps.cartocdn.com/gl/positron-gl-style/style.json")!
        default: break
        }
        var sources: [String: Any] = [:]
        var layers: [[String: Any]] = [["id": "bg", "type": "background", "paint": ["background-color": "#060b17"]]]
        for (i, r) in raster.enumerated() {
            var src: [String: Any] = ["type": "raster", "tiles": [r.tiles], "tileSize": 256, "maxzoom": r.maxzoom, "minzoom": r.minzoom]
            if let a = r.attribution { src["attribution"] = a }
            sources["base\(i)"] = src
            var layer: [String: Any] = ["id": "base\(i)", "type": "raster", "source": "base\(i)"]
            if r.minzoom > 0 { layer["minzoom"] = r.minzoom }
            layers.append(layer)
        }
        let style: [String: Any] = ["version": 8, "name": name, "sources": sources, "layers": layers]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("contrail-\(rawValue).json")
        if let data = try? JSONSerialization.data(withJSONObject: style) { try? data.write(to: url) }
        return url
    }
}

/// RainViewer radar (free, no key): the newest frame as a tile URL template.
enum WeatherRadar {
    static func latestTiles() async -> String? {
        guard let url = URL(string: "https://api.rainviewer.com/public/weather-maps.json"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let host = obj["host"] as? String,
              let radar = obj["radar"] as? [String: Any],
              let past = radar["past"] as? [[String: Any]],
              let path = past.last?["path"] as? String else { return nil }
        return "\(host)\(path)/256/{z}/{x}/{y}/2/1_1.png"
    }
}
