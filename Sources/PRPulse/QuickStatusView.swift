import AppKit
import SwiftUI
import PRPulseCore

/// The primary UI: a rounded panel just below the menu bar icon.
struct QuickStatusView: View {
    static let width: CGFloat = 380
    static let maxHeight: CGFloat = 620

    @ObservedObject var store: AppStore
    var dismiss: () -> Void = {}
    /// The height the panel needs; the controller resizes the window to it.
    var onHeightChange: (CGFloat) -> Void = { _ in }
    @EnvironmentObject private var updater: AppUpdater
    @Environment(\.appActions) private var actions
    @State private var topHeight: CGFloat = 0
    @State private var listHeight: CGFloat = 0
    @State private var footerHeight: CGFloat = 0

    private static let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

    /// The list grows with its content until the panel reaches its maximum height, then scrolls.
    private var visibleListHeight: CGFloat {
        min(listHeight, max(80, Self.maxHeight - topHeight - footerHeight))
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                tabs
                searchField
                banners
            }
            .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 4)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { topHeight = $0 }

            ScrollView {
                list
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
            }
            .frame(height: visibleListHeight)
            .scrollBounceBehavior(.basedOnSize)

            footer
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 }
        }
        .frame(width: Self.width)
        .background(DashboardTheme.background, in: Self.shape)
        .overlay(Self.shape.strokeBorder(.white.opacity(0.1), lineWidth: 0.8))
        .clipShape(Self.shape)
        .onChange(of: topHeight + visibleListHeight + footerHeight, initial: true) { _, height in
            if height > 0 { onHeightChange(height) }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(alignment: .topLeading) { shortcuts }
        .preferredColorScheme(.dark)
    }

    // MARK: Tabs and search

    private var tabs: some View {
        HStack(spacing: 2) {
            tab(.all, count: store.scopedPullRequests.count, color: .white)
            tab(.attention, count: store.scopedAttentionCount, color: .orange)
            tab(.ready, count: store.scopedReadyCount, color: .green)
        }
        .padding(3)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private func tab(_ filter: PRFilter, count: Int, color: Color) -> some View {
        let selected = store.filter == filter
        return Button { store.filter = filter } label: {
            HStack(spacing: 5) {
                Text("\(count)").fontWeight(.semibold).monospacedDigit()
                    .foregroundStyle(selected ? .white : color)
                Text(filter.rawValue).foregroundStyle(selected ? .white : DashboardTheme.secondary)
            }
            .font(.system(size: 13))
            .frame(maxWidth: .infinity).padding(.vertical, 6)
            .background(selected ? PanelTheme.selection : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(filter.rawValue): \(count)")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(DashboardTheme.secondary)
            TextField("Buscar PR ou repositório", text: $store.search).textFieldStyle(.plain)
            if !store.search.isEmpty {
                Button { store.search = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(DashboardTheme.secondary).help("Limpar busca")
            }
            Button { store.showDrafts.toggle() } label: {
                Text("Drafts").font(.system(size: 11, weight: .medium))
                    .foregroundStyle(store.showDrafts ? .white : DashboardTheme.secondary)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(store.showDrafts ? PanelTheme.selection : .white.opacity(0.08), in: Capsule())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("d", modifiers: .command)
            .help(store.showDrafts ? "Ocultar drafts (⌘D)" : "Mostrar drafts (⌘D)")
            .accessibilityLabel(store.showDrafts ? "Ocultar drafts" : "Mostrar drafts")
        }
        .font(.system(size: 13))
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 0.8))
    }

    @ViewBuilder
    private var banners: some View {
        if let error = store.errorMessage {
            VStack(alignment: .leading, spacing: 4) {
                Label(store.lastUpdated == nil ? "Não foi possível conectar" : "Dados desatualizados",
                      systemImage: "exclamationmark.triangle.fill")
                    .fontWeight(.semibold)
                Text(error).lineLimit(3).textSelection(.enabled).help(error)
            }
            .font(.system(size: 11)).foregroundStyle(.orange)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10).background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
        }
        if let warning = store.warning {
            Label(warning, systemImage: "info.circle").font(.system(size: 10)).foregroundStyle(.orange)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: List

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            let groups = RepositoryGrouping.groups(store.filtered)
            if groups.isEmpty {
                emptyState
            }
            ForEach(groups) { group in
                RepositorySection(group: group, open: open, showDetails: showDetails)
            }
        }
        .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 4)
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: store.isLoading ? "arrow.triangle.pull" : emptyIcon)
                .font(.system(size: 22)).foregroundStyle(store.filter == .ready ? .green : .mint)
            Text(emptyTitle).font(.system(size: 13, weight: .semibold))
            if let hint = emptyHint {
                Text(hint).font(.system(size: 11)).foregroundStyle(DashboardTheme.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity).padding(.vertical, 28)
    }

    private var emptyIcon: String {
        switch store.filter {
        case .all: "tray"
        case .attention: "checkmark.seal"
        case .ready: "hourglass"
        }
    }

    private var emptyTitle: String {
        if store.isLoading && store.lastUpdated == nil { return "Buscando seus PRs…" }
        if !store.search.trimmingCharacters(in: .whitespaces).isEmpty { return "Nenhum PR encontrado" }
        return switch store.filter {
        case .all: "Nenhum PR aberto"
        case .attention: "Nada pedindo sua atenção"
        case .ready: "Nenhum PR pronto para merge"
        }
    }

    private var emptyHint: String? {
        if store.isLoading && store.lastUpdated == nil { return nil }
        if !store.search.trimmingCharacters(in: .whitespaces).isEmpty { return "Tente outro termo de busca." }
        return store.showDrafts ? nil : "Drafts estão ocultos (⌘D para mostrar)."
    }

    private func open(_ pr: PullRequest) {
        dismiss()
        NSWorkspace.shared.open(pr.url)
    }

    private func showDetails(_ pr: PullRequest) {
        dismiss()
        store.detailRequest = pr.id
        actions.openDashboard()
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 10) {
            TimelineView(.periodic(from: .now, by: 15)) { context in
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.isDemo ? "PR Pulse \(Self.version) · demo" : "PR Pulse \(Self.version)")
                    Text(status(at: context.date))
                }
                .font(.system(size: 11)).foregroundStyle(DashboardTheme.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button { store.refresh() } label: {
                ZStack {
                    if store.isLoading {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise").font(.system(size: 13, weight: .semibold))
                    }
                }
                .frame(width: 30, height: 30)
                .background(.white.opacity(0.1), in: Circle())
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(store.isLoading)
            .help("Atualizar agora (⌘R)")
            Menu {
                if !store.login.isEmpty {
                    Text("@\(store.login) · \(store.host)")
                    Divider()
                }
                Button("Atualizar agora") { store.refresh() }
                    .disabled(store.isLoading)
                Toggle("Mostrar drafts", isOn: $store.showDrafts)
                Button("Abrir dashboard") { dismiss(); actions.openDashboard() }
                Divider()
                Button("Ajustes…") { dismiss(); actions.openSettings() }
                Button("Buscar atualizações…") { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates)
                Divider()
                Button("Sair do PR Pulse") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 14, weight: .semibold))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .frame(width: 30, height: 30)
            .background(.white.opacity(0.1), in: Circle())
            .help("Mais opções")
        }
        .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 12)
    }

    private func status(at now: Date) -> String {
        if store.isLoading { return "Atualizando…" }
        if store.errorMessage != nil && store.lastUpdated == nil { return "Sem conexão com o GitHub" }
        guard let next = store.nextRefresh else { return "A cada \(store.interval) min" }
        let minutes = max(1, Int((next.timeIntervalSince(now) / 60).rounded(.up)))
        return "Próxima atualização em \(minutes) min"
    }

    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"

    /// Shortcuts for actions that live in the "…" menu, whose items only respond while it is open.
    private var shortcuts: some View {
        ZStack {
            Button("Atualizar") { store.refresh() }.keyboardShortcut("r", modifiers: .command)
            Button("Dashboard") { dismiss(); actions.openDashboard() }.keyboardShortcut("o", modifiers: .command)
            Button("Ajustes") { dismiss(); actions.openSettings() }.keyboardShortcut(",", modifiers: .command)
            Button("Sair") { NSApp.terminate(nil) }.keyboardShortcut("q", modifiers: .command)
        }
        .opacity(0).frame(width: 0, height: 0).allowsHitTesting(false).accessibilityHidden(true)
    }
}

