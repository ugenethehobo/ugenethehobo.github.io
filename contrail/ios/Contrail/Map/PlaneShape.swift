import Foundation

/// Aircraft silhouettes as SVG path data in a 32×32 box, nose up. Generated with js/icons.js by tools/make_icons.py.
enum PlaneShape: String, CaseIterable {
    case narrow, wide, quad, tailjet, bizjet, twinprop, quadprop, single, highwing, fighter, drone, heli, glider, balloon, ground

    var imageName: String { "ac-\(rawValue)" }

    var path: String {
        switch self {
        case .narrow: return "M16 3.12 16.38 3.2 16.74 3.44 17.04 3.81 17.27 4.3 17.42 4.87 17.47 5.48 17.47 21.67 16.46 28.88 15.54 28.88 14.53 21.67 14.53 5.48 14.58 4.87 14.73 4.3 14.96 3.81 15.26 3.44 15.62 3.2 16 3.12ZM17.1 12.78 29.34 18.3 29.34 20.14 17.1 18.30ZM14.9 18.3 2.66 20.14 2.66 18.3 14.9 12.78ZM20.46 12.95 20.89 12.32 22.15 12.32 22.58 12.95 22.58 16.37 20.46 16.37ZM11.54 16.37 9.42 16.37 9.42 12.95 9.85 12.32 11.11 12.32 11.54 12.95ZM16.74 24.46 21.15 26.86 21.15 28.05 16.74 27.59ZM15.26 27.59 10.85 28.05 10.85 26.86 15.26 24.46Z"
        case .wide: return "M16 1 16.54 1.11 17.05 1.45 17.48 1.98 17.82 2.68 18.03 3.49 18.1 4.36 18.1 22.6 16.5 31 15.5 31 13.9 22.6 13.9 4.36 13.97 3.49 14.18 2.68 14.52 1.98 14.95 1.45 15.46 1.11 16 1ZM17.5 11.5 31.5 18.5 31.5 20.7 17.5 18.70ZM14.5 18.7 0.5 20.7 0.5 18.5 14.5 11.50ZM21 12.04 21.56 11.2 23.24 11.2 23.8 12.04 23.8 16.2 21 16.20ZM11 16.2 8.2 16.2 8.2 12.04 8.76 11.2 10.44 11.2 11 12.04ZM17 25 22.2 28 22.2 29.4 17 28.80ZM15 28.8 9.8 29.4 9.8 28 15 25Z"
        case .quad: return "M16 0.6 16.57 0.74 17.1 1.16 17.56 1.83 17.91 2.7 18.13 3.71 18.2 4.8 18.2 22.78 16.5 31.4 15.5 31.4 13.8 22.78 13.8 4.8 13.87 3.71 14.09 2.7 14.44 1.83 14.9 1.16 15.43 0.74 16 0.60ZM17.6 11.2 31.6 18.8 31.6 20.8 17.6 18.80ZM14.4 18.8 0.4 20.8 0.4 18.8 14.4 11.20ZM20.4 11.52 20.88 10.8 22.32 10.8 22.8 11.52 22.8 15.4 20.4 15.40ZM11.6 15.4 9.2 15.4 9.2 11.52 9.68 10.8 11.12 10.8 11.6 11.52ZM25.3 14.26 25.74 13.6 27.06 13.6 27.5 14.26 27.5 18 25.3 18ZM6.7 18 4.5 18 4.5 14.26 4.94 13.6 6.26 13.6 6.7 14.26ZM17 25 22.4 28 22.4 29.4 17 28.80ZM15 28.8 9.6 29.4 9.6 28 15 25Z"
        case .tailjet: return "M16 4.1 16.32 4.17 16.62 4.36 16.87 4.68 17.07 5.09 17.19 5.56 17.23 6.07 17.23 21.24 16.43 27.9 15.57 27.9 14.77 21.24 14.77 6.07 14.81 5.56 14.93 5.09 15.13 4.68 15.38 4.36 15.68 4.17 16 4.10ZM16.94 12.6 26.62 16.68 26.62 18.21 16.94 17.19ZM15.06 17.19 5.38 18.21 5.38 16.68 15.06 12.60ZM17.66 20.45 18.01 19.91 19.09 19.91 19.44 20.45 19.44 23.99 17.66 23.99ZM14.34 23.99 12.56 23.99 12.56 20.45 12.91 19.91 13.99 19.91 14.34 20.45ZM16.34 25.35 20.42 26.71 20.42 27.65 16.34 27.39ZM15.66 27.39 11.58 27.65 11.58 26.71 15.66 25.35Z"
        case .bizjet: return "M16 5.86 16.25 5.94 16.49 6.17 16.69 6.55 16.84 7.03 16.94 7.59 16.98 8.2 16.98 20.46 16.39 26.14 15.61 26.14 15.03 20.46 15.03 8.2 15.06 7.59 15.16 7.03 15.31 6.55 15.51 6.17 15.75 5.94 16 5.86ZM16.78 14.05 23.8 17.17 23.8 18.42 16.78 17.64ZM15.22 17.64 8.2 18.42 8.2 17.17 15.22 14.05ZM17.36 18.78 17.66 18.34 18.55 18.34 18.85 18.78 18.85 21.62 17.36 21.62ZM14.63 21.62 13.15 21.62 13.15 18.78 13.45 18.34 14.34 18.34 14.63 18.78ZM16.31 23.8 19.59 25.2 19.59 25.98 16.31 25.52ZM15.69 25.52 12.41 25.98 12.41 25.2 15.69 23.80Z"
        case .twinprop: return "M16 5.47 16.3 5.53 16.59 5.72 16.83 6.02 17.01 6.41 17.13 6.86 17.17 7.34 17.17 20.63 16.39 26.53 15.61 26.53 14.83 20.63 14.83 7.34 14.87 6.86 14.99 6.41 15.17 6.02 15.41 5.72 15.7 5.53 16 5.47ZM16.94 12.1 26.92 12.41 26.92 14.44 16.94 14.91ZM15.06 14.91 5.08 14.44 5.08 12.41 15.06 12.10ZM19.32 11.14 19.61 10.7 20.5 10.7 20.8 11.14 20.8 15.84 19.32 15.84ZM12.69 15.84 11.2 15.84 11.2 11.14 11.5 10.7 12.39 10.7 12.69 11.14ZM17.72 10.27 22.4 10.27 22.4 10.81 17.72 10.81ZM14.28 10.81 9.6 10.81 9.6 10.27 14.28 10.27ZM16.47 23.49 20.21 24.11 20.21 25.52 16.47 25.67ZM15.53 25.67 11.79 25.52 11.79 24.11 15.53 23.49Z"
        case .quadprop: return "M16 1.5 16.54 1.61 17.05 1.95 17.48 2.48 17.82 3.18 18.03 3.99 18.1 4.86 18.1 22.38 16.5 30.5 15.5 30.5 13.9 22.38 13.9 4.86 13.97 3.99 14.18 3.18 14.52 2.48 14.95 1.95 15.46 1.61 16 1.50ZM17.6 10.8 31.6 11.4 31.6 14.4 17.6 15.20ZM14.4 15.2 0.4 14.4 0.4 11.4 14.4 10.80ZM21 9.2 21.4 8.6 22.6 8.6 23 9.2 23 15.2 21 15.20ZM11 15.2 9 15.2 9 9.2 9.4 8.6 10.6 8.6 11 9.20ZM26.05 9.57 26.43 9 27.57 9 27.95 9.57 27.95 15 26.05 15ZM5.95 15 4.05 15 4.05 9.57 4.43 9 5.57 9 5.95 9.57ZM18.9 8.05 25.1 8.05 25.1 8.75 18.9 8.75ZM13.1 8.75 6.9 8.75 6.9 8.05 13.1 8.05ZM24.1 8.45 29.9 8.45 29.9 9.15 24.1 9.15ZM7.9 9.15 2.1 9.15 2.1 8.45 7.9 8.45ZM17 25 22.4 26 22.4 28.2 17 28.40ZM15 28.4 9.6 28.2 9.6 26 15 25Z"
        case .single: return "M16 7.6 16.23 7.65 16.44 7.81 16.62 8.05 16.76 8.37 16.85 8.74 16.88 9.14 16.88 19.7 16.35 24.4 15.65 24.4 15.12 19.7 15.12 9.14 15.15 8.74 15.24 8.37 15.38 8.05 15.56 7.81 15.77 7.65 16 7.60ZM16.7 12.5 25.1 12.92 25.1 14.74 16.7 15.02ZM15.3 15.02 6.9 14.74 6.9 12.92 15.3 12.50ZM13.76 7.36 18.24 7.36 18.24 7.85 13.76 7.85ZM18.24 7.85 13.76 7.85 13.76 7.36 18.24 7.36ZM16.35 22.02 19.64 22.44 19.64 23.7 16.35 23.84ZM15.65 23.84 12.36 23.7 12.36 22.44 15.65 22.02Z"
        case .highwing: return "M16 7.6 16.24 7.65 16.45 7.81 16.64 8.05 16.79 8.37 16.88 8.74 16.91 9.14 16.91 19.7 16.35 24.4 15.65 24.4 15.09 19.7 15.09 9.14 15.12 8.74 15.21 8.37 15.36 8.05 15.55 7.81 15.76 7.65 16 7.60ZM16.7 11.94 25.8 11.94 25.8 14.04 16.7 14.04ZM15.3 14.04 6.2 14.04 6.2 11.94 15.3 11.94ZM16.7 14.88 20.76 13.9 20.76 14.32 16.7 15.44ZM15.3 15.44 11.24 14.32 11.24 13.9 15.3 14.88ZM13.76 7.36 18.24 7.36 18.24 7.85 13.76 7.85ZM18.24 7.85 13.76 7.85 13.76 7.36 18.24 7.36ZM16.35 22.16 19.64 22.44 19.64 23.84 16.35 23.98ZM15.65 23.98 12.36 23.84 12.36 22.44 15.65 22.16Z"
        case .fighter: return "M16 4 16.29 4.15 16.56 4.59 16.79 5.29 16.97 6.2 17.08 7.26 17.12 8.4 17.12 20.13 16.96 26.4 15.04 26.4 14.88 20.13 14.88 8.4 14.92 7.26 15.03 6.2 15.21 5.29 15.44 4.59 15.71 4.15 16 4ZM16.96 12 24.4 20 24.4 21.6 16.96 21.20ZM15.04 21.2 7.6 21.6 7.6 20 15.04 12ZM16.8 21.6 20.96 25.28 20.96 26.72 16.8 25.92ZM15.2 25.92 11.04 26.72 11.04 25.28 15.2 21.60ZM16.8 10.4 17.92 11.2 17.92 16 16.8 16ZM15.2 16 14.08 16 14.08 11.2 15.2 10.40Z"
        case .drone: return "M16 6.65 16.24 6.72 16.47 6.92 16.66 7.25 16.81 7.67 16.9 8.16 16.94 8.69 16.94 19.5 16.43 24.5 15.57 24.5 15.06 19.5 15.06 8.69 15.1 8.16 15.19 7.67 15.34 7.25 15.53 6.92 15.76 6.72 16 6.65ZM16.77 13.45 28.75 13.96 28.75 15.15 16.77 15.49ZM15.24 15.49 3.25 15.15 3.25 13.96 15.24 13.45ZM16.51 22.8 20.25 25.69 20.25 26.54 16.51 24.67ZM15.49 24.67 11.75 26.54 11.75 25.69 15.49 22.80ZM13.88 24.88 18.12 24.88 18.12 25.48 13.88 25.48ZM18.12 25.48 13.88 25.48 13.88 24.88 18.12 24.88Z"
        case .heli: return "M16 10.07 16.62 10.14 17.22 10.35 17.75 10.68 18.2 11.13 18.53 11.66 18.74 12.26 18.81 12.88 18.74 13.5 18.53 14.1 18.2 14.63 17.75 15.08 17.22 15.41 16.62 15.62 16 15.69 15.38 15.62 14.78 15.41 14.25 15.08 13.8 14.63 13.47 14.1 13.26 13.5 13.19 12.88 13.26 12.26 13.47 11.66 13.8 11.13 14.25 10.68 14.78 10.35 15.38 10.14ZM15.53 14.44 16.47 14.44 16.47 24.58 15.53 24.58ZM13.5 23.8 18.5 23.8 18.5 24.89 13.5 24.89ZM6.48 5.55 7.11 4.92 25.52 20.21 24.89 20.84ZM7.11 20.84 6.48 20.21 24.89 4.92 25.52 5.55Z"
        case .glider: return "M16 6.65 16.21 6.72 16.4 6.92 16.57 7.25 16.7 7.67 16.78 8.16 16.81 8.69 16.81 20.73 16.43 26.2 15.57 26.2 15.19 20.73 15.19 8.69 15.22 8.16 15.3 7.67 15.43 7.25 15.6 6.92 15.79 6.72 16 6.65ZM16.68 13.11 29.26 13.62 29.26 14.47 16.68 15.15ZM15.32 15.15 2.74 14.47 2.74 13.62 15.32 13.11ZM16.34 24.84 19.4 25.18 19.4 26.03 16.34 26.20ZM15.66 26.2 12.6 26.03 12.6 25.18 15.66 24.84Z"
        case .balloon: return "M16 11.12 17.08 11.25 18.12 11.61 19.04 12.19 19.81 12.96 20.39 13.88 20.75 14.92 20.88 16 20.75 17.08 20.39 18.12 19.81 19.04 19.04 19.81 18.12 20.39 17.08 20.75 16 20.88 14.92 20.75 13.88 20.39 12.96 19.81 12.19 19.04 11.61 18.12 11.25 17.08 11.12 16 11.25 14.92 11.61 13.88 12.19 12.96 12.96 12.19 13.88 11.61 14.92 11.25Z"
        case .ground: return "M13 9 19 9 19 23 13 23Z"
        }
    }

