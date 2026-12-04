import SwiftUI
import PRPulseCore

struct PRCard: View {
    let pr: PullRequest
    let openDetails: () -> Void
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.pull").foregroundStyle(DashboardTheme.secondary)
                Text(pr.repository.split(separator: "/").last.map(String.init) ?? pr.repository)
                    .fontWeight(.semibold).lineLimit(1).help(pr.repository)
                Text("#\(String(pr.number))").foregroundStyle(DashboardTheme.secondary)
                Spacer(minLength: 0)
                if pr.isDraft {
                    Text("Draft").font(.system(size: 9, weight: .semibold))
                        .padding(.horizontal, 5).padding(.vertical, 3)
                        .background(.white.opacity(0.08), in: Capsule())
                }
                if pr.unresolvedThreads > 0 {
                    Label("\(pr.unresolvedThreads)", systemImage: "bubble.left")
                        .foregroundStyle(.orange).help("Conversas não resolvidas")
                }
                Link(destination: pr.url) { Image(systemName: "arrow.up.right") }
                    .foregroundStyle(DashboardTheme.secondary).help("Abrir PR no GitHub")
            }
            .font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)

            Button(action: openDetails) {
                VStack(alignment: .leading, spacing: 16) {
                    Text(pr.title).font(.system(size: 17, weight: .semibold))
                        .lineLimit(2).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 42, alignment: .topLeading)
                    VStack(spacing: 7) {
                        PRStatusRow(title: "REVIEW", icon: "person.2", value: pr.compactReview, signal: pr.reviewSignal, help: pr.reviewLabel)
                        PRStatusRow(title: "CI", icon: "arrow.clockwise", value: pr.compactCI, signal: pr.ciSignal, help: pr.ciLabel,
                                    color: pr.ciSignal.ciColor)
                        PRStatusRow(title: "MERGE", icon: "arrow.triangle.merge", value: pr.compactMerge, signal: pr.mergeSignal, help: pr.mergeLabel)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Ver reviewers e checks de \(pr.title)")
            .accessibilityLabel("Detalhes do PR \(pr.number): \(pr.title)")
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(DashboardTheme.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(borderColor.opacity(isHovering ? 0.85 : 0.45), lineWidth: 0.8))
        .onHover { isHovering = $0 }
    }

    private var borderColor: Color {
        if pr.loadError != nil || pr.ciSignal == .failure || pr.reviewSignal == .failure || pr.mergeSignal == .failure { return .red }
        if pr.mergeSignal == .success { return .green }
        if pr.isDraft { return .gray }
        return .orange
    }
}

struct PRStatusRow: View {
    let title: String
    let icon: String
    let value: String
    let signal: Signal
    let help: String
    var color: Color?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 14)).frame(width: 20)
            Text(title).font(.system(size: 10, weight: .medium)).frame(width: 48, alignment: .leading)
            Spacer(minLength: 0)
            Label(value, systemImage: signal.symbol)
                .font(.system(size: 11, weight: .semibold)).lineLimit(1)
                .foregroundStyle(color ?? signal.color)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background((color ?? signal.color).opacity(0.12), in: Capsule())
        }
        .foregroundStyle(DashboardTheme.secondary)
        .help(help).accessibilityElement(children: .ignore).accessibilityLabel("\(title): \(help)")
    }
}

extension PullRequest {
    var compactReview: String {
        guard loadError == nil else { return "Indisponível" }
        switch reviewDecision {
        case "APPROVED": return "Aprovado"
        case "CHANGES_REQUESTED": return "Alterações pedidas"
        case "REVIEW_REQUIRED": return approvalCount > 0 ? "\(approvalCount) aprov. · falta review" : "Aguardando"
        default: return approvalCount > 0 ? "\(approvalCount) aprovações" : "Não obrigatório"
        }
    }

    var compactCI: String {
        switch ciSignal {
        case .success: return "Passou"
        case .failure:
            let count = checks.filter { $0.signal == .failure }.count
            return count > 0 ? "\(count) falha(s)" : "Com falha"
        case .pending: return "Executando"
        case .neutral: return checks.isEmpty ? "Sem checks" : "Neutro/ignorado"
        case .unknown: return "Desconhecido"
        }
    }

    var compactMerge: String {
        if mergeSignal == .success { return "Pronto" }
        if mergeState == "BLOCKED", !isDraft, loadError == nil { return "Bloqueado" }
        return mergeLabel
    }
}
