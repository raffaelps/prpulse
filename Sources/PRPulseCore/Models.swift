import Foundation

public enum Signal: String, Sendable, Codable {
    case success, failure, pending, neutral, unknown

    public var symbol: String {
        switch self {
        case .success: "checkmark.circle.fill"
        case .failure: "xmark.circle.fill"
        case .pending: "clock.fill"
        case .neutral: "minus.circle"
        case .unknown: "questionmark.circle"
        }
    }
}

public struct Check: Identifiable, Sendable, Codable {
    public let id: String
    public let name: String
    public let signal: Signal
    public let url: URL?

    public init(id: String, name: String, signal: Signal, url: URL? = nil) {
        self.id = id; self.name = name; self.signal = signal; self.url = url
    }

    public static func signal(status: String?, conclusion: String?, state: String?) -> Signal {
        if let state {
            return switch state {
            case "SUCCESS": .success
            case "FAILURE", "ERROR": .failure
            case "PENDING", "EXPECTED": .pending
            default: .unknown
            }
        }
        guard status == "COMPLETED" else { return .pending }
        return switch conclusion {
        case "SUCCESS": .success
        case "NEUTRAL", "SKIPPED": .neutral
        case "FAILURE", "CANCELLED", "TIMED_OUT", "ACTION_REQUIRED", "STARTUP_FAILURE", "STALE": .failure
        default: .unknown
        }
    }
}

public struct Reviewer: Identifiable, Sendable, Codable {
    public var id: String { login }
    public let login: String
    public let state: String

    public init(login: String, state: String) { self.login = login; self.state = state }

    public var signal: Signal {
        switch state {
        case "APPROVED": .success
        case "CHANGES_REQUESTED": .failure
        case "REQUESTED", "PENDING": .pending
        default: .neutral
        }
    }

    public var label: String {
        switch state {
        case "APPROVED": "Aprovou"
        case "CHANGES_REQUESTED": "Pediu alterações"
        case "REQUESTED", "PENDING": "Review solicitado"
        case "DISMISSED": "Review descartado"
        default: "Comentou"
        }
    }
}

public struct PullRequest: Identifiable, Sendable, Codable {
    public let id: String
    public let number: Int
    public let title: String
    public let repository: String
    public let url: URL
    public let updatedAt: Date
    public var isDraft: Bool
    public var reviewDecision: String?
    public var mergeState: String
    public var mergeable: String
    public var checks: [Check]
    public var rollupState: String?
    public var reviewers: [Reviewer]
    public var approvalCount: Int
    public var unresolvedThreads: Int
    public var baseBranch: String
    public var headBranch: String
    public var loadError: String?

    public init(id: String, number: Int, title: String, repository: String, url: URL,
                updatedAt: Date = .now, isDraft: Bool = false, reviewDecision: String? = nil,
                mergeState: String = "UNKNOWN", mergeable: String = "UNKNOWN", checks: [Check] = [],
                rollupState: String? = nil, reviewers: [Reviewer] = [], approvalCount: Int = 0,
                unresolvedThreads: Int = 0, baseBranch: String = "main", headBranch: String = "",
                loadError: String? = nil) {
        self.id = id; self.number = number; self.title = title; self.repository = repository
        self.url = url; self.updatedAt = updatedAt; self.isDraft = isDraft
        self.reviewDecision = reviewDecision; self.mergeState = mergeState; self.mergeable = mergeable
        self.checks = checks; self.rollupState = rollupState; self.reviewers = reviewers
        self.approvalCount = approvalCount; self.unresolvedThreads = unresolvedThreads
        self.baseBranch = baseBranch; self.headBranch = headBranch; self.loadError = loadError
    }

    public var reviewSignal: Signal {
        guard loadError == nil else { return .unknown }
        switch reviewDecision {
        case "APPROVED": return .success
        case "CHANGES_REQUESTED": return .failure
        case "REVIEW_REQUIRED": return .pending
        default: return .neutral
        }
    }

