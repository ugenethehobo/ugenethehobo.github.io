import SwiftUI
import Charts

/// Flight details. At the small detent it shows the header and key numbers; pulled up, everything.
struct FlightSheet: View {
    @Environment(FeedStore.self) private var store
    @Environment(WatchStore.self) private var watch
    @Binding var detent: PresentationDetent
    @State private var saveChoices: [WatchItem] = []

    var body: some View {
        Group {
            if let a = store.selected {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header(a)
                        stats(a)
                        route(a)
                        actions(a)
                        if detent == .large {
                            altitudeChart(a)
                            photo(a)
                            sourceLine(a)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 24)
                }
                .scrollBounceBehavior(.basedOnSize)
            } else {
                Text("This aircraft is no longer being tracked.").foregroundStyle(Theme.muted).padding()
            }
        }
        .background(
            LinearGradient(colors: [Color(hex: 0x1E2C4E, opacity: 0.55), Color(hex: 0x0C1324, opacity: 0.8)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
    }

    private func header(_ a: Aircraft) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(a.title).font(.system(size: 24, weight: .semibold, design: .monospaced))
                Text([Format.airline(a.flight) ?? a.owner, a.desc ?? a.type, a.reg].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(1)
                if let c = Countries.of(a.hex) {
                    Text("\(Countries.flag(c.code)) Registered in \(c.name)")
                        .font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
            Spacer()
            badge(a)
            Button { store.select(nil) } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.muted)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Close")
            .padding(.top, -10)
            .padding(.trailing, -12)
        }
    }

    @ViewBuilder private func badge(_ a: Aircraft) -> some View {
        let (text, color): (String, Color) = a.isEmergency
            ? (Format.emergencyText[a.emergency ?? ""] ?? "\(a.squawk ?? "") · Emergency", Theme.red)
            : a.military ? ("MILITARY", Theme.amber) : ("LIVE", Theme.green)
        Text(text)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .padding(.horizontal, 7).padding(.vertical, 3)
            .foregroundStyle(color.opacity(0.95))
            .background(color.opacity(0.18), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(color.opacity(0.55)))
            .shadow(color: color.opacity(0.5), radius: 6)
    }

    private func stats(_ a: Aircraft) -> some View {
        let altColor = a.ground ? Theme.muted : Theme.altitudeColor(a.alt)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            stat("Altitude", Format.alt(a), color: altColor)
            stat("Speed", Format.gs(a))
            stat("Climb", Format.vrate(a))
            stat("Heading", Format.track(a))
            stat("Squawk", a.squawk ?? "—")
            stat("Hex", a.displayHex)
        }
    }

