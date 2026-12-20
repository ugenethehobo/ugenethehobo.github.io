import Foundation
import Observation
#if canImport(UserNotifications)
import UserNotifications
#endif

/// Watches the whole world for aircraft squawking 7700, 7600 or 7500, using adsb.fi's open data API
/// (free, one request a second, credit adsb.fi). New emergencies raise a local notification when enabled.
@MainActor
@Observable
final class EmergencyWatch {
    nonisolated static let squawks = ["7700", "7600", "7500"]

    nonisolated static func meaning(_ squawk: String?) -> String {
        switch squawk {
        case "7700": return "General emergency"
        case "7600": return "Radio failure"
        case "7500": return "Hijack code"
        default: return "Emergency"
        }
    }

    private(set) var list: [Aircraft] = []
    private(set) var lastCheck: Date?
    private(set) var failed = false
    /// Emergencies the user hasn't looked at yet.
    private(set) var unseen = 0

    var notify = UserDefaults.standard.bool(forKey: "notifyEmergencies") {
        didSet {
            UserDefaults.standard.set(notify, forKey: "notifyEmergencies")
            if notify { Task { await requestPermission() } }
        }
    }

    private var seen: Set<String> = []
    private var firstLoad = true
    private var loop: Task<Void, Never>?

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.check()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    func markSeen() { unseen = 0 }

    func check() async {
        var lists: [[Aircraft]] = []
        var errors = 0
        for (i, sq) in Self.squawks.enumerated() {
            if i > 0 { try? await Task.sleep(for: .milliseconds(1100)) }
            do { lists.append(try await FeedClient.squawk(sq)) } catch { errors += 1 }
        }
        failed = errors == Self.squawks.count
        guard !failed else { return }
        let now = Parsers.merge(lists)
            .filter { Self.squawks.contains($0.squawk ?? "") }
            .sorted { Self.rank($0) < Self.rank($1) }
        let fresh = now.filter { !seen.contains($0.hex) }
        seen = Set(now.map(\.hex))
        list = now
        lastCheck = .now
        if firstLoad {
            firstLoad = false
            unseen = now.count
            return
        }
        unseen += fresh.count
        if notify { fresh.forEach(post) }
    }

    nonisolated private static func rank(_ a: Aircraft) -> Int { squawks.firstIndex(of: a.squawk ?? "") ?? 9 }

    private func requestPermission() async {
        #if canImport(UserNotifications)
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        #endif
    }

    private func post(_ a: Aircraft) {
        #if canImport(UserNotifications)
        let c = UNMutableNotificationContent()
        c.title = "\(a.title) · squawk \(a.squawk ?? "")"
        var body = Self.meaning(a.squawk)
        if let t = a.type { body += " · \(t)" }
        if let alt = a.alt, !a.ground { body += " · \(Int(alt).formatted()) ft" }
        c.body = body
        c.sound = .default
        c.userInfo = ["hex": a.hex]
        let req = UNNotificationRequest(identifier: "emergency-\(a.hex)", content: c, trigger: nil)
        UNUserNotificationCenter.current().add(req)
        #endif
    }
}

#if canImport(UserNotifications)
/// Shows notifications while the app is open and opens the aircraft when one is tapped.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()
    var onOpen: (@MainActor (String) -> Void)?

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .sound, .list] }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let hex = response.notification.request.content.userInfo["hex"] as? String else { return }
        await MainActor.run { onOpen?(hex) }
    }
}
#endif
