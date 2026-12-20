import SwiftUI

/// Aircraft you starred. Live ones show their altitude; tap to find one on the map.
struct SavedScreen: View {
    @Environment(FeedStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var searching: String?

    var body: some View {
        NavigationStack {
            Group {
                if store.saved.isEmpty {
                    ContentUnavailableView("Nothing saved yet", systemImage: "star",
                                           description: Text("Tap Save on any flight to keep it here."))
                } else {
                    List {
                        ForEach(store.saved.sorted { $0.value < $1.value }, id: \.key) { hex, label in
                            Button { open(hex) } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(label).font(.system(size: 15, weight: .semibold, design: .monospaced))
                                        Text(hex.uppercased()).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.faint)
                                    }
                                    Spacer()
                                    if searching == hex { ProgressView() }
                                    else if let a = store.aircraft[hex] {
                                        Text(Format.alt(a)).font(.system(size: 13, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(Theme.altitudeColor(a.alt))
                                    } else {
                                        Text("Search").font(.system(size: 12)).foregroundStyle(Theme.faint)
                                    }
                                }
                            }
                            .listRowBackground(Color.white.opacity(0.06))
                        }
                        .onDelete { idx in
                            let keys = store.saved.sorted { $0.value < $1.value }.map(\.key)
                            for i in idx { store.saved[keys[i]] = nil }
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Theme.ground.opacity(0.6).ignoresSafeArea())
            .navigationTitle("Saved")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationBackground(.ultraThinMaterial)
    }

    private func open(_ hex: String) {
        if store.aircraft[hex] != nil {
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { store.select(hex, fly: true) }
            return
        }
        searching = hex
        Task {
            let found = await store.searchWorldwide(hex)
            searching = nil
            guard let a = found.first else { return }
            store.add(a)
            dismiss()
            try? await Task.sleep(for: .milliseconds(400))
            store.select(a.hex, fly: true)
        }
    }
}
