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
        Window(Text(verbatim: "PhotoRestore"), id: "principale") {
            ContentView()
                .environmentObject(transfer)
                .onAppear {
                    transfer.refresh()
                    transfer.replayIfAsked()
                }
        }
        .windowResizability(.contentSize)
    }
}

/// Site de l'auteur, lié depuis « par Johan Vivien ». À changer ici seulement quand le domaine
/// définitif sera en service.
private let authorSite = URL(string: "https://johanvivien-dev.pages.dev")!
private let projectSite = URL(string: "https://github.com/Hotfirenet/PhotoRestore")!

struct ContentView: View {
    @EnvironmentObject var transfer: Transfer
    @State private var showLog = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image("Logo")
                    .resizable()
                    .frame(width: 52, height: 52)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    // Le nom de l'app ne se traduit pas.
                    Text(verbatim: "PhotoRestore").font(.largeTitle.bold())
                    Text("Gets an iPhone's photos onto the Mac, or puts them back, over Wi-Fi or cable.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Picker("Link", selection: $transfer.link) {
                Text(verbatim: "Wi-Fi").tag(Transfer.Link.wifi)
                Text("Cable (with Xcode)").tag(Transfer.Link.cable)
            }
            .pickerStyle(.segmented)
            .disabled(transfer.phase == .running)

            if transfer.link == .wifi {
                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Picker("Device", selection: $transfer.selectedPeer) {
                                if transfer.peers.isEmpty {
                                    Text("No iPhone found").tag("")
                                } else if transfer.selectedPeer.isEmpty {
                                    Text("Choose…").tag("")
                                }
                                ForEach(transfer.peers, id: \.self) { peer in
                                    Text(peer).tag(peer)
                                }
                            }
                            .disabled(transfer.peers.isEmpty || transfer.phase == .running)
                            Button {
                                transfer.refresh()
                            } label: {
                                Label("Refresh", systemImage: "arrow.clockwise")
                            }
                            .disabled(transfer.phase == .running)
                        }
                        HStack {
                            Text("Code shown on the iPhone")
                            TextField(text: $transfer.code, prompt: Text(verbatim: "ABCD-2345-EFGH")) { Text("Code shown on the iPhone") }
                                // Remise en forme différée d'un tour : un champ en cours de saisie ignore
                                // une valeur changée pendant qu'il la transmet.
                                .onChange(of: transfer.code) { previous, typed in
                                    let shown = Transfer.display(typed, previous: previous)
                                    if shown != typed { DispatchQueue.main.async { transfer.code = shown } }
                                }
                                .labelsHidden()
                                .textFieldStyle(.roundedBorder)
                                .font(.body.monospaced())
                                .frame(width: 170)
                                .onSubmit { transfer.checkCode() }
                                .disabled(transfer.phase == .running)
                            Button("Check") { transfer.checkCode() }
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
                } label: {
                    Text(verbatim: "iPhone")
                }
            } else {
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Picker("Device", selection: $transfer.selectedDevice) {
                            if transfer.devices.isEmpty {
                                Text("No device").tag("")
                            } else if transfer.selectedDevice.isEmpty {
                                Text("Choose…").tag("")
                            }
                            ForEach(transfer.devices) { device in
                                Text(device.label).tag(device.id)
                            }
                        }
                        .disabled(transfer.devices.isEmpty || transfer.phase == .running)
                        Button {
                            transfer.refresh()
                        } label: {
                            Label("Refresh", systemImage: "arrow.clockwise")
                        }
                        .disabled(transfer.refreshing || transfer.phase == .running)
                    }
                    HStack {
                        Text("App on the iPhone")
                        TextField("Identifier of the installed PhotoRestore app", text: $transfer.bundleID)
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
            } label: {
                Text(verbatim: "iPhone")
            }
            }

            HStack(spacing: 12) {
                Button {
                    choose(.export)
                } label: {
                    actionLabel("Export from the iPhone…", "square.and.arrow.down", "Originals, albums and favorites, to a Mac folder.")
                }
                Button {
                    choose(.restore)
                } label: {
                    actionLabel("Restore to the iPhone…", "square.and.arrow.up", "Puts a folder of photos back into the photo library.")
                }
            }
            .buttonStyle(.bordered)
            .disabled(!transfer.canStart)

            Toggle("Resume an interrupted restore (do not send again the batches already done)", isOn: $transfer.resume)
                .disabled(transfer.phase == .running)

            if transfer.phase != .idle {
                GroupBox(transfer.kind == .export ? "Export" : "Restore") {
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
                        if transfer.phase == .running, let retryAt = transfer.retryAt {
                            TimelineView(.periodic(from: .now, by: 1)) { moment in
                                let left = Int(retryAt.timeIntervalSince(moment.date).rounded(.up))
                                Group {
                                    if left > 0 {
                                        Text("Next connection attempt in \(left) s")
                                    } else {
                                        Text("Trying to connect…")
                                    }
                                }
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            }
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
                                Button("Stop", role: .destructive) { transfer.stop() }
                            } else {
                                Button("Show the folder in the Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: transfer.folder)])
                                }
                            }
                            Spacer()
                        }
                        DisclosureGroup("Detailed log", isExpanded: $showLog) {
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
                Link("by Johan Vivien", destination: authorSite)
                Text(verbatim: "·").foregroundStyle(.secondary)
                Link("Project on GitHub", destination: projectSite)
                Text(verbatim: "·").foregroundStyle(.secondary)
                Text(verbatim: AppVersion.text).foregroundStyle(.secondary)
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

    private func actionLabel(_ title: LocalizedStringKey, _ symbol: String, _ detail: LocalizedStringKey) -> some View {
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
            panel.message = String(localized: "Choose the folder where the photos of the iPhone will go. An export already started in this folder resumes where it stopped.")
            panel.prompt = String(localized: "Export here")
        } else {
            panel.message = String(localized: "Choose the folder to put back on the iPhone: a folder of photos, or a folder in which each subfolder is a batch. Nothing in it is modified.")
            panel.prompt = String(localized: "Restore this folder")
        }
        if let last = kind == .export ? transfer.lastExportFolder : transfer.lastRestoreFolder {
            panel.directoryURL = URL(fileURLWithPath: last)
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        transfer.start(kind, folder: url)
    }
}
