import SwiftUI

@main
struct PhotoRestoreApp: App {
    @StateObject private var importer = Importer()
    @StateObject private var server = NetServer()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(importer)
                .environmentObject(server)
                .onAppear {
                    importer.start()
                    server.start()
                }
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var importer: Importer
    @EnvironmentObject var server: NetServer

    var body: some View {
        VStack(spacing: 20) {
            Text("PhotoRestore").font(.largeTitle.bold())

            Text(importer.statusLine)
                .multilineTextAlignment(.center)
                .foregroundStyle(importer.authorized ? Color.primary : Color.red)

            if importer.currentBatch != nil, importer.total > 0 {
                ProgressView(value: Double(importer.done), total: Double(importer.total))
                Text("\(importer.done) / \(importer.total)").monospacedDigit()
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Importés au total : \(importer.totalImported)")
                Text("Doublons sautés : \(importer.totalDuplicates)")
                Text("Échecs : \(importer.totalFailed)")
                Text("Exportés vers le Mac : \(importer.totalExported)")
                if importer.authorized {
                    Text(importer.detection
                         ? "Accès complet aux photos : doublons détectés, albums et favoris remis, export possible."
                         : "Accès complet aux photos non accordé : tout est importé, même ce qui est déjà présent, sans albums ni favoris, et l'export est impossible.")
                        .foregroundStyle(importer.detection ? Color.secondary : Color.orange)
                }
                Text("Lots terminés : \(importer.finishedBatches.joined(separator: ", "))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer()

            // Transfert par Wi-Fi : le code à saisir dans l'app Mac, et l'état de la liaison.
            VStack(spacing: 4) {
                if server.available {
                    Text("Code pour le Mac (Wi-Fi)").font(.footnote).foregroundStyle(.secondary)
                    Text(server.code).font(.title2.monospaced().bold()).textSelection(.enabled)
                    TimelineView(.periodic(from: .now, by: 2)) { context in
                        let linked = server.lastExchange.map { context.date.timeIntervalSince($0) < 20 } ?? false
                        Text(linked ? "Mac connecté par le Wi-Fi" : "En attente du Mac sur le Wi-Fi")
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

            Text("Garde l'app ouverte au premier plan, l'iPhone branché ou sur le même Wi-Fi que le Mac.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            HStack(spacing: 6) {
                Text("par Johan Vivien").foregroundStyle(.secondary)
                Text("·").foregroundStyle(.secondary)
                Link("Projet sur GitHub", destination: URL(string: "https://github.com/Hotfirenet/PhotoRestore")!)
            }
            .font(.caption)
        }
        .padding(24)
    }
}
