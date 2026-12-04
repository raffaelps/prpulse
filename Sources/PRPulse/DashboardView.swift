import SwiftUI
import PRPulseCore

enum DashboardTheme {
    static let background = Color(red: 0.055, green: 0.065, blue: 0.08)
    static let card = Color(red: 0.085, green: 0.095, blue: 0.11)
    static let secondary = Color(white: 0.73)
    /// Checks still running: blue, so they don't read as "waiting for review" orange.
    static let running = Color(red: 0.35, green: 0.66, blue: 1.0)
}

extension Signal {
    var color: Color {
        switch self {
        case .success: .green
        case .failure: .red
        case .pending: .orange
        case .neutral, .unknown: DashboardTheme.secondary
        }
    }

    /// Color for the CI status, where pending means the checks are running.
    var ciColor: Color { self == .pending ? DashboardTheme.running : color }
}

struct DashboardView: View {
    @ObservedObject var store: AppStore
    @Environment(\.appActions) private var actions
    @State private var selectedPR: PullRequest?
    private let columns = [GridItem(.adaptive(minimum: 280), spacing: 14, alignment: .top)]

    var body: some View {
        VStack(spacing: 0) {
            header
            VStack(spacing: 16) {
                summary
                searchBar
                if let error = store.errorMessage { connectionError(error) }
                if let warning = store.warning {
                    Label(warning, systemImage: "info.circle")
                        .font(.system(size: 12)).foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 22).padding(.top, 6).padding(.bottom, 18)

            ScrollView {
                if store.filtered.isEmpty {
                    emptyState.padding(.vertical, 60)
                } else {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(store.filtered) { pr in
                            PRCard(pr: pr) { selectedPR = pr }
                        }
                    }
                    .padding(.horizontal, 22).padding(.bottom, 16)
                }
            }
            .id(ListScope(status: store.filter, showDrafts: store.showDrafts, search: store.search))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            footer
        }
        .frame(minWidth: 850, minHeight: 580)
        .background(DashboardTheme.background.opacity(0.97))
        .dashboardWindowMaterial()
        .preferredColorScheme(.dark)
        // The menu bar panel's "Ver detalhes" asks for a pull request before opening this window.
        .onAppear(perform: showRequestedDetails)
        .onChange(of: store.detailRequest) { showRequestedDetails() }
        .sheet(item: $selectedPR) { selection in
            PRDetailView(pr: store.pullRequests.first { $0.id == selection.id } ?? selection)
        }
    }

    private func showRequestedDetails() {
        guard let id = store.detailRequest else { return }
        store.detailRequest = nil
        selectedPR = store.pullRequests.first { $0.id == id }
    }

