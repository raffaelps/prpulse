import Foundation
import Testing
@testable import PRPulseCore

private actor FixtureRunner: CommandRunning {
    var calls: [String] = []
    let failDetail: Bool
    init(failDetail: Bool = false) { self.failDetail = failDetail }

    func run(executable: String, arguments: [String]) async throws -> Data {
        let query = arguments.last ?? ""
        calls.append(query)
        let response: String
        if query.contains("viewer { login }") {
            response = #"{"data":{"viewer":{"login":"tester"}}}"#
        } else if query.contains("search(") {
            if query.contains("after:") {
                response = #"{"data":{"search":{"issueCount":1,"nodes":[],"pageInfo":{"hasNextPage":false,"endCursor":null}}}}"#
            } else {
                response = #"{"data":{"search":{"issueCount":1,"nodes":[{"id":"PR_1","number":42,"title":"Fix","url":"https://github.com/org/repo/pull/42","updatedAt":"2026-12-02T10:00:00Z","isDraft":false,"repository":{"nameWithOwner":"org/repo"}}],"pageInfo":{"hasNextPage":true,"endCursor":"search-page"}}}}"#
            }
        } else if query.contains("page: reviewThreads") {
            response = #"{"data":{"node":{"page":{"nodes":[{"isResolved":false}],"pageInfo":{"hasNextPage":false,"endCursor":null}}}}}"#
        } else if query.contains("contexts(first:100, after:") {
            response = #"{"data":{"node":{"commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"FAILURE","contexts":{"nodes":[{"id":"bad-check","name":"Tests","status":"COMPLETED","conclusion":"FAILURE","detailsUrl":"https://github.com/org/repo/actions/runs/2"}],"pageInfo":{"hasNextPage":false,"endCursor":null}}}}}]}}}}"#
        } else {
            if failDetail { throw GitHubError.api("Resource not accessible") }
            response = #"""
            {"data":{"node":{
              "state":"OPEN","isDraft":false,"reviewDecision":"REVIEW_REQUIRED","mergeStateStatus":"BLOCKED","mergeable":"MERGEABLE","baseRefName":"main","headRefName":"fix",
              "latestReviews":{"nodes":[{"state":"COMMENTED","author":{"login":"alice"}},{"state":"COMMENTED","author":{"login":"bot"}}],"pageInfo":{"hasNextPage":false,"endCursor":null}},
              "latestOpinionatedReviews":{"nodes":[{"state":"APPROVED","author":{"login":"alice"}}],"pageInfo":{"hasNextPage":false,"endCursor":null}},
              "reviewRequests":{"nodes":[{"requestedReviewer":{"login":"alice"}},{"requestedReviewer":{"slug":"mobile"}}],"pageInfo":{"hasNextPage":false,"endCursor":null}},
              "reviewThreads":{"nodes":[{"isResolved":true}],"pageInfo":{"hasNextPage":true,"endCursor":"threads-page"}},
              "commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"FAILURE","contexts":{"nodes":[{"id":"good-check","name":"Lint","status":"COMPLETED","conclusion":"SUCCESS"}],"pageInfo":{"hasNextPage":true,"endCursor":"checks-page"}}}}}]}
            }}}
            """#
        }
        return Data(response.utf8)
    }
}

@Test func fetchPaginatesAndKeepsAuthoritativeDecisions() async throws {
    let runner = FixtureRunner()
    let client = try GHClient(executable: "/usr/bin/true", runner: runner)
    let snapshot = try await client.fetch()
    let pr = try #require(snapshot.pullRequests.first)
    try #require(pr.loadError == nil, Comment(rawValue: pr.loadError ?? ""))
    #expect(snapshot.login == "tester")
    #expect(pr.approvalCount == 1)
    #expect(pr.reviewSignal == .pending)
    #expect(pr.reviewers.first { $0.login == "alice" }?.state == "REQUESTED")
    #expect(pr.reviewers.contains { $0.login == "team/mobile" })
    #expect(pr.reviewers.contains { $0.login == "bot" && $0.state == "COMMENTED" })
    #expect(pr.unresolvedThreads == 1)
    #expect(pr.checks.count == 2)
    #expect(pr.checks.first?.signal == .failure)
    #expect(pr.ciSignal == .failure)
    #expect(pr.mergeSignal == .pending)
    let calls = await runner.calls
    #expect(calls.count == 6)
    #expect(calls.contains { $0.contains("author:tester") })
}

@Test func detailErrorsDoNotHidePRs() async throws {
    let client = try GHClient(executable: "/usr/bin/true", runner: FixtureRunner(failDetail: true))
    let snapshot = try await client.fetch()
    let pr = try #require(snapshot.pullRequests.first)
    #expect(pr.number == 42)
    #expect(pr.loadError != nil)
    #expect(pr.mergeSignal == .unknown)
    #expect(pr.needsAttention)
    #expect(snapshot.warning != nil)
}

@Test func commandRunnerHandlesLargeOutputAndErrors() async throws {
    let runner = ProcessRunner()
    let data = try await runner.run(executable: "/usr/bin/seq", arguments: ["1", "30000"])
    #expect(data.count > 65_536)
    do {
        _ = try await runner.run(executable: "/usr/bin/false", arguments: [])
        Issue.record("Should throw on command failure")
    } catch { #expect(error is GitHubError) }
}

/// One PR whose detail returns the given rollup, to exercise how superseded runs are dropped.
private struct RollupRunner: CommandRunning {
    let rollup: String
    let checks: [String]

    func run(executable: String, arguments: [String]) async throws -> Data {
        let query = arguments.last ?? ""
        let empty = #"{"nodes":[],"pageInfo":{"hasNextPage":false,"endCursor":null}}"#
        let response: String
        if query.contains("viewer { login }") {
            response = #"{"data":{"viewer":{"login":"tester"}}}"#
        } else if query.contains("search(") {
            response = #"{"data":{"search":{"issueCount":1,"nodes":[{"id":"PR_1","number":7,"title":"Cache","url":"https://github.com/org/repo/pull/7","updatedAt":"2026-12-02T10:00:00Z","isDraft":false,"repository":{"nameWithOwner":"org/repo"}}],"pageInfo":{"hasNextPage":false,"endCursor":null}}}}"#
        } else {
            response = #"""
            {"data":{"node":{
              "state":"OPEN","isDraft":false,"reviewDecision":"APPROVED","mergeStateStatus":"CLEAN","mergeable":"MERGEABLE","baseRefName":"main","headRefName":"cache",
              "latestReviews":\#(empty),"latestOpinionatedReviews":\#(empty),"reviewRequests":\#(empty),"reviewThreads":\#(empty),
              "commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"\#(rollup)","contexts":{"nodes":[\#(checks.joined(separator: ","))],"pageInfo":{"hasNextPage":false,"endCursor":null}}}}}]}
            }}}
            """#
        }
        return Data(response.utf8)
    }

    func pullRequest() async throws -> PullRequest {
        let client = try GHClient(executable: "/usr/bin/true", runner: self)
        let pr = try #require(try await client.fetch().pullRequests.first)
        try #require(pr.loadError == nil, Comment(rawValue: pr.loadError ?? ""))
        return pr
    }
}

/// A GitHub Actions job as the rollup returns it; `run` is the workflow run's database id.
private func job(_ id: String, _ workflow: String, _ name: String, _ conclusion: String?, _ started: String?,
                 run: Int? = nil, event: String = "pull_request") -> String {
    let status = conclusion == nil ? "QUEUED" : "COMPLETED"
    let startedAt = started.map { "\"\($0)\"" } ?? "null"
    let result = conclusion.map { "\"\($0)\"" } ?? "null"
    let runID = run.map(String.init) ?? "null"
    return #"{"id":"\#(id)","name":"\#(name)","status":"\#(status)","conclusion":\#(result),"startedAt":\#(startedAt),"checkSuite":{"workflowRun":{"databaseId":\#(runID),"event":"\#(event)","workflow":{"name":"\#(workflow)"}}}}"#
}

private func status(_ id: String, _ context: String, _ state: String, _ created: String) -> String {
    #"{"id":"\#(id)","context":"\#(context)","state":"\#(state)","createdAt":"\#(created)"}"#
}

@Test func reRunJobsKeepOnlyTheirNewestAttempt() async throws {
    let pr = try await RollupRunner(rollup: "PENDING", checks: [
        job("1", "Application CI", "Tests", "FAILURE", "2026-12-02T10:00:00Z", run: 1),
        job("2", "Application CI", "Tests", "SUCCESS", "2026-12-02T11:00:00Z", run: 1),
        job("3", "Application CI", "Lint", "SUCCESS", "2026-12-02T11:00:00Z", run: 1),
        job("4", "Application CI", "Lint", "CANCELLED", "2026-12-02T10:00:00Z", run: 1),
        job("5", "Application CI", "E2E", "SKIPPED", "2026-12-02T11:00:00Z", run: 1),
        job("6", "Nightly", "Tests", "FAILURE", "2026-12-02T09:00:00Z", run: 2),
        job("7", "Application CI", "Build", "SUCCESS", "2026-12-02T10:00:00Z", run: 1),
        job("8", "Application CI", "Build", nil, nil, run: 1),
        status("9", "danger/PreBuild", "FAILURE", "2026-12-02T10:00:00Z"),
        status("10", "danger/PreBuild", "SUCCESS", "2026-12-02T11:00:00Z")
    ]).pullRequest()
    // Tests, Lint, E2E, Nightly/Tests, Build and danger: one entry per check, the newest run.
    #expect(Set(pr.checks.map(\.id)) == ["2", "3", "5", "6", "8", "10"])
    #expect(pr.checks.filter { $0.signal == .failure }.map(\.id) == ["6"])
    #expect(pr.checks.first { $0.id == "8" }?.signal == .pending)
}

/// The rollup of a real PR: a first "Application CI" run was cancelled and a second one passed.
/// GitHub's page shows 15 checks (10 passed, 5 skipped) while the rollup state stays FAILURE.
@Test func cancelledOlderWorkflowRunIsIgnored() async throws {
    let ci = "Application CI", ai = "AI Code Review"
    let pr = try await RollupRunner(rollup: "FAILURE", checks: [
        job("1", ci, "Configure runner", "CANCELLED", "2026-12-04T14:18:11Z", run: 100),
        job("2", ai, "pr-agent", "SKIPPED", "2026-12-04T14:18:12Z", run: 200),
        job("3", "JIRA validator", "validate", "SKIPPED", "2026-12-04T14:18:17Z", run: 300),
        job("4", ai, "pr-agent / pr-agent", "SUCCESS", "2026-12-04T14:18:39Z", run: 201),
        job("5", ci, "Configure runner", "SUCCESS", "2026-12-04T14:19:35Z", run: 101),
        job("6", ci, "Configure environment", "CANCELLED", "2026-12-04T14:18:23Z", run: 100),
        job("7", ci, "Configure environment", "SUCCESS", "2026-12-04T15:37:46Z", run: 101),
        job("8", ci, "Execute danger", "CANCELLED", "2026-12-04T14:18:23Z", run: 100),
        job("9", ci, "Execute danger", "SUCCESS", "2026-12-04T15:47:46Z", run: 101),
        job("10", ci, "Execute core tests", "SKIPPED", "2026-12-04T14:18:23Z", run: 100),
        job("11", ci, "Execute core tests / Check core tests", "SUCCESS", "2026-12-04T15:55:29Z", run: 101),
        job("12", ci, "Execute core tests / Core SPM: ${{ matrix.module }}", "SKIPPED", "2026-12-04T15:56:50Z", run: 101),
        job("13", ci, "Execute core tests / Result", "SUCCESS", "2026-12-04T15:57:04Z", run: 101),
        job("14", ci, "Execute feature tests", "SKIPPED", "2026-12-04T14:18:23Z", run: 100),
        job("15", ci, "Execute feature tests / Check feature tests to execute", "SUCCESS", "2026-12-04T15:56:50Z", run: 101),
        job("16", ci, "Execute feature tests / Execute feature tests for ${{ matrix.feature }}", "SKIPPED", "2026-12-04T15:58:05Z", run: 101),
        job("17", ci, "Execute feature tests / Result", "SUCCESS", "2026-12-04T15:58:19Z", run: 101),
        job("18", ci, "Check UI test file changes", "CANCELLED", "2026-12-04T14:18:23Z", run: 100),
        job("19", ci, "Check UI test file changes", "SKIPPED", "2026-12-04T15:55:28Z", run: 101),
        job("20", ci, "Execute e2e tests", "SKIPPED", "2026-12-04T14:18:23Z", run: 100),
        job("21", ci, "Execute e2e tests", "SKIPPED", "2026-12-04T15:55:28Z", run: 101),
        job("22", ci, "Clean environment", "SUCCESS", "2026-12-04T15:58:23Z", run: 101),
        status("23", "danger/PreBuild", "SUCCESS", "2026-12-04T15:55:06Z")
    ]).pullRequest()
    #expect(pr.checks.count == 15)
    #expect(pr.checks.filter { $0.signal == .success }.count == 10)
    #expect(pr.checks.filter { $0.signal == .neutral }.count == 5)
    #expect(pr.ciSignal == .success)
    #expect(pr.ciProgress == StatusProgress(done: 15, total: 15))
    #expect(!pr.needsAttention)
}
