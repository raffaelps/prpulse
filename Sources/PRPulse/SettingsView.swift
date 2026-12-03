import SwiftUI
import ServiceManagement
import PRPulseCore

struct SettingsView: View {
    @ObservedObject var store: AppStore
    /// Reports the view's size so the window can follow it (warnings and errors change the height).
    var onSizeChange: (CGSize) -> Void = { _ in }
    @EnvironmentObject private var updater: AppUpdater
    @State private var minutes = 5
    @State private var ghPath = ""
    @State private var host = "github.com"
    @State private var launchAtLogin = false
    @State private var readyAlerts = true
    @State private var alertsBlocked = false
    @State private var settingsError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.triangle.pull").font(.system(size: 26)).foregroundStyle(.mint)
                    .frame(width: 44, height: 44).pulseGlass(cornerRadius: 12, tint: .mint.opacity(0.1))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Ajustes do PR Pulse").font(.title3.bold())
                    Text("Acompanhe os PRs que você criou.").font(.caption).foregroundStyle(.secondary)
                }
            }
            GroupBox("Atualização") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Atualizar a cada")
                        Spacer()
                        TextField("Minutos", value: $minutes, format: .number)
                            .frame(width: 45).multilineTextAlignment(.trailing)
                        Text("minutos").foregroundStyle(.secondary)
                        Stepper("Intervalo", value: $minutes, in: 1...120)
                            .labelsHidden().frame(width: 20)
                    }
                    Text("De 1 a 120 minutos. Também atualiza ao iniciar e quando o Mac desperta.")
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle("Abrir ao iniciar sessão no Mac", isOn: $launchAtLogin)
                    Toggle("Avisar quando um PR ficar pronto para merge", isOn: $readyAlerts)
                    if readyAlerts && alertsBlocked {
                        Text("As notificações do PR Pulse estão desativadas em Ajustes do Sistema › Notificações.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
                .padding(8).frame(maxWidth: .infinity, alignment: .leading)
            }
            GroupBox("GitHub CLI") {
                VStack(alignment: .leading, spacing: 10) {
                    LabeledContent("Hostname") {
                        TextField("github.com", text: $host).textFieldStyle(.roundedBorder)
                    }
                    TextField("Caminho do gh (automático se vazio)", text: $ghPath)
                        .textFieldStyle(.roundedBorder)
                    Text("Detectado: \(GHClient.detectExecutable() ?? "gh não encontrado")")
                        .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    Text("Usa a conta ativa do gh neste hostname, incluindo repositórios privados aos quais ela tem acesso.")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("Para autenticar: gh auth login --hostname \(host)")
                        .font(.system(size: 10, design: .monospaced)).textSelection(.enabled)
                    Text("Para trocar de conta: gh auth switch --hostname \(host)")
                        .font(.system(size: 10, design: .monospaced)).textSelection(.enabled)
                }
                .padding(8).frame(maxWidth: .infinity, alignment: .leading)
            }
            GroupBox("Atualizações do app") {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text(updater.versionLabel).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Buscar atualizações…") { updater.checkForUpdates() }
                            .disabled(!updater.canCheckForUpdates)
                    }
                    Toggle("Verificar novas versões automaticamente", isOn: Binding(
                        get: { updater.automaticallyChecks },
                        set: { updater.setAutomaticChecks($0) }
                    )).disabled(!updater.configured)
                    if let message = updater.configurationMessage {
                        Text(message).font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(8)
            }
            if let error = settingsError { Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                Text("macOS 14+").font(.caption2).foregroundStyle(.tertiary)
                Spacer()
                Button("Cancelar") { NSApp.keyWindow?.close() }
                    .pulseGlassButton().keyboardShortcut(.cancelAction)
                Button("Salvar") {
                    do {
                        _ = try GHClient(executable: ghPath.trimmingCharacters(in: .whitespacesAndNewlines),
                                         host: host.trimmingCharacters(in: .whitespacesAndNewlines))
                        if launchAtLogin != (SMAppService.mainApp.status == .enabled) {
                            if launchAtLogin { try SMAppService.mainApp.register() }
                            else { try SMAppService.mainApp.unregister() }
                        }
                        store.setReadyAlerts(readyAlerts)
                        store.saveSettings(interval: minutes, ghPath: ghPath, host: host)
                        NSApp.keyWindow?.close()
                    } catch { settingsError = error.localizedDescription }
                }.buttonStyle(.borderedProminent).tint(.mint).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 500)
        // Always the ideal height, so the reported size is what the window must grow to.
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { onSizeChange($0) }
        .onAppear {
            minutes = store.interval; ghPath = store.ghPath; host = store.host
            launchAtLogin = SMAppService.mainApp.status == .enabled
            readyAlerts = ReadyNotifier.isEnabled
        }
        .task { alertsBlocked = await ReadyNotifier.isBlockedBySystem() }
    }
}
