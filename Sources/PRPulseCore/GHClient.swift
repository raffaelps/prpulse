import Foundation
import Darwin

public enum GitHubError: LocalizedError, Sendable {
    case missingCLI, command(String), timeout, api(String), invalidHost

    public var errorDescription: String? {
        switch self {
        case .missingCLI: "gh não encontrado. Instale com brew install gh ou informe o caminho nos ajustes."
        case .timeout: "O GitHub demorou para responder. Tente atualizar novamente."
        case .invalidHost: "Informe apenas o hostname do GitHub, por exemplo github.com."
        case .command(let message): "Falha ao consultar o gh. \(message)"
        case .api(let message): "GitHub: \(message)"
        }
    }
}

public protocol CommandRunning: Sendable {
    func run(executable: String, arguments: [String]) async throws -> Data
}

public struct ProcessRunner: CommandRunning {
    public init() {}

    public func run(executable: String, arguments: [String]) async throws -> Data {
        try await Task.detached(priority: .utility) {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: folder) }
            let outputURL = folder.appendingPathComponent("output")
            let errorURL = folder.appendingPathComponent("error")
            FileManager.default.createFile(atPath: outputURL.path, contents: nil, attributes: [.posixPermissions: 0o600])
            FileManager.default.createFile(atPath: errorURL.path, contents: nil, attributes: [.posixPermissions: 0o600])
            let output = try FileHandle(forWritingTo: outputURL)
            let error = try FileHandle(forWritingTo: errorURL)
            defer { try? output.close(); try? error.close() }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            var environment = ProcessInfo.processInfo.environment
            environment["GH_PROMPT_DISABLED"] = "1"
            environment["GH_PAGER"] = "cat"
            environment["GH_HTTP_TIMEOUT"] = "30"
            process.environment = environment
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = output
            process.standardError = error
            // Output goes to private files so a full pipe cannot deadlock a large response.
            try process.run()
            let watchdog = DispatchWorkItem {
                if process.isRunning { process.terminate() }
            }
            let killer = DispatchWorkItem {
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 40, execute: watchdog)
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 42, execute: killer)
            process.waitUntilExit()
            watchdog.cancel(); killer.cancel()
            if process.terminationReason == .uncaughtSignal { throw GitHubError.timeout }
            guard process.terminationStatus == 0 else {
                let message = String(decoding: try Data(contentsOf: errorURL), as: UTF8.self)
                throw GitHubError.command(String(message.prefix(1_200)).trimmingCharacters(in: .whitespacesAndNewlines))
            }
            return try Data(contentsOf: outputURL)
        }.value
    }
}

public struct GHClient: Sendable {
    private let runner: any CommandRunning
    private let executable: String
    private let host: String

    public init(executable: String = "", host: String = "github.com", runner: any CommandRunning = ProcessRunner()) throws {
        guard !host.isEmpty, host.range(of: #"^[A-Za-z0-9][A-Za-z0-9.-]*$"#, options: .regularExpression) != nil else {
            throw GitHubError.invalidHost
        }
        self.host = host
        self.runner = runner
        if !executable.isEmpty {
            guard FileManager.default.isExecutableFile(atPath: executable) else { throw GitHubError.missingCLI }
            self.executable = executable
        } else {
            guard let resolved = Self.detectExecutable() else { throw GitHubError.missingCLI }
            self.executable = resolved
        }
    }

