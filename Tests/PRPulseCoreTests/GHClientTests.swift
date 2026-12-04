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

/// One PR whose rollup lists superseded runs, like a re-run job or a run cancelled by a newer push.
private struct RerunRunner: CommandRunning {
    func run(executable: String, arguments: [String]) async throws -> Data {
        let query = arguments.last ?? ""
        let empty = #"{"nodes":[],"pageInfo":{"hasNextPage":false,"endCursor":null}}"#
        let response: String
        if query.contains("viewer { login }") {
            response = #"{"data":{"viewer":{"login":"tester"}}}"#
        } else if query.contains("search(") {
            response = #"{"data":{"search":{"issueCount":1,"nodes":[{"id":"PR_1","number":7,"title":"Cache","url":"https://github.com/org/repo/pull/7","updatedAt":"2026-12-02T10:00:00Z","isDraft":false,"repository":{"nameWithOwner":"org/repo"}}],"pageInfo":{"hasNextPage":false,"endCursor":null}}}}"#
        } else {
            func run(_ id: String, _ workflow: String, _ name: String, _ conclusion: String?, _ started: String?) -> String {
                let status = conclusion == nil ? "QUEUED" : "COMPLETED"
                let startedAt = started.map { "\"\($0)\"" } ?? "null"
                let result = conclusion.map { "\"\($0)\"" } ?? "null"
                return #"{"id":"\#(id)","name":"\#(name)","status":"\#(status)","conclusion":\#(result),"startedAt":\#(startedAt),"checkSuite":{"workflowRun":{"workflow":{"name":"\#(workflow)"}}}}"#
            }
            let checks = [
                run("1", "Application CI", "Tests", "FAILURE", "2026-12-02T10:00:00Z"),
                run("2", "Application CI", "Tests", "SUCCESS", "2026-12-02T11:00:00Z"),
                run("3", "Application CI", "Lint", "SUCCESS", "2026-12-02T11:00:00Z"),
                run("4", "Application CI", "Lint", "CANCELLED", "2026-12-02T10:00:00Z"),
                run("5", "Application CI", "E2E", "SKIPPED", "2026-12-02T11:00:00Z"),
                run("6", "Nightly", "Tests", "FAILURE", "2026-12-02T09:00:00Z"),
                run("7", "Application CI", "Build", "SUCCESS", "2026-12-02T10:00:00Z"),
                run("8", "Application CI", "Build", nil, nil),
                #"{"id":"9","context":"danger/PreBuild","state":"FAILURE","createdAt":"2026-12-02T10:00:00Z"}"#,
                #"{"id":"10","context":"danger/PreBuild","state":"SUCCESS","createdAt":"2026-12-02T11:00:00Z"}"#
            ].joined(separator: ",")
            response = #"""
            {"data":{"node":{
              "state":"OPEN","isDraft":false,"reviewDecision":"APPROVED","mergeStateStatus":"CLEAN","mergeable":"MERGEABLE","baseRefName":"main","headRefName":"cache",
              "latestReviews":\#(empty),"latestOpinionatedReviews":\#(empty),"reviewRequests":\#(empty),"reviewThreads":\#(empty),
              "commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"PENDING","contexts":{"nodes":[\#(checks)],"pageInfo":{"hasNextPage":false,"endCursor":null}}}}}]}
            }}}
            """#
        }
        return Data(response.utf8)
    }
}

@Test func supersededCheckRunsAreIgnored() async throws {
    let client = try GHClient(executable: "/usr/bin/true", runner: RerunRunner())
    let pr = try #require(try await client.fetch().pullRequests.first)
    try #require(pr.loadError == nil, Comment(rawValue: pr.loadError ?? ""))
    // Tests, Lint, E2E, Nightly/Tests, Build and danger: one entry per check, the newest run.
    #expect(Set(pr.checks.map(\.id)) == ["2", "3", "5", "6", "8", "10"])
    #expect(pr.checks.filter { $0.signal == .failure }.map(\.id) == ["6"])
    #expect(pr.checks.first { $0.id == "8" }?.signal == .pending)
}
