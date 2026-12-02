import SwiftUI
import PRPulseCore

/// The primary UI: attached flush below the menu bar icon.
struct QuickStatusView: View {
    @ObservedObject var store: AppStore
    var dismiss: () -> Void = {}
    @EnvironmentObject private var updater: AppUpdater
    @Environment(\.appActions) private var actions
    @State private var expanded: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            header
            VStack(spacing: 10) {
                GlassControls {
                    HStack(spacing: 8) {
                        statistic("Atenção", count: store.scopedAttentionCount, color: .orange, filter: .attention)
                        statistic("Prontos", count: store.scopedReadyCount, color: .green, filter: .ready)
                        statistic("Aguardando", count: store.scopedWaitingCount, color: DashboardTheme.secondary, filter: .all)
                    }
                }
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(DashboardTheme.secondary)
                    TextField("Buscar PR ou repositório", text: $store.search).textFieldStyle(.plain)
                    if !store.search.isEmpty {
                        Button { store.search = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).help("Limpar busca")
                    }
                }
                .font(.system(size: 12)).padding(9).pulseGlass(cornerRadius: 10)
                HStack(spacing: 16) {
                    Picker("Status dos PRs", selection: $store.filter) {
                        ForEach(PRFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    Toggle("Mostrar drafts", isOn: $store.showDrafts).toggleStyle(.checkbox).fixedSize()
                }.font(.system(size: 11))
            }
            .padding(.horizontal, 14).padding(.bottom, 12)

            if let error = store.errorMessage {
                VStack(alignment: .leading, spacing: 4) {
                    Label(store.lastUpdated == nil ? "Não foi possível conectar" : "Dados desatualizados", systemImage: "exclamationmark.triangle.fill")
                        .fontWeight(.semibold)
                    Text(error).lineLimit(3).textSelection(.enabled).help(error)
                }
                .font(.system(size: 11)).foregroundStyle(.orange)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10).background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal, 14).padding(.bottom, 8)
            }
            if let warning = store.warning {
                Label(warning, systemImage: "info.circle").font(.system(size: 10)).foregroundStyle(.orange)
                    .padding(.horizontal, 14).padding(.bottom, 8)
            }

            ScrollView {
                LazyVStack(spacing: 7) {
                    if store.filtered.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: store.isLoading ? "arrow.triangle.pull" : "tray")
                                .font(.system(size: 24)).foregroundStyle(.mint)
                            Text(store.isLoading ? "Buscando seus PRs…" : "Nenhum PR neste filtro")
                                .font(.system(size: 13, weight: .semibold))
                            Text("Ajuste os filtros ou inclua os drafts.")
                                .font(.system(size: 11)).foregroundStyle(DashboardTheme.secondary)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 45)
                    }
                    ForEach(store.filtered) { pr in
                        QuickPRRow(pr: pr, expanded: expanded.contains(pr.id)) {
                            if !expanded.insert(pr.id).inserted { expanded.remove(pr.id) }
                        }
                    }
                }
                .padding(.horizontal, 14).padding(.bottom, 10)
            }
            .id(Scope(filter: store.filter, showDrafts: store.showDrafts, search: store.search))
            .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
            Divider()
            footer
        }
        // Filtering and expanding rows must never resize the hosting panel.
        .frame(width: 560, height: 620)
        .background(DashboardTheme.background.opacity(0.97), in: Self.shape)
        .overlay(Self.shape.strokeBorder(.white.opacity(0.08), lineWidth: 0.8))
        .clipShape(Self.shape)
        .preferredColorScheme(.dark)
    }

    // Square top edge so the panel reads as attached to the menu bar.
    private static let shape = UnevenRoundedRectangle(bottomLeadingRadius: 18, bottomTrailingRadius: 18, style: .continuous)

    private struct Scope: Hashable {
        let filter: PRFilter
        let showDrafts: Bool
        let search: String
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.triangle.pull").font(.system(size: 23, weight: .semibold)).foregroundStyle(.mint)
            VStack(alignment: .leading, spacing: 3) {
                Text("PR Pulse").font(.system(size: 18, weight: .bold))
                Text(store.login.isEmpty ? "Seus pull requests" : "@\(store.login) · \(store.pullRequests.count) abertos")
                    .font(.system(size: 10)).foregroundStyle(DashboardTheme.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if store.isDemo { Text("DEMO").font(.system(size: 9, weight: .bold)).foregroundStyle(.orange) }
            GlassControls {
                HStack(spacing: 8) {
                    Button { store.refresh() } label: {
                        Group {
                            if store.isLoading { ProgressView().controlSize(.mini) }
                            else { Image(systemName: "arrow.clockwise") }
                        }.frame(width: 18, height: 22)
                    }
                    .pulseGlassButton().disabled(store.isLoading).keyboardShortcut("r", modifiers: .command)
                    .help("Atualizar PRs").accessibilityLabel("Atualizar PRs")
                    Button { dismiss(); actions.openSettings() } label: {
                        Image(systemName: "gearshape").frame(width: 18, height: 22)
                    }
                    .pulseGlassButton().help("Ajustes").accessibilityLabel("Ajustes")
                }
            }
        }.padding(14)
    }

    private func statistic(_ title: String, count: Int, color: Color, filter: PRFilter) -> some View {
        Button { store.filter = filter } label: {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text("\(count)").font(.system(size: 20, weight: .semibold, design: .rounded)).foregroundStyle(color)
                Text(title).font(.system(size: 11)).foregroundStyle(DashboardTheme.secondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .pulseGlass(cornerRadius: 11, interactive: true)
        }.buttonStyle(.plain)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button {
                dismiss()
                actions.openDashboard()
            } label: {
                Label("Abrir dashboard", systemImage: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11, weight: .medium))
            }
            .pulseGlassButton().keyboardShortcut("o", modifiers: .command)
            Spacer(minLength: 8)
            TimelineView(.periodic(from: .now, by: 15)) { _ in
                VStack(alignment: .trailing, spacing: 2) {
                    if let date = store.lastUpdated { Text("Há ") + Text(date, style: .relative) }
                    else { Text("Sem atualização") }
                    Text("A cada \(store.interval) min")
                }
                .font(.system(size: 10)).foregroundStyle(DashboardTheme.secondary)
                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
            }
            Menu {
                Button("Buscar atualizações…") { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates)
                Button("Ajustes…") { dismiss(); actions.openSettings() }
                Divider()
                Button("Sair do PR Pulse") { NSApp.terminate(nil) }.keyboardShortcut("q")
            } label: { Image(systemName: "ellipsis").frame(width: 26, height: 26) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Mais opções")
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
    }
}

private struct QuickPRRow: View {
    let pr: PullRequest
    let expanded: Bool
    let toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top, spacing: 8) {
                Button(action: toggle) {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .bold)).foregroundStyle(DashboardTheme.secondary).padding(.top, 2)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text("\(pr.repository) #\(String(pr.number))").lineLimit(1)
                                if pr.isDraft { Text("Draft").foregroundStyle(.orange) }
                                if pr.unresolvedThreads > 0 {
                                    Label("\(pr.unresolvedThreads)", systemImage: "bubble.left").foregroundStyle(.orange).fixedSize()
                                }
                            }
                            .font(.system(size: 10)).foregroundStyle(DashboardTheme.secondary)
                            Text(pr.title).font(.system(size: 12, weight: .semibold))
                                .lineLimit(expanded ? nil : 1).multilineTextAlignment(.leading).help(pr.title)
                        }
                        Spacer(minLength: 0)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help("Mostrar reviewers e checks")
                Link(destination: pr.url) { Image(systemName: "arrow.up.right.square") }
                    .font(.system(size: 12)).foregroundStyle(DashboardTheme.secondary).help("Abrir PR no GitHub")
            }
            HStack(spacing: 6) {
                badge(pr.compactReview, signal: pr.reviewSignal, help: "Review: \(pr.reviewLabel)")
                badge(pr.compactCI, signal: pr.ciSignal, help: "CI: \(pr.ciLabel)")
                badge(pr.compactMerge, signal: pr.mergeSignal, help: "Merge: \(pr.mergeLabel)")
            }
            if expanded { details }
        }
        .padding(10).background(DashboardTheme.card, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(pr.needsAttention ? .orange.opacity(0.4) : .white.opacity(0.08), lineWidth: 0.8))
    }

    private func badge(_ title: String, signal: Signal, help: String) -> some View {
        Label(title, systemImage: signal.symbol)
            .font(.system(size: 10, weight: .medium)).lineLimit(1)
            .foregroundStyle(signal.color)
            .padding(.horizontal, 6).padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(signal.color.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
            .help(help).accessibilityLabel(help)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 9) {
            Divider()
            if let error = pr.loadError {
                Text(error).foregroundStyle(.orange).textSelection(.enabled)
            } else {
                Text("\(pr.headBranch) → \(pr.baseBranch)")
                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(DashboardTheme.secondary).lineLimit(1)
                Text("REVIEWERS").font(.system(size: 9, weight: .semibold)).foregroundStyle(DashboardTheme.secondary)
                if pr.reviewers.isEmpty { Text("Nenhum review até agora").foregroundStyle(DashboardTheme.secondary) }
                ForEach(pr.reviewers) { reviewer in
                    HStack {
                        Label(reviewer.login, systemImage: reviewer.signal.symbol).foregroundStyle(reviewer.signal.color)
                        Spacer()
                        Text(reviewer.label).foregroundStyle(DashboardTheme.secondary)
                    }
                }
                Text("CHECKS · \(pr.checks.count)").font(.system(size: 9, weight: .semibold)).foregroundStyle(DashboardTheme.secondary)
                if pr.checks.isEmpty { Text("Nenhum check reportado").foregroundStyle(DashboardTheme.secondary) }
                ForEach(pr.checks) { check in
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: check.signal.symbol).foregroundStyle(check.signal.color)
                        if let url = check.url { Link(check.name, destination: url).foregroundStyle(.white) }
                        else { Text(check.name) }
                    }
                }
            }
        }.font(.system(size: 11))
    }
}