    public var reviewLabel: String {
        guard loadError == nil else { return "Review indisponível" }
        switch reviewDecision {
        case "APPROVED": return "Review aprovado"
        case "CHANGES_REQUESTED": return "Alterações pedidas"
        case "REVIEW_REQUIRED": return approvalCount > 0 ? "\(approvalCount) aprov. · faltam reviews" : "Aguardando review"
        default: return approvalCount > 0 ? "\(approvalCount) aprovação(ões)" : "Sem review obrigatório"
        }
    }

    public var ciSignal: Signal {
        guard loadError == nil else { return .unknown }
        // GitHub's rollup state also counts superseded runs (such as a cancelled older run), so
        // the complete, de-duplicated check list decides; the rollup is only a fallback.
        if checks.isEmpty {
            return switch rollupState {
            case "SUCCESS": .success
            case "FAILURE", "ERROR": .failure
            case "PENDING", "EXPECTED": .pending
            default: .neutral
            }
        }
        if checks.contains(where: { $0.signal == .failure }) { return .failure }
        if checks.contains(where: { $0.signal == .pending }) { return .pending }
        if checks.contains(where: { $0.signal == .unknown }) { return .unknown }
        return checks.allSatisfy { $0.signal == .neutral } ? .neutral : .success
    }

    public var ciLabel: String {
        let failed = checks.filter { $0.signal == .failure }.count
        let pending = checks.filter { $0.signal == .pending }.count
        return switch ciSignal {
        case .failure: failed > 0 ? "\(failed) CI com falha" : "CI com falha"
        case .pending: pending > 0 ? "\(pending) em execução" : "CI pendente"
        case .success: "CI passou"
        case .neutral: checks.isEmpty ? "Sem checks" : "CI ignorado/neutro"
        case .unknown: "CI desconhecido"
        }
    }

    public var mergeSignal: Signal {
        guard loadError == nil else { return .unknown }
        if isDraft { return .neutral }
        if mergeable == "CONFLICTING" || mergeState == "DIRTY" { return .failure }
        switch mergeState {
        case "CLEAN":
            guard mergeable == "MERGEABLE", ciSignal != .unknown else { return .unknown }
            return reviewSignal != .failure && reviewSignal != .pending && ciSignal != .failure
                && ciSignal != .pending && unresolvedThreads == 0 ? .success : .pending
        case "HAS_HOOKS", "BLOCKED", "BEHIND", "UNSTABLE": return .pending
        default: return .unknown
        }
    }

    public var mergeLabel: String {
        guard loadError == nil else { return "Merge indisponível" }
        if isDraft { return "Rascunho" }
        if mergeable == "CONFLICTING" || mergeState == "DIRTY" { return "Conflitos" }
        return switch mergeState {
        case "CLEAN": mergeSignal == .success ? "Pronto para merge" : "Pendências"
        case "BEHIND": "Atualizar branch"
        case "BLOCKED": "Merge bloqueado"
        case "UNSTABLE": "Checks pendentes/falhos"
        case "HAS_HOOKS": "Validar hooks de merge"
        default: "Calculando merge"
        }
    }

    public var needsAttention: Bool {
        loadError != nil || (!isDraft && (ciSignal == .failure || reviewSignal == .failure
            || mergeable == "CONFLICTING" || mergeState == "DIRTY" || unresolvedThreads > 0))
    }

    public var priority: Int {
        if loadError != nil { return 0 }
        if needsAttention { return 1 }
        if mergeSignal == .success { return 2 }
        if isDraft { return 4 }
        return 3
    }
}

public struct Snapshot: Sendable {
    public let login: String
    public let pullRequests: [PullRequest]
    public let warning: String?

    public init(login: String, pullRequests: [PullRequest], warning: String? = nil) {
        self.login = login; self.pullRequests = pullRequests; self.warning = warning
    }
}
