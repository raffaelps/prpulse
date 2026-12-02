import Foundation

/// Detects pull requests that have just become ready to merge between two refreshes.
public enum ReadyTracker {
    public struct Update: Sendable {
        /// PRs that were not ready in the previous state and are ready now.
        public let newlyReady: [PullRequest]
        /// The state to keep for the next refresh.
        public let readyIDs: Set<String>
    }

    /// - Parameter previous: IDs considered ready after the last refresh, or `nil` when there is no
    ///   baseline yet (first run or a different account). Without a baseline nothing is reported, so
    ///   PRs that were already ready never produce an alert.
    public static func update(previous: Set<String>?, pullRequests: [PullRequest]) -> Update {
        var ready = Set<String>()
        for pr in pullRequests {
            switch pr.mergeSignal {
            case .success:
                ready.insert(pr.id)
            case .unknown:
                // Missing details or a merge state GitHub is still computing say nothing new:
                // keep the previous answer so the PR is not reported again when it comes back.
                if previous?.contains(pr.id) == true { ready.insert(pr.id) }
            default:
                break
            }
        }
        guard let previous else { return Update(newlyReady: [], readyIDs: ready) }
        let newlyReady = pullRequests.filter { ready.contains($0.id) && !previous.contains($0.id) }
        return Update(newlyReady: newlyReady, readyIDs: ready)
    }
}