    public static func detectExecutable() -> String? {
        let path = ProcessInfo.processInfo.environment["PATH", default: ""].split(separator: ":").map { "\($0)/gh" }
        return (["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/usr/bin/gh"] + path)
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    public func fetch() async throws -> Snapshot {
        let viewer: ViewerResponse = try await query("query { viewer { login } }")
        var references: [Reference] = []
        var cursor: String?
        var capped = false
        repeat {
            let search = "is:pr is:open author:\(viewer.viewer.login) sort:updated-desc"
            let response: SearchResponse = try await query("""
            query { search(type: ISSUE, query: \(quoted(search)), first: 100\(after(cursor))) {
              issueCount pageInfo { hasNextPage endCursor }
              nodes { ... on PullRequest { id number title url updatedAt isDraft repository { nameWithOwner } } }
            } }
            """)
            references += response.search.nodes
            cursor = response.search.pageInfo.hasNextPage ? response.search.pageInfo.endCursor : nil
            if references.count >= 1_000 {
                capped = response.search.issueCount > references.count
                break
            }
        } while cursor != nil

        var results: [PullRequest] = []
        // Bound concurrency to avoid flooding gh processes or GitHub's secondary rate limits.
        for start in stride(from: 0, to: references.count, by: 4) {
            let batch = Array(references[start..<min(start + 4, references.count)])
            let fetched = await withTaskGroup(of: PullRequest?.self) { group in
                for reference in batch {
                    group.addTask {
                        do { return try await detail(reference) }
                        catch { return reference.model(error: error.localizedDescription) }
                    }
                }
                var values: [PullRequest] = []
                for await value in group { if let value { values.append(value) } }
                return values
            }
            results += fetched
        }
        results.sort { $0.priority == $1.priority ? $0.updatedAt > $1.updatedAt : $0.priority < $1.priority }
        let failures = results.filter { $0.loadError != nil }.count
        var warnings: [String] = []
        if capped { warnings.append("A busca do GitHub está limitada a 1.000 PRs.") }
        if failures > 0 { warnings.append("Não foi possível obter detalhes de \(failures) PR(s).") }
        return Snapshot(login: viewer.viewer.login, pullRequests: results,
                        warning: warnings.isEmpty ? nil : warnings.joined(separator: " "))
    }

    private func detail(_ reference: Reference) async throws -> PullRequest? {
        let response: NodeResponse<Detail> = try await query("""
        query { node(id: \(quoted(reference.id))) { ... on PullRequest {
          state isDraft reviewDecision mergeStateStatus mergeable baseRefName headRefName
          latestReviews(first:100) { \(Self.reviewFields) }
          latestOpinionatedReviews(first:100) { \(Self.reviewFields) }
          reviewRequests(first:100) { \(Self.requestFields) }
          reviewThreads(first:100) { \(Self.threadFields) }
          commits(last:1) { nodes { commit { statusCheckRollup {
            state contexts(first:100) { \(Self.checkFields) }
          } } } }
        } } }
        """)
        guard let raw = response.node else { throw GitHubError.api("PR não está mais acessível.") }
        guard raw.state == "OPEN" else { return nil }

        let reviews: [RawReview] = try await pages(raw.latestReviews, id: reference.id, field: "latestReviews", fields: Self.reviewFields)
        let opinions: [RawReview] = try await pages(raw.latestOpinionatedReviews, id: reference.id, field: "latestOpinionatedReviews", fields: Self.reviewFields)
        let requests: [ReviewRequest] = try await pages(raw.reviewRequests, id: reference.id, field: "reviewRequests", fields: Self.requestFields)
        let threads: [ReviewThread] = try await pages(raw.reviewThreads, id: reference.id, field: "reviewThreads", fields: Self.threadFields)
        let rollup = raw.commits.nodes.first?.commit.statusCheckRollup
        var contexts = rollup?.contexts.nodes ?? []
        var info = rollup?.contexts.pageInfo
        while info?.hasNextPage == true, let cursor = info?.endCursor {
            let next: NodeResponse<CommitContainer> = try await query("""
            query { node(id:\(quoted(reference.id))) { ... on PullRequest {
              commits(last:1) { nodes { commit { statusCheckRollup {
                state contexts(first:100, after:\(quoted(cursor))) { \(Self.checkFields) }
              } } } }
            } } }
            """)
            guard let page = next.node?.commits.nodes.first?.commit.statusCheckRollup?.contexts else {
                throw GitHubError.api("Os checks mudaram durante a consulta. Atualize novamente.")
            }
            contexts += page.nodes; info = page.pageInfo
        }

        var reviewers = Dictionary(reviews.compactMap { review in
            review.author.map { ($0.login, Reviewer(login: $0.login, state: review.state)) }
        }, uniquingKeysWith: { _, latest in latest })
        // A comment after an approval must not erase that user's approving opinion.
        for opinion in opinions {
            if let login = opinion.author?.login { reviewers[login] = Reviewer(login: login, state: opinion.state) }
        }
        for request in requests {
            if let name = request.requestedReviewer?.name {
                // Re-requested reviews must remain visible even when an older approval exists.
                reviewers[name] = Reviewer(login: name, state: "REQUESTED")
            }
        }
        var model = reference.model()
        model.isDraft = raw.isDraft; model.reviewDecision = raw.reviewDecision
        model.mergeState = raw.mergeStateStatus; model.mergeable = raw.mergeable
        model.headBranch = raw.headRefName; model.baseBranch = raw.baseRefName
        model.checks = RawCheck.latest(contexts).map { $0.model }.sorted {
            let order: [Signal: Int] = [.failure: 0, .pending: 1, .unknown: 2, .success: 3, .neutral: 4]
            return order[$0.signal, default: 5] < order[$1.signal, default: 5]
        }
        model.rollupState = rollup?.state
        model.reviewers = reviewers.values.sorted { $0.login.localizedCaseInsensitiveCompare($1.login) == .orderedAscending }
        model.approvalCount = opinions.filter { $0.state == "APPROVED" }.count
        model.unresolvedThreads = threads.filter { !$0.isResolved }.count
        return model
    }

    private func pages<T: Decodable & Sendable>(_ initial: Connection<T>, id: String, field: String, fields: String) async throws -> [T] {
        var values = initial.nodes
        var page = initial.pageInfo
        while page.hasNextPage, let cursor = page.endCursor {
            let response: NodeResponse<PageField<T>> = try await query("""
            query { node(id:\(quoted(id))) { ... on PullRequest {
              page: \(field)(first:100, after:\(quoted(cursor))) { \(fields) }
            } } }
            """)
            guard let next = response.node?.page else { throw GitHubError.api("PR não está mais acessível.") }
            values += next.nodes; page = next.pageInfo
        }
        return values
    }

    private func query<T: Decodable & Sendable>(_ query: String) async throws -> T {
        try Task.checkCancellation()
        let data = try await runner.run(executable: executable, arguments: ["api", "graphql", "--hostname", host, "-f", "query=\(query)"])
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let response = try decoder.decode(Envelope<T>.self, from: data)
        if let errors = response.errors, !errors.isEmpty { throw GitHubError.api(errors.map(\.message).joined(separator: "; ")) }
        guard let value = response.data else { throw GitHubError.api("Resposta vazia.") }
        return value
    }

    private func quoted(_ value: String) -> String { String(decoding: try! JSONEncoder().encode(value), as: UTF8.self) }
    private func after(_ cursor: String?) -> String { cursor.map { ", after: \(quoted($0))" } ?? "" }
    private static let pageInfo = "pageInfo { hasNextPage endCursor }"
    private static let reviewFields = "nodes { state author { login } } \(pageInfo)"
    private static let requestFields = "nodes { requestedReviewer { ... on User { login } ... on Team { slug } ... on Bot { login } } } \(pageInfo)"
    private static let threadFields = "nodes { isResolved } \(pageInfo)"
    private static let checkFields = """
    nodes { ... on CheckRun { id name status conclusion detailsUrl startedAt checkSuite { workflowRun { databaseId event workflow { name } } } }
            ... on StatusContext { id context state targetUrl createdAt } }
    \(pageInfo)
    """
}

private struct Envelope<T: Decodable>: Decodable { let data: T?; let errors: [APIError]? }
private struct APIError: Decodable { let message: String }
private struct ActorName: Decodable, Sendable { let login: String }
private struct ViewerResponse: Decodable, Sendable { let viewer: ActorName }
private struct PageInfo: Decodable, Sendable { let hasNextPage: Bool; let endCursor: String? }
private struct Connection<T: Decodable & Sendable>: Decodable, Sendable { let nodes: [T]; let pageInfo: PageInfo }
private struct NodeResponse<T: Decodable & Sendable>: Decodable, Sendable { let node: T? }
private struct PageField<T: Decodable & Sendable>: Decodable, Sendable { let page: Connection<T> }
private struct SearchResponse: Decodable, Sendable { let search: SearchResult }
private struct SearchResult: Decodable, Sendable { let nodes: [Reference]; let pageInfo: PageInfo; let issueCount: Int }
private struct Reference: Decodable, Sendable {
    let id: String; let number: Int; let title: String; let url: URL; let updatedAt: Date; let isDraft: Bool
    let repository: Repository
    func model(error: String? = nil) -> PullRequest {
        PullRequest(id: id, number: number, title: title, repository: repository.nameWithOwner,
                    url: url, updatedAt: updatedAt, isDraft: isDraft, loadError: error)
    }
}
private struct Repository: Decodable, Sendable { let nameWithOwner: String }
private struct Detail: Decodable, Sendable {
    let state: String; let isDraft: Bool; let reviewDecision: String?; let mergeStateStatus: String; let mergeable: String
    let baseRefName: String; let headRefName: String
    let latestReviews: Connection<RawReview>; let latestOpinionatedReviews: Connection<RawReview>
    let reviewRequests: Connection<ReviewRequest>; let reviewThreads: Connection<ReviewThread>
    let commits: Commits
}
private struct RawReview: Decodable, Sendable { let state: String; let author: ActorName? }
private struct ReviewRequest: Decodable, Sendable { let requestedReviewer: RequestedReviewer? }
private struct RequestedReviewer: Decodable, Sendable {
    let login: String?; let slug: String?
    var name: String? { login ?? slug.map { "team/\($0)" } }
}
private struct ReviewThread: Decodable, Sendable { let isResolved: Bool }
private struct CommitContainer: Decodable, Sendable { let commits: Commits }
private struct Commits: Decodable, Sendable { let nodes: [CommitNode] }
private struct CommitNode: Decodable, Sendable { let commit: Commit }
private struct Commit: Decodable, Sendable { let statusCheckRollup: Rollup? }
private struct Rollup: Decodable, Sendable { let state: String; let contexts: Connection<RawCheck> }
private struct RawCheck: Decodable, Sendable {
    let id: String; let name: String?; let context: String?; let status: String?
    let conclusion: String?; let state: String?; let detailsUrl: URL?; let targetUrl: URL?
    var startedAt: Date?; var createdAt: Date?; var checkSuite: CheckSuite?
    var model: Check {
        Check(id: id, name: name ?? context ?? "Check", signal: Check.signal(status: status, conclusion: conclusion, state: state), url: detailsUrl ?? targetUrl)
    }

