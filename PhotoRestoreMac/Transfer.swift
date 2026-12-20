import CryptoKit
import Foundation
import Network
import SwiftUI

/// Un appareil vu par `xcrun devicectl list devices`.
struct Device: Identifiable, Hashable {
    /// UDID de l'appareil : c'est la valeur attendue par les scripts dans `DEVICE`.
    let id: String
    let name: String
    let model: String
    let wired: Bool

    var label: String {
        wired ? String(localized: "\(name) (\(model), cable)") : "\(name) (\(model))"
    }
}

/// Résultat d'une commande lancée pour interroger l'appareil.
private struct ToolResult {
    let status: Int32
    let output: String
}

/// État de l'app Mac : appareil choisi, transfert en cours, bilan.
///
/// L'app ne connaît pas le protocole d'échange avec l'iPhone : elle exécute `restore.sh` et
/// `export.sh`, copiés dans son bundle à la compilation, et lit ce qu'ils affichent.
@MainActor
final class Transfer: ObservableObject {
    enum Kind { case export, restore }
    /// Liaison avec l'iPhone : le Wi-Fi (sans Xcode) ou le câble (devicectl, fourni avec Xcode).
    enum Link: String { case wifi, cable }
    enum Phase { case idle, running, finished, stopped, failed }

    // Liaison
    @Published var link: Link = Link(rawValue: UserDefaults.standard.string(forKey: "liaison") ?? "") ?? .wifi {
        didSet {
            guard oldValue != link else { return }
            defaults.set(link.rawValue, forKey: "liaison")
            refresh()
        }
    }

    // Wi-Fi
    @Published var peers: [String] = []
    @Published var selectedPeer: String = "" { didSet { if oldValue != selectedPeer { wifiOK = false; wifiHint() } } }
    @Published var code: String = "" { didSet { if oldValue != code { wifiOK = false } } }

    /// Met le code saisi dans la forme affichée par l'iPhone : majuscules, 12 caractères au plus, et
    /// un tiret qui se pose tout seul après chaque groupe de 4. `previous` sert à laisser effacer ce
    /// tiret : sans cela il reviendrait aussitôt et on ne pourrait plus corriger le début du code.
    static func display(_ typed: String, previous: String = "") -> String {
        var clean = String(NetTransport.normalize(typed).prefix(NetTransport.codeLength))
        if previous.hasSuffix("-"), typed == String(previous.dropLast()) { clean = String(clean.dropLast()) }
        let shown = NetTransport.display(clean)
        return !clean.isEmpty && clean.count % 4 == 0 && clean.count < NetTransport.codeLength ? shown + "-" : shown
    }

    /// Arguments d'essai (`-PRAuto…`, `-PRReplay…`) : ils n'existent que dans les versions de
    /// développement, pour qu'un autre programme ne puisse pas lancer un export sans clic.
    private var launchArguments: [String: Any] {
        #if DEBUG
        return defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        #else
        return [:]
        #endif
    }

    @Published var wifiMessage = String(localized: "Looking for the iPhone on the network…")
    @Published var wifiOK = false
    /// Dernier couple iPhone + code accepté, pour le revérifier seul quand l'iPhone réapparaît.
    private var verified: (peer: String, code: String)?
    @Published var checking = false
    private var browser: NWBrowser?
    private var browserDenied = false

    // Appareil (câble)
    @Published var devices: [Device] = []
    @Published var selectedDevice: String = "" { didSet { if oldValue != selectedDevice { deviceChanged() } } }
    @Published var bundleID: String = ""
    @Published var deviceMessage = String(localized: "Looking for the iPhone…")
    @Published var deviceOK = false
    @Published var refreshing = false

    // Transfert
    @Published var phase: Phase = .idle
    @Published var kind: Kind = .export
    @Published var folder: String = ""
    @Published var status = ""
    /// Heure du prochain essai de connexion annoncé par le script, pour le décompte affiché.
    @Published var retryAt: Date?
    @Published var progress: Double?
    @Published var counts: [(String, Int)] = []
    @Published var log: [String] = []
    /// Reprendre une restauration interrompue : les lots déjà terminés pour ce dossier sont sautés.
    @Published var resume = true

