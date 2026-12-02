import Foundation

/// A "done of total" count, drawn as a bar in the menu bar panel.
public struct StatusProgress: Equatable, Sendable {
    public let done: Int
    public let total: Int

    public init(done: Int, total: Int) { self.done = done; self.total = total }

    public var fraction: Double { total > 0 ? min(1, Double(done) / Double(total)) : 0 }
}

extension PullRequest {
    /// Approvals among the reviewers expected to decide. Commenters and dismissed reviews do not count.
    /// `nil` when nobody is expected to review, so the panel shows only the review label.
    public var reviewProgress: StatusProgress? {
        let deciding = reviewers.filter { ["APPROVED", "CHANGES_REQUESTED", "REQUESTED", "PENDING"].contains($0.state) }
        guard loadError == nil, !deciding.isEmpty else { return nil }
        return StatusProgress(done: deciding.filter { $0.state == "APPROVED" }.count, total: deciding.count)
    }

    /// Finished checks that did not fail (passed, skipped or neutral). `nil` without checks.
    public var ciProgress: StatusProgress? {
        guard loadError == nil, !checks.isEmpty else { return nil }
        return StatusProgress(done: checks.filter { $0.signal == .success || $0.signal == .neutral }.count, total: checks.count)
    }
}

/// Pull requests of one repository, in the order they were given.
public struct RepositoryGroup: Identifiable, Sendable {
    public var id: String { repository }
    public let repository: String
    /// The repository name without its owner, unless another group has the same name.
    public let title: String
    public let pullRequests: [PullRequest]
}

public enum RepositoryGrouping {
    /// Groups keep the order of their first pull request, so a priority-sorted list stays priority-sorted.
    public static func groups(_ pullRequests: [PullRequest]) -> [RepositoryGroup] {
        var order: [String] = []
        var members: [String: [PullRequest]] = [:]
        for pr in pullRequests {
            if members[pr.repository] == nil { order.append(pr.repository) }
            members[pr.repository, default: []].append(pr)
        }
        let shortName = { (repository: String) in String(repository.split(separator: "/").last ?? Substring(repository)) }
        var nameCount: [String: Int] = [:]
        for repository in order { nameCount[shortName(repository).lowercased(), default: 0] += 1 }
        return order.map { repository in
            let name = shortName(repository)
            return RepositoryGroup(repository: repository,
                                   title: nameCount[name.lowercased(), default: 0] > 1 ? repository : name,
                                   pullRequests: members[repository] ?? [])
        }
    }
}
