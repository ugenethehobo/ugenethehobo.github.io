import SwiftUI
import UIKit
import MapLibre

/// The MapLibre map with every aircraft drawn on the GPU, tinted by altitude, with glows and trails.
struct AircraftMapView: UIViewRepresentable {
    var store: FeedStore
    // Passed in so SwiftUI calls updateUIView when they change.
    var revision: Int
    var basemap: Basemap
    var weather: Bool
    var flyTo: CLLocationCoordinate2D?
    var locateTick: Int

    func makeCoordinator() -> Coordinator { Coordinator(store: store) }

    func makeUIView(context: Context) -> MLNMapView {
        let map = MLNMapView(frame: .zero, styleURL: basemap.styleURL)
        map.delegate = context.coordinator
        map.setCenter(store.center, zoomLevel: store.zoom, animated: false)
        map.allowsRotating = false
        map.allowsTilting = false
        map.compassView.isHidden = true
        map.backgroundColor = UIColor(hex: 0x060B17)
        map.attributionButtonMargins = CGPoint(x: 10, y: 92)
        map.logoViewMargins = CGPoint(x: 10, y: 92)

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        for r in map.gestureRecognizers ?? [] {
            if let t = r as? UITapGestureRecognizer, t.numberOfTapsRequired == 2 { tap.require(toFail: t) }
        }
        map.addGestureRecognizer(tap)

        let c = context.coordinator
        c.mapView = map
        c.currentBasemap = basemap
        c.weatherOn = weather
        c.lastLocateTick = locateTick
        c.startTimer()
        return map
    }

    func updateUIView(_ map: MLNMapView, context: Context) {
        let c = context.coordinator
        c.store = store
        if c.currentBasemap != basemap {
            c.currentBasemap = basemap
            map.styleURL = basemap.styleURL
        }
        if c.weatherOn != weather {
            c.weatherOn = weather
            c.applyWeather()
        }
        if let target = flyTo {
            map.setCenter(target, zoomLevel: max(map.zoomLevel, 8), animated: true)
            DispatchQueue.main.async { store.flyTo = nil }
        }
        if c.lastLocateTick != locateTick {
            c.lastLocateTick = locateTick
            map.showsUserLocation = true
            map.setUserTrackingMode(.follow, animated: true, completionHandler: nil)
        }
        c.redraw()
    }

    static func dismantleUIView(_ map: MLNMapView, coordinator: Coordinator) {
        coordinator.stopTimer()
    }

    @MainActor
    final class Coordinator: NSObject, MLNMapViewDelegate {
        var store: FeedStore
        weak var mapView: MLNMapView?
        var currentBasemap: Basemap = .dark
        var weatherOn = false
        var lastLocateTick = 0
        private var timer: Timer?
        private var labels: [String: TagLabel] = [:]
        private var styleReady = false

        init(store: FeedStore) { self.store = store }