    private var process: Process?
    private var activity: NSObjectProtocol?
    private var pending = ""
    private var stopRequested = false
    /// Une ligne des scripts a déjà expliqué l'échec : le message final ne doit pas l'écraser.
    private var failureExplained = false
    /// Xcode (devicectl) est absent : le message à ce sujet ne doit pas être remplacé.
    private var xcodeMissing = false

    // Compteurs alimentés par la sortie des scripts
    private var lotsTotal = 0
    private var lotsDone = 0
    private var lotsSkipped = 0
    private var photos = 0, livePhotos = 0, videos = 0, duplicates = 0, failures = 0, ignored = 0
    private var received = 0
    private var libraryTotal: Int?
    private var alreadyReceived = 0
    private var exportLimit = 0

    private let defaults = UserDefaults.standard
    private var autoStarted = false

    var canStart: Bool {
        guard phase != .running else { return false }
        switch link {
        case .wifi: return wifiOK && !selectedPeer.isEmpty
        case .cable: return deviceOK && !selectedDevice.isEmpty && !bundleID.isEmpty
        }
    }

    // MARK: - Wi-Fi

    /// Écoute en continu les iPhone qui annoncent PhotoRestore sur le réseau local.
    private func startBrowsing() {
        browser?.cancel()
        browserDenied = false
        let browser = NWBrowser(for: .bonjour(type: NetTransport.serviceType, domain: nil), using: NWParameters())
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let names = results.compactMap { result -> String? in
                if case .service(let name, _, _, _) = result.endpoint { return name }
                return nil
            }.sorted()
            Task { @MainActor in self?.peersChanged(names) }
        }
        browser.stateUpdateHandler = { [weak self] state in
            var denied = false
            if case .waiting(let error) = state, case .dns = error { denied = true }
            if case .failed = state { denied = true }
            Task { @MainActor in
                self?.browserDenied = denied
                self?.wifiHint()
            }
        }
        browser.start(queue: .main)
        self.browser = browser
        wifiHint()
    }

    private func peersChanged(_ names: [String]) {
        peers = names
        if !names.contains(selectedPeer) {
            let last = defaults.string(forKey: "dernierIphoneWifi") ?? ""
            selectedPeer = names.contains(last) ? last : (names.count == 1 ? names[0] : "")
        }
        if !names.contains(selectedPeer) { wifiOK = false }
        wifiHint()
        // L'iPhone a disparu puis est revenu (app relancée, Wi-Fi coupé) : le code déjà vérifié n'a
        // pas à être redemandé, on le revérifie tout seul.
        if !wifiOK, !checking, let verified, verified.peer == selectedPeer, verified.code == code {
            checkCode()
        }
    }

    /// Message d'aide tant que le code n'est pas vérifié.
    private func wifiHint() {
        guard !wifiOK, !checking else { return }
        if browserDenied {
            wifiMessage = String(localized: "macOS is blocking local network access: allow PhotoRestore in System Settings > Privacy & Security > Local Network, then refresh.")
        } else if peers.isEmpty {
            wifiMessage = String(localized: "No iPhone found. Open PhotoRestore on the iPhone, on the same Wi-Fi as this Mac, and allow local network access if it asks.")
        } else if selectedPeer.isEmpty {
            wifiMessage = String(localized: "Several iPhones have PhotoRestore open: choose the one to use.")
        } else {
            wifiMessage = String(localized: "Enter the code shown by PhotoRestore on the iPhone, then click Check.")
        }
    }

    /// Vérifie le code saisi en ouvrant une connexion chiffrée vers l'iPhone.
    func checkCode() {
        guard !checking, !selectedPeer.isEmpty else { return }
        guard NetTransport.isComplete(code) else {
            wifiOK = false
            wifiMessage = String(localized: "The code is 12 characters long, like ABCD-2345-EFGH: copy the one shown on the iPhone.")
            return
        }
        checking = true
        wifiMessage = String(localized: "Checking the code…")
        let peer = selectedPeer, code = code
        Task {
            let result = await NetClient.check(peer: peer, code: code)
            checking = false
            guard peer == selectedPeer, code == self.code else { return }
            switch result {
            case .ok:
                wifiOK = true
                verified = (peer, code)
                defaults.set(peer, forKey: "dernierIphoneWifi")
                // Le message d'erreur d'une tentative précédente contredirait « Prêt » : on l'efface.
                if phase == .failed { phase = .idle; status = "" }
                wifiMessage = String(localized: "Ready. A restore needs PhotoRestore on screen on the iPhone; an export, once allowed there, can continue with the iPhone locked (iOS 26 or later).")
            case .badCode:
                wifiOK = false
                wifiMessage = String(localized: "Code refused by the iPhone. Copy the code shown by PhotoRestore.")
            case .unreachable(let detail):
                wifiOK = false
                wifiMessage = String(localized: "The iPhone is not responding (\(detail)). Check that PhotoRestore is open in the foreground on it and that it is on the same Wi-Fi.")
            }
            autoStartIfAsked()
        }
    }

    // MARK: - Appareil

    /// Relit la liste des appareils, puis cherche l'app PhotoRestore sur celui qui est choisi.
    func refresh() {
        applyAutoLink()
        guard link == .cable else {
            startBrowsing()
            return
        }
        browser?.cancel()
        browser = nil
        guard !refreshing else { return }
        refreshing = true
        Task {
            await loadDevices()
            await inspectDevice()
            refreshing = false
            autoStartIfAsked()
        }
    }

    private func loadDevices() async {
        guard await Self.run(["--find", "devicectl"]).status == 0 else {
            devices = []
            deviceOK = false
            xcodeMissing = true
            deviceMessage = String(localized: "Xcode was not found: the devicectl tool, which comes with Xcode, is used to talk to the iPhone. Install Xcode from the App Store, open it once, then refresh.")
            return
        }
        xcodeMissing = false
        let file = Self.temporaryFile("appareils")
        defer { try? FileManager.default.removeItem(at: file) }
        _ = await Self.run(["devicectl", "list", "devices", "--json-output", file.path])
        var found: [Device] = []
        if let data = try? Data(contentsOf: file),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let result = root["result"] as? [String: Any],
           let list = result["devices"] as? [[String: Any]] {
            for entry in list {
                let hardware = entry["hardwareProperties"] as? [String: Any] ?? [:]
                let properties = entry["deviceProperties"] as? [String: Any] ?? [:]
                let connection = entry["connectionProperties"] as? [String: Any] ?? [:]
                guard let udid = hardware["udid"] as? String,
                      (hardware["platform"] as? String) == "iOS",
                      (connection["pairingState"] as? String) == "paired",
                      (connection["tunnelState"] as? String) != "unavailable" else { continue }
                found.append(Device(id: udid,
                                    name: properties["name"] as? String ?? "iPhone",
                                    model: hardware["marketingName"] as? String ?? "iOS",
                                    wired: (connection["transportType"] as? String) == "wired"))
            }
        }
        devices = found.sorted { $0.name < $1.name }
        if !devices.contains(where: { $0.id == selectedDevice }) {
            let last = defaults.string(forKey: "dernierAppareil") ?? ""
            selectedDevice = devices.first(where: { $0.id == last })?.id ?? (devices.count == 1 ? devices[0].id : "")
        }
    }

    private func deviceChanged() {
        guard !refreshing else { return }
        refreshing = true
        Task {
            await inspectDevice()
            refreshing = false
        }
    }

    /// Cherche l'app PhotoRestore installée sur l'appareil choisi et vérifie qu'il est déverrouillé.
    private func inspectDevice() async {
        guard !devices.isEmpty else {
            if xcodeMissing { return }
            deviceOK = false
            deviceMessage = String(localized: "No iPhone detected. Plug it in with its cable, unlock it and accept “Trust This Computer”, then refresh.")
            return
        }
        guard !selectedDevice.isEmpty else {
            deviceOK = false
            deviceMessage = String(localized: "Several devices are connected: choose the one to use.")
            return
        }
        defaults.set(selectedDevice, forKey: "dernierAppareil")
        let udid = selectedDevice

        let appsFile = Self.temporaryFile("apps")
        defer { try? FileManager.default.removeItem(at: appsFile) }
        let apps = await Self.run(["devicectl", "device", "info", "apps", "--device", udid, "--json-output", appsFile.path])
        guard udid == selectedDevice else { return }

        var installed: [String] = []
        if apps.status == 0,
           let data = try? Data(contentsOf: appsFile),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let result = root["result"] as? [String: Any],
           let list = result["apps"] as? [[String: Any]] {
            installed = list.filter { ($0["name"] as? String) == "PhotoRestore" }.compactMap { $0["bundleIdentifier"] as? String }
        }
        let saved = defaults.string(forKey: "identifiantApp.\(udid)") ?? ""

        if apps.status != 0 {
            // L'appareil ne répond pas : on garde l'identifiant connu, l'utilisateur peut aussi le saisir.
            bundleID = saved
            deviceOK = !saved.isEmpty
            deviceMessage = String(localized: "The iPhone is not responding. Check that it is plugged in and unlocked, then refresh.")
            return
        }
        guard let found = installed.first(where: { $0 == saved }) ?? installed.first else {
            bundleID = saved
            deviceOK = !saved.isEmpty
            deviceMessage = String(localized: "The PhotoRestore app was not found on this iPhone. Install it with Xcode (see the README), or enter its identifier below if it has another name.")
            return
        }
        bundleID = found
        defaults.set(found, forKey: "identifiantApp.\(udid)")
        deviceOK = true

        // État de verrouillage : simple indication, le transfert réessaie de toute façon.
        let lockFile = Self.temporaryFile("verrou")
        defer { try? FileManager.default.removeItem(at: lockFile) }
        let lock = await Self.run(["devicectl", "device", "info", "lockState", "--device", udid, "--json-output", lockFile.path])
        guard udid == selectedDevice else { return }
        var locked = false
        if lock.status == 0,
           let data = try? Data(contentsOf: lockFile),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let result = root["result"] as? [String: Any] {
            locked = (result["passcodeRequired"] as? Bool) == true
        }
        deviceMessage = locked
            ? String(localized: "The iPhone is locked: unlock it and open PhotoRestore before starting a transfer.")
            : String(localized: "Ready. Keep the iPhone unlocked, with PhotoRestore open in the foreground.")
    }

    /// L'utilisateur a saisi l'identifiant de l'app à la main.
    func bundleIDEdited() {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !selectedDevice.isEmpty else { return }
        bundleID = trimmed
        defaults.set(trimmed, forKey: "identifiantApp.\(selectedDevice)")
        deviceOK = true
    }

    // MARK: - Transfert

    var lastExportFolder: String? { defaults.string(forKey: "dernierDossierExport") }
    var lastRestoreFolder: String? { defaults.string(forKey: "dernierDossierRestauration") }

    /// Lance `export.sh` ou `restore.sh` sur le dossier choisi.
    func start(_ kind: Kind, folder: URL, limit: Int = 0) {
        guard canStart else { return }
        let scriptName = kind == .export ? "export" : "restore"
        guard let script = Bundle.main.url(forResource: scriptName, withExtension: "sh") else {
            phase = .failed
            status = String(localized: "The script \(scriptName).sh is missing from the app: rebuild it from the complete repository.")
            return
        }

        self.kind = kind
        self.folder = folder.path
        defaults.set(folder.path, forKey: kind == .export ? "dernierDossierExport" : "dernierDossierRestauration")
        log = []
        pending = ""
        stopRequested = false
        failureExplained = false
        lotsDone = 0; lotsSkipped = 0
        photos = 0; livePhotos = 0; videos = 0; duplicates = 0; failures = 0; ignored = 0
        received = 0; libraryTotal = nil; alreadyReceived = 0; exportLimit = limit
        progress = nil

        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        // Les scripts parlent la langue de l'app, et lui envoient des lignes « @pr » qu'elle lit
        // pour suivre l'avancement sans dépendre de cette langue.
        environment["PHOTORESTORE_LANG"] = Self.language
        environment["PHOTORESTORE_MACHINE"] = "1"
        switch link {
        case .cable:
            environment["DEVICE"] = selectedDevice
            environment["BUNDLE_ID"] = bundleID
            environment["PHOTORESTORE_TRANSPORT"] = nil
        case .wifi:
            // Les scripts appellent ce même binaire, en mode `--copy`, à la place de devicectl.
            environment["PHOTORESTORE_TRANSPORT"] = "network"
            environment["PHOTORESTORE_COPY"] = Bundle.main.executablePath
            environment["PHOTORESTORE_PEER"] = selectedPeer
            environment["PHOTORESTORE_CODE"] = code
        }
        var arguments = [script.path]

        switch kind {
        case .export:
            status = String(localized: "Request sent to the iPhone…")
            if limit > 0 { arguments += ["--limit", String(limit)] }
        case .restore:
            // Même règle que restore.sh : un lot par sous-dossier, ou le dossier lui-même s'il n'en a pas.
            let children = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            let lots = children.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            lotsTotal = max(lots.count, 1)
            progress = 0
            status = String(localized: "Preparing the first batch…")
            // Le bundle est en lecture seule : l'état des lots terminés va dans Application Support,
            // un dossier par couple appareil + dossier source.
            guard let state = stateDirectory(for: folder) else {
                phase = .failed
                status = String(localized: "Could not create the app's state folder.")
                return
            }
            environment["PHOTORESTORE_STATE"] = state.path
        }
        arguments.append(folder.path)
        updateCounts()

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/zsh")
        task.arguments = arguments
        task.environment = environment
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            let text = String(decoding: data, as: UTF8.self)
            Task { @MainActor in self?.consume(text) }
        }
        task.terminationHandler = { [weak self] finished in
            let code = finished.terminationStatus
            Task { @MainActor in
                // Laisse le temps aux dernières lignes d'arriver avant d'afficher le bilan.
                try? await Task.sleep(nanoseconds: 300_000_000)
                self?.finished(code)
            }
        }
        do {
            try task.run()
        } catch {
            phase = .failed
            status = String(localized: "Could not run the script: \(error.localizedDescription)")
            return
        }
        process = task
        phase = .running
        // Un transfert dure longtemps : le Mac ne doit pas se mettre en veille au milieu.
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled],
            reason: "Transfert de photos avec l'iPhone") // texte technique, jamais affiché dans l'app
    }

    /// Arrête le transfert. Rien n'est perdu : les scripts reprennent là où ils se sont arrêtés.
    func stop() {
        guard let process, process.isRunning else { return }
        stopRequested = true
        status = String(localized: "Stopping…")
        // Le script attend souvent une copie devicectl : on arrête d'abord ses enfants.
        let killer = Process()
        killer.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        killer.arguments = ["-TERM", "-P", String(process.processIdentifier)]
        try? killer.run()
        killer.waitUntilExit()
        process.terminate()
    }

    private func finished(_ code: Int32) {
        if !pending.isEmpty { handle(line: pending); pending = "" }
        process = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        updateCounts()
        if stopRequested {
            phase = .stopped
            status = String(localized: "Stopped. Run the same action on the same folder to resume.")
        } else if code == 0 {
            phase = .finished
            progress = 1
            status = kind == .export
                ? String(localized: "Export finished in \(folder).")
                : String(localized: "Restore finished.")
        } else {
            phase = .failed
            if !failureExplained {
                status = String(localized: "The transfer stopped on an error (see the log). Run the same action again to resume.")
            }
        }
    }

    private func stateDirectory(for source: URL) -> URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let device = link == .cable ? selectedDevice : "wifi:" + selectedPeer
        let digest = SHA256.hash(data: Data((device + "\n" + source.standardizedFileURL.path).utf8))
        var name = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        // Sans reprise, un dossier d'état neuf : tous les lots sont renvoyés (les doublons restent sautés par l'iPhone).
        if !resume { name += "-" + String(Int(Date().timeIntervalSince1970)) }
        let directory = support.appendingPathComponent("PhotoRestore/state/\(name)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            return directory
        } catch {
            return nil
        }
    }

    // MARK: - Lecture de la sortie des scripts

    private func consume(_ text: String) {
        pending += text
        while let newline = pending.firstIndex(of: "\n") {
            let line = String(pending[..<newline])
            pending = String(pending[pending.index(after: newline)...])
            handle(line: line)
        }
    }

    /// Les scripts écrivent deux sortes de lignes : des messages pour l'utilisateur, dans sa langue,
    /// qui vont tels quels dans le journal ; et des lignes « @pr<TAB>événement<TAB>champs… »,
    /// indépendantes de la langue, que l'app interprète ici (fonction `machine` des scripts).
    private func handle(line: String) {
        guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        guard line.hasPrefix("@pr\t") else {
            log.append(line)
            if log.count > 3000 { log.removeFirst(log.count - 3000) }
            return
        }
        let fields = line.components(separatedBy: "\t")
        guard fields.count >= 2 else { return }
        func text(_ index: Int) -> String { fields.count > index ? fields[index] : "" }
        func number(_ index: Int) -> Int { Int(text(index)) ?? 0 }
        let lot = text(2)

        // Tout autre événement veut dire que le script a repris la main : plus de décompte.
        if fields[1] == "retry-in" {
            retryAt = Date().addingTimeInterval(TimeInterval(number(2)))
            return
        }
        retryAt = nil

        switch fields[1] {
        // Restauration
        case "lot-start":
            status = String(localized: "Batch \(lot): sending \(number(3)) files (\(text(4))) to the iPhone…")
        case "lot-copied":
            status = String(localized: "Batch \(lot): import in progress on the iPhone…")
        case "lot-skipped":
            lotsDone += 1
            lotsSkipped += 1
        case "lot-done":
            lotsDone += 1
            let json = fields.dropFirst(3).joined(separator: "\t")
            if let result = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] {
                photos += result["photos"] as? Int ?? 0
                livePhotos += result["livePhotos"] as? Int ?? 0
                videos += result["videos"] as? Int ?? 0
                duplicates += result["duplicates"] as? Int ?? 0
                ignored += result["skipped"] as? Int ?? 0
                failures += (result["failed"] as? [Any])?.count ?? 0
            }
            status = String(localized: "Batch \(lot) done.")
        case "lot-error":
            failureExplained = true
            status = text(3) == "missing-folder"
                ? String(localized: "Batch \(lot): folder not found.")
                : String(localized: "Batch \(lot): the copy to the iPhone failed. Run the same action again to resume.")

        // Export
        case "total":
            libraryTotal = number(2)
            alreadyReceived = number(3)
            status = String(localized: "The iPhone is preparing the batches…")
        case "lot-received":
            received += number(3)
            status = String(localized: "Batch \(lot) received and verified. The iPhone is preparing the next one…")
        case "app-restarted":
            status = String(localized: "The app was relaunched on the iPhone: the request is being sent again.")
        case "unreachable":
            status = String(localized: "Cannot reach the iPhone: check that it is unlocked, with PhotoRestore open. The transfer will resume by itself.")
        case "copy-retry":
            status = String(localized: "Batch \(lot): the copy failed, trying again…")
        case "lot-lost":
            failureExplained = true
            status = String(localized: "Batch \(lot): could not be retrieved. Nothing is lost, run the export again to resume.")
        case "stopped-by-app":
            failureExplained = true
            let reason = fields.dropFirst(2).joined(separator: " ")
            status = String(localized: "Export stopped by the iPhone app: \(reason)")
        case "failures":
            failures = number(2)

        // Liaison Wi-Fi refusée avant de commencer (code de sortie de l'outil de copie)
        case "link-error":
            failureExplained = true
            wifiOK = false
            switch number(2) {
            case 3:
                status = String(localized: "Code refused by the iPhone. Copy the code shown by PhotoRestore.")
            case 4:
                status = String(localized: "iPhone not found on the network: PhotoRestore must be open in the foreground, on the same Wi-Fi as the Mac.")
            default:
                status = String(localized: "The Wi-Fi link with the iPhone failed (see the log).")
            }
            wifiMessage = status
        default:
            break
        }

        switch kind {
        case .restore:
            if lotsTotal > 0 { progress = min(1, Double(lotsDone) / Double(lotsTotal)) }
        case .export:
            if exportLimit > 0 {
                progress = min(1, Double(received) / Double(exportLimit))
            } else if let libraryTotal, libraryTotal > 0 {
                progress = min(1, Double(alreadyReceived + received) / Double(libraryTotal))
            }
        }
        updateCounts()
    }

    private func updateCounts() {
        switch kind {
        case .restore:
            counts = [(String(localized: "Batches processed"), lotsDone), (String(localized: "Batches to process"), lotsTotal),
                      (String(localized: "Photos"), photos), (String(localized: "Live Photos"), livePhotos), (String(localized: "Videos"), videos),
                      (String(localized: "Duplicates skipped"), duplicates), (String(localized: "Failures"), failures)]
            if lotsSkipped > 0 { counts.insert((String(localized: "Batches already done, skipped"), lotsSkipped), at: 2) }
            if ignored > 0 { counts.append((String(localized: "Files ignored"), ignored)) }
        case .export:
            // Même nombre que « Reçus par le Mac » sur l'iPhone : tout ce que le dossier contient.
            counts = [(String(localized: "Items received"), alreadyReceived + received)]
            if alreadyReceived > 0 { counts.append((String(localized: "Of which during this export"), received)) }
            if let libraryTotal { counts.append((String(localized: "Items to export in total"), libraryTotal)) }
            counts.append((String(localized: "Failures"), failures))
        }
    }

    /// Langue de l'interface, transmise aux scripts et à l'outil de copie : « fr » ou « en ».
    static var language: String {
        (Bundle.main.preferredLocalizations.first ?? "en").hasPrefix("fr") ? "fr" : "en"
    }

    // MARK: - Lancement automatique (pour vérifier l'app sans cliquer)

    /// `-PRAutoLink wifi|cable` choisit la liaison ; en Wi-Fi, `-PRAutoCode <code>` saisit le code
    /// et le vérifie dès que l'iPhone est trouvé.
    private var autoLinkApplied = false
    private func applyAutoLink() {
        guard !autoLinkApplied else { return }
        autoLinkApplied = true
        let arguments = launchArguments
        if let wanted = (arguments["PRAutoLink"] as? String).flatMap(Link.init(rawValue:)), wanted != link {
            link = wanted
        }
        guard link == .wifi, let autoCode = arguments["PRAutoCode"] as? String else { return }
        code = Self.display(autoCode)
        Task {
            for _ in 0..<40 where selectedPeer.isEmpty { try? await Task.sleep(nanoseconds: 250_000_000) }
            checkCode()
        }
    }

    /// `-PRReplay <fichier> [-PRReplayKind export|restore]` rejoue dans l'interface la sortie d'un
    /// script enregistrée dans un fichier (avec PHOTORESTORE_MACHINE=1), sans iPhone : sert à
    /// vérifier la lecture des lignes « @pr » et l'affichage du bilan.
    func replayIfAsked() {
        let arguments = launchArguments
        guard !autoStarted, let path = arguments["PRReplay"] as? String,
              let text = try? String(contentsOfFile: path, encoding: .utf8) else { return }
        autoStarted = true
        kind = (arguments["PRReplayKind"] as? String) == "restore" ? .restore : .export
        folder = path
        log = []
        lotsTotal = kind == .restore ? max(1, text.components(separatedBy: "\n").filter { $0.hasPrefix("@pr\tlot-start") || $0.hasPrefix("@pr\tlot-skipped") }.count) : 0
        phase = .running
        consume(text)
        // Un enregistrement qui s'arrête sur une attente reste « en cours », pour voir le décompte.
        if text.split(separator: "\n").last?.hasPrefix("@pr\tretry-in") == true { return }
        finished(text.contains("@pr\tlink-error") || text.contains("@pr\tlot-lost") ? 1 : 0)
    }

    /// `-PRAutoExport <dossier> [-PRAutoLimit N]` ou `-PRAutoRestore <dossier>` sur la ligne de
    /// commande lance l'action dès que l'iPhone est prêt. Voir CLAUDE.md.
    private func autoStartIfAsked() {
        guard !autoStarted, canStart else { return }
        if let path = launchArguments["PRAutoExport"] as? String {
            autoStarted = true
            let limit = Int(launchArguments["PRAutoLimit"] as? String ?? "") ?? 0
            start(.export, folder: URL(fileURLWithPath: path), limit: limit)
        } else if let path = launchArguments["PRAutoRestore"] as? String {
            autoStarted = true
            start(.restore, folder: URL(fileURLWithPath: path))
        }
    }

    // MARK: - Outils

    private static func temporaryFile(_ name: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("photorestore-\(name)-\(UUID().uuidString).json")
    }

    /// Lance `xcrun` avec ces arguments et attend la fin, sans bloquer l'interface.
    private static func run(_ arguments: [String]) async -> ToolResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let task = Process()
                task.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
                task.arguments = arguments
                let pipe = Pipe()
                task.standardOutput = pipe
                task.standardError = pipe
                do {
                    try task.run()
                } catch {
                    continuation.resume(returning: ToolResult(status: -1, output: error.localizedDescription))
                    return
                }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                task.waitUntilExit()
                continuation.resume(returning: ToolResult(status: task.terminationStatus, output: String(decoding: data, as: UTF8.self)))
            }
        }
    }
}