    private struct ListScope: Hashable {
        let status: PRFilter
        let showDrafts: Bool
        let search: String
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.triangle.pull")
                .font(.system(size: 27, weight: .semibold)).foregroundStyle(.mint)
            Text("PR Pulse").font(.system(size: 24, weight: .bold))
            if store.isDemo {
                Text("DEMO").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.orange).padding(6).background(.orange.opacity(0.12), in: Capsule())
            }
            Spacer(minLength: 12)
            GlassControls {
                HStack(spacing: 10) {
                    Menu {
                        Text("Conta ativa do GitHub CLI")
                        Text(store.host)
                        Divider()
                        Button("Ajustar conexão…") { actions.openSettings() }
                    } label: {
                        HStack(spacing: 8) {
                            Label(store.login.isEmpty ? "Conectando…" : "@\(store.login)", systemImage: "person.crop.circle")
                                .lineLimit(1)
                            Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(DashboardTheme.secondary)
                        }
                        .font(.system(size: 13, weight: .medium))
                        .pulseGlassPill()
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                    .help("Conta do GitHub CLI")

                    Button { store.refresh() } label: {
                        Group {
                            if store.isLoading { ProgressView().controlSize(.small) }
                            else { Image(systemName: "arrow.clockwise") }
                        }
                        .font(.system(size: 14, weight: .medium)).frame(width: 22)
                        .pulseGlassPill()
                    }
                    .buttonStyle(.plain).disabled(store.isLoading)
                    .keyboardShortcut("r", modifiers: .command)
                    .help("Atualizar PRs (⌘R)").accessibilityLabel("Atualizar PRs")

                    Button { actions.openSettings() } label: {
                        Image(systemName: "gearshape").font(.system(size: 14, weight: .medium)).frame(width: 22)
                            .pulseGlassPill()
                    }
                    .buttonStyle(.plain).help("Ajustes").accessibilityLabel("Ajustes")
                }
            }
        }
        // Same left edge as the summary chips and cards; the traffic lights sit on the row above.
        .padding(.horizontal, 22).padding(.top, 12).padding(.bottom, 18)
    }

    private var summary: some View {
        HStack(spacing: 12) {
            GlassControls {
                HStack(spacing: 12) {
                    summaryChip("\(store.pullRequests.count) abertos", icon: "arrow.triangle.pull", color: .white, filter: .all)
                    summaryChip("\(store.scopedAttentionCount) atenção", icon: "exclamationmark.circle", color: .orange, filter: .attention)
                    summaryChip("\(store.scopedReadyCount) prontos", icon: "checkmark.circle.fill", color: .green, filter: .ready)
                }
            }
            Spacer(minLength: 8)
            TimelineView(.periodic(from: .now, by: 15)) { _ in
                Group {
                    if let date = store.lastUpdated {
                        Text("Atualizado há ") + Text(date, style: .relative)
                    } else { Text(store.isLoading ? "Buscando PRs…" : "Sem atualização") }
                }
                .font(.system(size: 11)).foregroundStyle(DashboardTheme.secondary).lineLimit(1)
            }
        }
    }

    private func summaryChip(_ title: String, icon: String, color: Color, filter: PRFilter) -> some View {
        Button { store.filter = filter } label: {
            HStack(spacing: 7) {
                Image(systemName: icon).foregroundStyle(color)
                Text(title).foregroundStyle(.white)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 12).padding(.vertical, 8)
            .pulseGlass(cornerRadius: 20, interactive: true)
        }
        .buttonStyle(.plain)
    }

    private var searchBar: some View {
        HStack(spacing: 22) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(DashboardTheme.secondary)
                TextField("Buscar PR ou repositório", text: $store.search).textFieldStyle(.plain)
                if !store.search.isEmpty {
                    Button { store.search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(DashboardTheme.secondary).help("Limpar busca")
                }
            }
            .font(.system(size: 13)).padding(.horizontal, 13).padding(.vertical, 11)
            .pulseGlass(cornerRadius: 12)
            Toggle("Mostrar drafts", isOn: $store.showDrafts)
                .toggleStyle(.checkbox).font(.system(size: 13)).fixedSize()
                .help("Incluir PRs em rascunho nos resultados")
        }
    }

    private var footer: some View {
        ZStack {
            HStack(spacing: 4) {
                ForEach(PRFilter.allCases, id: \.self) { filter in
                    Button { store.filter = filter } label: {
                        Label(filter.rawValue, systemImage: filter.symbol)
                            .font(.system(size: 13, weight: store.filter == filter ? .semibold : .regular))
                            .foregroundStyle(store.filter == filter ? Color.black : DashboardTheme.secondary)
                            .padding(.horizontal, 18).padding(.vertical, 10)
                            .background(store.filter == filter ? Color.white : .clear, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(store.filter == filter ? [.isSelected] : [])
                }
            }
            .padding(5).pulseGlass(cornerRadius: 28)
            HStack {
                Text("\(store.filtered.count) exibidos")
                Spacer()
                Text("A cada \(store.interval) min")
            }
            .font(.system(size: 11)).foregroundStyle(DashboardTheme.secondary)
            .allowsHitTesting(false)
        }
        .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 18)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: store.isLoading ? "arrow.triangle.pull" : "tray")
                .font(.system(size: 32)).foregroundStyle(.mint)
            Text(store.isLoading ? "Buscando seus PRs…" : "Nenhum PR por aqui")
                .font(.system(size: 18, weight: .semibold))
            Text(store.lastUpdated == nil ? "O app usa a sessão do GitHub CLI deste Mac." : "Tente outro filtro, termo de busca ou inclua os drafts.")
                .font(.system(size: 13)).foregroundStyle(DashboardTheme.secondary)
        }.frame(maxWidth: .infinity)
    }

    private func connectionError(_ error: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 5) {
                Text(store.lastUpdated == nil ? "Não foi possível conectar" : "Dados desatualizados")
                    .font(.system(size: 12, weight: .semibold))
                Text(error).font(.system(size: 11)).foregroundStyle(DashboardTheme.secondary)
                    .lineLimit(3).help(error).textSelection(.enabled)
            }
            Spacer()
        }
        .padding(12).background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }
}

private extension PRFilter {
    var symbol: String {
        switch self {
        case .all: "arrow.triangle.pull"
        case .attention: "exclamationmark.circle"
        case .ready: "checkmark.circle"
        }
    }
}