        func startTimer() {
            timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.redraw() }
            }
        }

        func stopTimer() {
            timer?.invalidate()
            timer = nil
        }

        // MARK: Style

        nonisolated func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
            MainActor.assumeIsolated { self.setUpLayers(style) }
        }

        private func setUpLayers(_ style: MLNStyle) {
            for shape in PlaneShape.allCases { style.setImage(PlaneIcons.image(for: shape), forName: shape.imageName) }

            let trails = MLNShapeSource(identifier: "trails", shape: nil, options: nil)
            let ac = MLNShapeSource(identifier: "ac", shape: nil, options: nil)
            let sel = MLNShapeSource(identifier: "ac-sel", shape: nil, options: nil)
            [trails, ac, sel].forEach(style.addSource)

            let stops = Self.altitudeStops
            let ramp = NSExpression(format: "mgl_interpolate:withCurveType:parameters:stops:(alt, 'linear', nil, %@)", stops)
            let color = NSExpression(format: "TERNARY(emg == YES, %@, mgl_interpolate:withCurveType:parameters:stops:(alt, 'linear', nil, %@))",
                                     UIColor(hex: 0xFF5D5D), stops)
            let light = currentBasemap.isLight

            let trailGlow = MLNLineStyleLayer(identifier: "trail-glow", source: trails)
            trailGlow.lineColor = ramp
            trailGlow.lineWidth = NSExpression(format: "TERNARY(sel == YES, 10, 5)")
            trailGlow.lineBlur = NSExpression(forConstantValue: 6)
            trailGlow.lineOpacity = NSExpression(format: "TERNARY(sel == YES, 0.55, 0.18)")
            trailGlow.lineCap = NSExpression(forConstantValue: "round")
            style.addLayer(trailGlow)

            let trailLine = MLNLineStyleLayer(identifier: "trail-line", source: trails)
            trailLine.lineColor = ramp
            trailLine.lineWidth = NSExpression(format: "TERNARY(sel == YES, 3, 1.4)")
            trailLine.lineOpacity = NSExpression(format: "TERNARY(sel == YES, 1, 0.5)")
            trailLine.lineCap = NSExpression(forConstantValue: "round")
            trailLine.lineJoin = NSExpression(forConstantValue: "round")
            style.addLayer(trailLine)

            let glow = MLNCircleStyleLayer(identifier: "ac-glow", source: ac)
            glow.circleRadius = Self.zoomCurve([3: 5, 8: 11, 12: 16])
            glow.circleColor = color
            glow.circleBlur = NSExpression(forConstantValue: 1)
            glow.circleOpacity = NSExpression(forConstantValue: light ? 0.35 : 0.5)
            style.addLayer(glow)

            let icons = MLNSymbolStyleLayer(identifier: "ac-icon", source: ac)
            Self.configure(icons, scale: [2: 0.2, 5: 0.3, 7: 0.5, 11: 0.7], light: light)
            icons.iconColor = color
            style.addLayer(icons)

            let selGlow = MLNCircleStyleLayer(identifier: "ac-sel-glow", source: sel)
            selGlow.circleRadius = Self.zoomCurve([3: 14, 8: 24, 12: 34])
            selGlow.circleColor = NSExpression(forConstantValue: UIColor(hex: 0x4CC9F0))
            selGlow.circleBlur = NSExpression(forConstantValue: 1)
            selGlow.circleOpacity = NSExpression(forConstantValue: 0.55)
            style.addLayer(selGlow)

            let selIcon = MLNSymbolStyleLayer(identifier: "ac-sel-icon", source: sel)
            Self.configure(selIcon, scale: [3: 0.5, 7: 0.68, 11: 0.88], light: light)
            selIcon.iconColor = NSExpression(format: "TERNARY(emg == YES, %@, %@)", UIColor(hex: 0xFF5D5D), UIColor(hex: 0x7FE3FF))
            style.addLayer(selIcon)

            styleReady = true
            if weatherOn { applyWeather() }
            redraw()
        }

        private static var altitudeStops: [NSNumber: UIColor] {
            Dictionary(uniqueKeysWithValues: Theme.altitudeStops.map { (NSNumber(value: $0.0), UIColor(hex: $0.1)) })
        }

        private static func zoomCurve(_ stops: [Double: Double]) -> NSExpression {
            let s = Dictionary(uniqueKeysWithValues: stops.map { (NSNumber(value: $0.key), NSNumber(value: $0.value)) })
            return NSExpression(format: "mgl_interpolate:withCurveType:parameters:stops:($zoomLevel, 'linear', nil, %@)", s)
        }

        private static func configure(_ l: MLNSymbolStyleLayer, scale: [Double: Double], light: Bool) {
            l.iconImageName = NSExpression(forKeyPath: "icon")
            l.iconRotation = NSExpression(forKeyPath: "track")
            l.iconRotationAlignment = NSExpression(forConstantValue: "map")
            l.iconAllowsOverlap = NSExpression(forConstantValue: true)
            l.iconIgnoresPlacement = NSExpression(forConstantValue: true)
            l.iconScale = zoomCurve(scale)
            // Military aircraft get a thin amber outline: easy to spot once you know it, without shouting.
            let amber = UIColor(hex: 0xFFB020, alpha: light ? 0.95 : 0.85)
            let dark = UIColor(hex: 0x060B17, alpha: light ? 0.95 : 0.7)
            l.iconHaloColor = NSExpression(format: "TERNARY(mil == YES, %@, %@)", amber, dark)
            l.iconHaloWidth = NSExpression(format: "TERNARY(mil == YES, 1.4, %@)", NSNumber(value: light ? 1.6 : 1))
        }

        func applyWeather() {
            guard let style = mapView?.style, styleReady else { return }
            if let l = style.layer(withIdentifier: "wx") { style.removeLayer(l) }
            if let s = style.source(withIdentifier: "wx") { style.removeSource(s) }
            guard weatherOn else { return }
            Task { @MainActor [weak self] in
                guard let tiles = await WeatherRadar.latestTiles(), let self, self.weatherOn,
                      let style = self.mapView?.style, style.source(withIdentifier: "wx") == nil else { return }
                let src = MLNRasterTileSource(identifier: "wx", tileURLTemplates: [tiles], options: [.tileSize: 256, .maximumZoomLevel: 7])
                style.addSource(src)
                let layer = MLNRasterStyleLayer(identifier: "wx", source: src)
                layer.rasterOpacity = NSExpression(forConstantValue: 0.65)
                if let below = style.layer(withIdentifier: "trail-glow") { style.insertLayer(layer, below: below) } else { style.addLayer(layer) }
            }
        }

        // MARK: Drawing

        func redraw() {
            guard styleReady, let map = mapView, let style = map.style,
                  let acSrc = style.source(withIdentifier: "ac") as? MLNShapeSource,
                  let selSrc = style.source(withIdentifier: "ac-sel") as? MLNShapeSource,
                  let trailSrc = style.source(withIdentifier: "trails") as? MLNShapeSource else { return }
            let now = Date()
            var feats: [MLNPointFeature] = []
            var selFeats: [MLNPointFeature] = []
            var lines: [MLNPolylineFeature] = []
            var tagged: [(Aircraft, CLLocationCoordinate2D, Bool)] = []
            feats.reserveCapacity(store.aircraft.count)

            for a in store.aircraft.values {
                let sel = a.hex == store.selectedHex
                guard sel || store.filter.keeps(a) else { continue }
                let p = a.predicted(at: now)
                let f = MLNPointFeature()
                f.coordinate = p
                f.attributes = [
                    "hex": a.hex, "icon": PlaneShape.for(a).imageName, "mil": a.military, "track": a.track ?? 0,
                    "alt": a.ground ? 0 : (a.alt ?? 0), "emg": a.isEmergency,
                ]
                if sel { selFeats.append(f) } else { feats.append(f) }
                if sel || store.allTrails, let pts = store.trails[a.hex], !pts.isEmpty {
                    var prev = pts[0]
                    for pt in pts.dropFirst() + [TrailPoint(coordinate: p, alt: a.alt ?? prev.alt, time: now)] {
                        var coords = [prev.coordinate, pt.coordinate]
                        let line = MLNPolylineFeature(coordinates: &coords, count: 2)
                        line.attributes = ["alt": pt.alt, "sel": sel]
                        lines.append(line)
                        prev = pt
                    }
                }
                if sel || a.isEmergency { tagged.append((a, p, sel)) }
            }
            acSrc.shape = MLNShapeCollectionFeature(shapes: feats)
            selSrc.shape = MLNShapeCollectionFeature(shapes: selFeats)
            trailSrc.shape = MLNShapeCollectionFeature(shapes: lines)
            updateTags(tagged, in: map)

            if store.following, let s = store.selected {
                map.setCenter(s.predicted(at: now), animated: true)
            }
        }

        private func updateTags(_ items: [(Aircraft, CLLocationCoordinate2D, Bool)], in map: MLNMapView) {
            var seen = Set<String>()
            for (a, coord, sel) in items.prefix(40) {
                seen.insert(a.hex)
                let tag = labels[a.hex] ?? {
                    let t = TagLabel()
                    map.addSubview(t)
                    labels[a.hex] = t
                    return t
                }()
                tag.configure(text: sel ? a.title : (a.squawk ?? "SOS"), emergency: a.isEmergency && !sel)
                let pt = map.convert(coord, toPointTo: map)
                tag.frame.origin = CGPoint(x: pt.x + 14, y: pt.y - tag.bounds.height / 2)
            }
            for (hex, t) in labels where !seen.contains(hex) {
                t.removeFromSuperview()
                labels[hex] = nil
            }
        }

        // MARK: Interaction

        @objc func handleTap(_ gr: UITapGestureRecognizer) {
            guard let map = mapView else { return }
            let pt = gr.location(in: map)
            let rect = CGRect(x: pt.x - 22, y: pt.y - 22, width: 44, height: 44)
            let hits = map.visibleFeatures(in: rect, styleLayerIdentifiers: ["ac-icon", "ac-sel-icon"])
            let nearest = hits.min { a, b in
                let pa = map.convert(a.coordinate, toPointTo: map), pb = map.convert(b.coordinate, toPointTo: map)
                return hypot(pa.x - pt.x, pa.y - pt.y) < hypot(pb.x - pt.x, pb.y - pt.y)
            }
            if let hex = nearest?.attribute(forKey: "hex") as? String {
                store.select(hex)
            } else if store.selectedHex != nil {
                store.select(nil)
            }
        }

        nonisolated func mapView(_ mapView: MLNMapView, regionWillChangeWith reason: MLNCameraChangeReason, animated: Bool) {
            let byGesture = reason.contains(.gesturePan) || reason.contains(.gesturePinch)
            MainActor.assumeIsolated {
                if byGesture, self.store.following { self.store.following = false }
            }
        }

        nonisolated func mapView(_ mapView: MLNMapView, regionDidChangeAnimated animated: Bool) {
            MainActor.assumeIsolated {
                let center = mapView.centerCoordinate
                let ne = mapView.visibleCoordinateBounds.ne
                let radius = Geo.distanceNm(center, ne) * 1.1
                self.store.setViewport(center: center, zoom: mapView.zoomLevel, radiusNm: radius)
            }
        }
    }
}