    /// Identifies "the same check" across re-runs: workflow plus job name, or the status context.
    private var key: String {
        if let context { return "status/\(context)" }
        return "\(checkSuite?.workflowRun?.workflow.name ?? "")/\(name ?? id)"
    }

    /// The workflow a GitHub Actions job belongs to, per triggering event.
    private var workflowKey: String? {
        checkSuite?.workflowRun.map { "\($0.workflow.name)/\($0.event ?? "")" }
    }

    /// The commit's rollup also lists superseded runs: older runs of a workflow (for example one
    /// cancelled by a newer run) and earlier attempts of re-run jobs. Like GitHub's PR page,
    /// keep only each workflow's newest run, then the most recent run of each check.
    static func latest(_ checks: [RawCheck]) -> [RawCheck] {
        var newestRun: [String: Int] = [:]
        for check in checks {
            guard let workflow = check.workflowKey, let run = check.checkSuite?.workflowRun?.databaseId else { continue }
            newestRun[workflow] = max(newestRun[workflow] ?? run, run)
        }
        let current = checks.filter { check in
            guard let workflow = check.workflowKey, let run = check.checkSuite?.workflowRun?.databaseId else { return true }
            return run == newestRun[workflow]
        }

        var latest: [String: (index: Int, check: RawCheck)] = [:]
        for (index, check) in current.enumerated() {
            guard let existing = latest[check.key] else { latest[check.key] = (index, check); continue }
            // A run that hasn't started yet (queued) is newer than any that has.
            let old = existing.check.startedAt ?? existing.check.createdAt ?? .distantFuture
            let new = check.startedAt ?? check.createdAt ?? .distantFuture
            if new >= old { latest[check.key] = (existing.index, check) }
        }
        return latest.values.sorted { $0.index < $1.index }.map(\.check)
    }
}
private struct CheckSuite: Decodable, Sendable { let workflowRun: WorkflowRun? }
private struct WorkflowRun: Decodable, Sendable { var databaseId: Int?; var event: String?; let workflow: Workflow }
private struct Workflow: Decodable, Sendable { let name: String }
