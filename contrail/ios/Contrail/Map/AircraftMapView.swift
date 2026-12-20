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
        private var flagsAdded = Set<String>()   // flag images already given to the current style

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
            flagsAdded = []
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

            // Military: amber corner brackets around the aircraft, a small amber ring when zoomed out.
            let amber = UIColor(hex: 0xFFB020)
            let ring = MLNCircleStyleLayer(identifier: "mil-ring", source: ac)
            ring.predicate = NSPredicate(format: "mil == YES")
            ring.maximumZoomLevel = 6
            ring.circleRadius = Self.zoomCurve([2: 4.5, 6: 7])
            ring.circleColor = NSExpression(forConstantValue: UIColor.clear)
            ring.circleStrokeColor = NSExpression(forConstantValue: amber)
            ring.circleStrokeWidth = NSExpression(forConstantValue: 1.4)
            ring.circleStrokeOpacity = NSExpression(forConstantValue: 0.9)
            style.addLayer(ring)

            style.setImage(Self.bracketImage(), forName: "mil-brackets")
            let brackets = MLNSymbolStyleLayer(identifier: "mil-brackets", source: ac)
            brackets.predicate = NSPredicate(format: "mil == YES")
            brackets.minimumZoomLevel = 6
            brackets.iconImageName = NSExpression(forConstantValue: "mil-brackets")
            brackets.iconColor = NSExpression(forConstantValue: amber)
            brackets.iconOpacity = NSExpression(forConstantValue: 0.9)
            brackets.iconRotationAlignment = NSExpression(forConstantValue: "viewport")
            brackets.iconAllowsOverlap = NSExpression(forConstantValue: true)
            brackets.iconIgnoresPlacement = NSExpression(forConstantValue: true)
            brackets.iconScale = Self.zoomCurve(Self.iconScale, times: 1.3, byShape: true)
            style.addLayer(brackets)

            let icons = MLNSymbolStyleLayer(identifier: "ac-icon", source: ac)
            Self.configure(icons, scale: Self.iconScale, light: light)
            icons.iconColor = color
            style.addLayer(icons)

            // Country of registration: a small flag at the aircraft's upper left. Flags hide where they would overlap.
            let flags = MLNSymbolStyleLayer(identifier: "ac-flag", source: ac)
            flags.predicate = NSPredicate(format: "cc != nil")
            flags.minimumZoomLevel = 6.5
            flags.iconImageName = NSExpression(format: "mgl_join({'flag-', cc})")
            flags.iconAnchor = NSExpression(forConstantValue: "bottom-right")
            flags.iconRotationAlignment = NSExpression(forConstantValue: "viewport")
            flags.iconScale = Self.zoomCurve([6.5: 0.75, 9: 0.9, 12: 1])
            flags.iconOffset = NSExpression(forConstantValue: NSValue(cgVector: CGVector(dx: -9, dy: -8)))
            flags.iconAllowsOverlap = NSExpression(forConstantValue: false)
            flags.iconIgnoresPlacement = NSExpression(forConstantValue: false)
            flags.iconPadding = NSExpression(forConstantValue: 2)
            flags.symbolSortKey = NSExpression(format: "-z")
            style.addLayer(flags)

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

        private static let iconScale: [Double: Double] = [2: 0.2, 5: 0.3, 7: 0.5, 11: 0.7]

        /// A zoom curve whose stops are multiplied by `times` and, with byShape, by each feature's `ext` (how much
        /// of the icon box its silhouette fills), so the brackets hug small and large aircraft alike.
        private static func zoomCurve(_ stops: [Double: Double], times: Double, byShape: Bool) -> NSExpression {
            let s = Dictionary(uniqueKeysWithValues: stops.map { (k, v) -> (NSNumber, NSExpression) in
                let n = NSNumber(value: v * times)
                return (NSNumber(value: k), byShape ? NSExpression(format: "ext * %@", n) : NSExpression(forConstantValue: n))
            })
            return NSExpression(format: "mgl_interpolate:withCurveType:parameters:stops:($zoomLevel, 'linear', nil, %@)", s)
        }

        /// Four corner brackets in a 40-point box, the same box the aircraft icons use. Drawn white, tinted by the layer.
        private static func bracketImage() -> UIImage {
            let size: CGFloat = 40, arm: CGFloat = 9, w: CGFloat = 2.6, inset: CGFloat = w / 2
            let img = UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { ctx in
                let p = UIBezierPath()
                let lo = inset, hi = size - inset
                p.move(to: CGPoint(x: lo, y: lo + arm)); p.addLine(to: CGPoint(x: lo, y: lo)); p.addLine(to: CGPoint(x: lo + arm, y: lo))
                p.move(to: CGPoint(x: hi - arm, y: lo)); p.addLine(to: CGPoint(x: hi, y: lo)); p.addLine(to: CGPoint(x: hi, y: lo + arm))
                p.move(to: CGPoint(x: hi, y: hi - arm)); p.addLine(to: CGPoint(x: hi, y: hi)); p.addLine(to: CGPoint(x: hi - arm, y: hi))
                p.move(to: CGPoint(x: lo + arm, y: hi)); p.addLine(to: CGPoint(x: lo, y: hi)); p.addLine(to: CGPoint(x: lo, y: hi - arm))
                p.lineWidth = w
                p.lineCapStyle = .round
                p.lineJoinStyle = .round
                UIColor.white.setStroke()
                p.stroke()
            }
            return img.withRenderingMode(.alwaysTemplate)
        }

        /// A country flag emoji drawn into an image with a soft shadow so it reads on any basemap.
        private static func flagImage(_ code: String) -> UIImage {
            let text = Countries.flag(code) as NSString
            let font = UIFont.systemFont(ofSize: 15)
            let size = text.size(withAttributes: [.font: font])
            let pad: CGFloat = 2
            return UIGraphicsImageRenderer(size: CGSize(width: size.width + pad * 2, height: size.height + pad * 2)).image { ctx in
                ctx.cgContext.setShadow(offset: .zero, blur: 2, color: UIColor.black.withAlphaComponent(0.6).cgColor)
                text.draw(at: CGPoint(x: pad, y: pad), withAttributes: [.font: font])
            }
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
            l.iconHaloColor = NSExpression(forConstantValue: UIColor(hex: 0x060B17, alpha: light ? 0.95 : 0.7))
            l.iconHaloWidth = NSExpression(forConstantValue: light ? 1.6 : 1)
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
                let shape = PlaneShape.for(a)
                var attrs: [String: Any] = [
                    "hex": a.hex, "icon": shape.imageName, "ext": PlaneShape.extent[shape] ?? 0.8, "mil": a.military,
                    "track": a.track ?? 0, "alt": a.ground ? 0 : (a.alt ?? 0), "emg": a.isEmergency,
                    "z": a.isEmergency ? 2 : Double(a.alt ?? 0) / 100_000,
                ]
                if let c = Countries.of(a.hex) {
                    attrs["cc"] = c.code
                    if flagsAdded.insert(c.code).inserted { style.setImage(Self.flagImage(c.code), forName: "flag-\(c.code)") }
                }
                f.attributes = attrs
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