enum PanelTheme {
    /// The vivid GitHub blue used for the selected tab and active toggles.
    static let selection = Color(red: 0.18, green: 0.51, blue: 0.97)
}

private struct RepositorySection: View {
    let group: RepositoryGroup
    let open: (PullRequest) -> Void
    let showDetails: (PullRequest) -> Void

    private var needsAttention: Bool { group.pullRequests.contains(where: \.needsAttention) }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(group.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    .help(group.repository)
                Spacer()
                Image(systemName: "book.closed").font(.system(size: 13)).foregroundStyle(DashboardTheme.secondary)
            }
            .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(Array(group.pullRequests.enumerated()), id: \.element.id) { index, pr in
                    if index > 0 { Divider().overlay(.white.opacity(0.04)).padding(.horizontal, 12) }
                    PullRequestBlock(pr: pr, open: { open(pr) }, showDetails: { showDetails(pr) })
                }
            }
            .background(DashboardTheme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(needsAttention ? .orange.opacity(0.45) : .white.opacity(0.08), lineWidth: 0.8))
        }
        .padding(.bottom, 12)
    }
}

private struct PullRequestBlock: View {
    let pr: PullRequest
    let open: () -> Void
    let showDetails: () -> Void
    @State private var hovering = false

    private var stateColor: Color {
        if pr.needsAttention { return .orange }
        if pr.mergeSignal == .success { return .green }
        return DashboardTheme.secondary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(pr.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 4)
                if pr.isDraft { tag("Draft", color: .orange) }
                tag("#\(pr.number)", color: stateColor)
            }
            .padding(.bottom, 2)
            if let error = pr.loadError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11)).foregroundStyle(.orange).lineLimit(2)
            } else {
                StatusLine(title: "Review", progress: pr.reviewProgress, signal: pr.reviewSignal, text: pr.panelReview)
                StatusLine(title: "CI", progress: pr.ciProgress, signal: pr.ciSignal, text: pr.panelCI,
                           color: pr.ciSignal.ciColor)
                if pr.unresolvedThreads > 0 {
                    StatusLine(title: "Conversas", signal: .pending, text: "\(pr.unresolvedThreads) sem resposta",
                               symbol: "bubble.left.fill")
                }
                StatusLine(title: "Merge", signal: pr.mergeSignal, text: pr.compactMerge)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(hovering ? Color.white.opacity(0.04) : .clear)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: open)
        .help("\(pr.repository) #\(pr.number) · \(pr.title)\nClique para abrir no GitHub")
        .contextMenu {
            Button("Abrir no GitHub", action: open)
            Button("Ver detalhes no dashboard", action: showDetails)
            Divider()
            Button("Copiar link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(pr.url.absoluteString, forType: .string)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isLink)
        .accessibilityAction(named: "Ver detalhes no dashboard", showDetails)
    }

    private func tag(_ text: String, color: Color) -> some View {
        Text(text).font(.system(size: 11, weight: .semibold)).monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

/// One "label · bar · count · status" row, like a usage meter.
private struct StatusLine: View {
    let title: String
    var progress: StatusProgress?
    let signal: Signal
    let text: String
    var symbol: String?
    var color: Color?

    private var barColor: Color {
        switch signal {
        case .success: .green
        case .failure: .red
        default: PanelTheme.selection
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title).foregroundStyle(DashboardTheme.secondary).frame(width: 64, alignment: .leading)
            if let progress {
                ProgressBar(fraction: progress.fraction, color: barColor)
                Text("\(progress.done)/\(progress.total)").monospacedDigit()
                    .foregroundStyle(DashboardTheme.secondary).font(.system(size: 11))
                    .frame(width: 36, alignment: .trailing)
            } else {
                Spacer(minLength: 0)
            }
            Label {
                Text(text).lineLimit(1)
            } icon: {
                Image(systemName: symbol ?? signal.symbol)
            }
            .font(.system(size: 12, weight: signal == .neutral || signal == .unknown ? .regular : .medium))
            .foregroundStyle(color ?? signal.color)
            .frame(minWidth: progress == nil ? nil : 112, alignment: .trailing)
        }
        .font(.system(size: 12))
        .accessibilityElement(children: .combine)
    }
}

private struct ProgressBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        Capsule().fill(.white.opacity(0.1))
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule().fill(color).frame(width: max(fraction > 0 ? 6 : 0, proxy.size.width * fraction))
                }
            }
            .frame(height: 6)
            .frame(maxWidth: .infinity)
    }
}

private extension PullRequest {
    /// Short review state; the bar and the "1/2" count already carry the numbers.
    var panelReview: String {
        switch reviewSignal {
        case .success: "Aprovado"
        case .failure: "Alterações pedidas"
        case .pending: "Aguardando"
        case .neutral: approvalCount > 0 ? (approvalCount == 1 ? "1 aprovação" : "\(approvalCount) aprovações") : "Não obrigatório"
        case .unknown: "Indisponível"
        }
    }

    var panelCI: String {
        guard ciSignal == .failure else { return compactCI }
        let failed = checks.filter { $0.signal == .failure }.count
        return switch failed {
        case 0: "Com falha"
        case 1: "1 falha"
        default: "\(failed) falhas"
        }
    }
}
