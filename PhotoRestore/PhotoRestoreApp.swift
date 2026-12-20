import SwiftUI

@main
struct PhotoRestoreApp: App {
    @StateObject private var importer = Importer()
    @StateObject private var server = NetServer()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(importer)
                .environmentObject(server)
                .onAppear {
                    importer.start()
                    server.start()
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { BackgroundExport.shared.resumeIfWanted() }
                }
        }
    }
}

/// Site de l'auteur, lié depuis « par Johan Vivien ». À changer ici seulement quand le domaine
/// définitif sera en service.
private let authorSite = URL(string: "https://johanvivien-dev.pages.dev")!
private let projectSite = URL(string: "https://github.com/Hotfirenet/PhotoRestore")!

struct ContentView: View {
    @EnvironmentObject var importer: Importer
    @EnvironmentObject var server: NetServer
    @State private var confirmNewCode = false

    var body: some View {
        VStack(spacing: 20) {
            HStack(spacing: 12) {
                Image("Logo")
                    .resizable()
                    .frame(width: 48, height: 48)
                    .accessibilityHidden(true)
                // Le nom de l'app ne se traduit pas.
                Text(verbatim: "PhotoRestore").font(.largeTitle.bold())
            }

            Text(importer.statusLine)
                .multilineTextAlignment(.center)
                .foregroundStyle(importer.authorized ? Color.primary : Color.red)

            if importer.currentBatch != nil, importer.total > 0 {
                ProgressView(value: Double(importer.done), total: Double(importer.total))
                // En export, ce nombre est celui des éléments préparés : il a toujours un lot d'avance sur
                // ce que le Mac a reçu, affiché plus bas.
                if importer.currentBatch == "export" {
                    Text("Prepared on the iPhone: \(importer.done) / \(importer.total)").monospacedDigit()
                } else {
                    Text("\(importer.done) / \(importer.total)").monospacedDigit()
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Imported in total: \(importer.totalImported)")
                Text("Duplicates skipped: \(importer.totalDuplicates)")
                Text("Failures: \(importer.totalFailed)")
                Text("Received by the Mac: \(importer.totalExported)")
                if importer.authorized {
                    Text(importer.detection
                         ? "Full access to photos: duplicates detected, albums and favorites restored, export available."
                         : "Full access to photos not granted: everything is imported, even what is already there, without albums or favorites, and export is not available.")
                        .foregroundStyle(importer.detection ? Color.secondary : Color.orange)
                }
                Text("Batches done: \(importer.finishedBatches.joined(separator: ", "))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer()

            // Transfert par Wi-Fi : le code à saisir dans l'app Mac, et l'état de la liaison.
            VStack(spacing: 4) {
                if server.available {
                    Text("Code for the Mac (Wi-Fi)").font(.footnote).foregroundStyle(.secondary)
                    Text(server.code).font(.title2.monospaced().bold()).textSelection(.enabled)
                    Button("New code") { confirmNewCode = true }
                        .alert("Allow the export?", isPresented: $importer.exportRequestPending) {
                            Button("Allow") { importer.answerExportRequest(allow: true) }
                            Button("Refuse", role: .cancel) { importer.answerExportRequest(allow: false) }
                        } message: {
                            Text("A Mac that knows the code is asking to copy your whole photo library. Allow it only if you started this export yourself.\n\nHidden photos are left out while the Hidden album is locked: to export them too, first turn off “Use Face ID” (or Touch ID, or the passcode) in Settings > Apps > Photos, then turn it back on afterwards.")
                        }
                        .font(.footnote)
                        .confirmationDialog("Change the code? A Mac using the current code will be refused until you type the new one.",
                                            isPresented: $confirmNewCode, titleVisibility: .visible) {
                            Button("New code", role: .destructive) { server.renewCode() }
                        }
                    TimelineView(.periodic(from: .now, by: 2)) { context in
                        let linked = server.lastExchange.map { context.date.timeIntervalSince($0) < 20 } ?? false
                        Text(linked ? "Mac connected over Wi-Fi" : "Waiting for the Mac on Wi-Fi")
                            .font(.footnote)
                            .foregroundStyle(linked ? Color.green : Color.secondary)
                    }
                } else {
                    Text(server.message)
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                }
            }

            // À partir d'iOS 26, un export autorisé continue hors de l'écran (voir `BackgroundExport`).
            Group {
                if #available(iOS 26.0, *) {
                    Text("For a restore, keep the app on screen. An export you allowed continues even with the iPhone locked or in another app.")
                } else {
                    Text("Keep the app open in the foreground, with the iPhone plugged in or on the same Wi-Fi as the Mac.")
                }
            }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            HStack(spacing: 6) {
                Link("by Johan Vivien", destination: authorSite)
                Text(verbatim: "·").foregroundStyle(.secondary)
                Link("Project on GitHub", destination: projectSite)
                Text(verbatim: "·").foregroundStyle(.secondary)
                Text(verbatim: AppVersion.text).foregroundStyle(.secondary)
            }
            .font(.caption)
        }
        .padding(24)
    }
}