    static let extent: [PlaneShape: Double] = [.narrow: 0.834, .wide: 0.969, .quad: 0.975, .tailjet: 0.744, .bizjet: 0.634, .twinprop: 0.683, .quadprop: 0.975, .single: 0.569, .highwing: 0.612, .fighter: 0.75, .drone: 0.797, .heli: 0.692, .glider: 0.829, .balloon: 0.305, .ground: 0.438]

    static let typeRules: [(PlaneShape, String)] = [
        (.drone, #"^(Q1|Q4|Q9|Q25|HRON|RQ\d|MQ\d|TB2|HERM)"#),
        (.heli, #"^(EC\d|AS3|AS5|AS6|H1\d|H2\d|H47|H53|H60|H500|H269|H64|H6|R22|R44|R66|B06|B05|B47|B206|B407|B412|B427|B429|B430|B505|A109|A119|A129|A139|A149|A169|A189|S61|S64|S76|S92|UH1|AH1|CH47|MH|EH10|NH90|BK17|EXPL|MD52|MD60|MD50|MI8|MI17|MI24|MI26|KA\d|LYNX|PUMA|GAZL|ALO3|AS32|AS35|AS50|AS55|AS65|TIGR|V22)"#),
        (.balloon, #"^(BALL|SHIP|ZEPP|BLMP)"#),
        (.ground, #"^(GND|TWR|SERV|EMER|ADSB|TEST)$"#),
        (.glider, #"^(GLID|ASK|ASW|ASG|ASH|DG\d|LS\d|DUO|ARCP|JS1|VENT|DISC|NIMB|PIK|LAK|GROB|G10\d|G103|SZD|BLAN)"#),
        (.fighter, #"^(F1[4-8]|F15|F16|F18|F22|F35|F5|F4|EUFI|RFAL|GRIF|HAWK|T38|T45|T50|T7|A10|L39|L159|M346|M339|AJET|TOR|MIR2|MG2\d|MG29|SU2\d|SU3\d|SU57|J10|J11|J20|JF17|K8|B1|F117|TEJ|KFIR|AMX|HUNT|SB39|M2000|ALPH|TUCA)"#),
        (.quadprop, #"^(C130|C30J|L100|A400|P3|AN12|AN22|E2$|CL44|L188|DHC7|TU95|IL18)"#),
        (.quad, #"^(B74|A38|A34|IL96|IL76|IL62|C5M$|C5$|C17$|K35|KC135|E3TF|E3CF|E6|B52|A124|A225|B703|B701|DC8|VC10|BA46|B461|B462|B463|RJ70|RJ85|RJ1H|A3ST|BLCF)"#),
        (.wide, #"^(A30|A31[0]|A33|A35|A3ST|B76|B77|B78|MD11|DC10|L101|KC10|KC46|IL86|A310|A306|A30B)"#),
        (.tailjet, #"^(CRJ|MD8|MD9|B712|F100|F70|F28|DC9|E135|E145|E35L|E45X|T154|YK40|YK42|IL62)"#),
        (.bizjet, #"^(GLF|GL5T|GL6T|GL7T|GLEX|G150|G200|G280|CL30|CL35|CL60|LJ|C25|C5[0-9]|C6[0-9]|C68A|C700|C750|E50P|E55P|E545|E550|FA|F2TH|F900|H25|HDJT|PRM1|BE40|SF50|PC24|ASTR|WW24|GALX|EA50|D328J|J328|C501|C510|C525|C550|C560|C56X|C650|C680)"#),
        (.narrow, #"^(A31[89]|A32|A20N|A21N|A19N|B73|B37M|B38M|B39M|B3XM|B75|C919|BCS|A22|E17|E19|E75|E29|SU95|MC23|A148|A158|TU20|T204|B72|B721|B722|AN14)"#),
        (.twinprop, #"^(AT4|AT5|AT7|DH8|SF34|SB20|JS3|JS4|D328|BE20|BE30|B350|B300|B190|BE9L|BE9T|BE99|BE10|C425|C441|PAY|P68|BN2|DHC6|L410|C212|CN35|C295|AN26|AN24|AN30|AN32|AN28|DO28|D228|MU2|P180|E110|E120|F50|F27|Y12|BE58|BE55|BE56|BE60|BE76|BE95|PA34|PA31|PA30|PA23|PA44|PA60|P31T|DA42|DA62|C310|C320|C335|C340|C337|C401|C402|C404|C414|C421|AEST|TWEN|SW[234]|MA60|IL114|C27J|G222|C160|SH36|SH33|S2P)"#),
        (.highwing, #"^(C15\d|C17[0-7]|C18\d|C195|C20[5-8]|T206|T210|BL17|C210|C208|PC6|DHC2|DHC3|KODI|M7|CH7|CUB|J3|PA18|PA20|PA22|L8|BL8|ATLA|A5|SAVG|IR23|GA8|ECHO|SKYV|EVOT|AN2|KITF|RANS|MAUL)"#),
        (.single, #"^(PA2|P28|PA3|P32|PA46|P46T|SR2|S22T|DA40|DA20|DA50|BE3|BE2|BE33|BE35|BE36|M20|RV\d|TBM|PC12|PC21|PC7|PC9|T6|TEX2|EMB3|AT3|AT6|AT8|C82|C72R|TB\d|AA5|AA1|C77|EPIC|M600|M500|P210|NAVI|T34|T28|P51|SPIT|YK52|EXTR|CAP|PITS|ZLIN|G115|S260|TOBA|TAMP|DR40|DV20|BW6|ULAC|COL\d|VL3|LNC\d|EVSS)"#),
    ]
    static let categoryShapes: [String: PlaneShape] = ["A1": .single, "A2": .bizjet, "A3": .narrow, "A4": .narrow, "A5": .wide, "A6": .fighter, "A7": .heli, "B1": .glider, "B2": .balloon, "B4": .highwing, "B6": .drone, "C1": .ground, "C2": .ground, "C3": .ground]

    private static let compiled: [(PlaneShape, NSRegularExpression)] = typeRules.compactMap { shape, pattern in
        (try? NSRegularExpression(pattern: pattern)).map { (shape, $0) }
    }

    static func isHeliType(_ t: String?) -> Bool { t.map { shape(forType: $0) == .heli } ?? false }

    static func shape(forType t: String) -> PlaneShape? {
        let t = t.uppercased()
        let range = NSRange(t.startIndex..., in: t)
        return compiled.first { $0.1.firstMatch(in: t, range: range) != nil }?.0
    }

    /// The silhouette for an aircraft: by ICAO type code, then ADS-B category, then a generic jet.
    static func `for`(_ a: Aircraft) -> PlaneShape {
        if let t = a.type, !t.isEmpty, let s = shape(forType: t) { return s }
        if a.kind == "flarm" { return .glider }
        return categoryShapes[a.category ?? ""] ?? (a.military ? .fighter : .narrow)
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
