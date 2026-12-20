#!/usr/bin/env python3
"""Draws Contrail's aircraft silhouettes and writes them into js/icons.js and the iOS PlaneShape.swift.

Every shape is built from simple polygons in a 32x32 box, nose up, centred on x=16. Parts on one side are
mirrored. All polygons wind the same way, so with the nonzero fill rule they merge into one silhouette.
Run: python3 contrail/tools/make_icons.py
"""
import math, json, re, pathlib

C = 16.0


def mirror(poly):
    return [(2 * C - x, y) for x, y in reversed(poly)]


def body(nose, tail, w, nose_len=None, tail_w=0.5):
    """Fuselage: rounded nose, straight sides, tapering to the tail."""
    nl = nose_len or w * 1.6
    pts = []
    for i in range(0, 7):
        a = math.pi / 2 * i / 6
        pts.append((C + w * math.sin(a), nose + nl * (1 - math.sin(math.pi / 2 - a)) if False else nose + nl - nl * math.cos(a)))
    side_end = tail - (tail - nose) * 0.28
    pts += [(C + w, side_end), (C + tail_w, tail)]
    right = pts
    left = [(2 * C - x, y) for x, y in reversed(right)]
    return right + left


def wing(root_y, root_chord, span, sweep, tip_chord, x0=1.0, dihedral=0.0):
    """One wing: leading edge root -> tip, trailing edge back. span is half-span from the centreline."""
    return [(C + x0, root_y), (C + span, root_y + sweep), (C + span, root_y + sweep + tip_chord), (C + x0, root_y + root_chord)]


def pod(x, y, w, l):
    """Engine nacelle (rounded-ish rectangle) centred at x, starting at y."""
    r = w / 2
    return [(C + x - r, y + r * 0.6), (C + x - r * 0.6, y), (C + x + r * 0.6, y), (C + x + r, y + r * 0.6), (C + x + r, y + l), (C + x - r, y + l)]


def prop(x, y, span):
    return [(C + x - span / 2, y - 0.35), (C + x + span / 2, y - 0.35), (C + x + span / 2, y + 0.35), (C + x - span / 2, y + 0.35)]


def disc(cx, cy, r, n=28):
    return [(C + cx + r * math.sin(2 * math.pi * i / n), cy - r * math.cos(2 * math.pi * i / n)) for i in range(n)]


def sym(*parts):
    out = []
    for p in parts:
        out.append(p)
        out.append(mirror(p))
    return out


def scale(polys, k, cy=16.0):
    return [[(C + (x - C) * k, cy + (y - cy) * k) for x, y in p] for p in polys]


SHAPES = {}

# Narrow-body twin jet (A320, 737, 757, E-Jets, A220)
SHAPES['narrow'] = scale([body(2, 30, 1.6)] + sym(
    wing(12.5, 6.0, 14.5, 6.0, 2.0, 1.2),
    pod(6.0, 12.0, 2.3, 4.4),
    wing(25.2, 3.4, 5.6, 2.6, 1.3, 0.8),
), 0.92)

# Wide-body twin jet (A330, A350, 767, 777, 787)
SHAPES['wide'] = [body(1, 31, 2.1)] + sym(
    wing(11.5, 7.2, 15.5, 7.0, 2.2, 1.5),
    pod(6.4, 11.2, 2.8, 5.0),
    wing(25.0, 3.8, 6.2, 3.0, 1.4, 1.0),
)

# Four-engine jet (747, A380, A340, C-17, KC-135)
SHAPES['quad'] = [body(0.6, 31.4, 2.2, nose_len=4.2)] + sym(
    wing(11.2, 7.6, 15.6, 7.6, 2.0, 1.6),
    pod(5.6, 10.8, 2.4, 4.6),
    pod(10.4, 13.6, 2.2, 4.4),
    wing(25.0, 3.8, 6.4, 3.0, 1.4, 1.0),
)

# Regional / airliner with rear engines and T-tail (CRJ, ERJ-145, MD-80, 717)
SHAPES['tailjet'] = scale([body(2, 30, 1.45)] + sym(
    wing(12.0, 5.4, 12.5, 4.8, 1.8, 1.1),
    pod(3.0, 20.6, 2.1, 4.8),
    wing(27.0, 2.4, 5.2, 1.6, 1.1, 0.4),
), 0.85)

# Business jet (Citation, Gulfstream, Learjet, Challenger)
SHAPES['bizjet'] = scale([body(3, 29, 1.25, nose_len=3.0)] + sym(
    wing(13.5, 4.6, 10.0, 4.0, 1.6, 1.0),
    pod(2.7, 19.0, 1.9, 4.2),
    wing(26.0, 2.2, 4.6, 1.8, 1.0, 0.4),
), 0.78)