/// Small glowing callsign tag next to the selected aircraft or an emergency.
final class TagLabel: UILabel {
    private let inset = UIEdgeInsets(top: 2, left: 6, bottom: 2, right: 6)

    override init(frame: CGRect) {
        super.init(frame: frame)
        font = .monospacedSystemFont(ofSize: 10, weight: .semibold)
        layer.cornerRadius = 6
        layer.borderWidth = 1
        layer.masksToBounds = false
        layer.shadowOpacity = 0.6
        layer.shadowRadius = 7
        layer.shadowOffset = .zero
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func configure(text: String, emergency: Bool) {
        let tint = emergency ? UIColor(hex: 0xFF5D5D) : UIColor(hex: 0x4CC9F0)
        if self.text != text {
            self.text = text
            sizeToFit()
            bounds.size = CGSize(width: bounds.width + inset.left + inset.right, height: bounds.height + inset.top + inset.bottom)
        }
        textColor = emergency ? UIColor(hex: 0xFFE1E1) : UIColor(hex: 0xDFF7FF)
        backgroundColor = tint.withAlphaComponent(0.25)
        layer.borderColor = tint.withAlphaComponent(0.6).cgColor
        layer.shadowColor = tint.cgColor
    }

    override func drawText(in rect: CGRect) { super.drawText(in: rect.inset(by: inset)) }
}
