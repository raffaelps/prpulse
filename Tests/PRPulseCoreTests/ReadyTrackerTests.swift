import Foundation
import Testing
@testable import PRPulseCore

private func pr(_ id: String, mergeState: String = "BLOCKED", loadError: String? = nil, isDraft: Bool = false) -> PullRequest {
    PullRequest(id: id, number: 1, title: id, repository: "org/repo", url: URL(string: "https://github.com")!,
                isDraft: isDraft, reviewDecision: "APPROVED", mergeState: mergeState,
                mergeable: mergeState == "CLEAN" ? "MERGEABLE" : "UNKNOWN", loadError: loadError)
}

@Test func firstRefreshOnlyRecordsBaseline() {
    let update = ReadyTracker.update(previous: nil, pullRequests: [pr("a", mergeState: "CLEAN"), pr("b")])
    #expect(update.newlyReady.isEmpty)
    #expect(update.readyIDs == ["a"])
}

@Test func reportsOnlyTransitionsToReady() {
    let update = ReadyTracker.update(previous: ["a"], pullRequests: [
        pr("a", mergeState: "CLEAN"), pr("b", mergeState: "CLEAN"), pr("c"), pr("d", mergeState: "CLEAN", isDraft: true)
    ])
    #expect(update.newlyReady.map(\.id) == ["b"])
    #expect(update.readyIDs == ["a", "b"])
}

@Test func unknownStateKeepsPreviousAnswerAndDoesNotRealert() {
    // Detail failure and GitHub still computing the merge state must not drop a ready PR.
    let unknown = ReadyTracker.update(previous: ["a", "b"], pullRequests: [
        pr("a", mergeState: "CLEAN", loadError: "timeout"), pr("b", mergeState: "UNKNOWN"), pr("c", mergeState: "UNKNOWN")
    ])
    #expect(unknown.newlyReady.isEmpty)
    #expect(unknown.readyIDs == ["a", "b"])
    let back = ReadyTracker.update(previous: unknown.readyIDs, pullRequests: [pr("a", mergeState: "CLEAN"), pr("b", mergeState: "CLEAN")])
    #expect(back.newlyReady.isEmpty)
}

@Test func readyAgainAfterLosingReadinessAlertsAgain() {
    let blocked = ReadyTracker.update(previous: ["a"], pullRequests: [pr("a", mergeState: "BLOCKED")])
    #expect(blocked.readyIDs.isEmpty)
    let ready = ReadyTracker.update(previous: blocked.readyIDs, pullRequests: [pr("a", mergeState: "CLEAN")])
    #expect(ready.newlyReady.map(\.id) == ["a"])
}