# Twin turboprop / piston twin (ATR, Dash 8, King Air, Baron)
SHAPES['twinprop'] = scale([body(2.5, 29.5, 1.5)] + sym(
    wing(11.0, 3.6, 14.0, 0.4, 2.6, 1.2),
    pod(5.2, 9.2, 1.9, 6.6),
    prop(5.2, 9.0, 6.0),
    wing(25.6, 2.8, 5.4, 0.8, 1.8, 0.6),
), 0.78)

# Four-engine turboprop (C-130, A400M, P-3)
SHAPES['quadprop'] = [body(1.5, 30.5, 2.1)] + sym(
    wing(10.8, 4.4, 15.6, 0.6, 3.0, 1.6),
    pod(6.0, 8.6, 2.0, 6.6),
    pod(11.0, 9.0, 1.9, 6.0),
    prop(6.0, 8.4, 6.2),
    prop(11.0, 8.8, 5.8),
    wing(25.0, 3.4, 6.4, 1.0, 2.2, 1.0),
)

# Single engine, low wing (PA-28, SR22, TBM, PC-12)
SHAPES['single'] = scale([body(4, 28, 1.25, nose_len=2.2)] + sym(
    wing(11.0, 3.6, 13.0, 0.6, 2.6, 1.0),
    prop(0, 4.0, 6.4),
    wing(24.6, 2.6, 5.2, 0.6, 1.8, 0.5),
), 0.7)

# Single engine, high wing (Cessna 172/182/208): straight wing with struts
SHAPES['highwing'] = scale([body(4, 28, 1.3, nose_len=2.2)] + sym(
    wing(10.2, 3.0, 14.0, 0.0, 3.0, 1.0),
    [(C + 1.0, 14.4), (C + 6.8, 13.0), (C + 6.8, 13.6), (C + 1.0, 15.2)],
    prop(0, 4.0, 6.4),
    wing(24.8, 2.6, 5.2, 0.4, 2.0, 0.5),
), 0.7)

# Fighter / fast jet (F-16, F-35, Typhoon, trainers)
SHAPES['fighter'] = scale([body(1, 29, 1.4, nose_len=5.5, tail_w=1.2)] + sym(
    [(C + 1.2, 11.0), (C + 10.5, 21.0), (C + 10.5, 23.0), (C + 1.2, 22.5)],
    [(C + 1.0, 23.0), (C + 6.2, 27.6), (C + 6.2, 29.4), (C + 1.0, 28.4)],
    [(C + 1.0, 9.0), (C + 2.4, 10.0), (C + 2.4, 16.0), (C + 1.0, 16.0)],
), 0.8)

# Drone (MQ-9, RQ-4): long straight wings, V-tail, pusher
SHAPES['drone'] = scale([body(5, 26, 1.1, nose_len=2.4)] + sym(
    wing(13.0, 2.4, 15.0, 0.6, 1.4, 0.9),
    [(C + 0.6, 24.0), (C + 5.0, 27.4), (C + 5.0, 28.4), (C + 0.6, 26.2)],
    prop(0, 26.8, 5.0),
), 0.85)

# Helicopter: body, tail boom, two rotor blades crossing
SHAPES['heli'] = scale([
    disc(0, 12, 3.6),
    [(C - 0.6, 14.0), (C + 0.6, 14.0), (C + 0.6, 27.0), (C - 0.6, 27.0)],
    [(C - 3.2, 26.0), (C + 3.2, 26.0), (C + 3.2, 27.4), (C - 3.2, 27.4)],
    [(C - 12.2, 0.6 + 2.0), (C - 11.4, 1.8), (C + 12.2, 21.4), (C + 11.4, 22.2)],
    [(C + 12.2, 2.6), (C + 11.4, 1.8), (C - 12.2, 21.4), (C - 11.4, 22.2)],
], 0.78)
# give the rotor polygons the same winding as the rest
SHAPES['heli'][3] = list(reversed(SHAPES['heli'][3]))

# Glider: very long thin wings
SHAPES['glider'] = scale([body(5, 28, 0.95, nose_len=2.4)] + sym(
    wing(12.6, 2.4, 15.6, 0.6, 1.0, 0.8),
    wing(26.4, 1.6, 4.0, 0.4, 1.0, 0.4),
), 0.85)

# Balloon / airship
SHAPES['balloon'] = scale([disc(0, 16, 6.5)], 0.75)

# Ground vehicle
SHAPES['ground'] = [[(C - 3, 9), (C + 3, 9), (C + 3, 23), (C - 3, 23)][::-1]]


