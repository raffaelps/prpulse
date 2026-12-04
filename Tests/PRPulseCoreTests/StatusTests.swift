import Foundation
import Testing
@testable import PRPulseCore

@Test func noConflictsDoesNotMeanReady() {
    let pr = PullRequest(id: "1", number: 1, title: "PR", repository: "a/b", url: URL(string: "https://github.com/a/b/pull/1")!,
                         reviewDecision: "REVIEW_REQUIRED", mergeState: "BLOCKED", mergeable: "MERGEABLE",
                         checks: [Check(id: "1", name: "CI", signal: .success)], approvalCount: 1)
    #expect(pr.mergeSignal == .pending)
    #expect(pr.reviewSignal == .pending)
    #expect(pr.reviewLabel.contains("faltam reviews"))
}

@Test func draftAndUnknownNeverShowReady() {
    var pr = PullRequest(id: "1", number: 1, title: "PR", repository: "a/b", url: URL(string: "https://github.com")!,
                         isDraft: true, reviewDecision: "APPROVED", mergeState: "CLEAN", mergeable: "MERGEABLE")
    #expect(pr.mergeSignal == .neutral)
    pr.isDraft = false
    pr.mergeState = "UNKNOWN"
    #expect(pr.mergeSignal == .unknown)
    pr.mergeState = "HAS_HOOKS"
    #expect(pr.mergeSignal == .pending)
    pr.mergeState = "CLEAN"
    pr.unresolvedThreads = 1
    #expect(pr.mergeSignal != .success)
    pr.unresolvedThreads = 0
    pr.checks = [Check(id: "unknown", name: "New check type", signal: .unknown)]
    #expect(pr.mergeSignal == .unknown)
    pr.checks = []
    pr.loadError = "Sem permissão"
    #expect(pr.ciSignal == .unknown)
    #expect(pr.mergeSignal == .unknown)
    #expect(pr.reviewSignal == .unknown)
}

@Test(arguments: ["FAILURE", "CANCELLED", "TIMED_OUT", "ACTION_REQUIRED", "STARTUP_FAILURE", "STALE"])
func failingCheckConclusions(conclusion: String) {
    #expect(Check.signal(status: "COMPLETED", conclusion: conclusion, state: nil) == .failure)
}

@Test func pendingAndSkippedChecks() {
    #expect(Check.signal(status: "IN_PROGRESS", conclusion: nil, state: nil) == .pending)
    #expect(Check.signal(status: "QUEUED", conclusion: nil, state: nil) == .pending)
    #expect(Check.signal(status: "COMPLETED", conclusion: "SKIPPED", state: nil) == .neutral)
    #expect(Check.signal(status: "COMPLETED", conclusion: "NEUTRAL", state: nil) == .neutral)
    #expect(Check.signal(status: nil, conclusion: nil, state: "ERROR") == .failure)
    #expect(Check.signal(status: nil, conclusion: nil, state: "PENDING") == .pending)
}

@Test func failureWinsOverPendingAndMissingChecksAreNotGreen() {
    var pr = PullRequest(id: "1", number: 1, title: "PR", repository: "a/b", url: URL(string: "https://github.com")!)
    #expect(pr.ciSignal == .neutral)
    pr.checks = [Check(id: "1", name: "Build", signal: .pending), Check(id: "2", name: "Tests", signal: .failure)]
    #expect(pr.ciSignal == .failure)
    #expect(pr.needsAttention)
    // The rollup state also counts superseded runs, so it only decides when no checks are listed.
    pr.checks = [Check(id: "1", name: "Lint", signal: .success)]
    pr.rollupState = "FAILURE"
    #expect(pr.ciSignal == .success)
    pr.checks = []
    #expect(pr.ciSignal == .failure)
    pr.rollupState = "SUCCESS"
    #expect(pr.ciSignal == .success)
}
