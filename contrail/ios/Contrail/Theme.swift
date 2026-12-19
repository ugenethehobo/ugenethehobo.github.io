import SwiftUI

/// The same tokens as the web app (css/app.css).
enum Theme {
    static let ground = Color(hex: 0x060B17)
    static let text = Color(hex: 0xE6EDF7)
    static let muted = Color(hex: 0xB4C2D9)
    static let faint = Color(hex: 0x8A9BB8)
    static let cyan = Color(hex: 0x4CC9F0)
    static let cyanHi = Color(hex: 0x7FE3FF)
    static let violet = Color(hex: 0x8B5CF6)
    static let amber = Color(hex: 0xFFB020)
    static let green = Color(hex: 0x5EE6A0)
    static let red = Color(hex: 0xFF5D5D)

    /// Altitude colour scale, feet -> colour. Matches ALT_STOPS in js/format.js.
    static let altitudeStops: [(Double, UInt32)] = [
        (0, 0x8B7CF6), (5000, 0x4C8DF0), (12000, 0x2FC3D6), (20000, 0x7BD86A),
        (28000, 0xF2D14B), (36000, 0xFFB020), (45000, 0xFFE7B3),
    ]

    static func altitudeColor(_ alt: Double?) -> Color {
        guard let alt else { return muted }
        var c = altitudeStops[0].1
        for (v, col) in altitudeStops where alt >= v { c = col }
        return Color(hex: c)
    }

    static let accentGradient = LinearGradient(colors: [cyanHi, Color(hex: 0x2F8FD6)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let rampGradient = LinearGradient(colors: altitudeStops.map { Color(hex: $0.1) }, startPoint: .leading, endPoint: .trailing)
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

/// Frosted glass panel with a faint gradient, light top edge and soft shadow.
struct Glass: ViewModifier {
    var radius: CGFloat = 22
    var glow: Color? = nil

    func body(content: Content) -> some View {
        content
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hex: 0x28385C, opacity: 0.42), Color(hex: 0x0A0F1C, opacity: 0.28)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder((glow ?? .white).opacity(glow == nil ? 0.12 : 0.45), lineWidth: 1)
            )
            .shadow(color: (glow ?? .black).opacity(glow == nil ? 0.35 : 0.3), radius: glow == nil ? 14 : 16, y: glow == nil ? 8 : 0)
    }
}

extension View {
    func glass(radius: CGFloat = 22, glow: Color? = nil) -> some View { modifier(Glass(radius: radius, glow: glow)) }
}

/// A small glowing status dot.
struct GlowDot: View {
    var color: Color
    var size: CGFloat = 7
    var body: some View {
        Circle().fill(color).frame(width: size, height: size).shadow(color: color, radius: 4)
    }
}
