import AppKit
import PRPulseCore
@preconcurrency import UserNotifications

/// Posts a system alert when a pull request becomes ready to merge. Clicking it opens the PR.
@MainActor
final class ReadyNotifier: NSObject {
    static let enabledKey = "notifyReadyToMerge"
    private static let stateKey = "readyToMergeIDs"

    /// UserNotifications needs a real app bundle; `swift run` or the --diagnose path has none.
    private let available = Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    override init() {
        super.init()
        guard available else { return }
        UNUserNotificationCenter.current().delegate = self
        if Self.isEnabled { requestAuthorization() }
    }

    /// True when the user turned PR Pulse notifications off in System Settings.
    static func isBlockedBySystem() async -> Bool {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return false }
        return await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    func requestAuthorization() {
        guard available else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Forget the baseline, e.g. after switching account, so existing ready PRs do not alert.
    func reset() {
        UserDefaults.standard.removeObject(forKey: Self.stateKey)
    }

    func process(_ pullRequests: [PullRequest]) {
        let previous = (UserDefaults.standard.array(forKey: Self.stateKey) as? [String]).map(Set.init)
        let update = ReadyTracker.update(previous: previous, pullRequests: pullRequests)
        UserDefaults.standard.set(update.readyIDs.sorted(), forKey: Self.stateKey)
        guard available, Self.isEnabled else { return }
        for pr in update.newlyReady { post(pr) }
    }

    private func post(_ pr: PullRequest) {
        let content = UNMutableNotificationContent()
        content.title = "Pronto para merge"
        content.subtitle = "\(pr.repository) #\(pr.number)"
        content.body = pr.title
        content.sound = .default
        content.threadIdentifier = "ready-to-merge"
        content.userInfo = ["url": pr.url.absoluteString]
        // One alert per PR: a repeated identifier replaces the older alert instead of stacking.
        let request = UNNotificationRequest(identifier: "ready-\(pr.id)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

extension ReadyNotifier: UNUserNotificationCenterDelegate {
    // The menu bar panel can make the app active; still show the banner.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let link = (response.notification.request.content.userInfo["url"] as? String).flatMap(URL.init(string:))
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier, let link {
            DispatchQueue.main.async { NSWorkspace.shared.open(link) }
        }
        completionHandler()
    }
}