def winding(p):
    return sum((x2 - x1) * (y2 + y1) for (x1, y1), (x2, y2) in zip(p, p[1:] + p[:1]))


def path(polys):
    out = []
    for p in polys:
        if winding(p) > 0:  # make every polygon wind the same way
            p = list(reversed(p))
        out.append('M' + ' '.join(f'{x:.2f} {y:.2f}'.replace('.00', '') for x, y in p) + 'Z')
    return re.sub(r'(\d)\.(\d)0\b', r'\1.\2', ''.join(out))


PATHS = {k: path(v) for k, v in SHAPES.items()}
# How far each silhouette reaches from the centre, as a share of the 16-unit half box: used to fit the
# military brackets snugly around big and small aircraft alike.
EXTENT = {k: round(max(max(abs(x - C), abs(y - C)) for p in v for x, y in p) / 16, 3) for k, v in SHAPES.items()}

# ICAO type designator -> shape. First match wins; anything unmatched falls back to the ADS-B category.
TYPE_RULES = [
    ('drone', r'^(Q1|Q4|Q9|Q25|HRON|RQ\d|MQ\d|TB2|HERM)'),
    ('heli', r'^(EC\d|AS3|AS5|AS6|H1\d|H2\d|H47|H53|H60|H500|H269|H64|H6|R22|R44|R66|B06|B05|B47|B206|B407|B412|B427|B429|B430|B505|A109|A119|A129|A139|A149|A169|A189|S61|S64|S76|S92|UH1|AH1|CH47|MH|EH10|NH90|BK17|EXPL|MD52|MD60|MD50|MI8|MI17|MI24|MI26|KA\d|LYNX|PUMA|GAZL|ALO3|AS32|AS35|AS50|AS55|AS65|TIGR|V22)'),
    ('balloon', r'^(BALL|SHIP|ZEPP|BLMP)'),
    ('ground', r'^(GND|TWR|SERV|EMER|ADSB|TEST)$'),
    ('glider', r'^(GLID|ASK|ASW|ASG|ASH|DG\d|LS\d|DUO|ARCP|JS1|VENT|DISC|NIMB|PIK|LAK|GROB|G10\d|G103|SZD|BLAN)'),
    ('fighter', r'^(F1[4-8]|F15|F16|F18|F22|F35|F5|F4|EUFI|RFAL|GRIF|HAWK|T38|T45|T50|T7|A10|L39|L159|M346|M339|AJET|TOR|MIR2|MG2\d|MG29|SU2\d|SU3\d|SU57|J10|J11|J20|JF17|K8|B1|F117|TEJ|KFIR|AMX|HUNT|SB39|M2000|ALPH|TUCA)'),
    ('quadprop', r'^(C130|C30J|L100|A400|P3|AN12|AN22|E2$|CL44|L188|DHC7|TU95|IL18)'),
    ('quad', r'^(B74|A38|A34|IL96|IL76|IL62|C5M$|C5$|C17$|K35|KC135|E3TF|E3CF|E6|B52|A124|A225|B703|B701|DC8|VC10|BA46|B461|B462|B463|RJ70|RJ85|RJ1H|A3ST|BLCF)'),
    ('wide', r'^(A30|A31[0]|A33|A35|A3ST|B76|B77|B78|MD11|DC10|L101|KC10|KC46|IL86|A310|A306|A30B)'),
    ('tailjet', r'^(CRJ|MD8|MD9|B712|F100|F70|F28|DC9|E135|E145|E35L|E45X|T154|YK40|YK42|IL62)'),
    ('bizjet', r'^(GLF|GL5T|GL6T|GL7T|GLEX|G150|G200|G280|CL30|CL35|CL60|LJ|C25|C5[0-9]|C6[0-9]|C68A|C700|C750|E50P|E55P|E545|E550|FA|F2TH|F900|H25|HDJT|PRM1|BE40|SF50|PC24|ASTR|WW24|GALX|EA50|D328J|J328|C501|C510|C525|C550|C560|C56X|C650|C680)'),
    ('narrow', r'^(A31[89]|A32|A20N|A21N|A19N|B73|B37M|B38M|B39M|B3XM|B75|C919|BCS|A22|E17|E19|E75|E29|SU95|MC23|A148|A158|TU20|T204|B72|B721|B722|AN14)'),
    ('twinprop', r'^(AT4|AT5|AT7|DH8|SF34|SB20|JS3|JS4|D328|BE20|BE30|B350|B300|B190|BE9L|BE9T|BE99|BE10|C425|C441|PAY|P68|BN2|DHC6|L410|C212|CN35|C295|AN26|AN24|AN30|AN32|AN28|DO28|D228|MU2|P180|E110|E120|F50|F27|Y12|BE58|BE55|BE56|BE60|BE76|BE95|PA34|PA31|PA30|PA23|PA44|PA60|P31T|DA42|DA62|C310|C320|C335|C340|C337|C401|C402|C404|C414|C421|AEST|TWEN|SW[234]|MA60|IL114|C27J|G222|C160|SH36|SH33|S2P)'),
    ('highwing', r'^(C15\d|C17[0-7]|C18\d|C195|C20[5-8]|T206|T210|BL17|C210|C208|PC6|DHC2|DHC3|KODI|M7|CH7|CUB|J3|PA18|PA20|PA22|L8|BL8|ATLA|A5|SAVG|IR23|GA8|ECHO|SKYV|EVOT|AN2|KITF|RANS|MAUL)'),
    ('single', r'^(PA2|P28|PA3|P32|PA46|P46T|SR2|S22T|DA40|DA20|DA50|BE3|BE2|BE33|BE35|BE36|M20|RV\d|TBM|PC12|PC21|PC7|PC9|T6|TEX2|EMB3|AT3|AT6|AT8|C82|C72R|TB\d|AA5|AA1|C77|EPIC|M600|M500|P210|NAVI|T34|T28|P51|SPIT|YK52|EXTR|CAP|PITS|ZLIN|G115|S260|TOBA|TAMP|DR40|DV20|BW6|ULAC|COL\d|VL3|LNC\d|EVSS)'),
]

