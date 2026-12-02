import Foundation

public enum PRFilter: String, CaseIterable, Sendable {
    case all = "Todos", attention = "Atenção", ready = "Prontos"
}

public struct PRQuery: Sendable {
    public var showDrafts: Bool
    public var filter: PRFilter
    public var search: String

    public init(showDrafts: Bool = false, filter: PRFilter = .all, search: String = "") {
        self.showDrafts = showDrafts; self.filter = filter; self.search = search
    }

    public func results(in pullRequests: [PullRequest]) -> [PullRequest] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return pullRequests.filter { pr in
            guard showDrafts || !pr.isDraft else { return false }
            guard term.isEmpty || "\(pr.repository) \(pr.title) #\(pr.number)".localizedCaseInsensitiveContains(term) else { return false }
            switch filter {
            case .all: return true
            case .attention: return pr.needsAttention
            case .ready: return pr.mergeSignal == .success
            }
        }
    }
}
