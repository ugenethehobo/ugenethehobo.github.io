import Foundation

/// adsb.fi refuses more than about one request a second from one address. Every adsb.fi request the app
/// makes (map tiles, saved-item checks, emergency checks) waits its turn here, 1.25 s apart.
actor FiPacer {
    static let shared = FiPacer()
    static let gap: TimeInterval = 1.25
    private var next = Date.distantPast

    func turn() async {
        let now = Date()
        let slot = max(now, next)
        next = slot.addingTimeInterval(Self.gap)
        let wait = slot.timeIntervalSince(now)
        if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
    }

    /// After a refusal, hold everyone back for a while.
    func backOff(_ seconds: TimeInterval) {
        next = max(next, Date().addingTimeInterval(seconds))
    }
}
