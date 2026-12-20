import Foundation

/// Aircraft silhouettes as SVG path data in a 24×24 box, nose up. Same shapes as js/icons.js.
enum PlaneShape: String, CaseIterable {
    case jet, heavy, light, heli, glider, ground

    var imageName: String { "ac-\(rawValue)" }

    var path: String {
        switch self {
        case .jet: return "M12 2c.8 0 1.3.9 1.3 2v5.2l7.7 4.3v2l-7.7-2.2v4.6l2.2 1.6V21L12 20l-3.5 1v-1.5l2.2-1.6v-4.6L3 15.5v-2l7.7-4.3V4c0-1.1.5-2 1.3-2z"
        case .heavy: return "M12 1.2c1 0 1.6 1.1 1.6 2.5v4.9l8.9 4.9v2.4l-8.9-2.5v4.4l2.8 1.9v1.8L12 20.6l-4.4.9v-1.8l2.8-1.9v-4.4l-8.9 2.5v-2.4l8.9-4.9V3.7c0-1.4.6-2.5 1.6-2.5z"
        case .light: return "M11.2 2.5h1.6l.4 5.3h8.3v2.4h-8.3l-.4 6.6 3 .7v1.9H8.2v-1.9l3-.7-.4-6.6H2.5V7.8h8.3z"
        case .heli: return "M12 5.2C13.8 5.2 15 6.9 15 9.1S13.8 13 12 13 9 11.3 9 9.1 10.2 5.2 12 5.2zM11.3 12.6h1.4v6.2h2.6v1.4H8.7v-1.4h2.6zM3.5 4.2l.9-.9 15.3 15.3-.9.9zM19.6 3.3l.9.9L5.2 19.5l-.9-.9z"
        case .glider: return "M11.4 4h1.2l.2 6.6 10.2.9v1.2l-10.2.6v5.5l2.5.5v1.1H8.7v-1.1l2.5-.5v-5.5L1 12.7v-1.2l10.2-.9z"
        case .ground: return "M8.5 5h7v14h-7z"
        }
    }

    static func isHeliType(_ t: String?) -> Bool {
        guard let t = t?.uppercased() else { return false }
        return t.range(of: #"^(EC|AS|H1|H2|H6|R22|R44|R66|B06|B407|B412|B429|A109|A119|A139|A169|S76|S92|UH|AH|CH|MH|EH10|NH90|BK17|EXPL|MD52|MD60)"#,
                       options: .regularExpression) != nil
    }

    static func `for`(_ a: Aircraft) -> PlaneShape {
        let c = a.category ?? ""
        let t = (a.type ?? "").uppercased()
        if c == "A7" || isHeliType(t) { return .heli }
        if c == "B1" || c == "B4" || a.kind == "flarm" { return .glider }
        if c.hasPrefix("C") { return .ground }
        if c == "A5" || t.range(of: #"^(A30|A31|A33|A34|A35|A38|B74|B76|B77|B78|IL96|MD11|DC10|C5|C17|A400|A124|K35R|KC10)"#, options: .regularExpression) != nil { return .heavy }
        if c == "A1" || t.range(of: #"^(C1|C2|PA|SR2|DA4|DA2|BE3|BE2|M20|P28|P32|C82|C77|C72|C68)"#, options: .regularExpression) != nil { return .light }
        return .jet
    }

    /// Minimal SVG path parser: M L H V C S Z, absolute and relative, with implicit repeats.
    enum Command: Equatable {
        case move(Double, Double)
        case line(Double, Double)
        case curve(Double, Double, Double, Double, Double, Double)
        case close
    }

    static func parse(_ d: String) -> [Command] {
        var tokens: [String] = []
        var cur = ""
        func flush() { if !cur.isEmpty { tokens.append(cur); cur = "" } }
        for ch in d {
            if ch.isLetter { flush(); tokens.append(String(ch)) }
            else if ch == "," || ch == " " { flush() }
            else if ch == "-" { if !cur.isEmpty && !cur.hasSuffix("e") { flush() }; cur.append(ch) }
            else if ch == "." { if cur.contains(".") { flush() }; cur.append(ch) }
            else { cur.append(ch) }
        }
        flush()

        var out: [Command] = []
        var i = 0
        var cmd: Character = "M"
        var x = 0.0, y = 0.0, sx = 0.0, sy = 0.0
        var lastCtrl: (Double, Double)?
        func num() -> Double? {
            guard i < tokens.count, let v = Double(tokens[i]) else { return nil }
            i += 1
            return v
        }
        while i < tokens.count {
            if let c = tokens[i].first, c.isLetter { cmd = c; i += 1 }
            let rel = cmd.isLowercase
            switch cmd.uppercased() {
            case "M":
                guard let a = num(), let b = num() else { return out }
                x = rel ? x + a : a; y = rel ? y + b : b; sx = x; sy = y
                out.append(.move(x, y)); lastCtrl = nil
                cmd = rel ? "l" : "L"
            case "L":
                guard let a = num(), let b = num() else { return out }
                x = rel ? x + a : a; y = rel ? y + b : b
                out.append(.line(x, y)); lastCtrl = nil
            case "H":
                guard let a = num() else { return out }
                x = rel ? x + a : a
                out.append(.line(x, y)); lastCtrl = nil
            case "V":
                guard let b = num() else { return out }
                y = rel ? y + b : b
                out.append(.line(x, y)); lastCtrl = nil
            case "C":
                guard let x1 = num(), let y1 = num(), let x2 = num(), let y2 = num(), let ex = num(), let ey = num() else { return out }
                let c1 = rel ? (x + x1, y + y1) : (x1, y1)
                let c2 = rel ? (x + x2, y + y2) : (x2, y2)
                let e = rel ? (x + ex, y + ey) : (ex, ey)
                out.append(.curve(c1.0, c1.1, c2.0, c2.1, e.0, e.1))
                lastCtrl = c2; x = e.0; y = e.1
            case "S":
                guard let x2 = num(), let y2 = num(), let ex = num(), let ey = num() else { return out }
                let c1 = lastCtrl.map { (2 * x - $0.0, 2 * y - $0.1) } ?? (x, y)
                let c2 = rel ? (x + x2, y + y2) : (x2, y2)
                let e = rel ? (x + ex, y + ey) : (ex, ey)
                out.append(.curve(c1.0, c1.1, c2.0, c2.1, e.0, e.1))
                lastCtrl = c2; x = e.0; y = e.1
            case "Z":
                out.append(.close); x = sx; y = sy; lastCtrl = nil
            default:
                i += 1
            }
        }
        return out
    }
}
