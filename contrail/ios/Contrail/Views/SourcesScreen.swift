import SwiftUI

/// Every source with an on/off switch and its live status.
struct SourcesScreen: View {
    @Environment(FeedStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            List {
                Section {
                    row(FeedSource.all.first { $0.kind == .receiver }!)
                    TextField("http://192.168.1.40/tar1090", text: $store.receiverURL)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .font(.system(size: 13, design: .monospaced))
                        .onSubmit { if !store.receiverURL.isEmpty { store.enabled.insert("receiver") } }
                } header: { Text("Your receiver") } footer: {
                    Text("Any readsb, dump1090-fa or tar1090 feeder on your Wi-Fi. Add it when you set one up.")
                }
                Section("Free networks") {
                    ForEach(FeedSource.all.filter { $0.kind != .receiver }) { row($0) }
                }
                Section {
                    Text("ADS-B Exchange, Flightradar24 and FlightAware need paid keys and will appear here when added.")
                        .font(.footnote).foregroundStyle(Theme.faint)
                }
            }
            .scrollContentBackground(.hidden)
            .background(
                ZStack {
                    Theme.ground
                    RadialGradient(colors: [Theme.cyan.opacity(0.22), .clear], center: .topTrailing, startRadius: 0, endRadius: 420)
                    RadialGradient(colors: [Theme.violet.opacity(0.2), .clear], center: .bottomLeading, startRadius: 0, endRadius: 420)
                }
                .ignoresSafeArea()
            )
            .navigationTitle("Data sources")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationBackground(.ultraThinMaterial)
    }

    private func row(_ s: FeedSource) -> some View {
        let on = store.enabled.contains(s.id)
        let st = store.status[s.id]
        let line = !on ? "Off" : st.map { $0.ok ? "\(Format.number(Double($0.count))) aircraft · \($0.ms) ms" : ($0.error ?? "Not reachable") } ?? s.about
        let dot: Color = !on ? .white.opacity(0.2) : st.map { $0.ok ? Theme.green : Theme.red } ?? Theme.amber
        return Toggle(isOn: Binding(get: { on }, set: { v in if v { store.enabled.insert(s.id) } else { store.enabled.remove(s.id) } })) {
            HStack(spacing: 12) {
                GlowDot(color: dot, size: 9)
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.name).font(.system(size: 15, weight: .semibold))
                    Text(line).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.faint).lineLimit(1)
                }
            }
        }
        .tint(Theme.cyan)
        .listRowBackground(Color.white.opacity(0.06))
    }
}