CATEGORY = {'A1': 'single', 'A2': 'bizjet', 'A3': 'narrow', 'A4': 'narrow', 'A5': 'wide', 'A6': 'fighter', 'A7': 'heli',
            'B1': 'glider', 'B2': 'balloon', 'B4': 'highwing', 'B6': 'drone', 'C1': 'ground', 'C2': 'ground', 'C3': 'ground'}

if __name__ == '__main__':
    root = pathlib.Path(__file__).resolve().parent.parent
    js = root / 'js' / 'icons.js'
    s = js.read_text()
    block = 'export const SHAPES = {\n' + ''.join(f"  {k}: '{v}',\n" for k, v in PATHS.items()) + '};'
    s = re.sub(r'export const SHAPES = \{.*?\n\};', block, s, flags=re.S)
    js.write_text(s)
    sw = root / 'ios' / 'Contrail' / 'Map' / 'PlaneShape.swift'
    t = sw.read_text()
    cases = ''.join(f'        case .{k}: return "{v}"\n' for k, v in PATHS.items())
    t = re.sub(r'(    var path: String \{\n        switch self \{\n).*?(        \}\n    \})', lambda m: m.group(1) + cases + m.group(2), t, flags=re.S)
    t = re.sub(r'    case [a-z, ]+\n(\n?)    var imageName', lambda m: '    case ' + ', '.join(PATHS) + '\n' + m.group(1) + '    var imageName', t, count=1)
    sw.write_text(t)
    s = js.read_text()
    s = re.sub(r'export const SHAPE_EXTENT = \{.*?\};', 'export const SHAPE_EXTENT = ' + json.dumps(EXTENT) + ';', s, flags=re.S)
    js.write_text(s)
    t = sw.read_text()
    t = re.sub(r'    static let extent: \[PlaneShape: Double\] = \[[^\n]*\]', '    static let extent: [PlaneShape: Double] = [' + ', '.join(f'.{k}: {v}' for k, v in EXTENT.items()) + ']', t)
    sw.write_text(t)
    rules_js = 'export const TYPE_RULES = [\n' + ''.join(f"  ['{k}', /{r}/],\n" for k, r in TYPE_RULES) + '];\n' + \
        'export const CATEGORY_SHAPES = ' + json.dumps(CATEGORY) + ';'
    s = js.read_text()
    s = re.sub(r'export const TYPE_RULES = \[.*?\n\];\nexport const CATEGORY_SHAPES = \{.*?\};', lambda m: rules_js, s, flags=re.S)
    js.write_text(s)
    rules_sw = '    static let typeRules: [(PlaneShape, String)] = [\n' + ''.join(f'        (.{k}, #"{r}"#),\n' for k, r in TYPE_RULES) + '    ]\n' + \
        '    static let categoryShapes: [String: PlaneShape] = [' + ', '.join(f'"{c}": .{k}' for c, k in CATEGORY.items()) + ']\n'
    t = sw.read_text()
    t = re.sub(r'    static let typeRules: .*?\n    \]\n    static let categoryShapes: [^\n]*\n', lambda m: rules_sw, t, flags=re.S)
    sw.write_text(t)
    print('wrote', len(PATHS), 'shapes')
