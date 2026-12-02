import AppKit
import Combine
import PRPulseCore
import ServiceManagement

@MainActor
final class AppStore: ObservableObject {
    @Published private(set) var pullRequests: [PullRequest] = []
    @Published private(set) var login = ""
    @Published private(set) var isLoading = false
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var lastAttempt: Date?
    /// When the timer will refresh next; shown in the menu bar panel's footer.
    @Published private(set) var nextRefresh: Date?
    /// A pull request whose details the dashboard should show when it appears.
    @Published var detailRequest: String?
    @Published private(set) var errorMessage: String?
    @Published private(set) var warning: String?
    @Published var search = ""
    @Published var filter: PRFilter = .all
    @Published var showDrafts = false {
        didSet { UserDefaults.standard.set(showDrafts, forKey: "showDrafts") }
    }
    @Published private(set) var interval: Int
    @Published private(set) var ghPath: String
    @Published private(set) var host: String
    let isDemo: Bool
    private let notifier: ReadyNotifier?
    private var timerTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var wakeObserver: AnyCancellable?

    init(demo: Bool = false) {
        isDemo = demo
        notifier = demo ? nil : ReadyNotifier()
        let saved = UserDefaults.standard.integer(forKey: "refreshMinutes")
        interval = saved > 0 ? min(120, max(1, saved)) : 5
        ghPath = UserDefaults.standard.string(forKey: "ghPath") ?? ""
        host = UserDefaults.standard.string(forKey: "githubHost") ?? "github.com"
        if let saved = UserDefaults.standard.object(forKey: "showDrafts") as? Bool {
            showDrafts = saved
        } else if let legacy = UserDefaults.standard.string(forKey: "draftFilter") {
            showDrafts = legacy != "Sem drafts"
        }
        if demo {
            login = "raffaelps"
            pullRequests = DemoData.pullRequests
            lastUpdated = .now
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in Task { @MainActor in self?.refresh() } }
        restartTimer()
        if !demo { refresh() }
    }

    var attentionCount: Int { pullRequests.filter(\.needsAttention).count }
    var readyCount: Int { pullRequests.filter { $0.mergeSignal == .success }.count }
    var waitingCount: Int { pullRequests.count - attentionCount - readyCount }
    var scopedPullRequests: [PullRequest] {
        PRQuery(showDrafts: showDrafts).results(in: pullRequests)
    }
    var scopedAttentionCount: Int { scopedPullRequests.filter(\.needsAttention).count }
    var scopedReadyCount: Int { scopedPullRequests.filter { $0.mergeSignal == .success }.count }
    var scopedWaitingCount: Int { scopedPullRequests.count - scopedAttentionCount - scopedReadyCount }
    var filtered: [PullRequest] {
        PRQuery(showDrafts: showDrafts, filter: filter, search: search).results(in: pullRequests)
    }

    func saveSettings(interval: Int, ghPath: String, host: String) {
        let changedAccount = self.host != host || self.ghPath != ghPath
        self.interval = min(120, max(1, interval))
        self.ghPath = ghPath.trimmingCharacters(in: .whitespacesAndNewlines)
        self.host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(self.interval, forKey: "refreshMinutes")
        UserDefaults.standard.set(self.ghPath, forKey: "ghPath")
        UserDefaults.standard.set(self.host, forKey: "githubHost")
        if changedAccount {
            // Invalidate any response from the previous host before displaying a new account.
            refreshTask?.cancel()
            isLoading = false
            pullRequests = []; login = ""; lastUpdated = nil; warning = nil; errorMessage = nil
            // PRs already ready on the new account are a baseline, not news.
            notifier?.reset()
        }
        restartTimer()
        refresh()
    }

    func setReadyAlerts(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: ReadyNotifier.enabledKey)
        if enabled { notifier?.requestAuthorization() }
    }

    func refresh() {
        guard !isLoading else { return }
        if isDemo { lastUpdated = .now; return }
        isLoading = true
        lastAttempt = .now
        let path = ghPath, hostname = host
        refreshTask = Task { [weak self] in
            do {
                let snapshot = try await GHClient(executable: path, host: hostname).fetch()
                guard !Task.isCancelled, let self else { return }
                self.pullRequests = snapshot.pullRequests
                self.notifier?.process(snapshot.pullRequests)
                self.login = snapshot.login
                self.warning = snapshot.warning
                self.lastUpdated = .now
                self.errorMessage = nil
                self.isLoading = false
            } catch {
                guard !Task.isCancelled, let self else { return }
                // Keep the last successful result visible, explicitly marked as outdated.
                self.errorMessage = error.localizedDescription
                self.isLoading = false
            }
        }
    }

    private func restartTimer() {
        timerTask?.cancel()
        let seconds = UInt64(interval * 60)
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.nextRefresh = Date.now.addingTimeInterval(TimeInterval(seconds))
                do { try await Task.sleep(nanoseconds: seconds * 1_000_000_000) }
                catch { return }
                self?.refresh()
            }
        }
    }
}

