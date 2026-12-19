import AppKit
import SwiftUI

/// Point d'entrée : avec `--copy`, le binaire sert d'outil de copie par le réseau pour les scripts
/// (voir `CopyTool`) et n'ouvre aucune fenêtre ; sinon c'est l'app.
@main
enum Entry {
    static func main() {
        if CommandLine.arguments.contains("--copy") {
            CopyTool.run(arguments: CommandLine.arguments)
        }
        PhotoRestoreMacApp.main()
    }
}

struct PhotoRestoreMacApp: App {
    @StateObject private var transfer = Transfer()

    var body: some Scene {
        Window("PhotoRestore", id: "principale") {
            ContentView()
                .environmentObject(transfer)
                .onAppear { transfer.refresh() }
        }
        .windowResizability(.contentSize)
    }
}

struct ContentView: View {
    @EnvironmentObject var transfer: Transfer
    @State private var showLog = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("PhotoRestore").font(.largeTitle.bold())
                Text("Récupère les photos d'un iPhone sur le Mac, ou les y remet, par le Wi-Fi ou le câble.")
                    .foregroundStyle(.secondary)
            }

            Picker("Liaison", selection: $transfer.link) {
                Text("Wi-Fi").tag(Transfer.Link.wifi)
                Text("Câble (avec Xcode)").tag(Transfer.Link.cable)
            }
            .pickerStyle(.segmented)
            .disabled(transfer.phase == .running)

            if transfer.link == .wifi {
                GroupBox("iPhone") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Picker("Appareil", selection: $transfer.selectedPeer) {
                                if transfer.peers.isEmpty {
                                    Text("Aucun iPhone trouvé").tag("")
                                } else if transfer.selectedPeer.isEmpty {
                                    Text("Choisir…").tag("")
                                }
                                ForEach(transfer.peers, id: \.self) { peer in
                                    Text(peer).tag(peer)
                                }
                            }
                            .disabled(transfer.peers.isEmpty || transfer.phase == .running)
                            Button {
                                transfer.refresh()
                            } label: {
                                Label("Actualiser", systemImage: "arrow.clockwise")
                            }
                            .disabled(transfer.phase == .running)
                        }
                        HStack {
                            Text("Code affiché sur l'iPhone")
                            TextField("ABCD-2345", text: $transfer.code)
                                .textFieldStyle(.roundedBorder)
                                .font(.body.monospaced())
                                .frame(width: 130)
                                .onSubmit { transfer.checkCode() }
                                .disabled(transfer.phase == .running)
                            Button("Vérifier") { transfer.checkCode() }
                                .disabled(transfer.checking || transfer.selectedPeer.isEmpty || transfer.phase == .running)
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            if transfer.checking {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: transfer.wifiOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                    .foregroundStyle(transfer.wifiOK ? Color.green : Color.orange)
                            }
                            Text(transfer.wifiMessage)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.callout)
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
            GroupBox("iPhone") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Picker("Appareil", selection: $transfer.selectedDevice) {
                            if transfer.devices.isEmpty {
                                Text("Aucun appareil").tag("")
                            } else if transfer.selectedDevice.isEmpty {
                                Text("Choisir…").tag("")
                            }
                            ForEach(transfer.devices) { device in
                                Text(device.label).tag(device.id)
                            }
                        }
                        .disabled(transfer.devices.isEmpty || transfer.phase == .running)
                        Button {
                            transfer.refresh()
                        } label: {
                            Label("Actualiser", systemImage: "arrow.clockwise")
                        }
                        .disabled(transfer.refreshing || transfer.phase == .running)
                    }
                    HStack {
                        Text("App sur l'iPhone")
                        TextField("Identifiant de l'app PhotoRestore installée", text: $transfer.bundleID)
                            .textFieldStyle(.roundedBorder)
                            .font(.body.monospaced())
                            .onSubmit { transfer.bundleIDEdited() }
                            .disabled(transfer.phase == .running)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if transfer.refreshing {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: transfer.deviceOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(transfer.deviceOK ? Color.green : Color.orange)
                        }
                        Text(transfer.deviceMessage)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.callout)
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            }

            HStack(spacing: 12) {
                Button {
                    choose(.export)
                } label: {
                    actionLabel("Exporter depuis l'iPhone…", "square.and.arrow.down", "Originaux, albums et favoris, vers un dossier du Mac.")
                }
                Button {
                    choose(.restore)
                } label: {
                    actionLabel("Restaurer vers l'iPhone…", "square.and.arrow.up", "Remet un dossier de photos dans la photothèque.")
                }
            }
            .buttonStyle(.bordered)
            .disabled(!transfer.canStart)

            Toggle("Reprendre une restauration interrompue (ne pas renvoyer les lots déjà terminés)", isOn: $transfer.resume)
                .disabled(transfer.phase == .running)

            if transfer.phase != .idle {
                GroupBox(transfer.kind == .export ? "Export" : "Restauration") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(transfer.folder)
                            .font(.callout.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            statusIcon
                            Text(transfer.status).fixedSize(horizontal: false, vertical: true)
                        }
                        if transfer.phase == .running || transfer.progress != nil {
                            if let progress = transfer.progress {
                                ProgressView(value: progress)
                            } else {
                                ProgressView().progressViewStyle(.linear)
                            }
                        }
                        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 3) {
                            ForEach(transfer.counts, id: \.0) { name, value in
                                GridRow {
                                    Text(name).foregroundStyle(.secondary)
                                    Text("\(value)").monospacedDigit()
                                }
                            }
                        }
                        HStack {
                            if transfer.phase == .running {
                                Button("Arrêter", role: .destructive) { transfer.stop() }
                            } else {
                                Button("Afficher le dossier dans le Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: transfer.folder)])
                                }
                            }
                            Spacer()
                        }
                        DisclosureGroup("Journal détaillé", isExpanded: $showLog) {
                            ScrollViewReader { proxy in
                                ScrollView {
                                    Text(transfer.log.joined(separator: "\n"))
                                        .font(.caption.monospaced())
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Color.clear.frame(height: 1).id("fin")
                                }
                                .frame(height: 160)
                                .onChange(of: transfer.log.count) { proxy.scrollTo("fin") }
                            }
                        }
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            HStack(spacing: 6) {
                Spacer()
                Text("par Johan Vivien").foregroundStyle(.secondary)
                Text("·").foregroundStyle(.secondary)
                Link("Projet sur GitHub", destination: URL(string: "https://github.com/Hotfirenet/PhotoRestore")!)
                Spacer()
            }
            .font(.caption)
        }
        .padding(20)
        .frame(width: 620)
    }

    @ViewBuilder private var statusIcon: some View {
        switch transfer.phase {
        case .finished: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed: Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
        case .stopped: Image(systemName: "pause.circle.fill").foregroundStyle(.orange)
        default: EmptyView()
        }
    }

    private func actionLabel(_ title: String, _ symbol: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol).font(.headline)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(6)
    }

    /// Demande le dossier puis lance l'action.
    private func choose(_ kind: Transfer.Kind) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = kind == .export
        if kind == .export {
            panel.message = "Choisis le dossier où ranger les photos de l'iPhone. Un export déjà commencé dans ce dossier reprend là où il s'était arrêté."
            panel.prompt = "Exporter ici"
        } else {
            panel.message = "Choisis le dossier à remettre sur l'iPhone : un dossier de photos, ou un dossier dont chaque sous-dossier est un lot. Rien n'y est modifié."
            panel.prompt = "Restaurer"
        }
        if let last = kind == .export ? transfer.lastExportFolder : transfer.lastRestoreFolder {
            panel.directoryURL = URL(fileURLWithPath: last)
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        transfer.start(kind, folder: url)
    }
}