    private func stat(_ label: String, _ value: String, color: Color = Theme.text) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(0.6).foregroundStyle(Theme.muted)
            Text(value).font(.system(size: 15, weight: .semibold, design: .monospaced)).foregroundStyle(color)
                .shadow(color: color == Theme.text ? .clear : color.opacity(0.6), radius: 6)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(LinearGradient(colors: [.white.opacity(0.07), .white.opacity(0.02)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.10)))
    }

    @ViewBuilder private func route(_ a: Aircraft) -> some View {
        if let r = store.route(for: a) {
            let progress = progressAlong(r, a)
            VStack(spacing: 10) {
                HStack(alignment: .lastTextBaseline) {
                    VStack(alignment: .leading) {
                        Text(r.origin.code).font(.system(size: 22, weight: .semibold, design: .monospaced))
                        Text(r.origin.city ?? "").font(.system(size: 12)).foregroundStyle(Theme.faint).lineLimit(1)
                    }
                    Spacer()
                    Text(progress.label).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.faint)
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text(r.destination.code).font(.system(size: 22, weight: .semibold, design: .monospaced))
                        Text(r.destination.city ?? "").font(.system(size: 12)).foregroundStyle(Theme.faint).lineLimit(1)
                    }
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.10))
                        Capsule().fill(LinearGradient(colors: [Theme.violet, Theme.cyan], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(6, g.size.width * progress.fraction))
                            .shadow(color: Theme.cyan, radius: 5)
                    }
                }
                .frame(height: 6)
            }
            .padding(14)
            .background(LinearGradient(colors: [Theme.cyan.opacity(0.10), Theme.violet.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.10)))
        } else if store.routeIsLoading(for: a) {
            ProgressView().frame(maxWidth: .infinity)
        }
    }

    private func progressAlong(_ r: Route, _ a: Aircraft) -> (fraction: Double, label: String) {
        guard let o = r.origin.coordinate, let d = r.destination.coordinate else { return (0, "") }
        let done = Geo.distanceNm(o, a.coordinate)
        let togo = Geo.distanceNm(a.coordinate, d)
        let f = min(1, max(0.02, done / max(1, done + togo)))
        if let gs = a.gs, gs > 80, !a.ground {
            let mins = Int((togo / gs * 60).rounded())
            return (f, mins >= 60 ? "\(mins / 60) h \(mins % 60) m left" : "\(mins) min left")
        }
        return (f, "\(Format.number(togo)) nm to go")
    }

    private func actions(_ a: Aircraft) -> some View {
        let saved = watch.isSaved(a)
        return HStack(spacing: 10) {
            Button { store.following.toggle() } label: {
                Text(store.following ? "Following" : "Follow").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(GlowButtonStyle(primary: !store.following))
            Button { saveChoices = watch.candidates(for: a) } label: {
                Label(saved ? "Saved" : "Save", systemImage: saved ? "star.fill" : "star").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(GlowButtonStyle(primary: false))
            .confirmationDialog("Save", isPresented: Binding(get: { !saveChoices.isEmpty }, set: { if !$0 { saveChoices = [] } }), titleVisibility: .hidden) {
                ForEach(saveChoices) { c in
                    Button(c.kind == .flight ? "Save flight \(c.label)" : "Save aircraft \(c.label)") { watch.add(c) }
                }
            } message: {
                Text("Saved aircraft and flights alert you when they take off or land.")
            }
            ShareLink(item: URL(string: "https://ugenethehobo.github.io/contrail/#hex=\(a.hex)&lat=\(a.lat)&lon=\(a.lon)&z=8")!,
                      subject: Text(a.title), message: Text("\(a.title) on Contrail")) {
                Text("Share").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(GlowButtonStyle(primary: false))
        }
    }

    @ViewBuilder private func altitudeChart(_ a: Aircraft) -> some View {
        let pts = store.trails[a.hex] ?? []
        if pts.count >= 2 {
            VStack(alignment: .leading, spacing: 6) {
                Text("ALTITUDE").font(.system(size: 10, weight: .semibold)).tracking(0.6).foregroundStyle(Theme.muted)
                Chart(Array(pts.enumerated()), id: \.offset) { _, p in
                    AreaMark(x: .value("Time", p.time), y: .value("Feet", p.alt))
                        .foregroundStyle(LinearGradient(colors: [Theme.altitudeColor(a.alt).opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.catmullRom)
                    LineMark(x: .value("Time", p.time), y: .value("Feet", p.alt))
                        .foregroundStyle(Theme.altitudeColor(a.alt))
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                }
                .chartXAxis(.hidden)
                .chartYAxis { AxisMarks(position: .trailing) { _ in AxisValueLabel().foregroundStyle(Theme.faint) } }
                .frame(height: 90)
                .shadow(color: Theme.altitudeColor(a.alt).opacity(0.5), radius: 6)
            }
        }
    }

    @ViewBuilder private func photo(_ a: Aircraft) -> some View {
        ZStack(alignment: .bottomTrailing) {
            if let p = store.photo(for: a) {
                AsyncImage(url: p.url) { img in img.resizable().scaledToFill() } placeholder: { ProgressView() }
                    .frame(maxWidth: .infinity).frame(height: 180).clipped()
                if let link = p.link {
                    Link("© \(p.photographer ?? "Planespotters.net")", destination: link)
                        .font(.system(size: 10)).foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 6)).padding(6)
                }
            } else {
                Label("No photo yet", systemImage: "photo").font(.system(size: 12)).foregroundStyle(Theme.faint)
                    .frame(maxWidth: .infinity).frame(height: 120)
            }
        }
        .background(LinearGradient(colors: [Theme.cyan.opacity(0.16), Theme.violet.opacity(0.14)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.10)))
    }

    private func sourceLine(_ a: Aircraft) -> some View {
        let names = a.src.map { id in FeedSource.all.first { $0.id == id }?.name ?? id }
        return TimelineView(.periodic(from: .now, by: 1)) { ctx in
            HStack(spacing: 8) {
                GlowDot(color: Theme.green, size: 7)
                Text("From **\(names.first ?? "unknown")** · \(Format.kind(a.kind)) · \(Format.age(ctx.date.timeIntervalSince1970 * 1000 - a.ts))\(names.count > 1 ? " · seen by \(names.count) sources" : "")")
                    .font(.system(size: 13)).foregroundStyle(Theme.muted)
            }
        }
    }
}

struct GlowButtonStyle: ButtonStyle {
    var primary: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(primary ? Color(hex: 0x06101F) : Theme.text)
            .background(
                Group {
                    if primary { RoundedRectangle(cornerRadius: 14).fill(Theme.accentGradient) }
                    else { RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.06)) }
                }
            )
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(primary ? Theme.cyanHi.opacity(0.8) : .white.opacity(0.12)))
            .shadow(color: primary ? Theme.cyan.opacity(0.45) : .clear, radius: 10)
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}
