import SwiftUI
import SafariServices

let extensionBundleIdentifier = "com.pupil247.SafariCast.Extension"

@main
struct SafariCastApp: App {
    var body: some Scene {
        WindowGroup("SafariCast") {
            ContentView()
                .frame(minWidth: 520, minHeight: 480)
        }
        .windowResizability(.contentSize)
    }
}

struct ContentView: View {
    @State private var extensionEnabled: Bool?
    @State private var devices: [CastDevice] = []
    @State private var searching = false
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("SafariCast").font(.largeTitle).bold()
            Text("Envoie la vidéo de la page Safari courante vers un Chromecast.")
                .foregroundStyle(.secondary)

            GroupBox("Extension Safari") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Circle().fill(statusColor).frame(width: 10, height: 10)
                        Text(statusText)
                    }
                    Text("Pour l'activer (Safari 17+) : Safari > Réglages… > Avancés > « Afficher les fonctionnalités pour les développeurs web », puis l'onglet Développeur > « Autoriser les extensions non signées » (mot de passe demandé ; à recocher après chaque fermeture de Safari), puis l'onglet Extensions > cochez SafariCast. Cette app doit avoir été ouverte au moins une fois. Si elle n'apparaît toujours pas : Réglages > Profils, ou dans Terminal : pluginkit -mAvvv -p com.apple.Safari.web-extension")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Ouvrir les réglages d'extensions de Safari") { openSafariSettings() }
                        Button("Actualiser") { refreshState() }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            }

            GroupBox("Test : Chromecast sur le réseau") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Button(searching ? "Recherche…" : "Rechercher des Chromecast") { search() }
                            .disabled(searching)
                        if searching { ProgressView().controlSize(.small) }
                    }
                    if devices.isEmpty {
                        Text(message.isEmpty ? "Autorisez l'accès au réseau local si macOS le demande." : message)
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(devices, id: \.id) { d in
                            Label(d.model.map { "\(d.name) — \($0)" } ?? d.name, systemImage: "tv")
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            }
            Spacer()
            Text("v\(NativeMessageRouter.version)").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(20)
        .onAppear { refreshState() }
    }

    private var statusColor: Color {
        switch extensionEnabled {
        case .some(true): return .green
        case .some(false): return .orange
        case .none: return .gray
        }
    }

    private var statusText: String {
        switch extensionEnabled {
        case .some(true): return "L'extension SafariCast est activée."
        case .some(false): return "L'extension SafariCast est désactivée dans Safari."
        case .none: return "État de l'extension inconnu (Safari ne l'a pas encore chargée)."
        }
    }

    private func refreshState() {
        SFSafariExtensionManager.getStateOfSafariExtension(withIdentifier: extensionBundleIdentifier) { state, _ in
            DispatchQueue.main.async { extensionEnabled = state?.isEnabled }
        }
    }

    private func openSafariSettings() {
        SFSafariApplication.showPreferencesForExtension(withIdentifier: extensionBundleIdentifier) { error in
            if let error {
                DispatchQueue.main.async { message = error.localizedDescription }
            }
        }
    }

    private func search() {
        searching = true
        message = ""
        Task {
            do {
                let found = try await CastDiscovery.discover(timeout: 4)
                await MainActor.run {
                    devices = found
                    message = found.isEmpty ? "Aucun Chromecast trouvé sur ce réseau." : ""
                    searching = false
                }
            } catch {
                await MainActor.run {
                    devices = []
                    message = error.localizedDescription
                    searching = false
                }
            }
        }
    }
}
