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
