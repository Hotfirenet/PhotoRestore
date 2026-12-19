import SwiftUI

@main
struct PhotoRestoreApp: App {
    @StateObject private var importer = Importer()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(importer)
                .onAppear { importer.start() }
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var importer: Importer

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
                if importer.authorized {
                    Text(importer.detection
                         ? "Détection des doublons : active"
                         : "Détection des doublons : inactive (accès complet aux photos non accordé). Tout est importé, même ce qui est déjà présent.")
                        .foregroundStyle(importer.detection ? Color.secondary : Color.orange)
                }
                Text("Lots terminés : \(importer.finishedBatches.joined(separator: ", "))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer()

            Text("Garde l'app ouverte au premier plan et l'iPhone branché.")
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
