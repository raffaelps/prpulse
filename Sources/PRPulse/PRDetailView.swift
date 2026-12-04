import SwiftUI
import PRPulseCore

struct PRDetailView: View {
    let pr: PullRequest
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(pr.repository) #\(String(pr.number))")
                        .font(.system(size: 12)).foregroundStyle(DashboardTheme.secondary)
                    Text(pr.title).font(.system(size: 20, weight: .semibold)).textSelection(.enabled)
                }
                Spacer(minLength: 12)
                Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 20, height: 22) }
                    .pulseGlassButton().keyboardShortcut(.cancelAction).help("Fechar detalhes")
            }
            HStack {
                Text("\(pr.headBranch) → \(pr.baseBranch)")
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(DashboardTheme.secondary)
                    .lineLimit(1).textSelection(.enabled)
                Spacer()
                Link("Abrir no GitHub ↗", destination: pr.url).font(.system(size: 12))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let error = pr.loadError {
                        Text(error).foregroundStyle(.orange).textSelection(.enabled)
                    } else {
                        GroupBox("Status") {
                            VStack(spacing: 9) {
                                PRStatusRow(title: "REVIEW", icon: "person.2", value: pr.reviewLabel, signal: pr.reviewSignal, help: pr.reviewLabel)
                                PRStatusRow(title: "CI", icon: "arrow.clockwise", value: pr.ciLabel, signal: pr.ciSignal, help: pr.ciLabel,
                                            color: pr.ciSignal.ciColor)
                                PRStatusRow(title: "MERGE", icon: "arrow.triangle.merge", value: pr.mergeLabel, signal: pr.mergeSignal, help: pr.mergeLabel)
                            }.padding(8)
                        }
                        if pr.unresolvedThreads > 0 {
                            Label("\(pr.unresolvedThreads) conversa(s) não resolvida(s)", systemImage: "bubble.left.and.bubble.right")
                                .font(.system(size: 12)).foregroundStyle(.orange)
                        }
                        GroupBox("Reviewers") {
                            VStack(alignment: .leading, spacing: 10) {
                                if pr.reviewers.isEmpty { Text("Nenhum review até agora").foregroundStyle(DashboardTheme.secondary) }
                                ForEach(pr.reviewers) { reviewer in
                                    HStack {
                                        Label(reviewer.login, systemImage: reviewer.signal.symbol).foregroundStyle(reviewer.signal.color)
                                        Spacer()
                                        Text(reviewer.label).foregroundStyle(DashboardTheme.secondary)
                                    }
                                }
                                if pr.approvalCount > 0 {
                                    Text("\(pr.approvalCount) aprovação(ões) registradas. A elegibilidade é determinada pelas regras do GitHub.")
                                        .font(.system(size: 10)).foregroundStyle(DashboardTheme.secondary)
                                }
                            }.font(.system(size: 12)).padding(8).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        GroupBox("Checks · \(pr.checks.count)") {
                            VStack(alignment: .leading, spacing: 11) {
                                if pr.checks.isEmpty { Text("Nenhum check reportado para o commit atual").foregroundStyle(DashboardTheme.secondary) }
                                ForEach(pr.checks) { check in
                                    HStack(alignment: .top, spacing: 9) {
                                        Image(systemName: check.signal.symbol).foregroundStyle(check.signal.color)
                                        if let url = check.url {
                                            Link(check.name, destination: url).foregroundStyle(.white)
                                            Spacer(minLength: 0)
                                            Image(systemName: "arrow.up.right").foregroundStyle(DashboardTheme.secondary)
                                        } else { Text(check.name) }
                                    }
                                }
                            }.font(.system(size: 12)).padding(8).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
        .padding(24).frame(width: 620, height: 600)
        .background(DashboardTheme.background).preferredColorScheme(.dark)
    }
}
