import UIKit

/// Renders the aircraft silhouettes as template images, so MapLibre can tint them by altitude.
enum PlaneIcons {
    static func image(for shape: PlaneShape, size: CGFloat = 32) -> UIImage {
        let s = size / 24
        let path = UIBezierPath()
        for c in PlaneShape.parse(shape.path) {
            switch c {
            case .move(let x, let y): path.move(to: CGPoint(x: x * s, y: y * s))
            case .line(let x, let y): path.addLine(to: CGPoint(x: x * s, y: y * s))
            case .curve(let x1, let y1, let x2, let y2, let x, let y):
                path.addCurve(to: CGPoint(x: x * s, y: y * s),
                              controlPoint1: CGPoint(x: x1 * s, y: y1 * s),
                              controlPoint2: CGPoint(x: x2 * s, y: y2 * s))
            case .close: path.close()
            }
        }
        let image = UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { _ in
            UIColor.white.setFill()
            path.fill()
        }
        return image.withRenderingMode(.alwaysTemplate)
    }
}
