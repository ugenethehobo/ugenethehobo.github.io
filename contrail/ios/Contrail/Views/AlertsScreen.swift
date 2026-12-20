import SwiftUI

/// Every aircraft in the world squawking an emergency code right now, with the notification switch.
struct AlertsScreen: View {
    @Environment(EmergencyWatch.self) private var alerts
    @Environment(\.dismiss) private var dismiss
    var open: (Aircraft) -> Void

    var body: some View {
        @Bindable var alerts = alerts
        NavigationStack {
            List {
                Section {
                    if alerts.list.isEmpty {
                        Text(alerts.failed ? "Couldn't reach adsb.fi. Trying again in a minute."
                                           : alerts.lastCheck == nil ? "Checking…" : "No aircraft are squawking an emergency right now.")
                            .font(.system(size: 14)).foregroundStyle(Theme.muted)
                    }
                    ForEach(alerts.list) { a in
                        Button { open(a) } label: { row(a) }
                    }
                } footer: {
                    Text("Squawk 7700 is a general emergency, 7600 a radio failure and 7500 a hijack code. Codes are sometimes set by mistake. Data from adsb.fi, checked every minute.")
                }
                .listRowBackground(Color.white.opacity(0.06))

                Section {
                    Toggle("Notify me of new emergencies", isOn: $alerts.notify)
                } footer: {
                    Text("Notifications arrive while Contrail is open or was used recently. iOS may pause checks when the app has been closed for a while.")
                }
                .listRowBackground(Color.white.opacity(0.06))
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Emergencies")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { alerts.markSeen() }
        }
    }

    private func row(_ a: Aircraft) -> some View {
        HStack(spacing: 12) {
            Text(a.squawk ?? "")
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(.white)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Theme.red.opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
                .shadow(color: Theme.red.opacity(0.6), radius: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(Countries.flagPrefix(a.hex) + a.title).font(.system(size: 15, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.text)
                Text([EmergencyWatch.meaning(a.squawk), a.type].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
            Spacer()
            Text(Format.alt(a)).font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.altitudeColor(a.alt))
        }
        .padding(.vertical, 2)
    }
}
