import Foundation
import Testing
@testable import PRPulseCore

private let queryFixtures: [PullRequest] = [
    PullRequest(id: "ready", number: 10, title: "Novos widgets", repository: "org/verse", url: URL(string: "https://github.com")!,
                reviewDecision: "APPROVED", mergeState: "CLEAN", mergeable: "MERGEABLE"),
    PullRequest(id: "failure", number: 20, title: "Corrigir build", repository: "org/health", url: URL(string: "https://github.com")!,
                mergeState: "BLOCKED", checks: [Check(id: "check", name: "Tests", signal: .failure)]),
    PullRequest(id: "draft", number: 42, title: "Refatorar widgets", repository: "org/verse", url: URL(string: "https://github.com")!,
                isDraft: true, loadError: "Sem permissão"),
    PullRequest(id: "waiting", number: 30, title: "Ajustar widgets", repository: "org/verse", url: URL(string: "https://github.com")!,
                reviewDecision: "REVIEW_REQUIRED", mergeState: "BLOCKED", mergeable: "MERGEABLE")
]

@Test func draftsCheckboxIncludesDraftsWithoutRemovingNormalPRs() {
    #expect(PRQuery().results(in: queryFixtures).map(\.id) == ["ready", "failure", "waiting"])
    #expect(PRQuery(showDrafts: true).results(in: queryFixtures).map(\.id) == ["ready", "failure", "draft", "waiting"])
}

@Test func checkboxCombinesWithAttentionAndSearch() {
    let hidden = PRQuery(showDrafts: false, filter: .attention, search: "#42")
    let included = PRQuery(showDrafts: true, filter: .attention, search: "#42")
    #expect(hidden.results(in: queryFixtures).isEmpty)
    #expect(included.results(in: queryFixtures).map(\.id) == ["draft"])
    #expect(PRQuery(filter: .attention).results(in: queryFixtures).map(\.id) == ["failure"])
}

@Test func readyFilterAndRepositorySearchKeepOnlyMatchingReadyPRs() {
    #expect(PRQuery(showDrafts: true, filter: .ready, search: "ORG/VERSE").results(in: queryFixtures).map(\.id) == ["ready"])
    #expect(PRQuery(filter: .ready, search: "org/health").results(in: queryFixtures).isEmpty)
}

@Test func searchTrimsSpacesAndPreservesPriorityOrder() {
    #expect(PRQuery(search: "  WIDGETS  ").results(in: queryFixtures).map(\.id) == ["ready", "waiting"])
    #expect(PRQuery(search: " \n ").results(in: queryFixtures).map(\.id) == ["ready", "failure", "waiting"])
}
