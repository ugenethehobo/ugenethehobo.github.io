import SwiftUI
import UserNotifications

@main
struct ContrailApp: App {
    @State private var store = FeedStore()
    @State private var alerts = EmergencyWatch()

    init() {
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
    }

    var body: some Scene {
        WindowGroup {
            MapScreen()
                .environment(store)
                .environment(alerts)
                .preferredColorScheme(.dark)
                .tint(Theme.cyan)
                .onAppear {
                    store.start()
                    alerts.start()
                    NotificationRouter.shared.onOpen = { hex in
                        if let a = alerts.list.first(where: { $0.hex == hex }) { store.add(a) }
                        store.select(hex, fly: true)
                    }
                }
        }
    }
}
