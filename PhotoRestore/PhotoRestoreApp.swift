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
                Text("Échecs : \(importer.totalFailed)")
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
        }
        .padding(24)
    }
}
