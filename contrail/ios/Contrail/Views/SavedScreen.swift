import SwiftUI

/// Saved aircraft and flights: add by registration, flight number or hex (checked before saving),
/// see where each one is, and choose which ones alert on take-off and landing.
struct SavedScreen: View {
    @Environment(FeedStore.self) private var store
    @Environment(WatchStore.self) private var watch
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var checking = false
    @State private var message: String?
    @State private var isError = false
    @State private var choices: [WatchItem] = []
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var watch = watch
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 8) {
                        TextField("N29981, UA123 or hex", text: $text)
                            .font(.system(size: 15, design: .monospaced))
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .focused($focused)
                            .onSubmit(submit)
                        Button(action: submit) {
                            if checking { ProgressView() } else { Text("Add").fontWeight(.semibold) }
                        }
                        .disabled(checking || text.trimmingCharacters(in: .whitespaces).count < 2)
                    }
                    if let message {
                        Text(message).font(.system(size: 13)).foregroundStyle(isError ? Theme.red : Theme.muted)
                    }
                    ForEach(choices) { c in
                        Button { save(c) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.label).font(.system(size: 15, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.text)
                                    Text(c.subtitle.isEmpty ? (c.kind == .flight ? "Flight" : "Aircraft") : c.subtitle)
                                        .font(.system(size: 12)).foregroundStyle(Theme.muted)
                                }
                                Spacer()
                                Label("Save", systemImage: "plus").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.cyanHi)
                            }
                        }
                    }
                } header: {
                    Text("Add")
                }
                .listRowBackground(Color.white.opacity(0.06))

                Section {
                    if watch.items.isEmpty {
                        Text("Nothing saved yet. Add a registration, flight number or hex code above, or tap Save on any flight.")
                            .font(.system(size: 13)).foregroundStyle(Theme.muted)
                    }
                    ForEach(watch.items) { w in row(w) }
                        .onDelete { idx in idx.map { watch.items[$0].id }.forEach(watch.remove) }
                } header: {
                    Text("Saved")
                }
                .listRowBackground(Color.white.opacity(0.06))

                Section {
                    Toggle("Notify me when they take off or land", isOn: $watch.notify)
                } footer: {
                    Text("Saved items are checked every minute anywhere in the world (adsb.fi), even when they're not flying now. Alerts arrive while Contrail is open or was used recently. When coverage is lost low and descending, Contrail says the aircraft has probably landed.")
                }
                .listRowBackground(Color.white.opacity(0.06))
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ground.opacity(0.6).ignoresSafeArea())
            .navigationTitle("Saved")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationBackground(.ultraThinMaterial)
    }

    private func row(_ w: WatchItem) -> some View {
        HStack(spacing: 10) {
            GlowDot(color: w.st.phase == .air ? Theme.green : w.st.phase == .ground ? Theme.amber : Theme.faint, size: 8)
            Button { open(w) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Countries.flagPrefix(w.hex) + w.label).font(.system(size: 15, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.text)
                    Text(WatchStore.status(w)).font(.system(size: 12)).foregroundStyle(Theme.muted)
                    if !w.subtitle.isEmpty {
                        Text(w.subtitle).font(.system(size: 11)).foregroundStyle(Theme.faint).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { watch.toggleAlerts(w.id) } label: {
                Image(systemName: w.alerts ? "bell.fill" : "bell.slash")
                    .foregroundStyle(w.alerts ? Theme.cyanHi : Theme.faint)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(w.alerts ? "Alerts on for \(w.label)" : "Alerts off for \(w.label)")
        }
    }

    private func submit() {
        let t = text
        guard !checking, t.trimmingCharacters(in: .whitespaces).count >= 2 else { return }
        checking = true
        message = "Checking…"
        isError = false
        choices = []
        Task {
            let r = await watch.validate(t)
            checking = false
            if let e = r.error { message = e; isError = true; return }
            let fresh = r.candidates.filter { !watch.contains($0) }
            if fresh.isEmpty { message = "Already saved."; return }
            if fresh.count == 1 { save(fresh[0]); text = ""; return }
            choices = fresh
            message = "\(WatchLogic.clean(t)) matches more than one thing. Choose:"
        }
    }

    private func save(_ w: WatchItem) {
        watch.add(w)
        choices.removeAll { $0.id == w.id }
        message = "Saved \(w.label).\(watch.notify ? "" : " Turn on notifications below to hear when it takes off or lands.")"
        isError = false
    }

    private func open(_ w: WatchItem) {
        guard let a = store.aircraft.values.first(where: { w.matches($0) }) else {
            message = "\(w.label) isn't being tracked right now\(w.st.seen.map { " (last seen \(WatchStore.ago($0)))" } ?? "")."
            isError = false
            return
        }
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { store.select(a.hex, fly: true) }
    }
}
