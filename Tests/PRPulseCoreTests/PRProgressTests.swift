import Foundation
import Testing
@testable import PRPulseCore

private func pr(_ id: String, repository: String, reviewers: [Reviewer] = [], checks: [Check] = [],
                loadError: String? = nil) -> PullRequest {
    PullRequest(id: id, number: 1, title: id, repository: repository, url: URL(string: "https://github.com")!,
                checks: checks, reviewers: reviewers, loadError: loadError)
}

@Test func reviewProgressCountsOnlyDecidingReviewers() {
    let reviewed = pr("a", repository: "org/app", reviewers: [
        Reviewer(login: "ana", state: "APPROVED"),
        Reviewer(login: "bia", state: "REQUESTED"),
        Reviewer(login: "caio", state: "COMMENTED"),
        Reviewer(login: "dani", state: "DISMISSED")
    ])
    #expect(reviewed.reviewProgress == StatusProgress(done: 1, total: 2))
    #expect(reviewed.reviewProgress?.fraction == 0.5)
    #expect(pr("b", repository: "org/app", reviewers: [Reviewer(login: "caio", state: "COMMENTED")]).reviewProgress == nil)
    #expect(pr("c", repository: "org/app").reviewProgress == nil)
}

@Test func ciProgressTreatsNeutralAsDoneAndPendingAsNotDone() {
    let checks = [Check(id: "1", name: "a", signal: .success), Check(id: "2", name: "b", signal: .neutral),
                  Check(id: "3", name: "c", signal: .pending), Check(id: "4", name: "d", signal: .failure)]
    #expect(pr("a", repository: "org/app", checks: checks).ciProgress == StatusProgress(done: 2, total: 4))
    #expect(pr("b", repository: "org/app").ciProgress == nil)
    #expect(pr("c", repository: "org/app", checks: checks, loadError: "x").ciProgress == nil)
}

@Test func groupsKeepFirstAppearanceOrderAndDisambiguateSameNames() {
    let groups = RepositoryGrouping.groups([
        pr("1", repository: "me/web"), pr("2", repository: "me/app"),
        pr("3", repository: "me/web"), pr("4", repository: "team/app")
    ])
    #expect(groups.map(\.repository) == ["me/web", "me/app", "team/app"])
    #expect(groups.map(\.title) == ["web", "me/app", "team/app"])
    #expect(groups[0].pullRequests.map(\.id) == ["1", "3"])
    #expect(RepositoryGrouping.groups([]).isEmpty)
}
