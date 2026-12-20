import SwiftUI

@main
struct ContrailApp: App {
    @State private var store = FeedStore()

    var body: some Scene {
        WindowGroup {
            MapScreen()
                .environment(store)
                .preferredColorScheme(.dark)
                .tint(Theme.cyan)
                .onAppear { store.start() }
        }
    }
}
