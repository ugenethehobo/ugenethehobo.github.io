import SwiftUI

/// The main screen: a full-bleed map with a slim search pill, a small control column and a floating tab pill.
struct MapScreen: View {
    @Environment(FeedStore.self) private var store
    @Environment(EmergencyWatch.self) private var alerts
    @State private var showLayers = false
    @State private var showAlerts = false
    @State private var showSources = false
    @State private var showSaved = false
    @State private var locateTick = 0
    @State private var detent: PresentationDetent = .height(210)

    var body: some View {
        ZStack {
            AircraftMapView(store: store, revision: store.revision, basemap: store.basemap, weather: store.weather,
                            flyTo: store.flyTo, locateTick: locateTick)
                .ignoresSafeArea()

            VStack(spacing: 10) {
                SearchBar()
                if showLayers {
                    HStack {
                        Spacer()
                        LayersPanel(isPresented: $showLayers)
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)

            controls
            tabPill
        }
        .animation(.easeOut(duration: 0.2), value: showLayers)
        .sheet(isPresented: Binding(get: { store.selectedHex != nil && !showSources && !showSaved && !showAlerts },
                                    set: { if !$0 { store.select(nil) } })) {
            FlightSheet(detent: $detent)
                .presentationDetents([.height(210), .large], selection: $detent)
                .presentationBackgroundInteraction(.enabled(upThrough: .height(210)))
                .presentationBackground(.ultraThinMaterial)
                .presentationCornerRadius(28)
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showSources) { SourcesScreen() }
        .sheet(isPresented: $showSaved) { SavedScreen() }
        .sheet(isPresented: $showAlerts) {
            AlertsScreen { a in
                showAlerts = false
                store.add(a)
                store.select(a.hex, fly: true)
            }
            .presentationDetents([.medium, .large])
            .presentationBackground(.ultraThinMaterial)
        }
    }

    private var controls: some View {
        VStack(spacing: 0) {
            Button { alerts.markSeen(); showAlerts = true } label: {
                Image(systemName: alerts.list.isEmpty ? "bell" : "bell.badge")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(alerts.unseen > 0 ? Theme.red : Theme.text)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .overlay(alignment: .topTrailing) {
                        if !alerts.list.isEmpty {
                            Text("\(alerts.list.count)")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5).frame(minWidth: 16, minHeight: 16)
                                .background(Theme.red, in: Capsule())
                                .shadow(color: Theme.red.opacity(0.7), radius: 6)
                                .offset(x: -4, y: 4)
                        }
                    }
            }
            .accessibilityLabel("Emergencies worldwide, \(alerts.list.count)")
            Button { showLayers.toggle() } label: { icon("square.3.layers.3d", on: showLayers) }
                .accessibilityLabel("Map layers")
            Button { store.weather.toggle() } label: { icon("cloud.rain", on: store.weather) }
                .accessibilityLabel("Weather radar")
            Button { locateTick += 1 } label: { icon("location", on: false) }
                .accessibilityLabel("Show my location")
        }
        .glass(radius: 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .padding(.trailing, 16)
        .offset(y: -40)
    }

    private var tabPill: some View {
        HStack(spacing: 4) {
            tab("map", label: "Map", on: true) { showLayers = false }
            tab("star", label: "Saved", on: false) { showSaved = true }
            tab("antenna.radiowaves.left.and.right", label: "Data sources", on: false) { showSources = true }
        }
        .padding(.horizontal, 6)
        .frame(height: 52)
        .glass(radius: 26)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, 8)
    }

    private func icon(_ name: String, on: Bool) -> some View {
        Image(systemName: name)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(on ? Theme.cyanHi : Theme.text)
            .frame(width: 44, height: 44)
            .background(on ? Theme.cyan.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 14))
            .shadow(color: on ? Theme.cyan.opacity(0.5) : .clear, radius: 8)
            .contentShape(Rectangle())
    }

    private func tab(_ symbol: String, label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(on ? Theme.cyanHi : Theme.muted)
                .frame(width: 48, height: 40)
                .background(on ? Theme.cyan.opacity(0.22) : .clear, in: Capsule())
                .shadow(color: on ? Theme.cyan.opacity(0.45) : .clear, radius: 8)
        }
        .accessibilityLabel(label)
    }
}

/// The slim search pill: search, live count, and the filter menu.
struct SearchBar: View {
    @Environment(FeedStore.self) private var store
    @State private var text = ""
    @State private var results: [Aircraft] = []
    @State private var note: String?
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var store = store
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.muted)
                TextField("Search", text: $text, prompt: Text("Search").foregroundStyle(Theme.faint))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($focused)
                    .onChange(of: text) { _, v in results = store.localMatches(v); note = nil }
                    .onSubmit(submit)
                    .accessibilityLabel("Search flights, registrations or hex codes")
                HStack(spacing: 5) {
                    GlowDot(color: store.okSourceCount > 0 ? Theme.green : Theme.red, size: 6)
                    Text(Format.number(Double(store.visibleCount))).font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.muted)
                }
                Menu {
                    Picker("Show", selection: $store.filter) {
                        ForEach(FeedStore.Filter.allCases) { Text($0.label).tag($0) }
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(store.filter == .all ? Theme.text : Theme.cyanHi)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Filter aircraft")
            }
            .padding(.leading, 14)
            .padding(.trailing, 2)
            .frame(height: 44)
            .glass(radius: 22)

            if focused && (!results.isEmpty || note != nil) {
                VStack(spacing: 0) {
                    ForEach(results) { a in
                        Button { pick(a) } label: {
                            HStack {
                                Text(a.title).font(.system(size: 14, weight: .semibold, design: .monospaced))
                                Spacer()
                                Text([a.reg, a.type, Format.alt(a)].compactMap { $0 }.joined(separator: " · "))
                                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
                            }
                            .padding(.horizontal, 12).frame(height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if let note {
                        Text(note).font(.system(size: 12)).foregroundStyle(Theme.faint).padding(12)
                    }
                }
                .padding(6)
                .glass(radius: 18)
            }
        }
    }

    private func submit() {
        if let first = store.localMatches(text).first { return pick(first) }
        guard text.count >= 2 else { return }
        note = "Searching worldwide…"
        let q = text
        Task {
            let found = await store.searchWorldwide(q)
            results = found
            note = found.isEmpty ? "No live aircraft matches that." : nil
        }
    }

    private func pick(_ a: Aircraft) {
        store.add(a)
        store.select(a.hex, fly: true)
        text = ""
        results = []
        focused = false
    }
}
