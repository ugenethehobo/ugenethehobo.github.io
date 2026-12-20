import SwiftUI
import UserNotifications

@main
struct ContrailApp: App {
    @State private var store: FeedStore
    @State private var alerts = EmergencyWatch()
    @State private var watch: WatchStore

    init() {
        let feed = FeedStore()
        _store = State(initialValue: feed)
        _watch = State(initialValue: WatchStore(feed: feed))
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
    }

    var body: some Scene {
        WindowGroup {
            MapScreen()
                .environment(store)
                .environment(alerts)
                .environment(watch)
                .preferredColorScheme(.dark)
                .tint(Theme.cyan)
                .onAppear {
                    store.start()
                    alerts.start()
                    watch.start()
                    NotificationRouter.shared.onOpen = { hex in
                        if let a = alerts.list.first(where: { $0.hex == hex }) { store.add(a) }
                        if store.aircraft[hex] == nil, let w = watch.items.first(where: { $0.st.hex == hex }), let lat = w.st.lat, let lon = w.st.lon {
                            store.add(Aircraft(hex: hex, flight: w.st.flight, lat: lat, lon: lon, alt: w.st.alt, ground: w.st.phase == .ground,
                                               military: false, ts: (w.st.seen ?? .now).timeIntervalSince1970 * 1000, src: ["adsbfi"]))
                        }
                        store.select(hex, fly: true)
                    }
                }
        }
    }
}
